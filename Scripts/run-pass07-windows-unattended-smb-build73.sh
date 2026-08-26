#!/bin/zsh
set -euo pipefail

(( EUID == 0 )) || {
  print -u2 -- 'pass07-unattended-smb-build73: run with sudo'
  exit 64
}

project_root="${0:A:h:h}"
installed_app='/Applications/PXE Studio.app/Contents/MacOS/PXE Studio'
installed_helper='/Applications/PXE Studio.app/Contents/Library/LaunchServices/PXEStudioDaemon'
installed_core='/Applications/PXE Studio.app/Contents/Frameworks/PXECore.framework/Versions/A/PXECore'
installed_service_kit='/Applications/PXE Studio.app/Contents/Frameworks/PXEServiceKit.framework/Versions/A/PXEServiceKit'
installed_bootstrap='/Applications/PXE Studio.app/Contents/Resources/ThirdParty/winpe/pxease-winpe-bootstrap.exe'
installed_third_party='/Applications/PXE Studio.app/Contents/Resources/ThirdParty'
ovmf_root='/Users/terry/Documents/PXE-Evidence/2026-08-15/pass04-q0-uefi-q1-linux-manual-20260815T170430Z/firmware/qemu-v11.1.0-pc-bios/ubuntu-noble-ovmf/extract/data/usr/share/OVMF'

receipt_version="$(/usr/sbin/pkgutil --pkg-info dev.pxestudio.local-helper.component 2>/dev/null | /usr/bin/awk '$1 == "version:" { print $2 }' || true)"
[[ "$receipt_version" == 73 ]] || {
  print -u2 -- "pass07-unattended-smb-build73: installed receipt is '${receipt_version:-none}', expected 73"
  print -u2 -- "Please run 'sudo ./Scripts/install-everything.sh' first."
  exit 64
}

verify_sha256() {
  local path="$1" expected="$2" observed
  [[ -f "$path" ]] || { print -u2 -- "pass07-unattended-smb-build73: missing $path"; exit 64; }
  observed="$(/usr/bin/shasum -a 256 "$path" | /usr/bin/awk '{print $1}')"
  [[ "$observed" == "$expected" ]] || {
    print -u2 -- "pass07-unattended-smb-build73: SHA-256 mismatch for $path"
    print -u2 -- "pass07-unattended-smb-build73: expected=$expected observed=$observed"
    exit 64
  }
}

verify_sha256 "$installed_app" '7d72656117fe1daccf1b2d760865104f9455ac4f2a003302dd2b37d6cc77dc1a'
verify_sha256 "$installed_helper" '899d4570c113a01df5c24377e0871bc3c8d9c7e355282383aeb700486b187c7c'
verify_sha256 "$installed_core" '91eac3394cee7081f2f07c2cdbf38dafcf55dedeb2642e3f0e3381c0a0ea3cac'
verify_sha256 "$installed_service_kit" '865940e20a351468eff2046605c4c96ed0f95bf7b634814951958c9dadd3a73b'
verify_sha256 "$installed_bootstrap" 'b5a29308366038b5eab318e281476554679bd01f58a37bc325f820a8a840f9a3'
verify_sha256 "$ovmf_root/OVMF_CODE_4M.fd" 'b44425a582c7ca4f92662942c63d4ed94cbb365d04f62b7428e048cc88cfc22d'
verify_sha256 "$ovmf_root/OVMF_VARS_4M.fd" '5d2ac383371b408398accee7ec27c8c09ea5b74a0de0ceea6513388b15be5d1e'

/usr/bin/swift "$project_root/Scripts/validate-runtime-manifest.swift" --check --root "$installed_third_party"
timestamp="$(/bin/date -u +%Y%m%dT%H%M%SZ)"
evidence_root="/Users/terry/Documents/PXE-Evidence/2026-08-26/pass07-windows-unattended-smb-build73-${timestamp}"

exec "$project_root/Scripts/run-q0-product-transaction.sh" \
  --interface en7 --server 192.168.68.107 --http-port 9090 \
  --mac 52:54:00:60:0A:55 --firmware uefi \
  --profile B0094EF6-69D2-4752-9A4B-FA7384A942F9 --display cocoa \
  --timeout 14400 --memory 20480 --smp 4 --disk 61440 \
  --capture-image B6F0B93D-374A-4E28-B4AF-5C02B5B1B49B \
  --capture-duration 14400 --capture-app '/Applications/PXE Studio.app' \
  --capture-startup-stabilization 90 \
  --server-stabilization 240 --root "$evidence_root" \
  --qemu /opt/homebrew/bin/qemu-system-x86_64 \
  --ovmf-code "$ovmf_root/OVMF_CODE_4M.fd" \
  --ovmf-vars "$ovmf_root/OVMF_VARS_4M.fd" \
  --boot-transient --source-mode authenticated-smb
