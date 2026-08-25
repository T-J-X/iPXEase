#!/bin/zsh
set -euo pipefail

(( EUID == 0 )) || {
  print -u2 -- "Please run with sudo: sudo $0"
  exit 64
}

project_root="${0:A:h:h}"

print "==> [1/4] Stopping any previous PXE / QEMU processes..."
pkill -9 -f 'qemu-system-x86_64|run-pass07|run-q0-product-transaction|PXE Studio|PXEHTTPServer|dnsmasq' 2>/dev/null || true
sleep 1

print "==> [2/4] Restarting privileged launch daemon (dev.pxestudio.daemon)..."
daemon_plist="/Library/LaunchDaemons/dev.pxestudio.daemon.plist"
if [[ -f "$daemon_plist" ]]; then
  /bin/launchctl bootout system/dev.pxestudio.daemon 2>/dev/null || true
  sleep 1
  /bin/launchctl bootstrap system "$daemon_plist" 2>/dev/null || true
  /bin/launchctl enable system/dev.pxestudio.daemon 2>/dev/null || true
  /bin/launchctl kickstart -k system/dev.pxestudio.daemon 2>/dev/null || true
fi
sleep 2

print "==> [3/4] Verifying Build 60 installation..."
/Applications/PXE\ Studio.app/Contents/MacOS/PXE\ Studio --version 2>/dev/null || true

print "==> [4/4] Starting attended Windows SMB installation session..."
exec "$project_root/Scripts/run-pass07-windows-attended-smb-build60.sh"
