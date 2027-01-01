#!/usr/bin/env python3
"""检查分层和几条写死的规矩。违反任何一条都算失败。"""

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APPLE = ROOT / "apple"

# 每一层能 import 什么。核心不依赖界面和 EventKit；swift test 会在真实的 Mac 上跑，所以那里也不许碰 EventKit。
ALLOWED = {
    "Sources/KeCore": {"Foundation", "Observation"},
    "Sources/KeEventKit": {"Foundation", "EventKit", "CoreLocation", "KeCore"},
    "Sources/KeLayout": {"Foundation", "CoreGraphics", "CoreText", "NaturalLanguage", "KeCore"},
    "Sources/KeUI": {"Foundation", "SwiftUI", "CoreText", "Network", "Synchronization", "KeCore", "KeLayout"},
    "Tests/KeCoreTests": {"Foundation", "Testing", "KeCore"},
    "Tests/KeLayoutTests": {"Foundation", "CoreGraphics", "Testing", "KeCore", "KeLayout"},
    "Tests/KeMenuTests": {"AppKit", "SwiftUI", "Testing", "KeCore", "KeLayout", "KeUI"},
    "Tests/KeStoreContractTests": {"Foundation", "Testing", "KeCore"},
}


def code(path: Path) -> list[str]:
    return [re.sub(r"\s*//.*", "", line) for line in path.read_text().splitlines()]


def problems(apple: Path, tracked: list[Path]) -> list[str]:
    found = []
    for folder, allowed in ALLOWED.items():
        for path in sorted((apple / folder).rglob("*.swift")):
            for number, line in enumerate(code(path), 1):
                match = re.match(r"\s*(?:@testable\s+)?import\s+(\w+)", line)
                if match and match[1] not in allowed:
                    found.append(f"{path}:{number}: {folder} 不能 import {match[1]}")
    for path in sorted((apple / "Sources").rglob("*.swift")):
        for number, line in enumerate(code(path), 1):
            if re.search(r"\b86[_]?400\b|\b604[_]?800\b", line):
                found.append(f"{path}:{number}: 日期计算用 Calendar，不用秒数")
    # 会读写系统日历的测试只能给模拟器构建，否则就可能在真实的 Mac 上跑起来。
    project = (apple / "Ke.xcodeproj/project.pbxproj").read_text()
    for name in ("systemtests", "uitests"):
        blocks = re.findall(r"buildSettings = \{(?:(?!\n\t\t\t\};).)*?com\.yepengfan\.ke\." + name + r".*?\n\t\t\t\};", project, re.S)
        if len(blocks) != 2 or any("SUPPORTED_PLATFORMS = iphonesimulator;" not in block for block in blocks):
            found.append(f"Ke.xcodeproj: {name} 只能支持 iphonesimulator")
    # Mac 开发版和用户在用的正式版是两个 app，日历权限和数据各管各的。
    for name, wanted in {"Debug": "com.yepengfan.ke.dev", "Release": None}.items():
        [block] = re.findall(r"/\* " + name + r" \*/ = \{\n\t*isa = XCBuildConfiguration;\n\t*buildSettings = \{\n\t*ASSETCATALOG.*?\n\t\t\t\};", project, re.S)
        found_identifier = re.search(r'"PRODUCT_BUNDLE_IDENTIFIER\[sdk=macosx\*\]" = ([\w.]+);', block)
        if (found_identifier and found_identifier[1]) != wanted:
            found.append(f"Ke.xcodeproj: Mac 的 {name} 标识应该是 {wanted or 'com.yepengfan.ke'}")
    # 用户可能正开着正式版。检查完只能按自己启动的进程号退出，不能按名字。
    for path in sorted((ROOT / "scripts").glob("*.sh")):
        for number, line in enumerate(path.read_text().splitlines(), 1):
            if re.search(r"\b(pkill|killall|osascript)\b", line):
                found.append(f"{path}:{number}: 只能按自己启动的进程号退出，不能按名字")
    for path in tracked:
        if path.is_file() and path.suffix not in {".png", ".avif", ".jpg"} and "\u2014" in path.read_text(errors="ignore"):
            found.append(f"{path}: 不用 U+2014，用普通的连字符")
    return found


def main() -> int:
    listed = subprocess.run(
        ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
        cwd=ROOT, check=True, capture_output=True, text=True,
    ).stdout
    found = problems(APPLE, [ROOT / name for name in listed.split("\0") if name])
    for problem in found:
        print(f"error: {problem}")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
