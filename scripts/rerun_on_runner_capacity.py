#!/usr/bin/env python3
"""检查因为排不到 xcode-27 机器而失败时，重跑失败的部分。

只认 GitHub 明说“没有等到机器”的那一种。测试失败、超时、有人取消，都不重跑；拿不准也不重跑。
由 .github/workflows/rerun-on-runner-capacity.yml 在每次 Checks 结束后运行。
"""

import json
import os
from collections.abc import Callable, Iterator
from pathlib import Path
from urllib.request import Request, urlopen

WORKFLOW = ".github/workflows/ci.yml"
# 这三个名字要和 ci.yml 里的一样，测试会核对。
APP, GATE, GATE_STEP = "app", "verify", "Require both jobs to pass"
# 连第一次在内，一共最多跑几次。
MAX_ATTEMPTS = 3

NOT_ACQUIRED = (".github", "failure", "The job was not acquired by Runner of type hosted even after multiple attempts")
# 机器紧张时，GitHub 有时会多给这一条提醒。
BUSY = (
    ".github", "notice",
    "Due to capacity constraints, jobs targeting macOS arm64 runners may experience longer queue times.",
)

Ask = Callable[[str, str], object]


def pages(ask: Ask, path: str, key: str | None = None) -> Iterator[dict]:
    page = 1
    while True:
        answer = ask("GET", f"{path}?per_page=100&page={page}")
        items = answer[key] if key else answer
        yield from items
        if len(items) < 100:
            return
        page += 1


def only_gate_failed(job: dict) -> bool:
    """verify 自己没出问题，只是因为 app 没通过才失败。"""
    failed = [(step["name"], step["conclusion"]) for step in job["steps"] if step["conclusion"] != "success"]
    return job["name"] == GATE and job["conclusion"] == "failure" and failed == [(GATE_STEP, "failure")]


def rerun_if_no_runner(run: dict, repository: str, ask: Ask) -> str:
    """需要时重跑，返回做了什么、为什么。"""
    attempt = run["run_attempt"]
    path = f"/repos/{repository}/actions/runs/{run['id']}"
    if run["path"] != WORKFLOW:
        return f"Skip: the run used {run['path']}, not {WORKFLOW}."
    # verify 总会运行，所以排不到机器时整次运行是 failure。cancelled 是有人取消的。
    if run["conclusion"] != "failure":
        return f"Skip: the run concluded {run['conclusion']}."
    if attempt >= MAX_ATTEMPTS:
        return f"Skip: attempt {attempt} reached the limit of {MAX_ATTEMPTS}."

    jobs = list(pages(ask, f"{path}/attempts/{attempt}/jobs", "jobs"))
    apps = [job for job in jobs if job["name"] == APP]
    if len(apps) != 1:
        return f"Skip: expected one {APP!r} job, found {len(apps)}."
    app = apps[0]
    if app["conclusion"] != "cancelled":
        return f"Skip: {APP!r} concluded {app['conclusion']}."
    if app["runner_id"] or app["runner_name"] or app["steps"]:
        return f"Skip: {APP!r} had already started on a runner."
    for job in jobs:
        if job is not app and job["conclusion"] != "success" and not only_gate_failed(job):
            return f"Skip: {job['name']!r} concluded {job['conclusion']}."

    # 排队时被人取消，也是没有机器、没有步骤，只有 GitHub 的说明能分清。
    check = int(app["check_run_url"].rsplit("/", 1)[-1])
    notes = {
        (note["path"], note["annotation_level"], note["message"])
        for note in pages(ask, f"/repos/{repository}/check-runs/{check}/annotations")
    }
    if NOT_ACQUIRED not in notes or notes - {NOT_ACQUIRED, BUSY}:
        return f"Skip: GitHub did not say that {APP!r} was cancelled for lack of a runner."

    now = ask("GET", path)
    if (now["run_attempt"], now["status"]) != (attempt, "completed"):
        return "Skip: the run has already been started again."
    ask("POST", f"{path}/rerun-failed-jobs")
    return f"No runner was available. Started attempt {attempt + 1} of at most {MAX_ATTEMPTS}."


def ask_github(method: str, path: str) -> object:
    headers = {
        "Accept": "application/vnd.github+json",
        "Authorization": f"Bearer {os.environ['GITHUB_TOKEN']}",
        "X-GitHub-Api-Version": "2022-11-28",
    }
    request = Request(f"{os.environ['GITHUB_API_URL']}{path}", headers=headers, method=method)
    with urlopen(request, timeout=30) as response:
        body = response.read()
    # 重跑成功时，GitHub 不一定回内容。
    return json.loads(body) if body else None


def main() -> None:
    run = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text(encoding="utf-8"))["workflow_run"]
    print(f"Checks run {run['id']}, attempt {run['run_attempt']}.", flush=True)
    print(rerun_if_no_runner(run, os.environ["GITHUB_REPOSITORY"], ask_github))


if __name__ == "__main__":
    main()
