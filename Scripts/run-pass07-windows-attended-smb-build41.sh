#!/bin/zsh
set -euo pipefail

(( EUID == 0 )) || {
  print -u2 -- 'pass07-attended-smb: run with sudo'
  exit 64
}

project_root="${0:A:h:h}"
installed_app='/Applications/PXE Studio.app/Contents/MacOS/PXE Studio'
installed_helper='/Applications/PXE Studio.app/Contents/Library/LaunchServices/PXEStudioDaemon'
installed_service_kit='/Applications/PXE Studio.app/Contents/Frameworks/PXEServiceKit.framework/Versions/A/PXEServiceKit'
ovmf_root='/Users/terry/Documents/PXE-Evidence/2026-08-15/pass04-q0-uefi-q1-linux-manual-20260815T170430Z/firmware/qemu-v11.1.0-pc-bios/ubuntu-noble-ovmf/extract/data/usr/share/OVMF'

receipt_version="$(/usr/sbin/pkgutil --pkg-info dev.pxestudio.local-helper.component \
  | /usr/bin/awk '$1 == "version:" { print $2 }')"
[[ "$receipt_version" == 41 ]] || {
  print -u2 -- "pass07-attended-smb: installed receipt is $receipt_version, expected 41"
  exit 64
}

[[ "$(/usr/bin/shasum -a 256 "$installed_app" | /usr/bin/awk '{print $1}')" == 9d04fc807ef691fde04bc80b985fdfe42e2de040491e4e72f722f71a181476cc ]] || exit 64
[[ "$(/usr/bin/shasum -a 256 "$installed_helper" | /usr/bin/awk '{print $1}')" == dfd9d8ea1194b74808be985044c0bebf45e8b9c896afde28e6c390bce34273ef ]] || exit 64
[[ "$(/usr/bin/shasum -a 256 "$installed_service_kit" | /usr/bin/awk '{print $1}')" == e0ffa8695002916b595c0bb5505e09481a5d3df8b4ad17e38359507d51b63075 ]] || exit 64

timestamp="$(/bin/date -u +%Y%m%dT%H%M%SZ)"
evidence_root="/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-attended-smb-build41-${timestamp}"

exec "$project_root/Scripts/run-q0-product-transaction.sh" \
  --interface en7 \
  --server 192.168.68.107 \
  --http-port 9090 \
  --mac 52:54:00:60:07:44 \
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
  --root "$evidence_root" \
  --qemu /opt/homebrew/bin/qemu-system-x86_64 \
  --ovmf-code "$ovmf_root/OVMF_CODE_4M.fd" \
  --ovmf-vars "$ovmf_root/OVMF_VARS_4M.fd" \
  --boot-transient \
  --source-mode authenticated-smb
