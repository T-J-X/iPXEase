#!/bin/zsh
set -euo pipefail

(( EUID == 0 )) || {
  print -u2 -- 'pass07-attended-smb-build42: run with sudo'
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
[[ "$receipt_version" == 42 ]] || {
  print -u2 -- "pass07-attended-smb-build42: installed receipt is $receipt_version, expected 42"
  exit 64
}

verify_sha256() {
  local path="$1"
  local expected="$2"
  local observed
  observed="$(/usr/bin/shasum -a 256 "$path" | /usr/bin/awk '{print $1}')"
  [[ "$observed" == "$expected" ]] || {
    print -u2 -- "pass07-attended-smb-build42: SHA-256 mismatch for $path"
    exit 64
  }
}

verify_sha256 "$installed_app" 'c25107563561e982357d5a62cf7158d7530b763743c28e65c977dbbede274e7d'
verify_sha256 "$installed_helper" 'c54e8475e681e73404c8f0fec665349e320c2fc6c9915b121bc951a8135bcd03'
verify_sha256 "$installed_service_kit" '12963a3d0f1ee30fab2260ec74d6b7357f6df0bcb4ce94f5874517254019d578'
verify_sha256 "$installed_bootstrap" 'cee440260f6e132d214bf5617a191a31f73190c536238040159a9773ac6d428c'

timestamp="$(/bin/date -u +%Y%m%dT%H%M%SZ)"
evidence_root="/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-build42-${timestamp}"

exec "$project_root/Scripts/run-q0-product-transaction.sh" \
  --interface en7 \
  --server 192.168.68.107 \
  --http-port 9090 \
  --mac 52:54:00:60:07:53 \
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
