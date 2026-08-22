#!/bin/zsh
set -euo pipefail

# Slice J operator launcher. This script exercises only the already-running
# PXEase data plane; it never enables a profile or creates qualification.
project_root="${0:A:h:h}"
evidence_base="${PXE_Q0_PRODUCT_EVIDENCE_BASE:-/Users/terry/Documents/PXE-Evidence}"
interface_name="${PXE_Q0_PRODUCT_INTERFACE:-en7}"
server_address="${PXE_Q0_PRODUCT_SERVER:-192.168.68.107}"
http_port="${PXE_Q0_PRODUCT_HTTP_PORT:-9090}"
client_mac="${PXE_Q0_PRODUCT_MAC:-52:54:00:12:34:60}"
firmware="seabios"
display_mode="none"
timeout_seconds="${PXE_Q0_PRODUCT_TIMEOUT:-45}"
guest_memory_mb="${PXE_Q0_PRODUCT_MEMORY:-1024}"
guest_smp_count="${PXE_Q0_PRODUCT_SMP:-2}"
guest_disk_mb="${PXE_Q0_PRODUCT_DISK:-0}"
guest_disk_file="${PXE_Q0_PRODUCT_DISK_FILE:-}"
boot_transient="${PXE_Q0_PRODUCT_BOOT_TRANSIENT:-0}"
capture_image_id="${PXE_Q0_PRODUCT_CAPTURE_IMAGE:-}"
capture_duration_seconds="${PXE_Q0_PRODUCT_CAPTURE_DURATION:-120}"
capture_app="${PXE_Q0_PRODUCT_CAPTURE_APP:-/Applications/PXE Studio.app}"
evidence_root=""
qemu_bin="${PXE_Q0_PRODUCT_QEMU:-qemu-system-x86_64}"
nic_rom_override="${PXE_Q0_PRODUCT_NIC_ROM:-}"
ovmf_code="${PXE_Q0_PRODUCT_OVMF_CODE:-/opt/homebrew/share/qemu/edk2-x86_64-code.fd}"
# Homebrew QEMU 11.0.3's x86_64 firmware manifest intentionally maps the
# x86_64 code image to the i386-named NVRAM template. Keep this default aligned
# with the installed manifest; callers can still override it explicitly.
ovmf_vars="${PXE_Q0_PRODUCT_OVMF_VARS:-/opt/homebrew/share/qemu/edk2-i386-vars.fd}"

usage() {
  cat <<'EOF'
Usage:
  run-q0-product-transaction.sh [options]

Options:
  --interface <name>       Bridged interface (default: en7)
  --server <ipv4>          PXEase server address (default: 192.168.68.107)
  --http-port <port>       PXEase HTTP port (default: 9091)
  --mac <mac>              Unique QEMU client MAC address
  --firmware <seabios|uefi> Firmware path to exercise (default: seabios)
  --display <none|cocoa>  Guest presentation (default: none; cocoa opens the
                          interactive QEMU window for attended installs)
  --timeout <seconds>      Bounded client runtime (default: 45)
  --memory <megabytes>     Guest RAM (512..16384 MB; default: 1024)
  --smp <count>            Guest virtual CPUs (1..8; default: 2)
  --disk <megabytes>       Virtual install disk (sparse raw, retained with the
                          evidence; 0 = diskless PXE client; default: 0)
  --disk-file <path>       Reuse an existing install disk instead of creating
                          one (resume an interrupted attended install)
  --capture-image <uuid>   Start an owner-authorized bounded capture in the paired PXEase app
  --capture-duration <s>   Capture lifetime (5..2700 seconds; default: 120)
  --capture-app <path>     Paired PXEase app to launch for capture mode
  --root <directory>       Explicit retained evidence root
  --qemu <path>             QEMU executable
  --nic-rom <path>          Explicit NIC option ROM (SeaBIOS PXE or UEFI NIC firmware)
  --ovmf-code <path>       UEFI code image
  --ovmf-vars <path>       UEFI vars template; copied before use
  --help                   Show this help

Without --capture-image, the launcher requires an already-running PXEase server.
With --capture-image, it launches the paired PXEase app in an explicit,
owner-authorized bounded capture mode. It records the live menu, exact QEMU
command, serial output, process identity, and cleanup result. It does not
accept qualification records or enable durable media publication.
Run it from an attended Terminal when vmnet authorization is required.
EOF
}

fail() { print -u2 -- "q0-product-transaction: $*"; exit 64; }

validate_token() {
  local value="$1"
  local label="$2"
  [[ "$value" =~ '^[A-Za-z0-9._:-]+$' ]] || fail "$label contains unsafe characters"
}

validate_ipv4() {
  local value="$1"
  [[ "$value" =~ '^[0-9]+(\.[0-9]+){3}$' ]] || fail "invalid IPv4 address: $value"
}

validate_port() {
  local value="$1"
  [[ "$value" =~ '^[0-9]+$' ]] || fail "invalid port: $value"
  (( value >= 1 && value <= 65535 )) || fail "port outside range: $value"
}

validate_mac() {
  [[ "$1" =~ '^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}$' ]] || fail "invalid client MAC: $1"
}

while (($#)); do
  case "$1" in
    --interface) interface_name="${2:?missing interface}"; shift 2 ;;
    --server) server_address="${2:?missing server}"; shift 2 ;;
    --http-port) http_port="${2:?missing port}"; shift 2 ;;
    --mac) client_mac="${2:?missing MAC}"; shift 2 ;;
    --firmware) firmware="${2:?missing firmware}"; shift 2 ;;
    --display) display_mode="${2:?missing display mode}"; shift 2 ;;
    --timeout) timeout_seconds="${2:?missing timeout}"; shift 2 ;;
    --memory) guest_memory_mb="${2:?missing guest memory}"; shift 2 ;;
    --smp) guest_smp_count="${2:?missing guest smp count}"; shift 2 ;;
    --disk) guest_disk_mb="${2:?missing guest disk size}"; shift 2 ;;
    --disk-file) guest_disk_file="${2:?missing guest disk file}"; shift 2 ;;
    --boot-transient|--transient-boot) boot_transient=1; shift ;;
    --capture-image) capture_image_id="${2:?missing capture image UUID}"; shift 2 ;;
    --capture-duration) capture_duration_seconds="${2:?missing capture duration}"; shift 2 ;;
    --capture-app) capture_app="${2:?missing capture app path}"; shift 2 ;;
    --root) evidence_root="${2:?missing evidence root}"; shift 2 ;;
    --qemu) qemu_bin="${2:?missing QEMU path}"; shift 2 ;;
    --nic-rom) nic_rom_override="${2:?missing NIC option ROM path}"; shift 2 ;;
    --ovmf-code) ovmf_code="${2:?missing OVMF code path}"; shift 2 ;;
    --ovmf-vars) ovmf_vars="${2:?missing OVMF vars path}"; shift 2 ;;
    --help|-h) usage; exit 0 ;;
    *) usage; fail "unknown option: $1" ;;
  esac
done

validate_token "$interface_name" interface
validate_ipv4 "$server_address"
validate_port "$http_port"
validate_mac "$client_mac"
[[ "$firmware" == seabios || "$firmware" == uefi ]] || fail "firmware must be seabios or uefi"
[[ "$display_mode" == none || "$display_mode" == cocoa ]] || fail "display must be none or cocoa"
[[ "$timeout_seconds" =~ '^[0-9]+$' ]] && (( timeout_seconds >= 5 && timeout_seconds <= 7200 )) || fail "timeout must be 5..7200 seconds"
[[ "$guest_memory_mb" =~ '^[0-9]+$' ]] && (( guest_memory_mb >= 512 && guest_memory_mb <= 16384 )) || fail "memory must be 512..16384 MB"
[[ "$guest_smp_count" =~ '^[0-9]+$' ]] && (( guest_smp_count >= 1 && guest_smp_count <= 8 )) || fail "smp must be 1..8"
[[ "$guest_disk_mb" =~ '^[0-9]+$' ]] && (( guest_disk_mb >= 0 && guest_disk_mb <= 262144 )) || fail "disk must be 0..262144 MB"
if [[ -n "$capture_image_id" ]]; then
  [[ "$capture_image_id" =~ '^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$' ]] || fail "capture image must be a UUID"
  [[ "$capture_duration_seconds" =~ '^[0-9]+$' ]] && (( capture_duration_seconds >= 5 && capture_duration_seconds <= 7200 )) || fail "capture duration must be 5..7200 seconds"
  [[ -d "$capture_app" ]] || fail "capture app not found: $capture_app"
fi
command -v curl >/dev/null || fail "curl is required"
command -v shasum >/dev/null || fail "shasum is required"
command -v awk >/dev/null || fail "awk is required"
command -v "$qemu_bin" >/dev/null 2>&1 || fail "QEMU executable not found: $qemu_bin"
if (( EUID != 0 )); then
  fail "vmnet-bridged requires an attended root-authorized Terminal; rerun this launcher with sudo"
fi
# Package installation is deliberately outside the Q0 transaction.
if [[ "$firmware" == uefi ]]; then
  [[ -f "$ovmf_code" ]] || fail "UEFI code image not found: $ovmf_code"
  [[ -f "$ovmf_vars" ]] || fail "UEFI vars template not found: $ovmf_vars"
fi

if [[ -z "$evidence_root" ]]; then
  evidence_root="$evidence_base/$(date -u +%Y-%m-%d)/q0-product-${firmware}-$(date -u +%Y%m%dT%H%M%SZ)"
fi
mkdir -p "$evidence_root"
evidence_root="${evidence_root:A}"
menu_file="$evidence_root/menu.ipxe"
health_file="$evidence_root/healthz.json"
serial_log="$evidence_root/serial.log"
manifest="$evidence_root/manifest.txt"
cleanup_log="$evidence_root/cleanup.txt"
topology_file="$evidence_root/data-plane-topology.txt"
vars_copy="$evidence_root/OVMF_VARS.fd"
capture_app_log="$evidence_root/capture-app.log"

qemu_pid=""
cleanup_done=0
capture_app_pid=""
capture_app_pids=""
capture_app_ruid=""
capture_app_euid=""
capture_app_uid=""
capture_app_user=""
capture_launcher_pid=""
capture_console_user=""
capture_console_uid=""
capture_started=0
capture_owned_pids=""
# The in-process lane spawns PXEHTTPServer as a child of the capture app; the
# launcher reaps any survivor of that executable as part of the owned set.
capture_http_child_executable="/Applications/PXE Studio.app/Contents/Library/LaunchServices/PXEHTTPServer"
phase0_preflight_root="$evidence_root/preflight"

menu_contains_boot_entry() {
  awk '$1 == "item" && $2 != "--gap" && $2 != "local" { found = 1; exit }
       $1 == "chain" && $2 ~ /^https?:/ && $2 ~ /\/boot\/(profile|image)\/[^[:space:]]+$/ { found = 1; exit }
       END { exit(found ? 0 : 1) }' "$menu_file"
}

capture_process_pids() {
  [[ -n "${capture_executable:-}" && -n "${capture_console_uid:-}" ]] || return 0
  "$project_root/Scripts/q0-capture-process-pids.sh" \
    "$capture_executable" "$capture_console_uid" "$capture_http_child_executable"
}

capture_pid_is_owned() {
  local pid="$1" executable="$2" uid="$3"
  [[ "$pid" =~ '^[0-9]+$' ]] || return 1
  "$project_root/Scripts/q0-capture-process-pids.sh" "$executable" "$uid" "$capture_http_child_executable" |
    /usr/bin/awk -v expected_pid="$pid" '$1 == expected_pid { found = 1 } END { exit(found ? 0 : 1) }'
}

terminate_owned_process_pid() {
  local pid="$1" executable="$2" uid="$3"
  [[ "$pid" =~ '^[0-9]+$' ]] || return 0
  if kill -0 "$pid" >/dev/null 2>&1; then
    capture_pid_is_owned "$pid" "$executable" "$uid" || return 0
    kill -TERM "$pid" >/dev/null 2>&1 || true
    sleep 2
    if kill -0 "$pid" >/dev/null 2>&1; then
      capture_pid_is_owned "$pid" "$executable" "$uid" || return 0
      kill -KILL "$pid" >/dev/null 2>&1 || true
    fi
  fi
}

cleanup() {
  (( cleanup_done )) && return
  cleanup_done=1
  local cleanup_state="not-running"
  if [[ -n "$qemu_pid" ]] && kill -0 "$qemu_pid" >/dev/null 2>&1; then
    kill -INT "$qemu_pid" >/dev/null 2>&1 || true
    sleep 2
    if kill -0 "$qemu_pid" >/dev/null 2>&1; then
      kill -TERM "$qemu_pid" >/dev/null 2>&1 || true
      sleep 1
    fi
    if kill -0 "$qemu_pid" >/dev/null 2>&1; then
      kill -KILL "$qemu_pid" >/dev/null 2>&1 || true
      cleanup_state="forced"
    else
      cleanup_state="interrupted"
    fi
  else
    cleanup_state="already-exited"
  fi
  if [[ "$capture_started" == 1 ]]; then
    # PXEHTTPServer is spawned by the capture app after the initial identity
    # snapshot. Refresh the exact owned set at teardown so a late child is
    # terminated and retained cleanup evidence cannot report a survivor that
    # the launcher never attempted to stop.
    capture_owned_pids="$(capture_process_pids || true)"
    for capture_pid in ${(f)capture_owned_pids}; do
      [[ -n "$capture_pid" ]] || continue
      terminate_owned_process_pid "$capture_pid" "$capture_executable" "$capture_console_uid"
    done
    if [[ -n "$capture_launcher_pid" && "$capture_launcher_pid" != "$capture_app_pid" ]]; then
      terminate_owned_process_pid "$capture_launcher_pid" "/bin/launchctl" "0"
    fi
  fi
  {
    print "ended-utc: $(date -u)"
    print "qemu-pid: ${qemu_pid:-none}"
    print "cleanup-status: $cleanup_state"
    print "owned-mac: $client_mac"
    print "remaining-owned-processes: $(pgrep -af "qemu-system-x86_64.*$client_mac" || true)"
    print "capture-app-pid: ${capture_app_pid:-none}"
    print "capture-app-ruid: ${capture_app_ruid:-none}"
    print "capture-app-euid: ${capture_app_euid:-none}"
    print "capture-app-uid: ${capture_app_uid:-none}"
    print "capture-app-user: ${capture_app_user:-none}"
    print "capture-launcher-pid: ${capture_launcher_pid:-none}"
    print "capture-console-user: ${capture_console_user:-none}"
    print "capture-console-uid: ${capture_console_uid:-none}"
    if [[ "$firmware" == uefi ]]; then
      print "ovmf-vars-runtime-sha256-after: $(shasum -a 256 "$vars_copy" 2>/dev/null | awk '{print $1}')"
    fi
    print "remaining-capture-app-processes: $(if [[ "$capture_started" == 1 ]]; then capture_process_pids || true; else print none; fi)"
  } > "$cleanup_log"
  # Service-side request evidence for the firmware acquisition leg. The daemon
  # log is root-only; the launcher is already root here.
  if [[ -r "/Library/Application Support/PXE Studio/Logs/dnsmasq.log" ]]; then
    tail -n 400 "/Library/Application Support/PXE Studio/Logs/dnsmasq.log" \
      > "$evidence_root/dnsmasq.log.tail" 2>/dev/null || true
  fi
  # Daemon service-event ledger: authoritative state transitions for the
  # transaction window (root-only SQLite; bounded read-only tail).
  local events_db="/Library/Application Support/PXE Studio/State/service-events.sqlite3"
  if [[ -r "$events_db" ]] && command -v sqlite3 >/dev/null 2>&1; then
    sqlite3 -readonly "$events_db" ".tables" > "$evidence_root/service-events.tables" 2>/dev/null || true
    for table_name in $(sqlite3 -readonly "$events_db" ".tables" 2>/dev/null); do
      sqlite3 -readonly "$events_db" \
        "SELECT * FROM \"$table_name\" ORDER BY rowid DESC LIMIT 60;" \
        > "$evidence_root/service-events-${table_name}.tail" 2>/dev/null || true
    done
  fi
}
trap cleanup EXIT INT TERM HUP

if [[ -n "$capture_image_id" ]]; then
  capture_firmware="bios"
  [[ "$firmware" == uefi ]] && capture_firmware="uefi"
  capture_executable="$capture_app/Contents/MacOS/PXE Studio"
  [[ -x "$capture_executable" ]] || fail "capture app executable not found: $capture_executable"

  capture_console_user="$(stat -f '%Su' /dev/console)"
  [[ -n "$capture_console_user" && "$capture_console_user" != root && "$capture_console_user" != loginwindow ]] || \
    fail "capture requires an active non-root console user"
  capture_console_uid="$(id -u "$capture_console_user" 2>/dev/null)" || \
    fail "could not resolve console user UID: $capture_console_user"
  capture_home="$(dscl . -read "/Users/$capture_console_user" NFSHomeDirectory 2>/dev/null | awk '{print $2}')"
  [[ -n "$capture_home" && -d "$capture_home" ]] || fail "could not resolve console user home: $capture_console_user"
  [[ -x "$project_root/Scripts/q0-capture-process-pids.sh" ]] || fail "capture process matcher is unavailable"

  # Close any prior user-facing app instance; the launchd-managed root helper
  # is never killed here (PASS 10 discipline). The capture app stops any
  # leftover service through its authenticated XPC path, and the daemon takes
  # over a dead-owner service for the new capture.
  /usr/bin/pkill -TERM -f "Contents/MacOS/PXE Studio" 2>/dev/null || true
  /usr/bin/pkill -TERM -f "Contents/Library/LaunchServices/PXEHTTPServer" 2>/dev/null || true
  for _ in {1..10}; do
    if ! /usr/bin/pgrep -f "Contents/MacOS/PXE Studio" >/dev/null 2>&1; then
      break
    fi
    sleep 0.5
  done
  /usr/bin/pkill -KILL -f "Contents/MacOS/PXE Studio" 2>/dev/null || true
  /usr/bin/pkill -KILL -f "Contents/Library/LaunchServices/PXEHTTPServer" 2>/dev/null || true
  sleep 1

  # Establish the same-transaction baseline only after prior user-facing
  # capture processes are gone. The launchd-managed root helper is never
  # killed here; its ownership is retained by phase-0 and the app's
  # authenticated qualification path. The app performs its own read-only
  # Diagnostics pass immediately before requesting server start.
  print "qualification-capture: phase0-preflight-begin"
  "$project_root/Scripts/run-phase0-evidence.sh" \
    --interface "$interface_name" \
    --root "$phase0_preflight_root" \
    preflight
  print "qualification-capture: phase0-preflight-complete"

  launchctl asuser "$capture_console_uid" /usr/bin/sudo -n -u "$capture_console_user" -H -- \
    "$capture_executable" \
    -PXEaseQualificationCapture "$capture_image_id" "$capture_firmware" \
    "$interface_name" "$server_address" "$http_port" "$capture_duration_seconds" \
    > >(tee "$capture_app_log") 2>&1 &
  capture_launcher_pid=$!
  capture_started=1
  sleep 2
  capture_app_pids="$(capture_process_pids)" || \
    fail "could not inspect capture process identity after launch"
  capture_owned_pids="$capture_app_pids"
  capture_app_pid_count="$(print -r -- "$capture_app_pids" | /usr/bin/awk 'NF { count++ } END { print count + 0 }')"
  (( capture_app_pid_count == 1 )) || \
    fail "capture app identity count was $capture_app_pid_count; expected exactly one console-user process"
  capture_app_pid="$capture_app_pids"
  capture_identity="$(/bin/ps -p "$capture_app_pid" -o ruid=,uid=,user= | /usr/bin/awk 'NF { print $1, $2, $3; exit }')"
  capture_identity_field_count="$(print -r -- "$capture_identity" | /usr/bin/awk 'NF { count += NF } END { print count + 0 }')"
  (( capture_identity_field_count == 3 )) || fail "capture app identity was not exactly ruid, euid, user"
  capture_app_ruid="${capture_identity%% *}"
  capture_identity="${capture_identity#* }"
  capture_app_euid="${capture_identity%% *}"
  capture_app_user="${capture_identity#* }"
  [[ "$capture_app_ruid" == "$capture_console_uid" && "$capture_app_euid" == "$capture_console_uid" ]] || \
    fail "capture app credentials were ruid=$capture_app_ruid euid=$capture_app_euid; expected console uid $capture_console_uid"
  capture_app_uid="$capture_app_euid"
else
  # Non-capture invocations retain a read-only baseline snapshot of the
  # already-running service.
  "$project_root/Scripts/run-phase0-evidence.sh" \
    --interface "$interface_name" \
    --root "$phase0_preflight_root" \
    preflight
fi

if [[ "$firmware" == uefi ]]; then
  cp -p "$ovmf_vars" "$vars_copy"
fi

menu_url="http://${server_address}:${http_port}/boot/menu.ipxe"
health_url="http://${server_address}:${http_port}/healthz"
ready=0
# The guest's iPXE performs its ProxyDHCP exchange immediately after the
# address DHCP, so the launcher must not start QEMU until the PXEase
# ProxyDHCP listener (UDP 4011) and TFTP listener (UDP 69) are bound AND
# the app has fully completed qualification setup (service-started).
for attempt in {1..90}; do
  if [[ -z "$capture_image_id" || -f "$capture_app_log" ]] \
    && grep -q "qualification-capture: service-started" "$capture_app_log" 2>/dev/null \
    && curl --fail --silent --show-error --max-time 8 "$health_url" > "$health_file" \
    && curl --fail --silent --show-error --max-time 8 "$menu_url" > "$menu_file" \
    && menu_contains_boot_entry \
    && /usr/sbin/lsof -nP -iUDP:4011 >/dev/null 2>&1 \
    && /usr/sbin/lsof -nP -iUDP:69 >/dev/null 2>&1; then
    ready=1
    break
  fi
  sleep 1
done
(( ready )) || fail "PXEase did not expose a bootable menu, ProxyDHCP (UDP 4011), and TFTP (UDP 69) listeners within the bounded startup window"

# Retain the live current-tip service ownership immediately before QEMU starts.
# This is intentionally raw host evidence; the manifest maps the observed rows
# to HTTP, ProxyDHCP and TFTP roles without substituting historical topology.
{
  print "captured-utc: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  print "listeners:"
  /usr/sbin/lsof -nP -iTCP:"$http_port" -iUDP:4011 -iUDP:69 2>&1 || true
  print "processes:"
  /bin/ps -axo pid,ppid,ruid,euid,user,command 2>&1 | \
    /usr/bin/grep -E 'PXEHTTPServer|PXEStudioDaemon|dnsmasq' | \
    /usr/bin/grep -v grep || true
} > "$topology_file"

# Clean up any lingering QEMU process on this MAC from a previous aborted run.
if /usr/bin/pgrep -f "qemu-system-x86_64.*mac=$client_mac([, ]|$)" >/dev/null 2>&1; then
  /usr/bin/pkill -TERM -f "qemu-system-x86_64.*mac=$client_mac([, ]|$)" 2>/dev/null || true
  sleep 1
  /usr/bin/pkill -KILL -f "qemu-system-x86_64.*mac=$client_mac([, ]|$)" 2>/dev/null || true
  sleep 1
fi
if /usr/bin/pgrep -f "qemu-system-x86_64.*mac=$client_mac([, ]|$)" >/dev/null 2>&1; then
  fail "could not terminate prior qemu-system-x86_64 process owning client MAC $client_mac"
fi

nic_rom_path="$nic_rom_override"
nic_rom_sha256=""
if [[ "$firmware" == seabios ]]; then
  # SeaBIOS has no built-in NIC PXE implementation in this fixture. Bind the
  # exact legacy iPXE NIC ROM at the QEMU device boundary so its origin is
  # retained and independently hashable in the canonical manifest.
  [[ -n "$nic_rom_path" ]] || nic_rom_path="/opt/homebrew/share/qemu/pxe-e1000.rom"
  [[ -f "$nic_rom_path" ]] || fail "SeaBIOS NIC option ROM not found: $nic_rom_path"
  nic_rom_sha256="$(shasum -a 256 "$nic_rom_path" | awk '{print $1}')"
fi
if (( boot_transient )); then
  nic_device_arg="e1000,netdev=net0,mac=$client_mac"
  if [[ -n "$nic_rom_path" ]]; then
    nic_device_arg+=",romfile=$nic_rom_path"
  fi
  if [[ "$firmware" == uefi ]]; then
    if [[ -f /opt/homebrew/share/qemu/efi-virtio.rom ]]; then
      nic_rom_path="/opt/homebrew/share/qemu/efi-virtio.rom"
      nic_device_arg="virtio-net-pci,netdev=net0,mac=$client_mac,romfile=$nic_rom_path"
    elif [[ -f /opt/homebrew/share/qemu/efi-e1000.rom ]]; then
      nic_rom_path="/opt/homebrew/share/qemu/efi-e1000.rom"
      nic_device_arg="e1000,netdev=net0,mac=$client_mac,romfile=$nic_rom_path"
    fi
    [[ -n "$nic_rom_path" ]] && nic_rom_sha256="$(shasum -a 256 "$nic_rom_path" | awk '{print $1}')"
  fi
else
  nic_device_arg="e1000,netdev=net0,mac=$client_mac,bootindex=1"
  if [[ -n "$nic_rom_path" ]]; then
    nic_device_arg="e1000,netdev=net0,mac=$client_mac,romfile=$nic_rom_path,bootindex=1"
  fi
  if [[ "$firmware" == uefi ]]; then
    if [[ -f /opt/homebrew/share/qemu/efi-virtio.rom ]]; then
      nic_rom_path="/opt/homebrew/share/qemu/efi-virtio.rom"
      nic_device_arg="virtio-net-pci,netdev=net0,mac=$client_mac,romfile=$nic_rom_path,bootindex=1"
    elif [[ -f /opt/homebrew/share/qemu/efi-e1000.rom ]]; then
      nic_rom_path="/opt/homebrew/share/qemu/efi-e1000.rom"
      nic_device_arg="e1000,netdev=net0,mac=$client_mac,romfile=$nic_rom_path,bootindex=1"
    fi
    [[ -n "$nic_rom_path" ]] && nic_rom_sha256="$(shasum -a 256 "$nic_rom_path" | awk '{print $1}')"
  fi
fi

qemu_args=(
  "$qemu_bin" -machine q35,accel=tcg -m "$guest_memory_mb" -smp "$guest_smp_count"
  -netdev "vmnet-bridged,id=net0,ifname=$interface_name"
  -device "$nic_device_arg"
  -qmp "unix:$evidence_root/qmp.sock,server=on,wait=off"
)
if (( boot_transient )); then
  qemu_args+=(-boot once=n)
fi
if [[ "$display_mode" == cocoa ]]; then
  # Attended lane: the guest's VGA opens in an interactive QEMU window.
  qemu_args+=(-display cocoa -serial mon:stdio -monitor none)
else
  qemu_args+=(-display none -nographic -serial mon:stdio -monitor none)
fi
if (( guest_disk_mb > 0 )) || [[ -n "$guest_disk_file" ]]; then
  # Attended installs need a target disk: a sparse raw image retained with
  # the evidence. The guest sees it as a plain virtio disk. --disk-file
  # reuses an existing image so an interrupted install can be resumed.
  if [[ -n "$guest_disk_file" ]]; then
    install_disk="$guest_disk_file"
    [[ -r "$install_disk" ]] || fail "reused install disk not readable: $install_disk"
  else
    install_disk="$evidence_root/install-disk.img"
    /usr/bin/mkfile -n "${guest_disk_mb}m" "$install_disk" 2>/dev/null \
      || /usr/bin/truncate -s "${guest_disk_mb}m" "$install_disk"
  fi
  qemu_args+=(
    -drive "if=none,id=install,format=raw,file=$install_disk,cache=unsafe"
    -device "virtio-blk-pci,drive=install"
  )
fi
# Canonical S21: OVMF must acquire the first-stage NBP over the network.
# No -kernel/-cdrom/loader shortcut is allowed here; the only firmware inputs
# are the OVMF pflash CODE image and a writable per-run VARS copy.
if [[ "$firmware" == uefi ]]; then
  qemu_args+=(
    -drive "if=pflash,format=raw,file=$ovmf_code,readonly=on"
    -drive "if=pflash,format=raw,file=$vars_copy"
  )
fi

{
  print "PXEase Slice J product transaction"
  print "started-utc: $(date -u)"
  print "project-root: $project_root"
  print "git-head: $(git -C "$project_root" rev-parse HEAD)"
  print "interface: $interface_name"
  print "server: $server_address"
  print "http-port: $http_port"
  print "firmware: $firmware"
  print "client-mac: $client_mac"
  print "timeout-seconds: $timeout_seconds"
  print "helper-state: external PXEase server reported healthy via $health_url"
  print "healthz-sha256: $(shasum -a 256 "$health_file" | awk '{print $1}')"
  print "menu-url: $menu_url"
  print "menu-sha256: $(shasum -a 256 "$menu_file" | awk '{print $1}')"
  print "publication-generation: not exposed by the HTTP health/menu contract"
  if menu_contains_boot_entry; then
    print "menu-eligibility: at least one boot entry present"
  else
    print "menu-eligibility: no boot entry present"
  fi
  print "qemu-version: $("$qemu_bin" --version | head -n 1)"
  print "qemu-path: $(command -v "$qemu_bin")"
  print "qemu-sha256: $(shasum -a 256 "$(command -v "$qemu_bin")" | awk '{print $1}')"
  if [[ "$firmware" == uefi ]]; then
    print "ovmf-code-path: $ovmf_code"
    print "ovmf-code-sha256: $(shasum -a 256 "$ovmf_code" | awk '{print $1}')"
    print "ovmf-vars-template-path: $ovmf_vars"
    print "ovmf-vars-template-sha256: $(shasum -a 256 "$ovmf_vars" | awk '{print $1}')"
    print "ovmf-vars-runtime-path: $vars_copy"
    print "ovmf-vars-runtime-sha256-before: $(shasum -a 256 "$vars_copy" | awk '{print $1}')"
  fi
  print "nic-rom-path: ${nic_rom_path:-none}"
  print "nic-rom-sha256: ${nic_rom_sha256:-none}"
  print "nic-rom-role: ${nic_rom_path:+NIC_BOOT_FIRMWARE}"
  print -n "command:"
  printf ' %q' "${qemu_args[@]}"
  print
  print "qualification-authority: PASS_03_Q0_SEABIOS_PRODUCT_TRANSACTION.md:45-51; S20 NIC_OPTION_ROM_PERMITTED branch selected for this acquisition-only SeaBIOS fixture"
  print "capture-mode: $([[ -n "$capture_image_id" ]] && print owner-authorized-bounded || print none)"
  print "capture-image-id: ${capture_image_id:-none}"
  print "capture-duration-seconds: ${capture_duration_seconds:-none}"
  print "capture-app-pid: ${capture_app_pid:-none}"
  print "capture-app-ruid: ${capture_app_ruid:-none}"
  print "capture-app-euid: ${capture_app_euid:-none}"
  print "capture-app-uid: ${capture_app_uid:-none}"
  print "capture-app-user: ${capture_app_user:-none}"
  print "capture-launcher-pid: ${capture_launcher_pid:-none}"
  print "capture-console-user: ${capture_console_user:-none}"
  print "capture-console-uid: ${capture_console_uid:-none}"
  print "capture-app-log: ${capture_app_log:-none}"
} > "$manifest"

print "PXEase Slice J transaction: $firmware"
print "Live menu: $menu_url"
print "Evidence: $evidence_root"
print "Starting bounded QEMU client; serial output is retained in $serial_log"
"${qemu_args[@]}" > >(tee "$serial_log") 2>&1 &
qemu_pid=$!
print "qemu-pid: $qemu_pid"
transaction_id="q0-${firmware}-$(/bin/date -u +%Y%m%dT%H%M%SZ)-$$"

# Spawn-boundary effective argv record, bound to the spawned child PID.
/usr/bin/python3 - "$evidence_root/qemu-effective-argv.json" "$qemu_pid" "$transaction_id" "${qemu_args[@]}" <<'PYEOF'
import json
import sys

path, pid, transaction_id = sys.argv[1], int(sys.argv[2]), sys.argv[3]
argv = sys.argv[4:]
with open(path, "w", encoding="utf-8") as handle:
    json.dump(
        {
            "schema_version": "1.0",
            "capture_point": "QEMU_SPAWN_BOUNDARY",
            "transaction_id": transaction_id,
            "pid": pid,
            "executable": argv[0],
            "argv": argv,
        },
        handle,
        indent=2,
    )
PYEOF

# Live QMP runtime-state capture from the same transaction ID/PID while the
# client runs. The query-option-roms list is populated by the firmware, so it
# is retried briefly instead of racing the guest's option-ROM scan.
(
  /usr/bin/python3 - "$evidence_root/qmp.sock" "$evidence_root/qemu-runtime-qmp.json" "$qemu_pid" "$transaction_id" <<'PYEOF'
import json
import socket
import sys
import time

sock_path, out_path, pid, transaction_id = (
    sys.argv[1],
    sys.argv[2],
    int(sys.argv[3]),
    sys.argv[4],
)


def read_response(stream):
    while True:
        line = stream.readline()
        if not line:
            raise RuntimeError("QMP stream closed before a response arrived")
        payload = json.loads(line)
        if "return" in payload or "error" in payload:
            return payload


sock = None
for _ in range(200):
    try:
        candidate = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        candidate.settimeout(3.0)
        candidate.connect(sock_path)
        sock = candidate
        break
    except OSError:
        if candidate is not None:
            candidate.close()
        time.sleep(0.1)
if sock is None:
    raise SystemExit("QMP socket never appeared")

stream = sock.makefile("rwb")
stream.readline()  # QMP greeting
stream.write(b'{"execute":"qmp_capabilities"}\n')
stream.flush()
read_response(stream)

queries = {}
for command in ("query-version", "query-block", "query-pci"):
    stream.write(json.dumps({"execute": command}).encode("utf-8") + b"\n")
    stream.flush()
    queries[command] = read_response(stream)

rom_command = "query-option-roms"
rom_response = None
for attempt in range(8):
    stream.write(json.dumps({"execute": rom_command}).encode("utf-8") + b"\n")
    stream.flush()
    candidate = read_response(stream)
    returned = candidate.get("return")
    if isinstance(returned, list) and returned:
        rom_response = candidate
        break
    if "error" in candidate:
        rom_command = "x-query-roms"
    time.sleep(2.0)
queries[rom_command] = rom_response if rom_response is not None else candidate

with open(out_path, "w", encoding="utf-8") as handle:
    json.dump(
        {
            "schema_version": "1.0",
            "capture_point": "QEMU_RUNNING_QMP",
            "transaction_id": transaction_id,
            "pid": pid,
            "queries": queries,
        },
        handle,
        indent=2,
    )

# Bounded periodic screendumps for terminal-outcome evidence while the guest
# runs. The VGA console is present even with -display none. The loop ends when
# the socket closes (QEMU exited) or after 60 captures (15s x 15min bound).
# A slow QMP response under TCG load skips that interval instead of ending the
# whole capture loop.
import os
screenshot_dir = os.path.join(os.path.dirname(out_path), "screenshots")
os.makedirs(screenshot_dir, exist_ok=True)
sock.settimeout(10.0)
for _ in range(60):
    # End the capture promptly once the QEMU client exits; otherwise a
    # vanished peer would keep this loop sleeping for the full 15-minute
    # bound and stall the launcher's cleanup.
    try:
        os.kill(pid, 0)
    except OSError:
        break
    time.sleep(15.0)
    stamp = time.strftime("%Y%m%dT%H%M%SZ", time.gmtime())
    shot_path = os.path.join(screenshot_dir, "qemu-" + stamp + ".png")
    stream.write(
        json.dumps(
            {
                "execute": "screendump",
                "arguments": {"filename": shot_path, "format": "png"},
            }
        ).encode("utf-8")
        + b"\n"
    )
    try:
        stream.flush()
        read_response(stream)
    except (BrokenPipeError, ConnectionResetError):
        break
    except OSError:
        continue
    except RuntimeError:
        break
PYEOF
) &
qmp_pid=$!

sleep "$timeout_seconds"
if kill -0 "$qemu_pid" >/dev/null 2>&1; then
  print "timeout-reached: stopping owned QEMU client"
  cleanup
else
  print "qemu-exited-before-timeout"
fi

qemu_status=0
wait "$qemu_pid" || qemu_status=$?
wait "$qmp_pid" 2>/dev/null || true
print "qemu-exit-status: $qemu_status"
if [[ ! -s "$serial_log" ]]; then
  print -u2 -- "q0-product-transaction: serial log was not retained"
  exit 65
fi
if [[ ! -s "$evidence_root/qemu-runtime-qmp.json" ]]; then
  print -u2 -- "q0-product-transaction: QMP runtime-state capture was not retained"
  exit 65
fi
print "qemu-exit-status: $qemu_status" >> "$manifest"
print "transaction-finished: $(date -u)"
