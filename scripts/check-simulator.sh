#!/bin/bash
# 在自己新建的 iPhone 模拟器里验证，用完删掉。不碰 Mac 上的日历，也不动别的模拟器。
# 平常只开一台，一组接一组跑，给同一台 Mac 上的别人留出地方。KE_LANES=3 是三台同时跑，快，但很占电脑：
#   一台：真正的 EventKit 读写，再像用户一样走一遍真的系统日历
#   一台：用虚构数据走一遍当天视图的画面和操作
#   一台：用虚构数据走一遍周和月、不能改和要先问的，再看深色
#   scripts/check-simulator.sh                                  全部
#   scripts/check-simulator.sh KeUITests/DayWalkTests           只跑其中一组
#   KE_DEVICE=iPhone-14-Pro-Max scripts/check-simulator.sh      换一种尺寸的手机
# 截图放在 apple/DerivedData/walk/。运行前确认这台 Mac 上没有别人在用模拟器。
set -euo pipefail
cd "$(dirname "$0")/.."
data=apple/DerivedData/simulator
runtime=$(xcrun simctl list runtimes available -j |
    python3 -c 'import json,sys; print([r["identifier"] for r in json.load(sys.stdin)["runtimes"] if r["platform"] == "iOS"][-1])')
devices=()
# shellcheck disable=SC2154 # d 就在这一行里赋值
trap 'for d in ${devices[@]+"${devices[@]}"}; do xcrun simctl shutdown "$d" >/dev/null 2>&1 || true; xcrun simctl delete "$d"; done' EXIT
rm -rf apple/DerivedData/walk "$data"/*.xcresult

# 用中文界面，和用户看到的一样。语言要重启才生效，和构建同时做。
boot() {
    local device=$1
    xcrun simctl boot "$device" && xcrun simctl bootstatus "$device" >/dev/null
    xcrun simctl spawn "$device" defaults write -g AppleLanguages -array zh-Hans
    xcrun simctl spawn "$device" defaults write -g AppleLocale zh_CN
    # 不要键盘第一次出现时的介绍页，它会盖住键盘。
    xcrun simctl spawn "$device" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool YES
    xcrun simctl shutdown "$device" && xcrun simctl boot "$device"
}

xcode() {
    xcodebuild -quiet -project apple/Ke.xcodeproj -scheme KeSimulator -derivedDataPath "$data" "$@"
}

# 在一台模拟器里依次跑几组。走查会收回日历权限，所以行为测试要自己先跑完。
check() {
    local device=$1 code=0
    shift
    xcrun simctl bootstatus "$device" >/dev/null
    xcrun simctl install "$device" "$data/Build/Products/Debug-iphonesimulator/Ke.app"
    for group in "$@"; do
        local name=${group//\//-}
        xcrun simctl privacy "$device" grant calendar com.yepengfan.ke
        [[ $group != *DarkWalkTests ]] || xcrun simctl ui "$device" appearance dark
        xcode test-without-building -destination "id=$device" -resultBundlePath "$data/$name.xcresult" -only-testing:"$group" \
            >"$data/$name.log" 2>&1 || code=1
        xcrun xcresulttool get test-results summary --path "$data/$name.xcresult" | python3 -c '
import json, sys
s = json.load(sys.stdin)
print(sys.argv[1], "通过", s["passedTests"], "失败", s["failedTests"], "跳过", s["skippedTests"])
for f in s["testFailures"]: print("  失败", f["testName"], f["failureText"][:200])
# 名字写错时 xcodebuild 一项都不跑，也说成功。
if not s["passedTests"] + s["failedTests"]: sys.exit("  一项都没跑")' "$name" || code=1
        xcrun xcresulttool export attachments --path "$data/$name.xcresult" --output-path "apple/DerivedData/walk/$name" >/dev/null
    done
    return $code
}

groups=("KeSystemTests KeUITests/SystemWalkTests" "KeUITests/DayWalkTests"
    "KeUITests/BrowseWalkTests KeUITests/RuleWalkTests KeUITests/DarkWalkTests")
[ $# = 0 ] || groups=("$*")
# 深色放在最后：换过去以后，这台模拟器就一直是深色。
[ "${KE_LANES:-1}" = 3 ] && lanes=("${groups[@]}") || lanes=("${groups[*]}")
boots=()
for i in "${!lanes[@]}"; do
    devices+=("$(xcrun simctl create "${KE_NAME:-ke-check}-$$-$i" "com.apple.CoreSimulator.SimDeviceType.${KE_DEVICE:-iPhone-18-Pro}" "$runtime")")
    boot "${devices[$i]}" &
    boots+=($!)
done
xcode build-for-testing -destination "id=${devices[0]}" SWIFT_TREAT_WARNINGS_AS_ERRORS=YES
for pid in "${boots[@]}"; do wait "$pid"; done

checks=() failed=0
for i in "${!lanes[@]}"; do
    # shellcheck disable=SC2086
    check "${devices[$i]}" ${lanes[$i]} &
    checks+=($!)
done
for pid in "${checks[@]}"; do wait "$pid" || failed=1; done
[ $failed = 0 ] && echo "全部通过，$SECONDS 秒"
exit $failed
