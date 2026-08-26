#!/bin/zsh
set -euo pipefail

(( EUID == 0 )) || {
  print -u2 -- "Please run with sudo: sudo $0"
  exit 64
}

project_root="${0:A:h:h}"

print "==> [1/3] Stopping any previous PXE / QEMU processes and clearing stale state..."
pkill -9 -f 'qemu-system-x86_64|run-pass07|run-q0-product-transaction|PXE Studio|PXEHTTPServer|dnsmasq' 2>/dev/null || true
sleep 1
for share in $(/usr/sbin/sharing -l 2>/dev/null | /usr/bin/awk '/^name:[[:space:]]+PXEStudio-/ { print $2 }'); do
  /usr/sbin/sharing -r "$share" 2>/dev/null || true
done
chmod -N "$HOME/Library/Application Support/PXEase" 2>/dev/null || true
chmod -N "$HOME/Library/Application Support/PXEase/Library" 2>/dev/null || true
chmod -N "/Users/terry/Library/Application Support/PXEase" 2>/dev/null || true
chmod -N "/Users/terry/Library/Application Support/PXEase/Library" 2>/dev/null || true

receipt_version="$(/usr/sbin/pkgutil --pkg-info dev.pxestudio.local-helper.component 2>/dev/null | /usr/bin/awk '$1 == "version:" { print $2 }' || true)"
if [[ "$receipt_version" != 74 ]]; then
  print "==> Installing hash-bound Build 74 package..."
  pkg_path="$project_root/dist/pass07-smb-ntlm-fix/PXEStudio-local-helper-0.1.0-74-20260826T205949Z.pkg"
  [[ -f "$pkg_path" ]] || { print -u2 -- "Build 74 package is missing: $pkg_path"; exit 66; }
  observed_pkg_sha256="$(/usr/bin/shasum -a 256 "$pkg_path" | /usr/bin/awk '{print $1}')"
  [[ "$observed_pkg_sha256" == 'e1a305894e13a5f4792d8b1849805a503acdae876c54a95bcfe3300278a5f799' ]] || {
    print -u2 -- "Build 74 package SHA-256 mismatch: $observed_pkg_sha256"
    exit 66
  }
  /usr/sbin/installer -pkg "$pkg_path" -target /
fi

print "==> [2/3] Restarting privileged launch daemon (dev.pxestudio.daemon)..."
daemon_plist="/Library/LaunchDaemons/dev.pxestudio.daemon.plist"
if [[ -f "$daemon_plist" ]]; then
  /bin/launchctl bootout system/dev.pxestudio.daemon 2>/dev/null || true
  sleep 1
  /bin/launchctl bootstrap system "$daemon_plist" 2>/dev/null || true
  /bin/launchctl enable system/dev.pxestudio.daemon 2>/dev/null || true
  /bin/launchctl kickstart -k system/dev.pxestudio.daemon 2>/dev/null || true
fi

print "==> [3/3] Opening PXE Studio and starting the unattended Windows SMB transaction..."
exec "$project_root/Scripts/run-pass07-windows-unattended-smb-build74.sh"
