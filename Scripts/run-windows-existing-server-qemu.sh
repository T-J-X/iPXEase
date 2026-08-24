#!/bin/zsh
set -euo pipefail

# Launch one Windows PXE client against an already-running PXEase server.
# This script never opens, quits, starts, or stops PXEase. It fails closed
# unless the exact profile is present in the live menu and SMB is listening.

server_address="${PXE_EXISTING_SERVER_ADDRESS:-192.168.68.107}"
http_port="${PXE_EXISTING_SERVER_HTTP_PORT:-9090}"
interface_name="${PXE_EXISTING_SERVER_INTERFACE:-en7}"
profile_id="${PXE_EXISTING_SERVER_PROFILE:-C0B6B013-1CB5-4B3F-805D-65DBEB2FB65C}"
client_mac="${PXE_EXISTING_SERVER_MAC:-52:54:00:60:07:41}"
memory_mb="${PXE_EXISTING_SERVER_MEMORY:-20480}"
smp_count="${PXE_EXISTING_SERVER_SMP:-4}"
disk_mb="${PXE_EXISTING_SERVER_DISK:-61440}"
timeout_seconds="${PXE_EXISTING_SERVER_TIMEOUT:-14400}"
stabilization_seconds="${PXE_EXISTING_SERVER_STABILIZATION:-60}"
qemu_bin="${PXE_EXISTING_SERVER_QEMU:-/opt/homebrew/bin/qemu-system-x86_64}"
ovmf_root="${PXE_EXISTING_SERVER_OVMF_ROOT:-/Users/terry/Documents/PXE-Evidence/2026-08-15/pass04-q0-uefi-q1-linux-manual-20260815T170430Z/firmware/qemu-v11.1.0-pc-bios/ubuntu-noble-ovmf/extract/data/usr/share/OVMF}"
evidence_root="${PXE_EXISTING_SERVER_ROOT:-/Users/terry/Documents/PXE-Evidence/$(date -u +%Y-%m-%d)/pass07-windows-attended-smb-existing-server-$(date -u +%Y%m%dT%H%M%SZ)}"

usage() {
  print 'Usage: sudo -- run-windows-existing-server-qemu.sh [options]'
  print '  --profile <uuid>       Exact profile required in the live iPXE menu'
  print '  --mac <mac>            Fresh client MAC'
  print '  --root <path>          Fresh evidence root'
  print '  --server <ipv4>        Existing PXEase server address'
  print '  --http-port <port>     Existing PXEase HTTP port'
  print '  --interface <name>     Bridged interface'
  print '  --display <cocoa>      Reserved; this attended runner always uses Cocoa'
  print '  --help                 Show this help'
}

fail() {
  print -u2 -- "windows-existing-server-qemu: $*"
  exit 64
}

while (($#)); do
  case "$1" in
    --profile) profile_id="${2:?missing profile UUID}"; shift 2 ;;
    --mac) client_mac="${2:?missing MAC}"; shift 2 ;;
    --root) evidence_root="${2:?missing evidence root}"; shift 2 ;;
    --server) server_address="${2:?missing server address}"; shift 2 ;;
    --http-port) http_port="${2:?missing HTTP port}"; shift 2 ;;
    --interface) interface_name="${2:?missing interface}"; shift 2 ;;
    --display)
      [[ "${2:?missing display}" == cocoa ]] || fail 'attended existing-server lane requires Cocoa'
      shift 2
      ;;
    --help|-h) usage; exit 0 ;;
    *) usage; fail "unknown option: $1" ;;
  esac
done

(( EUID == 0 )) || fail 'vmnet-bridged and the evidence root require sudo'
[[ "$profile_id" =~ '^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$' ]] || fail 'profile must be a UUID'
[[ "$client_mac" =~ '^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}$' ]] || fail 'client MAC is invalid'
[[ "$server_address" =~ '^[0-9]+(\.[0-9]+){3}$' ]] || fail 'server address is invalid'
[[ "$http_port" =~ '^[0-9]+$' ]] || fail 'HTTP port is invalid'
[[ "$interface_name" =~ '^[A-Za-z0-9._-]+$' ]] || fail 'interface contains unsafe characters'
[[ -x "$qemu_bin" ]] || fail "QEMU not found: $qemu_bin"

ovmf_code="$ovmf_root/OVMF_CODE_4M.fd"
ovmf_vars_template="$ovmf_root/OVMF_VARS_4M.fd"
[[ -f "$ovmf_code" && -f "$ovmf_vars_template" ]] || fail 'accepted OVMF pair is missing'
[[ "$(shasum -a 256 "$ovmf_code" | awk '{print $1}')" == b44425a582c7ca4f92662942c63d4ed94cbb365d04f62b7428e048cc88cfc22d ]] || fail 'OVMF CODE hash mismatch'
[[ "$(shasum -a 256 "$ovmf_vars_template" | awk '{print $1}')" == 5d2ac383371b408398accee7ec27c8c09ea5b74a0de0ceea6513388b15be5d1e ]] || fail 'OVMF VARS hash mismatch'

health_url="http://${server_address}:${http_port}/healthz"
menu_url="http://${server_address}:${http_port}/boot/menu.ipxe"
profile_url="http://${server_address}:${http_port}/boot/profile/${profile_id}.ipxe"
menu_body="$(curl --fail --silent --show-error --max-time 8 "$menu_url")" || fail 'PXEase HTTP server is not Online'
curl --fail --silent --show-error --max-time 8 "$health_url" >/dev/null || fail 'PXEase health endpoint is unavailable'
print -r -- "$menu_body" | grep -F "/boot/profile/${profile_id}.ipxe" >/dev/null || \
  fail "Online server does not publish profile $profile_id; QEMU was not started"
curl --fail --silent --show-error --max-time 8 "$profile_url" >/dev/null || fail 'exact profile route is unavailable'
/usr/sbin/lsof -nP -iUDP:4011 2>/dev/null | grep -q LISTEN || fail 'ProxyDHCP UDP 4011 is not owned'
/usr/sbin/lsof -nP -iUDP:69 2>/dev/null | grep -q UDP || fail 'TFTP UDP 69 is not owned'
/usr/bin/nc -G 3 -z "$server_address" 445 >/dev/null 2>&1 || fail 'authenticated SMB TCP 445 is not listening'

/usr/bin/install -d -m 0755 "$evidence_root"
[[ ! -e "$evidence_root/install-disk.img" ]] || fail 'evidence root is not fresh'
cp "$ovmf_vars_template" "$evidence_root/OVMF_VARS_4M.fd"
/usr/bin/mkfile -n "${disk_mb}m" "$evidence_root/install-disk.img"
print -r -- "$menu_body" > "$evidence_root/menu.ipxe"
curl --fail --silent --show-error --max-time 8 "$profile_url" > "$evidence_root/profile.ipxe"
shasum -a 256 "$ovmf_code" "$evidence_root/OVMF_VARS_4M.fd" "$qemu_bin" \
  > "$evidence_root/runtime-hashes.txt"

{
  print "started-utc: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  print "server: $server_address:$http_port"
  print "interface: $interface_name"
  print "profile: $profile_id"
  print "client-mac: $client_mac"
  print "memory-mib: $memory_mb"
  print "smp: $smp_count"
  print "disk-mib: $disk_mb"
  print "timeout-seconds: $timeout_seconds"
  print "stabilization-seconds: $stabilization_seconds"
  print "app-lifecycle: untouched-existing-process"
} > "$evidence_root/transaction.txt"

print "windows-existing-server-qemu: exact profile and listeners verified"
print "windows-existing-server-qemu: leaving the existing PXEase process untouched"
print "windows-existing-server-qemu: server-online stabilization wait=${stabilization_seconds}s"
sleep "$stabilization_seconds"

# Recheck the full live boundary after stabilization, immediately before QEMU.
curl --fail --silent --show-error --max-time 8 "$health_url" >/dev/null || fail 'PXEase left Online state during stabilization'
curl --fail --silent --show-error --max-time 8 "$profile_url" >/dev/null || fail 'profile route disappeared during stabilization'
/usr/bin/nc -G 3 -z "$server_address" 445 >/dev/null 2>&1 || fail 'SMB listener disappeared during stabilization'

qmp_root="$(/usr/bin/mktemp -d /private/tmp/pxease-existing-qmp.XXXXXXXX)"
qmp_socket="$qmp_root/qmp.sock"
qemu_pid=''
cleanup() {
  if [[ -n "$qemu_pid" ]] && kill -0 "$qemu_pid" >/dev/null 2>&1; then
    kill -INT "$qemu_pid" >/dev/null 2>&1 || true
    sleep 2
    kill -TERM "$qemu_pid" >/dev/null 2>&1 || true
  fi
  [[ -S "$qmp_socket" ]] && unlink "$qmp_socket" 2>/dev/null || true
  rmdir "$qmp_root" 2>/dev/null || true
}
trap cleanup EXIT INT TERM HUP

disk_serial="PXE${client_mac//:/}"
print "windows-existing-server-qemu: launching attended Cocoa PXE client"
"$qemu_bin" \
  -machine q35,accel=tcg \
  -cpu max \
  -m "$memory_mb" \
  -smp "$smp_count" \
  -netdev "vmnet-bridged,id=net0,ifname=$interface_name" \
  -device "virtio-net-pci,netdev=net0,mac=$client_mac,romfile=/opt/homebrew/share/qemu/efi-virtio.rom" \
  -boot once=n \
  -vga std \
  -display cocoa \
  -serial mon:stdio \
  -monitor none \
  -qmp "unix:$qmp_socket,server=on,wait=off" \
  -drive "if=none,id=install,format=raw,file=$evidence_root/install-disk.img,cache=unsafe" \
  -device "nvme,drive=install,serial=$disk_serial" \
  -drive "if=pflash,format=raw,file=$ovmf_code,readonly=on" \
  -drive "if=pflash,format=raw,file=$evidence_root/OVMF_VARS_4M.fd" \
  > >(tee "$evidence_root/serial.log") 2>&1 &
qemu_pid=$!
print "qemu-pid: $qemu_pid" | tee -a "$evidence_root/transaction.txt"

elapsed=0
while (( elapsed < timeout_seconds )) && kill -0 "$qemu_pid" >/dev/null 2>&1; do
  sleep 1
  (( elapsed += 1 ))
done
if kill -0 "$qemu_pid" >/dev/null 2>&1; then
  print "windows-existing-server-qemu: timeout reached; stopping owned QEMU client"
  cleanup
else
  wait "$qemu_pid" || true
  qemu_pid=''
  print "windows-existing-server-qemu: QEMU exited before the four-hour bound"
fi

