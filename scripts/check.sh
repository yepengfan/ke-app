#!/bin/bash
# 日常检查，约一分钟。互不依赖的部分同时跑，任何警告都算失败。不碰系统日历，也不开模拟器。
#   scripts/check.sh          全部
#   scripts/check.sh --fast   只跑格式、边界和单元测试，不构建 app
set -uo pipefail
cd "$(dirname "$0")/.."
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

build() {
    xcodebuild build -quiet -project apple/Ke.xcodeproj -scheme Ke -destination "$1" -derivedDataPath "apple/DerivedData/$2" \
        ONLY_ACTIVE_ARCH=YES SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES
}

build_ios() {
    build 'generic/platform=iOS Simulator' check-ios && python3 scripts/check_strings.py apple/DerivedData/check-ios
}

run 格式 xcrun swift-format lint --strict --recursive --parallel apple/Sources apple/Tests apple/KeAppHost apple/Package.swift
run 边界 python3 scripts/check_boundaries.py
run 单元测试 swift test --package-path apple -Xswiftc -warnings-as-errors
if [ "${1:-}" != --fast ]; then
    run iOS构建 build_ios
    run Mac构建 build 'platform=macOS' check-mac
fi

failed=0
for i in "${!pids[@]}"; do
    name=${names[$i]}
    if wait "${pids[$i]}"; then
        echo "通过  $name  $(cat "$logs/$name.time") 秒  $(grep -aoE 'Test run with [1-9][0-9]* tests.*' "$logs/$name" | paste -sd ';' -)"
    else
        failed=1
        echo "失败  $name"
        grep -aE 'error|warning|✘|失败' "$logs/$name" | grep -v 'swift-frontend' | head -40
        echo "      完整输出：$logs/$name"
    fi
done
[ $failed = 0 ] && rm -rf "$logs" && echo "全部通过，$SECONDS 秒"
exit $failed
