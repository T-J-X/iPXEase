#!/bin/zsh
set -euo pipefail

(( EUID == 0 )) || {
  print -u2 -- 'pass07-attended-smb-build43: run with sudo'
  exit 64
}

project_root="${0:A:h:h}"
installed_app='/Applications/PXE Studio.app/Contents/MacOS/PXE Studio'
installed_helper='/Applications/PXE Studio.app/Contents/Library/LaunchServices/PXEStudioDaemon'
installed_service_kit='/Applications/PXE Studio.app/Contents/Frameworks/PXEServiceKit.framework/Versions/A/PXEServiceKit'
installed_bootstrap='/Applications/PXE Studio.app/Contents/Resources/ThirdParty/winpe/pxease-winpe-bootstrap.exe'
ovmf_root='/Users/terry/Documents/PXE-Evidence/2026-08-15/pass04-q0-uefi-q1-linux-manual-20260815T170430Z/firmware/qemu-v11.1.0-pc-bios/ubuntu-noble-ovmf/extract/data/usr/share/OVMF'

receipt_version="$(/usr/sbin/pkgutil --pkg-info dev.pxestudio.local-helper.component \
  | /usr/bin/awk '$1 == "version:" { print $2 }')"
[[ "$receipt_version" == 43 ]] || {
  print -u2 -- "pass07-attended-smb-build43: installed receipt is $receipt_version, expected 43"
  exit 64
}

verify_sha256() {
  local path="$1"
  local expected="$2"
  local observed
  observed="$(/usr/bin/shasum -a 256 "$path" | /usr/bin/awk '{print $1}')"
  [[ "$observed" == "$expected" ]] || {
    print -u2 -- "pass07-attended-smb-build43: SHA-256 mismatch for $path"
    exit 64
  }
}

verify_sha256 "$installed_app" '73e90588b855eb0a4593e3e00df4f5235b691b4cdafc970d8fdb1230b21f3017'
verify_sha256 "$installed_helper" 'c680c58f4f587fccc1a122c130cae3389e71f0738e2115c8d9fe6b05520ea8ff'
verify_sha256 "$installed_service_kit" 'e16bfbfd8a438fbd9d49cc5ad7d3e1d2f85357d0c8a5418dcfae5fc3487df4f6'
verify_sha256 "$installed_bootstrap" 'cee440260f6e132d214bf5617a191a31f73190c536238040159a9773ac6d428c'

timestamp="$(/bin/date -u +%Y%m%dT%H%M%SZ)"
evidence_root="/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-build43-${timestamp}"

exec "$project_root/Scripts/run-q0-product-transaction.sh" \
  --interface en7 \
  --server 192.168.68.107 \
  --http-port 9090 \
  --mac 52:54:00:60:07:54 \
  --firmware uefi \
  --profile C0B6B013-1CB5-4B3F-805D-65DBEB2FB65C \
  --display cocoa \
  --timeout 14400 \
  --memory 20480 \
  --smp 4 \
  --disk 61440 \
  --capture-image B6F0B93D-374A-4E28-B4AF-5C02B5B1B49B \
  --capture-duration 14400 \
  --capture-app '/Applications/PXE Studio.app' \
  --server-stabilization 90 \
  --root "$evidence_root" \
  --qemu /opt/homebrew/bin/qemu-system-x86_64 \
  --ovmf-code "$ovmf_root/OVMF_CODE_4M.fd" \
  --ovmf-vars "$ovmf_root/OVMF_VARS_4M.fd" \
  --boot-transient \
  --source-mode authenticated-smb
