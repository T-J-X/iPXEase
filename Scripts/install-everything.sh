#!/bin/zsh
set -euo pipefail

# Hash-bound whole-package installer for PXE Studio Build 87 and its helper.
(( EUID == 0 )) || {
  print -u2 -- 'install-everything: run with sudo (sudo ./Scripts/install-everything.sh)'
  exit 64
}

project_root="${0:A:h:h}"
dist_root="$project_root/dist/pass07-smb-ntlm-fix"

pkg_path="$dist_root/PXEStudio-local-helper-0.1.0-87-20260829T011811Z.pkg"
expected_pkg_sha256='40be5607434d802502c912c0b10328e82876917104ff762a68dc592b130691ff'
[[ -f "$pkg_path" && ! -L "$pkg_path" ]] || { print -u2 -- "install-everything: Build 87 package not found or symbolic: $pkg_path"; exit 66; }
observed_pkg_sha256="$(/usr/bin/shasum -a 256 "$pkg_path" | /usr/bin/awk '{print $1}')"
[[ "$observed_pkg_sha256" == "$expected_pkg_sha256" ]] || {
  print -u2 -- "install-everything: Build 87 package SHA-256 mismatch: $observed_pkg_sha256"
  exit 66
}

print "==> Installing package: $pkg_path"
/usr/sbin/installer -pkg "$pkg_path" -target /

print "==> Validating installed components..."
installed_app="/Applications/PXE Studio.app"
installed_helper="$installed_app/Contents/Library/LaunchServices/PXEStudioDaemon"
installed_http="$installed_app/Contents/Library/LaunchServices/PXEHTTPServer"
installed_third_party="$installed_app/Contents/Resources/ThirdParty"

[[ -d "$installed_app" ]] || { print -u2 -- "Missing $installed_app"; exit 66; }
[[ -x "$installed_helper" ]] || { print -u2 -- "Missing $installed_helper"; exit 66; }
[[ -x "$installed_http" ]] || { print -u2 -- "Missing $installed_http"; exit 66; }

/usr/bin/codesign --verify --deep --strict "$installed_app"
/usr/bin/swift "$project_root/Scripts/validate-runtime-manifest.swift" --check --root "$installed_third_party"
"$project_root/Scripts/verify-third-party-licenses.sh" "$installed_third_party"

print "==> Checking QEMU and OVMF firmware prerequisites..."
qemu_bin="/opt/homebrew/bin/qemu-system-x86_64"
[[ -x "$qemu_bin" ]] || command -v qemu-system-x86_64 >/dev/null 2>&1 || {
  print -u2 -- "WARNING: qemu-system-x86_64 not found in /opt/homebrew/bin or PATH."
}

ovmf_root="/Users/terry/Documents/PXE-Evidence/2026-08-15/pass04-q0-uefi-q1-linux-manual-20260815T170430Z/firmware/qemu-v11.1.0-pc-bios/ubuntu-noble-ovmf/extract/data/usr/share/OVMF"
if [[ -f "$ovmf_root/OVMF_CODE_4M.fd" && -f "$ovmf_root/OVMF_VARS_4M.fd" ]]; then
  print "    OVMF firmware: Found ($ovmf_root)"
else
  print "    OVMF firmware: Defaulting to embedded / Library path"
fi

receipt_version="$(/usr/sbin/pkgutil --pkg-info dev.pxestudio.local-helper.component 2>/dev/null | /usr/bin/awk '$1 == "version:" { print $2 }' || true)"
installed_build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$installed_app/Contents/Info.plist" 2>/dev/null || true)"
[[ "$receipt_version" == 87 && "$installed_build" == 87 ]] || {
  print -u2 -- "Expected installed receipt/app Build 87, got receipt='${receipt_version:-none}' app='${installed_build:-none}'."
  exit 66
}
print "==> Installation complete! Installed receipt version: $receipt_version"
