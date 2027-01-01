#!/usr/bin/env python3
"""逐项核对打好的包：标识、版本、权限、图标、隐私清单、用途说明。有一项不对就算失败。

用法：check_archive.py iOS|macOS <归档，或者导出的目录> [--exported]
只打印对不对和差在哪，不打印证书和描述文件的内容：公开仓库的日志谁都能看。
"""

import os
import plistlib
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
IDENTIFIER = "com.yepengfan.ke"
CALENDAR = "NSCalendarsFullAccessUsageDescription"
# Mac 版只开这两样，不多开别的。
MAC_ENTITLEMENTS = {
    "com.apple.security.app-sandbox": True,
    "com.apple.security.personal-information.calendars": True,
}
ARCHITECTURES = {"iOS": {"arm64"}, "macOS": {"arm64", "x86_64"}}
# 签名和 TestFlight 自己会加的权限，只在导出后出现。
SIGNING = {
    "application-identifier", "com.apple.application-identifier", "com.apple.developer.team-identifier",
    "beta-reports-active", "get-task-allow", "com.apple.security.get-task-allow", "keychain-access-groups",
}
# 用到这些系统接口要在隐私清单里说明原因，没写的话 App Store Connect 不收。
# https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api
REASONS = {
    "NSPrivacyAccessedAPICategoryUserDefaults": r"_OBJC_CLASS_\$_NSUserDefaults|_\$s7SwiftUI10AppStorage.*",
    "NSPrivacyAccessedAPICategoryFileTimestamp":
        r"_(f|l)?stat(at)?|_(f|fd)?getattrlist(at|bulk)?|_NSFile(Creation|Modification)Date"
        r"|_NSURL(CreationDate|ContentModificationDate)Key",
    "NSPrivacyAccessedAPICategorySystemBootTime": r"_mach_absolute_time",
    "NSPrivacyAccessedAPICategoryDiskSpace": r"_f?statv?fs|_NSFileSystem(Free)?Size|_NSURLVolume(Available|Total)Capacity.*",
}


def output(*command: str | Path) -> bytes:
    return subprocess.run(command, check=True, capture_output=True).stdout


def find(platform: str, path: Path, scratch: Path) -> Path:
    """归档里直接有 app；导出的 .ipa 和 .pkg 要先拆开。"""
    if path.suffix == ".xcarchive":
        places = (path / "Products/Applications").glob("*.app")
    elif platform == "iOS":
        [package] = path.glob("*.ipa")
        output("ditto", "-x", "-k", package, scratch / "app")
        places = (scratch / "app/Payload").glob("*.app")
    else:
        [package] = path.glob("*.pkg")
        output("pkgutil", "--check-signature", package)
        output("pkgutil", "--expand-full", package, scratch / "app")
        places = (place for place in (scratch / "app").rglob("*.app") if place.is_dir())
    [app] = places
    return app


def needed_reasons(symbols: set[str]) -> set[str]:
    bare = {symbol.removesuffix("$INODE64") for symbol in symbols}
    return {name for name, pattern in REASONS.items() if any(re.fullmatch(pattern, symbol) for symbol in bare)}


def problems(platform: str, app: Path, exported: bool, expected: dict[str, str]) -> list[str]:
    found = []

    def check(name: str, actual: object, wanted: object) -> None:
        if actual != wanted:
            found.append(f"{name} is {actual!r}, expected {wanted!r}")

    contents = app if platform == "iOS" else app / "Contents"
    resources = app if platform == "iOS" else contents / "Resources"
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    names = plistlib.loads(output("plutil", "-convert", "xml1", "-o", "-", resources / "zh-Hans.lproj/InfoPlist.strings"))
    program = contents / "Ke" if platform == "iOS" else contents / "MacOS/Ke"

    check("file name", app.name, "Ke.app")
    check("identifier", info["CFBundleIdentifier"], IDENTIFIER)
    check("display name", names.get("CFBundleDisplayName"), "刻")
    check("menu name", names.get("CFBundleName"), "刻")
    for key, value in expected.items():
        check(key, info[key], value)
    if not re.fullmatch(r"\d+\.\d+\.\d+", info["CFBundleShortVersionString"]):
        found.append(f"the version must be X.Y.Z, found {info['CFBundleShortVersionString']}")
    if not re.fullmatch(r"20\d{10}", info["CFBundleVersion"]):
        found.append(f"the build number must be a UTC time as YYYYMMDDHHMM, found {info['CFBundleVersion']}")
    check("encryption declaration", info.get("ITSAppUsesNonExemptEncryption"), False)
    check("category", info.get("LSApplicationCategoryType"), "public.app-category.productivity")
    source = plistlib.loads((ROOT / "apple/KeAppHost/Info.plist").read_bytes())
    check("usage descriptions", {key: value for key, value in info.items() if key.endswith("UsageDescription")}, {CALENDAR: source[CALENDAR]})
    if platform == "macOS":
        check("minimum system", info["LSMinimumSystemVersion"], "26.0")
    else:
        check("minimum system", info["MinimumOSVersion"], "26.0")
        check("devices", info["UIDeviceFamily"], [1, 2])

    # 图标：系统从 Assets.car 里取各种尺寸和深浅，另外要有给旧接口用的图片。
    icon = info.get("CFBundleIconName") or info.get("CFBundleIcons", {}).get("CFBundlePrimaryIcon", {}).get("CFBundleIconName")
    pictures = ["AppIcon.icns"] if platform == "macOS" else ["AppIcon60x60@2x.png", "AppIcon76x76@2x~ipad.png"]
    catalog = resources / "Assets.car"
    if icon != "AppIcon" or not all((resources / name).is_file() for name in pictures):
        found.append("there is no app icon yet, so this cannot go to TestFlight")
    elif b'"AppIcon"' not in output("xcrun", "assetutil", "--info", catalog):
        found.append("Assets.car has no app icon")

    check("architectures", set(output("lipo", "-archs", program).decode().split()), ARCHITECTURES[platform])
    privacy = plistlib.loads((resources / "PrivacyInfo.xcprivacy").read_bytes())
    check("privacy manifest, tracking", (privacy["NSPrivacyTracking"], privacy["NSPrivacyTrackingDomains"]), (False, []))
    check("privacy manifest, collected data", privacy["NSPrivacyCollectedDataTypes"], [])
    symbols = set(output("nm", "-u", "-j", program).decode().split())
    used = needed_reasons(symbols)
    check("privacy manifest, required reason APIs", {entry["NSPrivacyAccessedAPIType"] for entry in privacy["NSPrivacyAccessedAPITypes"]}, used)

    for path in app.rglob("*"):
        if path.suffix in {".dylib", ".framework", ".appex", ".bundle", ".xctest"}:
            found.append(f"unexpected item in the app: {path.relative_to(app)}")

    if subprocess.run(["codesign", "--verify", "--strict", "--deep", app], capture_output=True).returncode:
        found.append("the signature is not valid")
    raw = output("codesign", "-d", "--entitlements", "-", "--xml", app)
    entitlements = plistlib.loads(raw) if raw else {}
    wanted = MAC_ENTITLEMENTS if platform == "macOS" else {}
    check("entitlements", {key: value for key, value in entitlements.items() if not exported or key not in SIGNING}, wanted)
    profiles = [*app.rglob("embedded.mobileprovision"), *app.rglob("embedded.provisionprofile")]
    if not exported:
        check("provisioning profiles", len(profiles), 0)
        return found

    for key in ("get-task-allow", "com.apple.security.get-task-allow"):
        check(key, entitlements.get(key, False), False)
    signed = entitlements.get("application-identifier") or entitlements.get("com.apple.application-identifier") or ""
    if not re.fullmatch(r"[A-Z0-9]{10}\." + re.escape(IDENTIFIER), signed):
        found.append("the signed identifier is wrong")
    check("provisioning profiles", len(profiles), 1)
    for path in profiles:
        profile = plistlib.loads(output("security", "cms", "-D", "-i", path))
        if "ProvisionedDevices" in profile:
            found.append("the provisioning profile is for specific devices, not for distribution")
    return found


def main() -> int:
    exported = "--exported" in sys.argv
    platform, path = [argument for argument in sys.argv[1:] if argument != "--exported"]
    expected = {
        key: os.environ[name]
        for key, name in {"CFBundleShortVersionString": "MARKETING_VERSION", "CFBundleVersion": "BUILD_NUMBER"}.items()
        if os.environ.get(name)
    }
    with tempfile.TemporaryDirectory() as scratch:
        app = find(platform, Path(path), Path(scratch))
        found = problems(platform, app, exported, expected)
        info = plistlib.loads((app / ("Info.plist" if platform == "iOS" else "Contents/Info.plist")).read_bytes())
    for problem in found:
        print(f"error: {platform}: {problem}")
    if not found:
        kind = "export" if exported else "archive"
        print(f"{platform} {kind} passed every check: {info['CFBundleShortVersionString']} ({info['CFBundleVersion']})")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
