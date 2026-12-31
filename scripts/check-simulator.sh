#!/bin/bash
# 在自己新建的 iPhone 模拟器里验证真正的 EventKit 读写，用完删掉。不碰 Mac 上的日历，也不动别的模拟器。
#   scripts/check-simulator.sh              行为测试 + 像用户一样走一遍
#   scripts/check-simulator.sh KeSystemTests   只跑其中一组
# 截图放在 apple/DerivedData/walk/。运行前确认这台 Mac 上没有别人在用模拟器。
set -euo pipefail
cd "$(dirname "$0")/.."
data=apple/DerivedData/simulator
result=$data/result.xcresult
runtime=$(xcrun simctl list runtimes available -j |
    python3 -c 'import json,sys; print([r["identifier"] for r in json.load(sys.stdin)["runtimes"] if r["platform"] == "iOS"][-1])')
device=$(xcrun simctl create "ke-check-$$" com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro "$runtime")
trap 'xcrun simctl shutdown "$device" >/dev/null 2>&1 || true; xcrun simctl delete "$device"' EXIT

# 用中文界面，和用户看到的一样。语言要重启才生效，和构建同时做。
boot() {
    xcrun simctl boot "$device" && xcrun simctl bootstatus "$device" >/dev/null
    xcrun simctl spawn "$device" defaults write -g AppleLanguages -array zh-Hans
    xcrun simctl spawn "$device" defaults write -g AppleLocale zh_CN
    xcrun simctl shutdown "$device" && xcrun simctl boot "$device"
}
boot &
test=(xcodebuild -quiet -project apple/Ke.xcodeproj -scheme KeSimulator -destination "id=$device" -derivedDataPath "$data")
"${test[@]}" build-for-testing SWIFT_TREAT_WARNINGS_AS_ERRORS=YES
wait
xcrun simctl bootstatus "$device" >/dev/null
xcrun simctl install "$device" "$data/Build/Products/Debug-iphonesimulator/Ke.app"
xcrun simctl privacy "$device" grant calendar com.yepengfan.ke

only=()
[ $# -gt 0 ] && only=(-only-testing:"$1")
rm -rf "$result" apple/DerivedData/walk
code=0
"${test[@]}" test-without-building -resultBundlePath "$result" ${only[@]+"${only[@]}"} || code=$?
xcrun xcresulttool get test-results summary --path "$result" |
    python3 -c 'import json,sys; s=json.load(sys.stdin); print("通过", s["passedTests"], "失败", s["failedTests"], "跳过", s["skippedTests"])'
xcrun xcresulttool export attachments --path "$result" --output-path apple/DerivedData/walk >/dev/null
exit $code
