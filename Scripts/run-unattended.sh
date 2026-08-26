#!/bin/zsh
set -euo pipefail

(( EUID == 0 )) || {
  print -u2 -- "Please run with sudo: sudo $0"
  exit 64
}

project_root="${0:A:h:h}"

print "==> [1/4] Stopping any previous PXE / QEMU processes and clearing stale state..."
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
if [[ "$receipt_version" != 72 ]]; then
  print "==> Installing Build 72 package..."
  pkg_path="$(/bin/ls -1t "$project_root"/dist/pass07-smb-ntlm-fix/PXEStudio-local-helper-0.1.0-72-*.pkg 2>/dev/null | /usr/bin/head -n 1 || true)"
  [[ -n "$pkg_path" && -f "$pkg_path" ]] || { print -u2 -- "Build 72 package is missing."; exit 66; }
  /usr/sbin/installer -pkg "$pkg_path" -target /
fi

print "==> [2/4] Restarting privileged launch daemon (dev.pxestudio.daemon)..."
daemon_plist="/Library/LaunchDaemons/dev.pxestudio.daemon.plist"
if [[ -f "$daemon_plist" ]]; then
  /bin/launchctl bootout system/dev.pxestudio.daemon 2>/dev/null || true
  sleep 1
  /bin/launchctl bootstrap system "$daemon_plist" 2>/dev/null || true
  /bin/launchctl enable system/dev.pxestudio.daemon 2>/dev/null || true
  /bin/launchctl kickstart -k system/dev.pxestudio.daemon 2>/dev/null || true
fi

print "==> Waiting 90 seconds for the newly restarted app/helper stack to settle..."
sleep 90

print "==> [3/4] Starting unattended Windows SMB installation session..."
exec "$project_root/Scripts/run-pass07-windows-unattended-smb-build72.sh"
