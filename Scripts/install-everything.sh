#!/bin/zsh
set -euo pipefail

# Complete installer script for PXE Studio Build 72 and privileged helper daemon.
(( EUID == 0 )) || {
  print -u2 -- 'install-everything: run with sudo (sudo ./Scripts/install-everything.sh)'
  exit 64
}

project_root="${0:A:h:h}"
dist_root="$project_root/dist/pass07-smb-ntlm-fix"

# Find the latest package (sorted by mtime)
pkg_path="$(/bin/ls -1t "$dist_root"/PXEStudio-local-helper-0.1.0-72-*.pkg 2>/dev/null | /usr/bin/head -n 1 || true)"
if [[ -z "$pkg_path" || ! -f "$pkg_path" ]]; then
  print -u2 -- "install-everything: Package not found in $dist_root"
  print -u2 -- "Building Build 72 package now..."
  OUTPUT_ROOT="$dist_root" BUILD_NUMBER=72 "$project_root/Scripts/build-local-helper-installer.sh"
  pkg_path="$(/bin/ls -1t "$dist_root"/PXEStudio-local-helper-0.1.0-72-*.pkg | /usr/bin/head -n 1)"
fi

print "==> Installing package: $pkg_path"
/usr/sbin/installer -pkg "$pkg_path" -target /

print "==> Bootstrapping privileged launch daemon (dev.pxestudio.daemon)..."
daemon_plist="/Library/LaunchDaemons/dev.pxestudio.daemon.plist"
if [[ -f "$daemon_plist" ]]; then
  /bin/launchctl bootout system/dev.pxestudio.daemon 2>/dev/null || true
  /bin/launchctl bootstrap system "$daemon_plist" 2>/dev/null || true
  /bin/launchctl enable system/dev.pxestudio.daemon 2>/dev/null || true
  /bin/launchctl kickstart -k system/dev.pxestudio.daemon 2>/dev/null || true
fi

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
[[ "$receipt_version" == 72 ]] || { print -u2 -- "Expected installed receipt 72, got '${receipt_version:-none}'."; exit 66; }
print "==> Installation complete! Installed receipt version: $receipt_version"
