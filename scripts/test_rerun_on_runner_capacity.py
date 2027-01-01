#!/usr/bin/env python3
"""自动重跑的测试：只有排不到机器才重跑，最多跑三次。不连网。"""

import json
import os
import re
import unittest
from copy import deepcopy
from io import BytesIO
from pathlib import Path
from unittest.mock import patch

from rerun_on_runner_capacity import (
    APP, BUSY, GATE, GATE_STEP, MAX_ATTEMPTS, NOT_ACQUIRED, WORKFLOW, ask_github, rerun_if_no_runner,
)

ROOT = Path(__file__).resolve().parent.parent
REPOSITORY = "yepengfan/ke-app"
API = "https://api.github.com"
RUN_PATH = f"/repos/{REPOSITORY}/actions/runs/53075069910"
CHECK_PATH = f"/repos/{REPOSITORY}/check-runs/164351357985"

# 2027 年 1 月 1 日真实发生的一次，只留用得到的字段。同一天的 53071109020 也是这样。
RUN = {"id": 53075069910, "path": WORKFLOW, "run_attempt": 1, "status": "completed", "conclusion": "failure"}
JOBS = [
    {
        "name": "workflows", "conclusion": "success", "runner_id": 1000007236, "runner_name": "GitHub Actions 1000007236",
        "steps": [{"name": "Check workflows", "conclusion": "success"}],
    },
    {
        "name": "app", "conclusion": "cancelled", "runner_id": 0, "runner_name": "", "steps": [],
        "check_run_url": f"{API}{CHECK_PATH}",
    },
    {
        "name": "verify", "conclusion": "failure", "runner_id": 1000007252, "runner_name": "GitHub Actions 1000007252",
        "steps": [
            {"name": "Set up job", "conclusion": "success"},
            {"name": "Require both jobs to pass", "conclusion": "failure"},
            {"name": "Complete job", "conclusion": "success"},
        ],
    },
]


def note(path: str, level: str, message: str) -> dict:
    return {"path": path, "annotation_level": level, "message": message}


class RerunTests(unittest.TestCase):
    def setUp(self) -> None:
        self.run_ = deepcopy(RUN)
        self.jobs = deepcopy(JOBS)
        self.workflows, self.app, self.gate = self.jobs
        self.notes = [note(*NOT_ACQUIRED)]
        self.now = self.run_
        self.posted: list[str] = []

    def github(self, method: str, path: str) -> object:
        if method == "POST":
            self.posted.append(path)
            return None
        return {
            RUN_PATH: self.now,
            f"{RUN_PATH}/attempts/{self.run_['run_attempt']}/jobs?per_page=100&page=1": {"jobs": self.jobs},
            f"{CHECK_PATH}/annotations?per_page=100&page=1": self.notes,
        }[path]

    def assert_reruns(self, ask=None) -> None:
        result = rerun_if_no_runner(self.run_, REPOSITORY, ask or self.github)
        self.assertEqual(self.posted, [f"{RUN_PATH}/rerun-failed-jobs"], result)

    def assert_skips(self, reason: str) -> None:
        result = rerun_if_no_runner(self.run_, REPOSITORY, self.github)
        self.assertIn(reason, result)
        self.assertEqual(self.posted, [])

    def test_排不到机器就重跑(self) -> None:
        self.assert_reruns()

    def test_多一条机器紧张的提醒也重跑(self) -> None:
        self.notes.append(note(*BUSY))
        self.assert_reruns()

    def test_最多跑三次(self) -> None:
        self.assertEqual(MAX_ATTEMPTS, 3)
        self.run_["run_attempt"] = 2
        self.assert_reruns()
        self.posted.clear()
        for attempt in (3, 4):
            self.run_["run_attempt"] = attempt
            self.assert_skips("reached the limit")

    def test_真正的失败不重跑(self) -> None:
        started = {"runner_id": 7, "runner_name": "GitHub Actions 7"}
        failed = [{"name": "Run the daily checks", "conclusion": "failure"}]
        stopped = [{"name": "Run the daily checks", "conclusion": "cancelled"}]
        for name, change, reason in [
            ("测试没通过", {**started, "conclusion": "failure", "steps": failed}, "concluded failure"),
            ("跑到一半超时", {**started, "conclusion": "cancelled", "steps": stopped}, "already started"),
            ("刚拿到机器就停了", {**started, "conclusion": "cancelled"}, "already started"),
            ("GitHub 算作超时", {"conclusion": "timed_out"}, "concluded timed_out"),
            ("其实通过了", {**started, "conclusion": "success"}, "concluded success"),
        ]:
            with self.subTest(name):
                self.app.clear()
                self.app.update(deepcopy(JOBS[1]), **change)
                self.assert_skips(reason)

    def test_别的检查也没通过就不重跑(self) -> None:
        for conclusion in ("failure", "cancelled", "skipped"):
            with self.subTest(conclusion):
                self.workflows["conclusion"] = conclusion
                self.assert_skips(f"'workflows' concluded {conclusion}")

    def test_verify_自己出了问题就不重跑(self) -> None:
        self.gate["steps"][0]["conclusion"] = "failure"
        self.assert_skips("'verify' concluded failure")

    def test_有人取消就不重跑(self) -> None:
        other = note(".github", "failure", "The run was canceled by @someone.")
        for name, notes in {
            "没有说明": [], "别的说明": [other], "两种说明都有": [note(*NOT_ACQUIRED), other], "只说机器紧张": [note(*BUSY)],
        }.items():
            with self.subTest(name):
                self.notes = notes
                self.assert_skips("did not say")

    def test_整次运行不是失败就不用看(self) -> None:
        for conclusion in ("success", "cancelled", "timed_out"):
            with self.subTest(conclusion):
                self.run_["conclusion"] = conclusion
                self.assert_skips(f"the run concluded {conclusion}")

    def test_别的工作流不重跑(self) -> None:
        self.run_["path"] = ".github/workflows/release.yml"
        self.assert_skips("release.yml")

    def test_找不到_app_就不重跑(self) -> None:
        self.app["name"] = "other"
        self.assert_skips("expected one 'app' job, found 0")

    def test_已经有人重跑就不再重跑(self) -> None:
        self.now = {**self.run_, "run_attempt": 2, "status": "queued", "conclusion": None}
        self.assert_skips("already been started again")

    def test_每个请求都带着工作流的_token(self) -> None:
        requests = []

        def respond(request, timeout):
            requests.append(request)
            answer = self.github(request.get_method(), request.full_url.removeprefix(API))
            return BytesIO(b"" if answer is None else json.dumps(answer).encode())

        environment = {"GITHUB_API_URL": API, "GITHUB_TOKEN": "workflow-token"}
        with patch.dict(os.environ, environment), patch("rerun_on_runner_capacity.urlopen", respond):
            self.assert_reruns(ask_github)
        self.assertEqual([request.get_method() for request in requests], ["GET", "GET", "GET", "POST"])
        for request in requests:
            self.assertEqual(request.get_header("Authorization"), "Bearer workflow-token")


class NameTests(unittest.TestCase):
    """ci.yml 里改了名字，这边没跟着改，自动重跑就会悄悄失效。"""

    def setUp(self) -> None:
        self.checks = (ROOT / WORKFLOW).read_text()

    def test_等的就是_Checks(self) -> None:
        name = re.search(r"^name: (.+)$", self.checks, re.M)[1]
        rerun = (ROOT / ".github/workflows/rerun-on-runner-capacity.yml").read_text()
        self.assertEqual(re.findall(r"^    workflows: \[(.+)\]$", rerun, re.M), [name])

    def test_job_和步骤的名字对得上(self) -> None:
        jobs = dict(re.findall(r"^  ([\w-]+):\n((?:(?:    .*)?\n)+)", self.checks.split("\njobs:\n")[1], re.M))
        self.assertIn("runs-on: xcode-27\n", jobs[APP])
        self.assertIn(f"- name: {GATE_STEP}\n", jobs[GATE])
        for job in (APP, GATE):
            # 写了 name，GitHub 显示的就不是这个编号了。
            self.assertNotRegex(jobs[job], r"(?m)^    name:")


if __name__ == "__main__":
    unittest.main()
