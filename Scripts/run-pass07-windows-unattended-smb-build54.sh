#!/bin/zsh
set -euo pipefail

(( EUID == 0 )) || {
  print -u2 -- 'pass07-unattended-smb-build54: run with sudo'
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

receipt_version="$(/usr/sbin/pkgutil --pkg-info dev.pxestudio.local-helper.component | /usr/bin/awk '$1 == "version:" { print $2 }')"
[[ "$receipt_version" == 54 ]] || {
  print -u2 -- "pass07-unattended-smb-build54: installed receipt is $receipt_version, expected 54"
  exit 64
}

verify_sha256() {
  local path="$1" expected="$2" observed
  [[ -f "$path" ]] || { print -u2 -- "pass07-unattended-smb-build54: missing $path"; exit 64; }
  observed="$(/usr/bin/shasum -a 256 "$path" | /usr/bin/awk '{print $1}')"
  [[ "$observed" == "$expected" ]] || {
    print -u2 -- "pass07-unattended-smb-build54: SHA-256 mismatch for $path"
    print -u2 -- "pass07-unattended-smb-build54: expected=$expected observed=$observed"
    exit 64
  }
}

verify_sha256 "$installed_app" 'f861eba30dbeee601cde2113b252661ecf002f823d147ffe0c40a7ae13080a17'
verify_sha256 "$installed_helper" '0d34bbd1888a5a3f80fcfcc80a6cecb21f821fc90c3cf430b6bd639d6506d281'
verify_sha256 "$installed_core" '00a3122c76103a5e6629dee9bdd9211cfe0b7ed1b8bdea3d73378c8fd01f2c6b'
verify_sha256 "$installed_service_kit" '297a15a559b3d5be5ef276fdda5ee340c17bd30e8b350b6ba0d3710a174b51ce'
verify_sha256 "$installed_bootstrap" '10ee34b4396fdcf0dcce86f57e3d6b56caaddfaa5ae67514da9f42f1f0868ab9'
verify_sha256 "$ovmf_root/OVMF_CODE_4M.fd" 'b44425a582c7ca4f92662942c63d4ed94cbb365d04f62b7428e048cc88cfc22d'
verify_sha256 "$ovmf_root/OVMF_VARS_4M.fd" '5d2ac383371b408398accee7ec27c8c09ea5b74a0de0ceea6513388b15be5d1e'

/usr/bin/swift "$project_root/Scripts/validate-runtime-manifest.swift" --check --root "$installed_third_party"
timestamp="$(/bin/date -u +%Y%m%dT%H%M%SZ)"
evidence_root="/Users/terry/Documents/PXE-Evidence/2026-08-24/pass07-windows-unattended-smb-build54-${timestamp}"

exec "$project_root/Scripts/run-q0-product-transaction.sh" \
  --interface en7 --server 192.168.68.107 --http-port 9090 \
  --mac 52:54:00:60:0A:56 --firmware uefi \
  --profile C3C96D96-E455-43FD-B45C-B6351AD553FD --display none \
  --timeout 14400 --memory 20480 --smp 4 --disk 61440 \
  --capture-image B6F0B93D-374A-4E28-B4AF-5C02B5B1B49B \
  --capture-duration 14400 --capture-app '/Applications/PXE Studio.app' \
  --server-stabilization 90 --root "$evidence_root" \
  --qemu /opt/homebrew/bin/qemu-system-x86_64 \
  --ovmf-code "$ovmf_root/OVMF_CODE_4M.fd" \
  --ovmf-vars "$ovmf_root/OVMF_VARS_4M.fd" \
  --boot-transient --source-mode authenticated-smb
