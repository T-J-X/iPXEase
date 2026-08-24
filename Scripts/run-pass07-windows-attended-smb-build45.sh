#!/bin/zsh
set -euo pipefail

(( EUID == 0 )) || {
  print -u2 -- 'pass07-attended-smb-build45: run with sudo'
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
[[ "$receipt_version" == 45 ]] || {
  print -u2 -- "pass07-attended-smb-build45: installed receipt is $receipt_version, expected 45"
  exit 64
}

verify_sha256() {
  local path="$1"
  local expected="$2"
  local observed
  observed="$(/usr/bin/shasum -a 256 "$path" | /usr/bin/awk '{print $1}')"
  [[ "$observed" == "$expected" ]] || {
    print -u2 -- "pass07-attended-smb-build45: SHA-256 mismatch for $path"
    exit 64
  }
}

verify_sha256 "$installed_app" 'e781bb62689024613d5cc9b01ccac97791ca62eff98aef113fc1e642197e9ace'
verify_sha256 "$installed_helper" '523464dfc158f0493c2c99c648fd235633ff4096e7835066c563fd7316cecc2e'
verify_sha256 "$installed_service_kit" 'c02fccbf3231bb3a009e3c2f54b19f6162268ad74bf824cca92a430419d2f915'
verify_sha256 "$installed_bootstrap" '189c7240b6f21f255a35b09a6bb49bd0bf0a935174b09f81e3133606b1a51c3e'

timestamp="$(/bin/date -u +%Y%m%dT%H%M%SZ)"
evidence_root="/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-build45-${timestamp}"

exec "$project_root/Scripts/run-q0-product-transaction.sh" \
  --interface en7 \
  --server 192.168.68.107 \
  --http-port 9090 \
  --mac 52:54:00:60:07:56 \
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
