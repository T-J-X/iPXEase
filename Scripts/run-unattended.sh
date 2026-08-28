#!/bin/zsh
set -euo pipefail

(( EUID == 0 )) || {
  print -u2 -- "Please run with sudo: sudo $0"
  exit 64
}

project_root="${0:A:h:h}"
pkg_path="$project_root/dist/pass07-smb-ntlm-fix/PXEStudio-local-helper-0.1.0-78-20260828T195708Z.pkg"
expected_pkg_sha256='ebf16120b90caa835bc2c20d6f6f40f7e83a41d1384ae9e2d3c6bcaa7c5077ba'

[[ -f "$pkg_path" && ! -L "$pkg_path" ]] || {
  print -u2 -- "Build 78 package is missing or symbolic: $pkg_path"
  exit 66
}
observed_pkg_sha256="$(/usr/bin/shasum -a 256 "$pkg_path" | /usr/bin/awk '{print $1}')"
[[ "$observed_pkg_sha256" == "$expected_pkg_sha256" ]] || {
  print -u2 -- "Build 78 package SHA-256 mismatch: $observed_pkg_sha256"
  exit 66
}

receipt_version="$(/usr/sbin/pkgutil --pkg-info dev.pxestudio.local-helper.component 2>/dev/null | /usr/bin/awk '$1 == "version:" { print $2 }' || true)"
installed_build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' '/Applications/PXE Studio.app/Contents/Info.plist' 2>/dev/null || true)"
if [[ "$receipt_version" != 78 || "$installed_build" != 78 ]]; then
  print "==> Installing complete hash-bound Build 78 package..."
  /usr/sbin/installer -pkg "$pkg_path" -target /
else
  print "==> Complete Build 78 package is already installed."
fi

print "==> Starting the unattended Windows SMB qualification transaction..."
exec "$project_root/Scripts/run-pass07-windows-unattended-smb-build78.sh"
