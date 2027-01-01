#!/bin/bash
# 普通打开 Mac 版时用哪个日历：开发版是虚构数据，正式版是全部系统日历。
#   scripts/check_launch.sh <开发版的产物目录> <正式版的产物目录>
# 直接问编译好的核心模块，和 app 里的是同一份。不启动 app，也不碰系统日历。
set -euo pipefail
folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
cat >"$folder/main.swift" <<'SWIFT'
import KeCore
print(LaunchChoice(arguments: ["Ke"]))
SWIFT

ask() {
    xcrun swiftc -target "$(uname -m)-apple-macos26.0" -module-cache-path "$folder/cache" -I "$1" \
        "$folder/main.swift" "$1/KeCore.o" -o "$folder/ask"
    "$folder/ask"
}

development=$(ask "${1:?开发版的产物目录}")
release=$(ask "${2:?正式版的产物目录}")
echo "开发版：$development"
echo "正式版：$release"
if [[ "$development" != sample\(* ]]; then
    echo "error: 开发版普通打开时必须只用虚构数据"
    exit 1
fi
if [[ "$release" != "system(only: nil)" ]]; then
    echo "error: 正式版普通打开时必须是全部系统日历"
    exit 1
fi
