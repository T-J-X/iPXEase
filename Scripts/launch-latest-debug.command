#!/bin/zsh

set -euo pipefail

pxease_script_dir=${0:A:h}
pxease_root=${pxease_script_dir:h}
pxease_developer_dir=/Applications/Xcode-27-beta-3.app/Contents/Developer
pxease_xcodebuild="$pxease_developer_dir/usr/bin/xcodebuild"
pxease_xcodegen=/opt/homebrew/bin/xcodegen
pxease_derived_data="$pxease_root/.build/xcode-latest-debug"
pxease_log_dir="$pxease_root/.build/validation"
pxease_log="$pxease_log_dir/launch-latest-debug.log"
pxease_app="$pxease_derived_data/Build/Products/Debug/PXE Studio.app"

if [[ ! -x "$pxease_xcodebuild" ]]; then
    print -u2 "PXEase requires the pinned Xcode 27 binary at $pxease_xcodebuild"
    read -k 1 "?Press any key to close."
    exit 1
fi
if [[ ! -x "$pxease_xcodegen" ]]; then
    pxease_xcodegen=$(command -v xcodegen || true)
fi
if [[ -z "$pxease_xcodegen" || ! -x "$pxease_xcodegen" ]]; then
    print -u2 "PXEase requires XcodeGen to refresh the generated Xcode project."
    read -k 1 "?Press any key to close."
    exit 1
fi

mkdir -p "$pxease_log_dir"
export DEVELOPER_DIR="$pxease_developer_dir"

print "Refreshing the PXEase Xcode project…" | tee "$pxease_log"
cd "$pxease_root"
"$pxease_xcodegen" generate --spec "$pxease_root/project.yml" 2>&1 | tee -a "$pxease_log"

print "Building the latest PXEase arm64 Debug product…" | tee -a "$pxease_log"
"$pxease_xcodebuild" \
    -project "$pxease_root/PXEStudio.xcodeproj" \
    -scheme "PXE Studio" \
    -configuration Debug \
    -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath "$pxease_derived_data" \
    build 2>&1 | tee -a "$pxease_log"

if [[ ! -d "$pxease_app" ]]; then
    print -u2 "The build succeeded but the expected PXEase app is missing: $pxease_app"
    read -k 1 "?Press any key to close."
    exit 1
fi

print "Opening $pxease_app"
/usr/bin/open -n "$pxease_app"
