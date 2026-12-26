#!/bin/zsh
set -euo pipefail

if [[ $# == 1 && ( "$1" == --help || "$1" == -h ) ]]; then
  print -r -- "Usage: sudo ./Scripts/run-unattended.sh"
  print -r -- "Runs the historical Build 115 protected-SMB network transaction on an already paired host."
  exit 0
fi
(( $# == 0 )) || { print -u2 -- "Unexpected argument. Use --help for usage."; exit 64; }
(( EUID == 0 )) || {
  print -u2 -- "Please run with sudo: sudo $0"
  exit 64
}

project_root="${0:A:h:h}"
pkg_path="$project_root/dist/pass10-build115-final-owner-app-detach-tmp-staging/PXEStudio-local-helper-0.1.0-115-20260902T044234Z.pkg"
expected_pkg_sha256='99b99e41d0ce09ff0c2d1979213d948c9378c79ac7b9e87407ae636cb0d1ac3f'

[[ -f "$pkg_path" && ! -L "$pkg_path" ]] || {
  print -u2 -- "Build 115 package is missing or symbolic: $pkg_path"
  exit 66
}
observed_pkg_sha256="$(/usr/bin/shasum -a 256 "$pkg_path" | /usr/bin/awk '{print $1}')"
[[ "$observed_pkg_sha256" == "$expected_pkg_sha256" ]] || {
  print -u2 -- "Build 115 package SHA-256 mismatch: $observed_pkg_sha256"
  exit 66
}

receipt_version="$(/usr/sbin/pkgutil --pkg-info dev.pxestudio.local-helper.component 2>/dev/null | /usr/bin/awk '$1 == "version:" { print $2 }' || true)"
installed_build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' '/Applications/PXE Studio.app/Contents/Info.plist' 2>/dev/null || true)"
if [[ "$receipt_version" != 115 || "$installed_build" != 115 ||
      -e "/Applications/IPXease.app" || -L "/Applications/IPXease.app" ]]; then
  print -u2 -- "This historical transaction requires the existing Build 115 app and receipt. No installation was attempted."
  exit 65
fi

# The dedicated runner independently verifies installed identities and payloads.
export PXE_PASS10_BUILD=115
print "==> Starting the unattended Windows SMB qualification transaction..."
exec "$project_root/Scripts/run-pass10-windows-unattended-smb-build115.sh"
