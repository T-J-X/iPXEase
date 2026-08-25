#!/bin/zsh
set -euo pipefail

(( EUID == 0 )) || {
  print -u2 -- 'pass07-unattended-smb-build52: run with sudo'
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

receipt_version="$(/usr/sbin/pkgutil --pkg-info dev.pxestudio.local-helper.component \
  | /usr/bin/awk '$1 == "version:" { print $2 }')"
[[ "$receipt_version" == 52 ]] || {
  print -u2 -- "pass07-unattended-smb-build52: installed receipt is $receipt_version, expected 52"
  exit 64
}

verify_sha256() {
  local path="$1"
  local expected="$2"
  local observed
  [[ -f "$path" ]] || {
    print -u2 -- "pass07-unattended-smb-build52: missing required file $path"
    exit 64
  }
  observed="$(/usr/bin/shasum -a 256 "$path" | /usr/bin/awk '{print $1}')"
  [[ "$observed" == "$expected" ]] || {
    print -u2 -- "pass07-unattended-smb-build52: SHA-256 mismatch for $path"
    print -u2 -- "pass07-unattended-smb-build52: expected=$expected observed=$observed"
    exit 64
  }
}

verify_sha256 "$installed_app" '4ebcc0f21506e6d77779f10e32f2423c570599c01167734323e88584efd07284'
verify_sha256 "$installed_helper" 'dfd9d8ea1194b74808be985044c0bebf45e8b9c896afde28e6c390bce34273ef'
verify_sha256 "$installed_core" 'e83578ce2ab8526d88fbf0e556d0022d822042be416089c053b2124e55410cd8'
verify_sha256 "$installed_service_kit" '005bd00f5c4957d90e1e69e86733924bc556fc8294287ebf8b8643d2a16386f2'
verify_sha256 "$installed_bootstrap" '013ca0715dfc5af16bb73a991afdce46a37140ac57b0836b35dd3b4d801a897b'
verify_sha256 "$ovmf_root/OVMF_CODE_4M.fd" 'b44425a582c7ca4f92662942c63d4ed94cbb365d04f62b7428e048cc88cfc22d'
verify_sha256 "$ovmf_root/OVMF_VARS_4M.fd" '5d2ac383371b408398accee7ec27c8c09ea5b74a0de0ceea6513388b15be5d1e'

/usr/bin/swift "$project_root/Scripts/validate-runtime-manifest.swift" \
  --check --root "$installed_third_party"

timestamp="$(/bin/date -u +%Y%m%dT%H%M%SZ)"
evidence_root="/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-unattended-smb-build52-${timestamp}"

exec "$project_root/Scripts/run-q0-product-transaction.sh" \
  --interface en7 \
  --server 192.168.68.107 \
  --http-port 9090 \
  --mac 52:54:00:60:07:5F \
  --firmware uefi \
  --profile C3C96D96-E455-43FD-B45C-B6351AD553FD \
  --display none \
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
