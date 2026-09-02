#!/bin/zsh
set -euo pipefail

# Current Build 115 unattended protected-SMB launcher. The immutable Build 95
# launchers remain in place as historical qualification evidence.
qualification_build="${PXE_PASS10_BUILD:-115}"
[[ "$qualification_build" == 115 || "$qualification_build" == 116 ]] || {
  print -u2 -- "pass10-unattended-smb-build115: unsupported qualification build: $qualification_build"
  exit 64
}
qualification_label="pass10-unattended-smb-build$qualification_build"
(( EUID == 0 )) || {
  print -u2 -- "$qualification_label: run with sudo"
  exit 64
}

project_root="${0:A:h:h}"
installed_bundle='/Applications/PXE Studio.app'
bundled_qualification_root="$installed_bundle/Contents/Resources/QualificationBundle"
bundled_qualification=0
if [[ -f "$project_root/SOURCE_IDENTITY" && -f "$project_root/SHA256SUMS" ]]; then
  [[ "$project_root" == "$bundled_qualification_root" ]] || {
    print -u2 -- "$qualification_label: bundled qualification root is not the installed app root"
    exit 64
  }
  bundled_qualification=1
fi
installed_app="$installed_bundle/Contents/MacOS/PXE Studio"
installed_helper="$installed_bundle/Contents/Library/LaunchServices/PXEStudioDaemon"
installed_http="$installed_bundle/Contents/Library/LaunchServices/PXEHTTPServer"
installed_core="$installed_bundle/Contents/Frameworks/PXECore.framework/Versions/A/PXECore"
installed_service_kit="$installed_bundle/Contents/Frameworks/PXEServiceKit.framework/Versions/A/PXEServiceKit"
installed_bootstrap="$installed_bundle/Contents/Resources/ThirdParty/winpe/pxease-winpe-bootstrap.exe"
installed_third_party="$installed_bundle/Contents/Resources/ThirdParty"
transaction_runner="$project_root/Scripts/run-q0-product-transaction.sh"
ovmf_root='/Users/terry/Documents/PXE-Evidence/2026-08-15/pass04-q0-uefi-q1-linux-manual-20260815T170430Z/firmware/qemu-v11.1.0-pc-bios/ubuntu-noble-ovmf/extract/data/usr/share/OVMF'
catalog='/Users/terry/Library/Application Support/PXEase/Library/catalog.sqlite3'
unattended_profile='C3C96D96-E455-43FD-B45C-B6351AD553FD'
unattended_bundle='/Users/terry/Library/Application Support/PXEase/Library/Support/Packs/org.pxestudio.core/1.3.0/Assets/automation/windows/unattend-qualification.xml'

receipt_version="$(/usr/sbin/pkgutil --pkg-info dev.pxestudio.local-helper.component 2>/dev/null | /usr/bin/awk '$1 == "version:" { print $2 }' || true)"
[[ "$receipt_version" == "$qualification_build" ]] || {
  print -u2 -- "$qualification_label: installed receipt is '${receipt_version:-none}', expected $qualification_build"
  print -u2 -- "Run the hash-bound Build $qualification_build package installer first."
  exit 64
}

installed_build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$installed_bundle/Contents/Info.plist" 2>/dev/null || true)"
[[ "$installed_build" == "$qualification_build" ]] || {
  print -u2 -- "$qualification_label: installed app is '${installed_build:-none}', expected $qualification_build"
  exit 64
}

verify_sha256() {
  local path="$1" expected="$2" observed
  [[ -f "$path" ]] || { print -u2 -- "$qualification_label: missing $path"; exit 64; }
  observed="$(/usr/bin/shasum -a 256 "$path" | /usr/bin/awk '{print $1}')"
  [[ "$observed" == "$expected" ]] || {
    print -u2 -- "$qualification_label: SHA-256 mismatch for $path"
    print -u2 -- "$qualification_label: expected=$expected observed=$observed"
    exit 64
  }
}

if (( bundled_qualification )); then
  (cd "$project_root" && /usr/bin/shasum -a 256 --check SHA256SUMS)
else
  verify_sha256 "$installed_app" '4f4f0b2232a695045086c7817c804f8772f330e31dcaea57ebcd0a316b322272'
  verify_sha256 "$installed_helper" '2c8e071d98a9df8da798717d2c45fe0881c84b6882b2f72737fa4a7f724ff866'
  verify_sha256 "$installed_http" 'c9f43b37fe73000ed885a3632568cd34dbdb14222f14838bd6b52c9bc01a555a'
  verify_sha256 "$installed_core" 'e27e7cfc410d7889166b147ff0b55c192cb4ca32ac7bb9b702cd402edc11d268'
  verify_sha256 "$installed_service_kit" 'b31ac73b125ecaa1ed2d5a3792a42a446812968a87187db7fb129c25eb06a515'
  verify_sha256 "$transaction_runner" '42571631809bae370cf8650d92b5a3cee37c98f827663db61b13c81b692911cf'
fi
verify_sha256 "$installed_bootstrap" '7c4131a63260ffa33bad86c621e8735cec0068887deb49e2a6221df7968f4d1c'
verify_sha256 "$ovmf_root/OVMF_CODE_4M.fd" 'b44425a582c7ca4f92662942c63d4ed94cbb365d04f62b7428e048cc88cfc22d'
verify_sha256 "$ovmf_root/OVMF_VARS_4M.fd" '5d2ac383371b408398accee7ec27c8c09ea5b74a0de0ceea6513388b15be5d1e'

[[ -f "$catalog" && ! -L "$catalog" ]] || {
  print -u2 -- "$qualification_label: the exact live catalog is unavailable or symbolic"
  exit 64
}
[[ -f "$unattended_bundle" && ! -L "$unattended_bundle" ]] || {
  print -u2 -- "$qualification_label: the exact unattended bundle is unavailable or symbolic"
  exit 64
}
[[ "$(/usr/bin/stat -f '%Lp|%Su|%Sg|%HT|%l' "$catalog")" == '600|terry|staff|Regular File|1' ]] || {
  print -u2 -- "$qualification_label: the live catalog identity or permissions changed"
  exit 64
}
[[ "$(/usr/bin/stat -f '%z|%Lp|%Su|%Sg|%HT' "$unattended_bundle")" == '2371|600|terry|staff|Regular File' ]] || {
  print -u2 -- "$qualification_label: the unattended bundle identity or permissions changed"
  exit 64
}
verify_sha256 "$unattended_bundle" '63461968272636030457a18d519b689372d65134aeeb504d28229b1183a43b7a'

expected_profile='C3C96D96-E455-43FD-B45C-B6351AD553FD|UNATTENDED_SMB|B6F0B93D-374A-4E28-B4AF-5C02B5B1B49B|1|0|automated|authenticatedSession|windowsUnattend|org.pxestudio.core|1.3.0|8a340963d929f8422546b71d537b8948cb488a7cec2cad68fae3ff7a239d4d36|automation/windows/unattend-qualification.xml|2371|63461968272636030457a18d519b689372d65134aeeb504d28229b1183a43b7a|0'
observed_profile="$(/usr/bin/sqlite3 -readonly -batch -noheader -separator '|' "$catalog" "SELECT id,name,canonical_image_id,enabled,is_default,install_mode,windows_smb_mode,automation_adapter,automation_pack_id,automation_pack_version,automation_pack_manifest_sha256,automation_bundle_path,automation_bundle_byte_count,automation_bundle_sha256,coalesce(length(unattended_payload_json),0) FROM boot_profile WHERE id='$unattended_profile';")"
[[ "$observed_profile" == "$expected_profile" ]] || {
  print -u2 -- "$qualification_label: the exact qualified unattended profile binding changed"
  exit 64
}

/usr/bin/codesign --verify --deep --strict "$installed_bundle"
/usr/bin/swift "$project_root/Scripts/validate-runtime-manifest.swift" --check --root "$installed_third_party"
evidence_day="$(/bin/date -u +%Y-%m-%d)"
timestamp="$(/bin/date -u +%Y%m%dT%H%M%SZ)"
evidence_root="/Users/terry/Documents/PXE-Evidence/$evidence_day/pass10-windows-unattended-smb-build$qualification_build-${timestamp}"

exec "$transaction_runner" \
  --interface en7 --server 192.168.68.107 --http-port 9090 \
  --mac 52:54:00:60:0A:55 --firmware uefi \
  --profile "$unattended_profile" --display cocoa \
  --timeout 14400 --memory 20480 --smp 4 --disk 102400 \
  --capture-image B6F0B93D-374A-4E28-B4AF-5C02B5B1B49B \
  --capture-duration 14400 --capture-app '/Applications/PXE Studio.app' \
  --capture-startup-stabilization 90 \
  --server-stabilization 240 --root "$evidence_root" \
  --qemu /opt/homebrew/bin/qemu-system-x86_64 \
  --swtpm /opt/homebrew/bin/swtpm \
  --ovmf-code "$ovmf_root/OVMF_CODE_4M.fd" \
  --ovmf-vars "$ovmf_root/OVMF_VARS_4M.fd" \
  --boot-transient --source-mode authenticated-smb \
  --restart-helper-before-launch
