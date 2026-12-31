#!/usr/bin/env python3
"""字符串目录要和代码里的文字一致。

用法：check_strings.py <DerivedData 目录> [--write]
编译器会把代码里要翻译的文字导出成 .stringsdata，这里用 Xcode 自带的 xcstringstool 合并后比较。
"""

import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

CATALOG = Path(__file__).resolve().parent.parent / "apple/KeAppHost/Localizable.xcstrings"


def main() -> int:
    data = [str(p) for p in Path(sys.argv[1]).rglob("*.stringsdata") if "KeUI.build" in str(p) or "Ke.build" in str(p)]
    if not data:
        print("error: 没有找到 .stringsdata，先构建一次 iOS 版")
        return 1
    with tempfile.TemporaryDirectory() as folder:
        copy = Path(folder) / CATALOG.name
        shutil.copy(CATALOG, copy)
        command = ["xcrun", "xcstringstool", "sync", str(copy)]
        for path in data:
            command += ["--stringsdata", path]
        subprocess.run(command, check=True)
        old, new = json.loads(CATALOG.read_text())["strings"], json.loads(copy.read_text())["strings"]
        stale = [key for key, value in new.items() if value.get("extractionState") == "stale"]
        if old == new and not stale:
            return 0
        if "--write" in sys.argv:
            content = json.loads(copy.read_text())
            for key in stale:
                del content["strings"][key]
            CATALOG.write_text(json.dumps(content, ensure_ascii=False, indent=2, separators=(",", " : ")) + "\n")
            print("已更新字符串目录")
            return 0
    for key in sorted(new.keys() - old.keys()):
        print(f"error: 字符串目录里缺少“{key}”")
    for key in stale:
        print(f"error: 字符串目录里的“{key}”已经没人用了")
    print("error: 运行 python3 scripts/check_strings.py <DerivedData 目录> --write 更新")
    return 1


if __name__ == "__main__":
    sys.exit(main())
