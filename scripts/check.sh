#!/bin/bash
# 日常检查，约一分钟，GitHub 上也跑它。互不依赖的部分同时跑，任何警告都算失败。不碰系统日历，也不开模拟器。
#   scripts/check.sh          全部
#   scripts/check.sh --fast   只跑格式、边界、单元测试和发布脚本的测试，不构建 app
set -uo pipefail
cd "$(dirname "$0")/.." || exit
logs=$(mktemp -d)
names=() pids=()

run() {
    local name=$1
    shift
    (
        start=$SECONDS
        "$@" >"$logs/$name" 2>&1
        code=$?
        echo $((SECONDS - start)) >"$logs/$name.time"
        exit $code
    ) &
    names+=("$name") pids+=($!)
}

# shellcheck disable=SC2329 # 由 run 调用
build() {
    xcodebuild build -quiet -project apple/Ke.xcodeproj -scheme Ke -configuration "$3" -destination "$1" \
        -derivedDataPath "apple/DerivedData/$2" ONLY_ACTIVE_ARCH=YES \
        SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES
}

run 格式 xcrun swift-format lint --strict --recursive --parallel apple/Sources apple/Tests apple/KeAppHost apple/Package.swift
run 边界 python3 scripts/check_boundaries.py
run 单元测试 swift test --package-path apple -Xswiftc -warnings-as-errors
run 发布脚本 python3 -B -m unittest discover -s scripts -p 'test_*.py'
if [ "${1:-}" != --fast ]; then
    run iOS构建 build 'generic/platform=iOS Simulator' check-ios Debug
    run Mac构建 build 'platform=macOS' check-mac Debug
    # 正式版的优化和开发版不一样，能编译开发版不等于能编译它。
    run Mac正式版构建 build 'platform=macOS' check-mac-release Release
fi

failed=0
report() {
    local name=${names[$1]}
    if wait "${pids[$1]}"; then
        echo "通过  $name  $(cat "$logs/$name.time") 秒  $(grep -aoE 'Test run with [1-9][0-9]* tests?.*' "$logs/$name" | paste -sd ';' -)"
    else
        failed=1
        echo "失败  $name"
        grep -aE 'error|warning|✘|失败' "$logs/$name" | grep -v 'swift-frontend' | head -40
        echo "      完整输出：$logs/$name"
    fi
}
for i in "${!pids[@]}"; do report "$i"; done
# 都构建好了，才知道哪些文字还在用、打开时用哪个日历。
if [ "${1:-}" != --fast ] && [ $failed = 0 ]; then
    first=${#pids[@]}
    run 字符串 python3 scripts/check_strings.py apple/DerivedData/check-ios apple/DerivedData/check-mac
    run 打开时的日历 scripts/check_launch.sh apple/DerivedData/check-mac/Build/Products/Debug \
        apple/DerivedData/check-mac-release/Build/Products/Release
    for ((i = first; i < ${#pids[@]}; i++)); do report "$i"; done
fi
[ $failed = 0 ] && rm -rf "$logs" && echo "全部通过，$SECONDS 秒"
exit $failed
