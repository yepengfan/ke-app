#!/bin/bash
# 打包、导出、上传 TestFlight。发版只在 GitHub Actions 里做，步骤见 docs/release.md。
#   scripts/testflight.sh archive iOS|macOS   打包并检查。不需要账号，在自己的 Mac 上也能跑
# 下面几步只在 .github/workflows/release.yml 里能跑：
#   scripts/testflight.sh source              看这次是发版还是试运行，标签不在 main 上就停
#   scripts/testflight.sh key                 把密钥写进临时文件
#   scripts/testflight.sh export iOS|macOS    签名并导出，不上传
#   scripts/testflight.sh upload iOS|macOS    上传，只有发版时可以
#   scripts/testflight.sh summary             把结果写在这次运行的页面上
set -euo pipefail
cd "$(dirname "$0")/.."

fail() {
    echo "error: $1" >&2
    exit 1
}

action=${1:-}
platform=${2:-}
event=${GITHUB_EVENT_NAME:-}
ref=${GITHUB_REF:-}

if [[ "$action" != archive ]]; then
    [[ "${GITHUB_ACTIONS:-}" == true && "${GITHUB_WORKFLOW_REF:-}" == "yepengfan/ke-app/.github/workflows/release.yml@$ref" ]] ||
        fail "发版只在 GitHub Actions 的发布流程里做，见 docs/release.md"
fi
is_tag() { [[ "$event" == push && "$ref" =~ ^refs/tags/v[0-9]+\.[0-9]+\.[0-9]+$ ]]; }

case "$action" in
source)
    commit=$(git rev-parse 'HEAD^{commit}')
    if is_tag; then
        mode=release version=${ref#refs/tags/v}
        git merge-base --is-ancestor "$commit" refs/remotes/origin/main || fail "标签指向的提交不在 main 上"
    elif [[ "$event" == workflow_dispatch && "${DRY_RUN:-}" == true ]]; then
        mode=dry-run version=
    else
        fail "发版要推 vX.Y.Z 标签；手动运行只能是试运行"
    fi
    printf 'commit=%s\nversion=%s\nmode=%s\n' "$commit" "$version" "$mode" >>"${GITHUB_OUTPUT:?}"
    exit
    ;;
key)
    for name in APPLE_TEAM_ID ASC_KEY_ID ASC_ISSUER_ID ASC_PRIVATE_KEY; do
        [[ -n "${!name:-}" ]] || fail "testflight 环境里缺少密钥 $name"
    done
    umask 077
    folder=$(mktemp -d "${RUNNER_TEMP:?}/asc-key.XXXXXX")
    # 先记下位置再写，写到一半出错也能删掉。
    printf 'ASC_KEY_DIR=%s\nASC_KEY_PATH=%s/AuthKey.p8\n' "$folder" "$folder" >>"${GITHUB_ENV:?}"
    printf '%s\n' "$ASC_PRIVATE_KEY" >"$folder/AuthKey.p8"
    exit
    ;;
summary)
    word() {
        case "$1" in
        success) echo 成功 ;;
        failure) echo 失败 ;;
        cancelled) echo 取消 ;;
        *) echo 没做 ;;
        esac
    }
    processed() {
        if [[ -f "${RELEASE_DIR:-}/$1-processing" ]]; then
            cat "$RELEASE_DIR/$1-processing"
        elif [[ "$2" == success ]]; then
            echo 没查到结果
        else
            echo 没做
        fi
    }
    title=试运行，没有上传
    [[ "${RELEASE_MODE:-}" != release ]] || title=发版
    {
        printf '## TestFlight：%s\n\n' "$title"
        printf -- '- 版本：%s\n- 构建号：%s\n- 提交：%s\n\n' \
            "${MARKETING_VERSION:-工程里写的}" "${BUILD_NUMBER:-还没定}" "${COMMIT:-}"
        printf '| 平台 | 签名并导出 | 上传 | 苹果处理 |\n| --- | --- | --- | --- |\n'
        printf '| iOS | %s | %s | %s |\n' "$(word "${EXPORT_IOS:-}")" "$(word "${UPLOAD_IOS:-}")" "$(processed iOS "${UPLOAD_IOS:-}")"
        printf '| macOS | %s | %s | %s |\n' "$(word "${EXPORT_MACOS:-}")" "$(word "${UPLOAD_MACOS:-}")" "$(processed macOS "${UPLOAD_MACOS:-}")"
    } >>"${GITHUB_STEP_SUMMARY:?}"
    exit
    ;;
archive | export) ;;
upload)
    is_tag && [[ "${RELEASE_MODE:-}" == release ]] || fail "只有推 vX.Y.Z 标签的发版才上传"
    ;;
*) fail "用法见文件开头" ;;
esac

[[ "$platform" == iOS || "$platform" == macOS ]] || fail "平台是 iOS 或 macOS"
folder=${RELEASE_DIR:-$PWD/apple/DerivedData/release}
archive="$folder/$platform.xcarchive"

if [[ "$action" == archive ]]; then
    # 先用临时签名打包，只为把权限留在里面；导出时再由 Xcode 换成正式签名。
    settings=(CURRENT_PROJECT_VERSION="${BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}")
    [[ -z "${MARKETING_VERSION:-}" ]] || settings+=(MARKETING_VERSION="$MARKETING_VERSION")
    rm -rf "$archive"
    xcodebuild archive -quiet -project apple/Ke.xcodeproj -scheme Ke -configuration Release \
        -destination "generic/platform=$platform" -archivePath "$archive" -derivedDataPath "$folder/build-$platform" \
        CODE_SIGN_STYLE=Manual CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- AD_HOC_CODE_SIGNING_ALLOWED=YES \
        PROVISIONING_PROFILE_REQUIRED=NO PROVISIONING_PROFILE_SUPPORTED=NO \
        SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES "${settings[@]}"
    exec python3 -B scripts/check_archive.py "$platform" "$archive"
fi

for name in APPLE_TEAM_ID ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_PATH; do
    [[ -n "${!name:-}" ]] || fail "缺少 $name"
done
[[ -d "$archive" ]] || fail "还没有打包：$archive"

options="$folder/$action.plist"
cp scripts/testflight-export.plist "$options"
plutil -insert teamID -string "$APPLE_TEAM_ID" "$options"
plutil -insert destination -string "$action" "$options"
rm -rf "${folder:?}/$action-$platform"
xcodebuild -exportArchive -archivePath "$archive" -exportPath "$folder/$action-$platform" -exportOptionsPlist "$options" \
    -allowProvisioningUpdates -authenticationKeyPath "$ASC_KEY_PATH" \
    -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID"
[[ "$action" == upload ]] || exec python3 -B scripts/check_archive.py "$platform" "$folder/export-$platform" --exported
