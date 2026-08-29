#!/bin/zsh
set -euo pipefail

(( EUID == 0 )) || {
  print -u2 -- 'pass07-unattended-smb-build89: run with sudo'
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

receipt_version="$(/usr/sbin/pkgutil --pkg-info dev.pxestudio.local-helper.component 2>/dev/null | /usr/bin/awk '$1 == "version:" { print $2 }' || true)"
[[ "$receipt_version" == 89 ]] || {
  print -u2 -- "pass07-unattended-smb-build89: installed receipt is '${receipt_version:-none}', expected 89"
  print -u2 -- 'Run the hash-bound Build 89 package installer first.'
  exit 64
}

installed_build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$installed_bundle/Contents/Info.plist" 2>/dev/null || true)"
[[ "$installed_build" == 89 ]] || {
  print -u2 -- "pass07-unattended-smb-build89: installed app is Build '${installed_build:-none}', expected 89"
  exit 64
}

verify_sha256() {
  local path="$1" expected="$2" observed
  [[ -f "$path" ]] || { print -u2 -- "pass07-unattended-smb-build89: missing $path"; exit 64; }
  observed="$(/usr/bin/shasum -a 256 "$path" | /usr/bin/awk '{print $1}')"
  [[ "$observed" == "$expected" ]] || {
    print -u2 -- "pass07-unattended-smb-build89: SHA-256 mismatch for $path"
    print -u2 -- "pass07-unattended-smb-build89: expected=$expected observed=$observed"
    exit 64
  }
}

verify_sha256 "$installed_app" '2fe4a97c1fb814bb9bbb9a18ad6f540937d2ad356a0b2a7726333d4a3fb6fa12'
verify_sha256 "$installed_helper" 'a46dd2c73db066dc7640f460c43d85e933ccae3945b7d7a4b1bd1baf8f73fba3'
verify_sha256 "$installed_http" '68cd10918360aa6ae1e8746cc2f999336869c8bff76478c8dcbe8aae6e35630c'
verify_sha256 "$installed_core" '14d37c2f22d0779ac27f945df1663a57d0fa8e3ded3c5ee3c59b25a175a6864e'
verify_sha256 "$installed_service_kit" '2684ddce0130b2ed033f601f60247ed0e13e737e0a63c0be22713fd936f3d449'
verify_sha256 "$installed_bootstrap" 'e3e42da3ae85fe7c9093632faf9eb8bab00d1210fe537f89144981a4e5e85db0'
verify_sha256 "$ovmf_root/OVMF_CODE_4M.fd" 'b44425a582c7ca4f92662942c63d4ed94cbb365d04f62b7428e048cc88cfc22d'
verify_sha256 "$ovmf_root/OVMF_VARS_4M.fd" '5d2ac383371b408398accee7ec27c8c09ea5b74a0de0ceea6513388b15be5d1e'

/usr/bin/codesign --verify --deep --strict "$installed_bundle"
/usr/bin/swift "$project_root/Scripts/validate-runtime-manifest.swift" --check --root "$installed_third_party"
timestamp="$(/bin/date -u +%Y%m%dT%H%M%SZ)"
evidence_root="/Users/terry/Documents/PXE-Evidence/2026-08-29/pass07-windows-unattended-smb-build89-${timestamp}"

exec "$project_root/Scripts/run-q0-product-transaction.sh" \
  --interface en7 --server 192.168.68.107 --http-port 9090 \
  --mac 52:54:00:60:0A:55 --firmware uefi \
  --profile B0094EF6-69D2-4752-9A4B-FA7384A942F9 --display cocoa \
  --timeout 14400 --memory 20480 --smp 4 --disk 102400 \
  --capture-image B6F0B93D-374A-4E28-B4AF-5C02B5B1B49B \
  --capture-duration 14400 --capture-app '/Applications/PXE Studio.app' \
  --capture-startup-stabilization 90 \
  --server-stabilization 240 --root "$evidence_root" \
  --qemu /opt/homebrew/bin/qemu-system-x86_64 \
  --ovmf-code "$ovmf_root/OVMF_CODE_4M.fd" \
  --ovmf-vars "$ovmf_root/OVMF_VARS_4M.fd" \
  --boot-transient --source-mode authenticated-smb \
  --restart-helper-before-launch
