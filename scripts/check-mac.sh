#!/bin/bash
# 像真人一样用鼠标、触控板和键盘操作“刻 开发版”，只用虚构数据，不碰系统日历。会占住屏幕最前面几分钟。
#   scripts/check-mac.sh --build   先编译，不开窗口
#   scripts/check-mac.sh           全部
#   scripts/check-mac.sh 周 月     只跑名字里有这些字的几段
# 截图放在 apple/DerivedData/walk-mac/。运行的这段时间不要动鼠标和键盘，动了它会自己停下。
set -euo pipefail
cd "$(dirname "$0")/.."
data=apple/DerivedData/check-mac
app="$data/Build/Products/Debug/刻 开发版.app"
tool=apple/DerivedData/walk-mac.tool
if [ "${1:-}" = --build ]; then
    xcodebuild build -quiet -project apple/Ke.xcodeproj -scheme Ke -configuration Debug -destination 'platform=macOS' \
        -derivedDataPath "$data" ONLY_ACTIVE_ARCH=YES
    xcrun swiftc -O -swift-version 5 scripts/walk-mac.swift -o "$tool"
    exit
fi
rm -rf apple/DerivedData/walk-mac
mkdir -p apple/DerivedData/walk-mac
exec "$tool" "$app" apple/DerivedData/walk-mac "$@"
