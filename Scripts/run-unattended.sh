#!/bin/zsh
set -euo pipefail

(( EUID == 0 )) || {
  print -u2 -- "Please run with sudo: sudo $0"
  exit 64
}

project_root="${0:A:h:h}"
pkg_path="$project_root/dist/pass07-smb-ntlm-fix/PXEStudio-local-helper-0.1.0-95-20260829T090203Z.pkg"
expected_pkg_sha256='48e33a588797dcd2b7e4dfabc9d52e08570139695f516e5ad919c3bba19b8899'

[[ -f "$pkg_path" && ! -L "$pkg_path" ]] || {
  print -u2 -- "Build 95 package is missing or symbolic: $pkg_path"
  exit 66
}
observed_pkg_sha256="$(/usr/bin/shasum -a 256 "$pkg_path" | /usr/bin/awk '{print $1}')"
[[ "$observed_pkg_sha256" == "$expected_pkg_sha256" ]] || {
  print -u2 -- "Build 95 package SHA-256 mismatch: $observed_pkg_sha256"
  exit 66
}

receipt_version="$(/usr/sbin/pkgutil --pkg-info dev.pxestudio.local-helper.component 2>/dev/null | /usr/bin/awk '$1 == "version:" { print $2 }' || true)"
installed_build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' '/Applications/PXE Studio.app/Contents/Info.plist' 2>/dev/null || true)"
if [[ "$receipt_version" != 95 || "$installed_build" != 95 ]]; then
  print "==> Installing complete hash-bound Build 95 package..."
  /usr/sbin/installer -pkg "$pkg_path" -target /
else
  print "==> Complete Build 95 package is already installed."
fi

print "==> Starting the unattended Windows SMB qualification transaction..."
exec "$project_root/Scripts/run-pass07-windows-unattended-smb-build95.sh"
