#!/usr/bin/env python3
"""发布脚本的测试：不是标签、不在 main 上、试运行、缺密钥时，都走不到上传那一步。

不连网，也不用真的密钥：xcodebuild 换成一个只记下参数的假命令。
"""

import os
import re
import shutil
import subprocess
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path
from tempfile import TemporaryDirectory

from check_archive import needed_reasons

ROOT = Path(__file__).resolve().parent.parent
WORKFLOW = "yepengfan/ke-app/.github/workflows/release.yml"
TAG, MAIN = "refs/tags/v0.1.0", "refs/heads/main"
KEYS = {"APPLE_TEAM_ID": "TEAM", "ASC_KEY_ID": "KEY", "ASC_ISSUER_ID": "ISSUER"}


def run_on(event: str, ref: str, **more: str) -> dict[str, str]:
    """GitHub 在这种情况下会给的环境变量。"""
    return {
        "GITHUB_ACTIONS": "true", "GITHUB_EVENT_NAME": event, "GITHUB_REF": ref,
        "GITHUB_WORKFLOW_REF": f"{WORKFLOW}@{ref}", **more,
    }


RELEASE = run_on("push", TAG, RELEASE_MODE="release")
DRY_RUN = run_on("workflow_dispatch", MAIN, RELEASE_MODE="dry-run")
# 哪些情况不能上传。
REFUSED = {
    "在自己的电脑上": {},
    "不是 GitHub Actions": {**RELEASE, "GITHUB_ACTIONS": "false"},
    "别的工作流": {**RELEASE, "GITHUB_WORKFLOW_REF": f"yepengfan/ke-app/.github/workflows/ci.yml@{TAG}"},
    "别的仓库": {**RELEASE, "GITHUB_WORKFLOW_REF": f"someone/ke-app/.github/workflows/release.yml@{TAG}"},
    "推的是分支": run_on("push", MAIN, RELEASE_MODE="release"),
    "标签不是 vX.Y.Z": run_on("push", "refs/tags/v0.1", RELEASE_MODE="release"),
    "标签后面多了东西": run_on("push", "refs/tags/v0.1.0-beta", RELEASE_MODE="release"),
    "试运行": DRY_RUN,
    "在标签上手动运行": run_on("workflow_dispatch", TAG, RELEASE_MODE="release"),
    "没有核对过标签": run_on("push", TAG),
}


class Bench(unittest.TestCase):
    def setUp(self) -> None:
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)
        self.calls = self.folder / "calls"
        fake = self.folder / "bin/xcodebuild"
        fake.parent.mkdir()
        # 打包时看得到密钥也算错。最后故意失败，不往下走。
        fake.write_text('#!/bin/bash\nprintf "%s\\n" "$@" "key=${ASC_KEY_PATH:-}" >>"' + str(self.calls) + '"\nexit 99\n')
        fake.chmod(0o755)
        for platform in ("iOS", "macOS"):
            (self.folder / f"release/{platform}.xcarchive").mkdir(parents=True)

    def run_script(self, *command: str, root: Path = ROOT, **context: str) -> subprocess.CompletedProcess:
        environment = {
            "PATH": f"{self.folder / 'bin'}:{os.environ['PATH']}", "RUNNER_TEMP": str(self.folder),
            "RELEASE_DIR": str(self.folder / "release"), **context,
        }
        for name in ("GITHUB_ENV", "GITHUB_OUTPUT", "GITHUB_STEP_SUMMARY"):
            environment[name] = str(self.folder / name)
        return subprocess.run(command, cwd=root, env=environment, capture_output=True, text=True, timeout=30)

    def step(self, *arguments: str, **more) -> subprocess.CompletedProcess:
        return self.run_script("bash", "scripts/testflight.sh", *arguments, **more)

    def written(self, name: str) -> dict[str, str]:
        return dict(line.split("=", 1) for line in (self.folder / name).read_text().splitlines())


class UploadTests(Bench):
    def test_只有发版才上传(self) -> None:
        for name, context in REFUSED.items():
            with self.subTest(name):
                result = self.step("upload", "iOS", **{**context, **KEYS, "ASC_KEY_PATH": "/key.p8"})
                self.assertEqual(result.returncode, 1, result.stderr)
                self.assertIn("error: ", result.stderr)
                self.assertFalse(self.calls.exists())

    def test_缺任何一个密钥都不上传(self) -> None:
        full = {**KEYS, "ASC_KEY_PATH": "/key.p8"}
        for name in full:
            with self.subTest(name):
                result = self.step("upload", "iOS", **{**RELEASE, **full, name: ""})
                self.assertEqual(result.returncode, 1)
                self.assertIn(name, result.stderr)
                self.assertFalse(self.calls.exists())

    def test_发版时上传_只给内部测试(self) -> None:
        for platform in ("iOS", "macOS"):
            result = self.step("upload", platform, **RELEASE, **KEYS, ASC_KEY_PATH="/key.p8")
            self.assertEqual(result.returncode, 99, result.stderr)
            self.assertIn("-exportArchive", self.calls.read_text())
            options = (self.folder / "release/upload.plist").read_text()
            self.assertRegex(options, r"<key>destination</key>\s*<string>upload</string>")
            self.assertRegex(options, r"<key>teamID</key>\s*<string>TEAM</string>")
            self.assertRegex(options, r"<key>testFlightInternalTestingOnly</key>\s*<true/>")

    def test_导出不会变成上传(self) -> None:
        for context in (RELEASE, DRY_RUN):
            result = self.step("export", "iOS", **context, **KEYS, ASC_KEY_PATH="/key.p8")
            self.assertEqual(result.returncode, 99, result.stderr)
            options = (self.folder / "release/export.plist").read_text()
            self.assertRegex(options, r"<key>destination</key>\s*<string>export</string>")

    def test_查处理结果也只在发版时(self) -> None:
        for name, context in REFUSED.items():
            with self.subTest(name):
                result = self.run_script("node", "scripts/wait-for-testflight.mjs", "iOS", **context)
                self.assertEqual(result.returncode, 1)
                self.assertIn("docs/release.md", result.stderr)
        result = self.run_script("node", "scripts/wait-for-testflight.mjs", "iOS", **RELEASE)
        self.assertEqual(result.returncode, 1)
        self.assertIn("missing key", result.stderr)


class SourceTests(Bench):
    """在一个小仓库里试：main 上一个提交，旁边的分支上一个提交。"""

    def setUp(self) -> None:
        super().setUp()
        self.repository = self.folder / "repository"
        (self.repository / "scripts").mkdir(parents=True)
        shutil.copy(ROOT / "scripts/testflight.sh", self.repository / "scripts")
        self.git("init", "-q")
        self.git("commit", "-q", "--allow-empty", "-m", "main")
        self.git("update-ref", "refs/remotes/origin/main", "HEAD")

    def git(self, *arguments: str) -> str:
        identity = ["-c", "user.name=test", "-c", "user.email=test", "-c", "commit.gpgsign=false"]
        return subprocess.run(
            ["git", *identity, *arguments], cwd=self.repository, check=True, capture_output=True, text=True
        ).stdout.strip()

    def source(self, context: dict[str, str], **more: str) -> subprocess.CompletedProcess:
        return self.step("source", root=self.repository, **{**context, **more})

    def test_main_上的标签可以发版(self) -> None:
        result = self.source(run_on("push", TAG))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            self.written("GITHUB_OUTPUT"), {"commit": self.git("rev-parse", "HEAD"), "version": "0.1.0", "mode": "release"})

    def test_不在_main_上的标签不发版(self) -> None:
        self.git("commit", "-q", "--allow-empty", "-m", "branch")
        result = self.source(run_on("push", TAG))
        self.assertEqual(result.returncode, 1)
        self.assertIn("not on main", result.stderr)
        self.assertFalse((self.folder / "GITHUB_OUTPUT").exists())

    def test_手动运行只能是试运行(self) -> None:
        for ref in (MAIN, TAG):
            result = self.source(run_on("workflow_dispatch", ref), DRY_RUN="false")
            self.assertEqual(result.returncode, 1)
            self.assertFalse((self.folder / "GITHUB_OUTPUT").exists())
        result = self.source(run_on("workflow_dispatch", MAIN), DRY_RUN="true")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.written("GITHUB_OUTPUT")["mode"], "dry-run")


class KeyTests(Bench):
    def test_缺任何一个密钥都停(self) -> None:
        full = {**KEYS, "ASC_PRIVATE_KEY": "private"}
        for name in full:
            with self.subTest(name):
                result = self.step("key", **{**RELEASE, **full, name: ""})
                self.assertEqual(result.returncode, 1)
                self.assertIn(name, result.stderr)
                self.assertFalse((self.folder / "GITHUB_ENV").exists())

    def test_密钥文件只有自己能读_位置记下来好删(self) -> None:
        result = self.step("key", **RELEASE, **KEYS, ASC_PRIVATE_KEY="private")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn("private", result.stdout + result.stderr)
        places = self.written("GITHUB_ENV")
        self.assertEqual(Path(places["ASC_KEY_PATH"]).read_text(), "private\n")
        self.assertEqual(Path(places["ASC_KEY_PATH"]).stat().st_mode & 0o777, 0o600)
        self.assertEqual(str(Path(places["ASC_KEY_PATH"]).parent), places["ASC_KEY_DIR"])


class ArchiveTests(Bench):
    def test_打包不用账号(self) -> None:
        for platform in ("iOS", "macOS"):
            self.calls.unlink(missing_ok=True)
            result = self.step("archive", platform, MARKETING_VERSION="0.2.0", BUILD_NUMBER="202701010200")
            self.assertEqual(result.returncode, 99, result.stderr)
            arguments = self.calls.read_text().splitlines()
            self.assertIn(f"generic/platform={platform}", arguments)
            self.assertIn("CODE_SIGN_IDENTITY=-", arguments)
            self.assertIn("MARKETING_VERSION=0.2.0", arguments)
            self.assertIn("CURRENT_PROJECT_VERSION=202701010200", arguments)
            self.assertIn("key=", arguments)
            self.assertFalse([name for name in arguments if name.startswith(("-authentication", "-allowProvisioning"))])

    def test_构建号默认是_UTC_时间(self) -> None:
        self.step("archive", "iOS", TZ="Pacific/Auckland")
        [build] = re.findall(r"CURRENT_PROJECT_VERSION=(.*)", self.calls.read_text())
        made = datetime.strptime(build, "%Y%m%d%H%M").replace(tzinfo=timezone.utc)
        self.assertLess(abs(datetime.now(timezone.utc) - made), timedelta(minutes=2))


class SummaryTests(Bench):
    def test_写出每个平台的结果(self) -> None:
        (self.folder / "release/iOS-processing").write_text("Ready to test\n")
        result = self.step(
            "summary", **RELEASE, MARKETING_VERSION="0.1.0", BUILD_NUMBER="202701010200", COMMIT="abc",
            EXPORT_IOS="success", UPLOAD_IOS="success", EXPORT_MACOS="success", UPLOAD_MACOS="failure")
        self.assertEqual(result.returncode, 0, result.stderr)
        text = (self.folder / "GITHUB_STEP_SUMMARY").read_text()
        self.assertIn("| iOS | Succeeded | Succeeded | Ready to test |", text)
        self.assertIn("| macOS | Succeeded | Failed | Not run |", text)
        self.assertIn("Version: 0.1.0", text)


class PrivacyTests(unittest.TestCase):
    def test_认得出要说明原因的接口(self) -> None:
        self.assertEqual(needed_reasons({"_malloc", "_EKEventStoreChangedNotification"}), set())
        self.assertEqual(
            needed_reasons({"_OBJC_CLASS_$_NSUserDefaults", "_stat$INODE64"}),
            {"NSPrivacyAccessedAPICategoryUserDefaults", "NSPrivacyAccessedAPICategoryFileTimestamp"})


if __name__ == "__main__":
    unittest.main()
