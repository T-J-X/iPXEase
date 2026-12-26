#!/bin/zsh

set -euo pipefail

pxease_script_dir=${0:A:h}
pxease_root=${pxease_script_dir:h}
pxease_developer_dir="${DEVELOPER_DIR:-$(/usr/bin/xcode-select -p 2>/dev/null || true)}"
if [[ -z "$pxease_developer_dir" ]]; then
    print -u2 "No selected Xcode developer directory. Set DEVELOPER_DIR or run xcode-select first."
    read -k 1 "?Press any key to close."
    exit 1
fi
pxease_xcodebuild="$pxease_developer_dir/usr/bin/xcodebuild"
pxease_xcodegen=/opt/homebrew/bin/xcodegen
pxease_derived_data="$pxease_root/.build/xcode-latest-debug"
pxease_log_dir="$pxease_root/.build/validation"
pxease_log="$pxease_log_dir/launch-latest-debug.log"
pxease_app="$pxease_derived_data/Build/Products/Debug/IPXease.app"
source "$pxease_script_dir/installed-product.zsh"
pxease_installed_app=""
pxease_local_helper_receipt="dev.pxestudio.local-helper.component"
pxease_pair_manifest="/Library/Application Support/PXEase/peer-pair.plist"

if [[ ! -x "$pxease_xcodebuild" ]]; then
    print -u2 "IPXease requires the selected Xcode 27 binary at $pxease_xcodebuild"
    read -k 1 "?Press any key to close."
    exit 1
fi
if [[ ! -x "$pxease_xcodegen" ]]; then
    pxease_xcodegen=$(command -v xcodegen || true)
fi
if [[ -z "$pxease_xcodegen" || ! -x "$pxease_xcodegen" ]]; then
    print -u2 "IPXease requires XcodeGen to refresh the generated Xcode project."
    read -k 1 "?Press any key to close."
    exit 1
fi

if /usr/sbin/pkgutil --pkg-info "$pxease_local_helper_receipt" >/dev/null 2>&1 || [[ -e "$pxease_pair_manifest" || -L "$pxease_pair_manifest" ]] || /bin/launchctl print system/dev.pxestudio.daemon >/dev/null 2>&1; then
    if ipxease_select_installed_app; then
        pxease_installed_app="$REPLY"
    fi
    print "IPXease has an installer-managed local helper on this Mac."
    print "A Debug build is not paired with that protected root helper, so it can show helper or server state that differs from the installed app."
    print "Use the installed-app launcher for helper validation: $pxease_installed_app"
    print
    if [[ -n "${PXEASE_DEBUG_LAUNCH_CHOICE:-}" ]]; then
        pxease_choice="$PXEASE_DEBUG_LAUNCH_CHOICE"
    else
        read -k 1 "pxease_choice?Press I to open the installed app, D to build Debug anyway, or any other key to cancel: "
    fi
    print
    case "$pxease_choice" in
        [Ii])
            if [[ -z "$pxease_installed_app" ]]; then
                print -u2 "No trusted installed IPXease app is available. Repair the paired installation first."
                read -k 1 "?Press any key to close."
                exit 1
            fi
            /usr/bin/open -n "$pxease_installed_app"
            exit 0
            ;;
        [Dd])
            print "Continuing with the Debug build by explicit request."
            ;;
        *)
            print "Cancelled. No IPXease app was launched."
            exit 0
            ;;
    esac
fi

mkdir -p "$pxease_log_dir"
export DEVELOPER_DIR="$pxease_developer_dir"

print "Refreshing the IPXease Xcode project…" | tee "$pxease_log"
cd "$pxease_root"
"$pxease_xcodegen" generate --spec "$pxease_root/project.yml" 2>&1 | tee -a "$pxease_log"

print "Building the latest IPXease arm64 Debug product…" | tee -a "$pxease_log"
"$pxease_xcodebuild" \
    -project "$pxease_root/PXEStudio.xcodeproj" \
    -scheme "IPXease" \
    -configuration Debug \
    -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath "$pxease_derived_data" \
    build 2>&1 | tee -a "$pxease_log"

if [[ ! -d "$pxease_app" ]]; then
    print -u2 "The build succeeded but the expected IPXease app is missing: $pxease_app"
    read -k 1 "?Press any key to close."
    exit 1
fi

print "Opening $pxease_app"
/usr/bin/open -n "$pxease_app"
