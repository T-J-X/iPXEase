#!/bin/zsh
set -euo pipefail

# Launch one Windows PXE client against an already-running PXEase server.
# This script never opens, quits, starts, or stops PXEase. It fails closed
# unless the exact profile is present in the live menu and SMB is listening.

server_address="${PXE_EXISTING_SERVER_ADDRESS:-192.168.68.107}"
http_port="${PXE_EXISTING_SERVER_HTTP_PORT:-9090}"
broker_port="${PXE_EXISTING_SERVER_BROKER_PORT:-9091}"
interface_name="${PXE_EXISTING_SERVER_INTERFACE:-en7}"
profile_id="${PXE_EXISTING_SERVER_PROFILE:-C0B6B013-1CB5-4B3F-805D-65DBEB2FB65C}"
client_mac="${PXE_EXISTING_SERVER_MAC:-52:54:00:60:07:41}"
memory_mb="${PXE_EXISTING_SERVER_MEMORY:-20480}"
smp_count="${PXE_EXISTING_SERVER_SMP:-4}"
disk_mb="${PXE_EXISTING_SERVER_DISK:-61440}"
timeout_seconds="${PXE_EXISTING_SERVER_TIMEOUT:-14400}"
stabilization_seconds="${PXE_EXISTING_SERVER_STABILIZATION:-90}"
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
  print '  --stabilization <s>    Continuously healthy Online time before QEMU (default: 90)'
  print '  --help                 Show this help'
}

fail() {
  print -u2 -- "windows-existing-server-qemu: $*"
  exit 64
}

# lsof can momentarily miss a live UDP socket during a macOS interface or
# socket-table transition. Use netstat as an independent kernel-table
# observation, then confirm absence for a bounded three-second window; a
# confirmed outage still fails closed before or during the owned QEMU run.
udp_listener_ready() {
  local port="$1"
  local attempt
  for (( attempt = 1; attempt <= 3; attempt++ )); do
    if /usr/sbin/lsof -nP -iUDP:"$port" >/dev/null 2>&1; then
      return 0
    fi
    if [[ -x /usr/sbin/netstat ]] && \
       /usr/sbin/netstat -anv -p udp 2>/dev/null | /usr/bin/awk \
         -v expected_port="$port" \
         '$1 ~ /^udp/ && $4 ~ ("\\." expected_port "$") { found = 1; exit }
          END { exit(found ? 0 : 1) }'; then
      return 0
    fi
    (( attempt < 3 )) && sleep 1
  done
  return 1
}

while (($#)); do
  case "$1" in
    --profile) profile_id="${2:?missing profile UUID}"; shift 2 ;;
    --mac) client_mac="${2:?missing MAC}"; shift 2 ;;
    --root) evidence_root="${2:?missing evidence root}"; shift 2 ;;
    --server) server_address="${2:?missing server address}"; shift 2 ;;
    --http-port) http_port="${2:?missing HTTP port}"; shift 2 ;;
    --interface) interface_name="${2:?missing interface}"; shift 2 ;;
    --stabilization) stabilization_seconds="${2:?missing stabilization seconds}"; shift 2 ;;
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
[[ "$broker_port" =~ '^[0-9]+$' ]] || fail 'credential broker port is invalid'
[[ "$interface_name" =~ '^[A-Za-z0-9._-]+$' ]] || fail 'interface contains unsafe characters'
[[ "$stabilization_seconds" =~ '^[0-9]+$' ]] && (( stabilization_seconds >= 10 && stabilization_seconds <= 300 )) || fail 'stabilization must be 10..300 seconds'
[[ -x "$qemu_bin" ]] || fail "QEMU not found: $qemu_bin"

ovmf_code="$ovmf_root/OVMF_CODE_4M.fd"
ovmf_vars_template="$ovmf_root/OVMF_VARS_4M.fd"
[[ -f "$ovmf_code" && -f "$ovmf_vars_template" ]] || fail 'accepted OVMF pair is missing'
[[ "$(shasum -a 256 "$ovmf_code" | awk '{print $1}')" == b44425a582c7ca4f92662942c63d4ed94cbb365d04f62b7428e048cc88cfc22d ]] || fail 'OVMF CODE hash mismatch'
[[ "$(shasum -a 256 "$ovmf_vars_template" | awk '{print $1}')" == 5d2ac383371b408398accee7ec27c8c09ea5b74a0de0ceea6513388b15be5d1e ]] || fail 'OVMF VARS hash mismatch'

health_url="http://${server_address}:${http_port}/healthz"
menu_url="http://${server_address}:${http_port}/boot/menu.ipxe"
profile_url="http://${server_address}:${http_port}/boot/profile/${profile_id}.ipxe"
nic_rom="/opt/homebrew/share/qemu/efi-e1000e.rom"
[[ -f "$nic_rom" ]] || fail "WinPE-compatible e1000e UEFI option ROM is missing: $nic_rom"

menu_body=""
live_boundary_ready() {
  curl --fail --silent --show-error --max-time 8 "$health_url" >/dev/null 2>&1 || return 1
  menu_body="$(curl --fail --silent --show-error --max-time 8 "$menu_url")" || return 1
  print -r -- "$menu_body" | grep -F "/boot/profile/${profile_id}.ipxe" >/dev/null || return 1
  curl --fail --silent --show-error --max-time 8 "$profile_url" >/dev/null 2>&1 || return 1
  udp_listener_ready 4011 || return 1
  udp_listener_ready 69 || return 1
  /usr/bin/nc -G 3 -z "$server_address" 445 >/dev/null 2>&1 || return 1
  /usr/bin/nc -G 3 -z "$server_address" "$broker_port" >/dev/null 2>&1 || return 1
}

live_boundary_ready || \
  fail 'PXEase is not fully Online with the exact profile, ProxyDHCP, TFTP, HTTP, authenticated SMB, and credential broker'

/usr/bin/install -d -m 0755 "$evidence_root"
[[ ! -e "$evidence_root/install-disk.img" ]] || fail 'evidence root is not fresh'
cp "$ovmf_vars_template" "$evidence_root/OVMF_VARS_4M.fd"
/usr/bin/mkfile -n "${disk_mb}m" "$evidence_root/install-disk.img"
print -r -- "$menu_body" > "$evidence_root/menu.ipxe"
curl --fail --silent --show-error --max-time 8 "$profile_url" > "$evidence_root/profile.ipxe"
shasum -a 256 "$ovmf_code" "$evidence_root/OVMF_VARS_4M.fd" "$qemu_bin" "$nic_rom" \
  > "$evidence_root/runtime-hashes.txt"

{
  print "started-utc: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  print "server: $server_address:$http_port"
  print "credential-broker: $server_address:$broker_port"
  print "interface: $interface_name"
  print "profile: $profile_id"
  print "client-mac: $client_mac"
  print "memory-mib: $memory_mb"
  print "smp: $smp_count"
  print "disk-mib: $disk_mb"
  print "timeout-seconds: $timeout_seconds"
  print "stabilization-seconds: $stabilization_seconds"
  print "app-lifecycle: untouched-existing-process"
  print "nic-model: e1000e"
  print "nic-rom: $nic_rom"
} > "$evidence_root/transaction.txt"

print "windows-existing-server-qemu: exact profile and listeners verified"
print "windows-existing-server-qemu: leaving the existing PXEase process untouched"
print "windows-existing-server-qemu: server-online stabilization wait=${stabilization_seconds}s"
for (( second = 1; second <= stabilization_seconds; second++ )); do
  live_boundary_ready || \
    fail "PXEase live boundary disappeared during stabilization at second $second"
  sleep 1
done
print "windows-existing-server-qemu: full live boundary remained ready for ${stabilization_seconds}s"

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
  -device "e1000e,netdev=net0,mac=$client_mac,romfile=$nic_rom" \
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
runtime_health_failed=0
: > "$evidence_root/runtime-health.log"
while (( elapsed < timeout_seconds )) && kill -0 "$qemu_pid" >/dev/null 2>&1; do
  sleep 1
  (( elapsed += 1 ))
  if (( elapsed % 10 == 0 )); then
    if live_boundary_ready; then
      print "$(date -u +%Y-%m-%dT%H:%M:%SZ) elapsed=$elapsed state=PASS reason=all-transaction-services-ready" \
        >> "$evidence_root/runtime-health.log"
    else
      print "$(date -u +%Y-%m-%dT%H:%M:%SZ) elapsed=$elapsed state=FAIL reason=live-boundary-unavailable" \
        >> "$evidence_root/runtime-health.log"
      runtime_health_failed=1
      break
    fi
  fi
done
if (( runtime_health_failed )); then
  print -u2 -- 'windows-existing-server-qemu: authenticated SMB transaction services became unavailable; stopping only the owned QEMU client'
  cleanup
  exit 65
fi
if kill -0 "$qemu_pid" >/dev/null 2>&1; then
  print "windows-existing-server-qemu: timeout reached; stopping owned QEMU client"
  cleanup
else
  wait "$qemu_pid" || true
  qemu_pid=''
  print "windows-existing-server-qemu: QEMU exited before the four-hour bound"
fi
