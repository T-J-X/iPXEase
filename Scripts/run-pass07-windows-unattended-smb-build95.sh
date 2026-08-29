#!/bin/zsh
set -euo pipefail

(( EUID == 0 )) || {
  print -u2 -- 'pass07-unattended-smb-build95: run with sudo'
  exit 64
}

project_root="${0:A:h:h}"
installed_bundle='/Applications/PXE Studio.app'
installed_app="$installed_bundle/Contents/MacOS/PXE Studio"
installed_helper="$installed_bundle/Contents/Library/LaunchServices/PXEStudioDaemon"
installed_http="$installed_bundle/Contents/Library/LaunchServices/PXEHTTPServer"
installed_core="$installed_bundle/Contents/Frameworks/PXECore.framework/Versions/A/PXECore"
installed_service_kit="$installed_bundle/Contents/Frameworks/PXEServiceKit.framework/Versions/A/PXEServiceKit"
installed_bootstrap="$installed_bundle/Contents/Resources/ThirdParty/winpe/pxease-winpe-bootstrap.exe"
installed_third_party="$installed_bundle/Contents/Resources/ThirdParty"
ovmf_root='/Users/terry/Documents/PXE-Evidence/2026-08-15/pass04-q0-uefi-q1-linux-manual-20260815T170430Z/firmware/qemu-v11.1.0-pc-bios/ubuntu-noble-ovmf/extract/data/usr/share/OVMF'
catalog='/Users/terry/Library/Application Support/PXEase/Library/catalog.sqlite3'
unattended_profile='C3C96D96-E455-43FD-B45C-B6351AD553FD'
unattended_bundle='/Users/terry/Library/Application Support/PXEase/Library/Support/Packs/org.pxestudio.core/1.3.0/Assets/automation/windows/unattend-qualification.xml'

receipt_version="$(/usr/sbin/pkgutil --pkg-info dev.pxestudio.local-helper.component 2>/dev/null | /usr/bin/awk '$1 == "version:" { print $2 }' || true)"
[[ "$receipt_version" == 95 ]] || {
  print -u2 -- "pass07-unattended-smb-build95: installed receipt is '${receipt_version:-none}', expected 95"
  print -u2 -- 'Run the hash-bound Build 95 package installer first.'
  exit 64
}

installed_build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$installed_bundle/Contents/Info.plist" 2>/dev/null || true)"
[[ "$installed_build" == 95 ]] || {
  print -u2 -- "pass07-unattended-smb-build95: installed app is Build '${installed_build:-none}', expected 95"
  exit 64
}

verify_sha256() {
  local path="$1" expected="$2" observed
  [[ -f "$path" ]] || { print -u2 -- "pass07-unattended-smb-build95: missing $path"; exit 64; }
  observed="$(/usr/bin/shasum -a 256 "$path" | /usr/bin/awk '{print $1}')"
  [[ "$observed" == "$expected" ]] || {
    print -u2 -- "pass07-unattended-smb-build95: SHA-256 mismatch for $path"
    print -u2 -- "pass07-unattended-smb-build95: expected=$expected observed=$observed"
    exit 64
  }
}

verify_sha256 "$installed_app" '5aab1eaa077d5a6d81795b25d440ebb520bc40a4118abcafa14a44310595a0a8'
verify_sha256 "$installed_helper" 'a46dd2c73db066dc7640f460c43d85e933ccae3945b7d7a4b1bd1baf8f73fba3'
verify_sha256 "$installed_http" '68cd10918360aa6ae1e8746cc2f999336869c8bff76478c8dcbe8aae6e35630c'
verify_sha256 "$installed_core" 'f8bd76e65e60932bf40daf190e193ae592a0ac4aeb03cbf1e14cce4490303f27'
verify_sha256 "$installed_service_kit" 'aadb5fb66ad900a815741ced67a99ec18043be0a3a16d8695992f80a63e2ad7e'
verify_sha256 "$installed_bootstrap" '7c4131a63260ffa33bad86c621e8735cec0068887deb49e2a6221df7968f4d1c'
verify_sha256 "$ovmf_root/OVMF_CODE_4M.fd" 'b44425a582c7ca4f92662942c63d4ed94cbb365d04f62b7428e048cc88cfc22d'
verify_sha256 "$ovmf_root/OVMF_VARS_4M.fd" '5d2ac383371b408398accee7ec27c8c09ea5b74a0de0ceea6513388b15be5d1e'

[[ -f "$catalog" && ! -L "$catalog" ]] || {
  print -u2 -- 'pass07-unattended-smb-build95: the exact live catalog is unavailable or symbolic'
  exit 64
}
[[ -f "$unattended_bundle" && ! -L "$unattended_bundle" ]] || {
  print -u2 -- 'pass07-unattended-smb-build95: the exact unattended bundle is unavailable or symbolic'
  exit 64
}
[[ "$(/usr/bin/stat -f '%Lp|%Su|%Sg|%HT|%l' "$catalog")" == '600|terry|staff|Regular File|1' ]] || {
  print -u2 -- 'pass07-unattended-smb-build95: the live catalog identity or permissions changed'
  exit 64
}
[[ "$(/usr/bin/stat -f '%z|%Lp|%Su|%Sg|%HT' "$unattended_bundle")" == '2371|600|terry|staff|Regular File' ]] || {
  print -u2 -- 'pass07-unattended-smb-build95: the unattended bundle identity or permissions changed'
  exit 64
}
verify_sha256 "$unattended_bundle" '63461968272636030457a18d519b689372d65134aeeb504d28229b1183a43b7a'

expected_profile='C3C96D96-E455-43FD-B45C-B6351AD553FD|UNATTENDED_SMB|B6F0B93D-374A-4E28-B4AF-5C02B5B1B49B|1|0|automated|authenticatedSession|windowsUnattend|org.pxestudio.core|1.3.0|8a340963d929f8422546b71d537b8948cb488a7cec2cad68fae3ff7a239d4d36|automation/windows/unattend-qualification.xml|2371|63461968272636030457a18d519b689372d65134aeeb504d28229b1183a43b7a|0'
observed_profile="$(/usr/bin/sqlite3 -readonly -batch -noheader -separator '|' "$catalog" "SELECT id,name,canonical_image_id,enabled,is_default,install_mode,windows_smb_mode,automation_adapter,automation_pack_id,automation_pack_version,automation_pack_manifest_sha256,automation_bundle_path,automation_bundle_byte_count,automation_bundle_sha256,coalesce(length(unattended_payload_json),0) FROM boot_profile WHERE id='$unattended_profile';")"
[[ "$observed_profile" == "$expected_profile" ]] || {
  print -u2 -- 'pass07-unattended-smb-build95: the exact qualified unattended profile binding changed'
  exit 64
}

/usr/bin/codesign --verify --deep --strict "$installed_bundle"
/usr/bin/swift "$project_root/Scripts/validate-runtime-manifest.swift" --check --root "$installed_third_party"
timestamp="$(/bin/date -u +%Y%m%dT%H%M%SZ)"
evidence_root="/Users/terry/Documents/PXE-Evidence/2026-08-29/pass07-windows-unattended-smb-build95-${timestamp}"

exec "$project_root/Scripts/run-q0-product-transaction.sh" \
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
