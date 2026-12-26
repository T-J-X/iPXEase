#!/bin/zsh
set -euo pipefail

# Historical Pass 10 fixture only. Never replace a newer or partial installation.
if [[ $# == 1 && ( "$1" == --help || "$1" == -h ) ]]; then
  print -r -- "Usage: sudo ./Scripts/install-everything.sh"
  print -r -- "Install historical Build 115 on a fresh qualification host only."
  exit 0
fi
(( $# == 0 )) || { print -u2 -- "Unexpected argument. Use --help for usage."; exit 64; }
(( EUID == 0 )) || {
  print -u2 -- 'install-everything: run with sudo (sudo ./Scripts/install-everything.sh)'
  exit 64
}

project_root="${0:A:h:h}"
dist_root="$project_root/dist/pass10-build115-final-owner-app-detach-tmp-staging"

pkg_path="$dist_root/PXEStudio-local-helper-0.1.0-115-20260902T044234Z.pkg"
expected_pkg_sha256='99b99e41d0ce09ff0c2d1979213d948c9378c79ac7b9e87407ae636cb0d1ac3f'
[[ -f "$pkg_path" && ! -L "$pkg_path" ]] || { print -u2 -- "install-everything: Build 115 package not found or symbolic: $pkg_path"; exit 66; }
observed_pkg_sha256="$(/usr/bin/shasum -a 256 "$pkg_path" | /usr/bin/awk '{print $1}')"
[[ "$observed_pkg_sha256" == "$expected_pkg_sha256" ]] || {
  print -u2 -- "install-everything: Build 115 package SHA-256 mismatch: $observed_pkg_sha256"
  exit 66
}

# A missing receipt alone cannot prove that an app/helper pair is absent.
# Normal uninstall forgets the receipts but keeps the managed library. Refuse
# either support root itself, even if inaccessible or a dangling link. Do not
# descend into the library or infer compatibility from a historical build.
for marker in "/Applications/PXE Studio.app" "/Applications/IPXease.app" \
    "/Library/Application Support/PXEase" \
    "/Library/Application Support/PXE Studio" \
    "/Library/LaunchDaemons/dev.pxestudio.daemon.plist"; do
  if [[ -e "$marker" || -L "$marker" ]]; then
    print -u2 -- "Existing installation state at $marker. Use the current paired installer."
    exit 65
  fi
done
receipts="$(/usr/sbin/pkgutil --pkgs)" || {
  print -u2 -- "Cannot verify installed package receipts. Refusing Build 115."
  exit 65
}
for receipt in "${(@f)receipts}"; do
  case "$receipt" in
    dev.pxestudio.local-helper.component|dev.pxestudio.app.component|dev.pxestudio.installer)
      print -u2 -- "Found $receipt. Use the current paired installer."
      exit 65
      ;;
  esac
done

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

swtpm_bin="/opt/homebrew/bin/swtpm"
[[ -x "$swtpm_bin" ]] || {
  print -u2 -- "The Windows QEMU qualification lane requires: brew install swtpm"
  exit 69
}
swtpm_bin="${swtpm_bin:A}"
swtpm_sha256="$(/usr/bin/shasum -a 256 "$swtpm_bin" | /usr/bin/awk '{print $1}')"
[[ "$swtpm_sha256" == '538a2dbbadcf907fb3910aa69e11b7c80d333950731809ade67129eda80c9a7a' ]] || {
  print -u2 -- "The installed swtpm executable does not match the pinned Q2 qualification tool."
  exit 65
}
print "    TPM emulator: Found and hash verified ($swtpm_bin)"

ovmf_root="/Users/terry/Documents/PXE-Evidence/2026-08-15/pass04-q0-uefi-q1-linux-manual-20260815T170430Z/firmware/qemu-v11.1.0-pc-bios/ubuntu-noble-ovmf/extract/data/usr/share/OVMF"
if [[ -f "$ovmf_root/OVMF_CODE_4M.fd" && -f "$ovmf_root/OVMF_VARS_4M.fd" ]]; then
  print "    OVMF firmware: Found ($ovmf_root)"
else
  print "    OVMF firmware: Defaulting to embedded / Library path"
fi

receipt_version="$(/usr/sbin/pkgutil --pkg-info dev.pxestudio.local-helper.component 2>/dev/null | /usr/bin/awk '$1 == "version:" { print $2 }' || true)"
installed_build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$installed_app/Contents/Info.plist" 2>/dev/null || true)"
[[ "$receipt_version" == 115 && "$installed_build" == 115 ]] || {
  print -u2 -- "Expected installed receipt/app Build 115, got receipt='${receipt_version:-none}' app='${installed_build:-none}'."
  exit 66
}
print "==> Installation complete! Installed receipt version: $receipt_version"
