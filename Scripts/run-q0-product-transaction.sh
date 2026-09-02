#!/bin/zsh
set -euo pipefail

# Slice J operator launcher. In canonical capture mode this script runs the
# same-run preflight, asks the installed app for a bounded transient
# qualification publication, waits for the full data plane, and only then
# starts one firmware PXE client.
project_root="${0:A:h:h}"
source_identity_file="$project_root/SOURCE_IDENTITY"

resolved_source_head() {
  local observed
  if observed="$(/usr/bin/git -C "$project_root" rev-parse HEAD 2>/dev/null)" &&
     [[ "$observed" =~ '^[0-9a-f]{40}$' ]]; then
    print -r -- "$observed"
    return 0
  fi
  if [[ -f "$source_identity_file" && ! -L "$source_identity_file" ]]; then
    observed="$(/usr/bin/awk -F= '$1 == "commit" { print $2; exit }' "$source_identity_file")"
    if [[ "$observed" =~ '^[0-9a-f]{40}$' ]]; then
      print -r -- "$observed"
      return 0
    fi
  fi
  print -r -- 'unknown'
}
evidence_base="${PXE_Q0_PRODUCT_EVIDENCE_BASE:-/Users/terry/Documents/PXE-Evidence}"
interface_name="${PXE_Q0_PRODUCT_INTERFACE:-en7}"
server_address="${PXE_Q0_PRODUCT_SERVER:-192.168.68.107}"
http_port="${PXE_Q0_PRODUCT_HTTP_PORT:-9090}"
client_mac="${PXE_Q0_PRODUCT_MAC:-52:54:00:12:34:60}"
firmware="seabios"
capture_profile_id="${PXE_Q0_PRODUCT_PROFILE:-}"
display_mode="none"
timeout_seconds="${PXE_Q0_PRODUCT_TIMEOUT:-14400}"
guest_memory_mb="${PXE_Q0_PRODUCT_MEMORY:-20480}"
guest_smp_count="${PXE_Q0_PRODUCT_SMP:-2}"
guest_disk_mb="${PXE_Q0_PRODUCT_DISK:-0}"
guest_disk_file="${PXE_Q0_PRODUCT_DISK_FILE:-}"
guest_cpu_model="qemu64"
install_disk_controller="virtio"
windows_qemu_lane=0
boot_transient="${PXE_Q0_PRODUCT_BOOT_TRANSIENT:-0}"
require_guest_exit="${PXE_Q0_PRODUCT_REQUIRE_GUEST_EXIT:-0}"
capture_image_id="${PXE_Q0_PRODUCT_CAPTURE_IMAGE:-}"
capture_duration_seconds="${PXE_Q0_PRODUCT_CAPTURE_DURATION:-14400}"
capture_app="${PXE_Q0_PRODUCT_CAPTURE_APP:-/Applications/PXE Studio.app}"
capture_startup_stabilization_seconds="${PXE_Q0_PRODUCT_CAPTURE_STARTUP_STABILIZATION:-10}"
server_online_stabilization_seconds="${PXE_Q0_PRODUCT_SERVER_STABILIZATION:-90}"
restart_helper_before_launch="${PXE_Q0_PRODUCT_RESTART_HELPER_BEFORE_LAUNCH:-0}"
windows_source_mode="${PXE_Q0_PRODUCT_WINDOWS_SOURCE_MODE:-profile}"
windows_smb_broker_port="${PXE_Q0_PRODUCT_WINDOWS_SMB_BROKER_PORT:-9091}"
local_source_iso="${PXE_Q0_PRODUCT_LOCAL_SOURCE_ISO:-}"
local_source_iso_sha256="${PXE_Q0_PRODUCT_LOCAL_SOURCE_ISO_SHA256:-}"
evidence_root=""
qemu_bin="${PXE_Q0_PRODUCT_QEMU:-qemu-system-x86_64}"
swtpm_bin="${PXE_Q0_PRODUCT_SWTPM:-/opt/homebrew/bin/swtpm}"
expected_swtpm_sha256="${PXE_Q0_PRODUCT_SWTPM_SHA256:-538a2dbbadcf907fb3910aa69e11b7c80d333950731809ade67129eda80c9a7a}"
nic_rom_override="${PXE_Q0_PRODUCT_NIC_ROM:-}"
seabios_code="${PXE_Q0_PRODUCT_SEABIOS_CODE:-/opt/homebrew/share/qemu/bios-256k.bin}"
mini_tftp_root_override="${PXE_Q0_PRODUCT_MINI_TFTP_ROOT:-}"
dnsmasq_runner_root="/Library/Application Support/PXE Studio/Runner"
dnsmasq_config_live="${PXE_Q0_PRODUCT_DNSMASQ_CONFIG:-$dnsmasq_runner_root/dnsmasq.conf}"
dnsmasq_executable_installation_root="$dnsmasq_runner_root/Executables"
dnsmasq_process_ledger_live="$dnsmasq_runner_root/dnsmasq-process.json"
# The Homebrew OVMF pair on this host is firmware-path valid but has no UEFI
# network stack. The accepted Pass 04 Ubuntu Noble pair is the default for
# this PXE launcher; explicit --ovmf-code/--ovmf-vars overrides remain
# available for separately qualified lanes.
adopted_ovmf_code_sha256="b44425a582c7ca4f92662942c63d4ed94cbb365d04f62b7428e048cc88cfc22d"
adopted_ovmf_vars_sha256="5d2ac383371b408398accee7ec27c8c09ea5b74a0de0ceea6513388b15be5d1e"
adopted_ovmf_code_candidate=""
adopted_ovmf_vars_candidate=""
for adopted_ovmf_root in \
  "/Library/Application Support/PXE Studio/State/firmware" \
  "$evidence_base/2026-08-15/pass04-q0-uefi-q1-linux-manual-20260815T170430Z/firmware/qemu-v11.1.0-pc-bios/ubuntu-noble-ovmf/extract/data/usr/share/OVMF"; do
  if [[ -z "$adopted_ovmf_code_candidate" && -f "$adopted_ovmf_root/OVMF_CODE_4M.fd" &&
        -f "$adopted_ovmf_root/OVMF_VARS_4M.fd" ]]; then
    candidate_code_sha256="$(shasum -a 256 "$adopted_ovmf_root/OVMF_CODE_4M.fd" | awk '{print $1}')"
    candidate_vars_sha256="$(shasum -a 256 "$adopted_ovmf_root/OVMF_VARS_4M.fd" | awk '{print $1}')"
    if [[ "$candidate_code_sha256" == "$adopted_ovmf_code_sha256" &&
          "$candidate_vars_sha256" == "$adopted_ovmf_vars_sha256" ]]; then
      adopted_ovmf_code_candidate="$adopted_ovmf_root/OVMF_CODE_4M.fd"
      adopted_ovmf_vars_candidate="$adopted_ovmf_root/OVMF_VARS_4M.fd"
    fi
  fi
done
ovmf_code="${PXE_Q0_PRODUCT_OVMF_CODE:-${adopted_ovmf_code_candidate:-/opt/homebrew/share/qemu/edk2-x86_64-code.fd}}"
ovmf_vars="${PXE_Q0_PRODUCT_OVMF_VARS:-${adopted_ovmf_vars_candidate:-/opt/homebrew/share/qemu/edk2-i386-vars.fd}}"
ovmf_pair_explicit=0
[[ -n "${PXE_Q0_PRODUCT_OVMF_CODE:-}" || -n "${PXE_Q0_PRODUCT_OVMF_VARS:-}" ]] && ovmf_pair_explicit=1

usage() {
  cat <<'EOF'
Usage:
  run-q0-product-transaction.sh [options]

Options:
  --interface <name>       Bridged interface (default: en7)
  --server <ipv4>          PXEase server address (default: 192.168.68.107)
  --http-port <port>       PXEase HTTP port (default: 9090)
  --mac <mac>              Unique QEMU client MAC address
  --firmware <seabios|uefi> Firmware path to exercise (default: seabios)
  --profile <uuid>          Exact qualification profile UUID (required for UEFI capture)
  --display <none|cocoa>  Guest presentation (default: none; cocoa opens the
                          interactive QEMU window for attended installs)
  --timeout <seconds>      Bounded QEMU runtime (default: 14400; four hours)
  --memory <megabytes>     Guest RAM (512..20480 MB; default: 20480)
  --smp <count>            Guest virtual CPUs (1..8; default: 2)
  --disk <megabytes>       Virtual install disk (sparse raw, retained with the
                          evidence; 0 = diskless PXE client; default: 0)
  --disk-file <path>       Reuse an existing install disk instead of creating
                          one (resume an interrupted attended install)
  --boot-transient         Boot PXE once, then prefer the local install disk
  --require-guest-exit     Fail an install qualification after cleanup unless
                           QEMU exits before the declared runtime bound
  --capture-image <uuid>   Start an owner-authorized bounded capture in the paired PXEase app
  --capture-duration <s>   Capture lifetime (5..14400 seconds; default: 14400)
  --capture-app <path>     Paired PXEase app to launch for capture mode
  --capture-startup-stabilization <seconds>
                           App-open settle before preflight/server start (default: 10)
  --server-stabilization <seconds>
                           Continuously healthy Online time before QEMU (default: 90)
  --restart-helper-before-launch
                           Restart the privileged helper only after all launch
                           prerequisites are complete, immediately before app launch
  --source-mode <profile|local|authenticated-smb>
                           Windows source policy for this capture
  --local-source-iso <path> Exact local Windows ISO for local-source mode
  --local-source-sha256 <sha256> Expected digest for the local Windows ISO
  --root <directory>       Explicit retained evidence root
  --qemu <path>             QEMU executable
  --swtpm <path>            TPM 2.0 emulator for Windows QEMU lanes
  --nic-rom <path>          Explicit NIC option ROM (SeaBIOS PXE or UEFI NIC firmware)
  --seabios-code <path>     Explicit SeaBIOS firmware image
  --mini-tftp-root <path>   Exact staged root used by the privileged mini-TFTP lane
  --ovmf-code <path>       Explicit UEFI code image override
  --ovmf-vars <path>       Explicit UEFI vars template override; copied before use
  --help                   Show this help

The canonical Pass 03 lane requires --capture-image. It launches the paired
PXEase app in an explicit, owner-authorized bounded capture mode and records
the live menu, exact QEMU
command, serial output, process identity, and cleanup result. It does not
accept qualification records or enable durable media publication.
Run it from an attended Terminal when vmnet authorization is required.
EOF
}

fail() {
  transaction_failure_reason="$*"
  print -u2 -- "q0-product-transaction: $*"
  exit 64
}

# lsof and netstat are observations of the kernel socket table, not the
# service's lifecycle authority. On macOS lsof can briefly return no rows while
# a socket is being rebound or while the interface event queue settles. Use
# netstat as an independent kernel-table observation, and when this is a
# capture transaction bind the observation to the exact process that owns the
# listener. Confirm a missing listener with a short bounded retry before
# fail-closing QEMU. A real outage still fails within three seconds and remains
# visible in the retained runtime-health log.
udp_socket_visible() {
  local port="$1"
  local expected_pid="${2:-}"
  if [[ -n "$expected_pid" ]]; then
    [[ "$expected_pid" =~ '^[0-9]+$' ]] || return 1
    if kill -0 "$expected_pid" >/dev/null 2>&1 && \
       /usr/sbin/lsof -nP -a -p "$expected_pid" -iUDP:"$port" >/dev/null 2>&1; then
      return 0
    fi
    [[ -x /usr/sbin/netstat ]] || return 1
    /usr/sbin/netstat -anv -p udp 2>/dev/null | /usr/bin/awk \
      -v expected_port="$port" -v expected_pid="$expected_pid" '
      $1 ~ /^udp/ &&
      $4 ~ ("\\." expected_port "$") &&
      $0 ~ ("(^|[[:space:]])[^[:space:]]+:" expected_pid "([[:space:]]|$)") {
        found = 1
        exit
      }
      END { exit(found ? 0 : 1) }'
    return $?
  fi
  if /usr/sbin/lsof -nP -iUDP:"$port" >/dev/null 2>&1; then
    return 0
  fi
  [[ -x /usr/sbin/netstat ]] || return 1
  /usr/sbin/netstat -anv -p udp 2>/dev/null | /usr/bin/awk \
    -v expected_port="$port" '
    $1 ~ /^udp/ && $4 ~ ("\\." expected_port "$") {
      found = 1
      exit
    }
    END { exit(found ? 0 : 1) }'
}

udp_listener_ready() {
  local port="$1"
  local expected_pid="${2:-}"
  local attempt
  for (( attempt = 1; attempt <= 3; attempt++ )); do
    if udp_socket_visible "$port" "$expected_pid"; then
      return 0
    fi
    (( attempt < 3 )) && sleep 1
  done
  return 1
}

monotonic_now_ns() {
  # Xcode 27 beta's process-relative time.monotonic_ns() resets for each
  # /usr/bin/python3 invocation on macOS 27. CLOCK_UPTIME_RAW is Darwin's
  # process-independent monotonic uptime and matches DispatchTime in the app.
  /usr/bin/python3 -c \
    'import time; print(time.clock_gettime_ns(time.CLOCK_UPTIME_RAW))'
}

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
    --require-guest-exit) require_guest_exit=1; shift ;;
    --capture-image) capture_image_id="${2:?missing capture image UUID}"; shift 2 ;;
    --profile) capture_profile_id="${2:?missing profile UUID}"; shift 2 ;;
    --capture-duration) capture_duration_seconds="${2:?missing capture duration}"; shift 2 ;;
    --capture-app) capture_app="${2:?missing capture app path}"; shift 2 ;;
    --capture-startup-stabilization) capture_startup_stabilization_seconds="${2:?missing capture startup stabilization seconds}"; shift 2 ;;
    --server-stabilization) server_online_stabilization_seconds="${2:?missing stabilization seconds}"; shift 2 ;;
    --restart-helper-before-launch) restart_helper_before_launch=1; shift ;;
    --source-mode) windows_source_mode="${2:?missing source mode}"; shift 2 ;;
    --local-source-iso) local_source_iso="${2:?missing local source ISO}"; shift 2 ;;
    --local-source-sha256) local_source_iso_sha256="${2:?missing local source ISO SHA-256}"; shift 2 ;;
    --root) evidence_root="${2:?missing evidence root}"; shift 2 ;;
    --qemu) qemu_bin="${2:?missing QEMU path}"; shift 2 ;;
    --swtpm) swtpm_bin="${2:?missing swtpm path}"; shift 2 ;;
    --nic-rom) nic_rom_override="${2:?missing NIC option ROM path}"; shift 2 ;;
    --seabios-code) seabios_code="${2:?missing SeaBIOS firmware path}"; shift 2 ;;
    --mini-tftp-root) mini_tftp_root_override="${2:?missing mini-TFTP root}"; shift 2 ;;
    --ovmf-code) ovmf_code="${2:?missing OVMF code path}"; ovmf_pair_explicit=1; shift 2 ;;
    --ovmf-vars) ovmf_vars="${2:?missing OVMF vars path}"; ovmf_pair_explicit=1; shift 2 ;;
    --help|-h) usage; exit 0 ;;
    *) usage; fail "unknown option: $1" ;;
  esac
done

validate_token "$interface_name" interface
validate_ipv4 "$server_address"
validate_port "$http_port"
validate_port "$windows_smb_broker_port"
validate_mac "$client_mac"
[[ "$firmware" == seabios || "$firmware" == uefi ]] || fail "firmware must be seabios or uefi"
[[ "$display_mode" == none || "$display_mode" == cocoa ]] || fail "display must be none or cocoa"
[[ "$windows_source_mode" == profile || "$windows_source_mode" == local || "$windows_source_mode" == authenticated-smb ]] || \
  fail "source mode must be profile, local, or authenticated-smb"
[[ "$timeout_seconds" =~ '^[0-9]+$' ]] && (( timeout_seconds >= 5 && timeout_seconds <= 14400 )) || fail "timeout must be 5..14400 seconds"
[[ "$capture_startup_stabilization_seconds" =~ '^[0-9]+$' ]] && (( capture_startup_stabilization_seconds >= 10 && capture_startup_stabilization_seconds <= 300 )) || fail "capture startup stabilization must be 10..300 seconds"
[[ "$server_online_stabilization_seconds" =~ '^[0-9]+$' ]] && (( server_online_stabilization_seconds >= 10 && server_online_stabilization_seconds <= 300 )) || fail "server stabilization must be 10..300 seconds"
[[ "$restart_helper_before_launch" == 0 || "$restart_helper_before_launch" == 1 ]] || fail "helper restart flag must be 0 or 1"
[[ "$require_guest_exit" == 0 || "$require_guest_exit" == 1 ]] || fail "require guest exit flag must be 0 or 1"
[[ "$guest_memory_mb" =~ '^[0-9]+$' ]] && (( guest_memory_mb >= 512 && guest_memory_mb <= 20480 )) || fail "memory must be 512..20480 MB"
[[ "$guest_smp_count" =~ '^[0-9]+$' ]] && (( guest_smp_count >= 1 && guest_smp_count <= 8 )) || fail "smp must be 1..8"
[[ "$guest_disk_mb" =~ '^[0-9]+$' ]] && (( guest_disk_mb >= 0 && guest_disk_mb <= 262144 )) || fail "disk must be 0..262144 MB"
command -v shasum >/dev/null || fail "shasum is required"
command -v awk >/dev/null || fail "awk is required"
if [[ -n "$capture_image_id" ]]; then
  [[ "$capture_image_id" =~ '^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$' ]] || fail "capture image must be a UUID"
  [[ "$capture_duration_seconds" =~ '^[0-9]+$' ]] && (( capture_duration_seconds >= 5 && capture_duration_seconds <= 14400 )) || fail "capture duration must be 5..14400 seconds"
  (( capture_duration_seconds >= timeout_seconds )) || fail "capture duration must cover the bounded QEMU runtime"
  [[ -d "$capture_app" ]] || fail "capture app not found: $capture_app"
fi
if [[ "$windows_source_mode" == local ]]; then
  [[ -n "$local_source_iso" && -f "$local_source_iso" ]] || fail "local source mode requires --local-source-iso"
  [[ "$local_source_iso_sha256" =~ '^[0-9A-Fa-f]{64}$' ]] || fail "local source mode requires --local-source-sha256"
  observed_local_source_sha256="$(shasum -a 256 "$local_source_iso" | awk '{print $1}')"
  [[ "$observed_local_source_sha256" == "$local_source_iso_sha256" ]] || \
    fail "local source ISO digest does not match the declared image binding"
  local_source_iso="${local_source_iso:A}"
elif [[ -n "$local_source_iso" || -n "$local_source_iso_sha256" ]]; then
  fail "--local-source-iso and --local-source-sha256 are valid only with --source-mode local"
fi
# Windows 11 24H2 executes SSE4.2/POPCNT during the WinPE handoff. QEMU's
# legacy qemu64 model exposes neither and causes bootmgfw/winload to reset back
# into OVMF. Windows also needs an inbox-supported target-disk controller;
# the installation media does not contain the out-of-box virtio-blk driver.
# Local and authenticated-SMB are explicit Windows source policies, so bind
# the qualified TCG CPU and native NVMe target for both Pass 07 Windows lanes.
if [[ "$windows_source_mode" == local || "$windows_source_mode" == authenticated-smb ]]; then
  windows_qemu_lane=1
  guest_cpu_model="max"
  install_disk_controller="nvme"
fi
if [[ -n "$capture_profile_id" ]]; then
  [[ "$capture_profile_id" =~ '^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$' ]] || fail "capture profile must be a UUID"
fi
[[ -n "$capture_image_id" ]] || fail "canonical Pass 03 requires --capture-image"
if [[ "$firmware" == uefi ]]; then
  [[ -n "$capture_profile_id" ]] || fail "UEFI qualification capture requires --profile"
fi
# An attended install must use PXE only for the first boot. The created disk
# receives the persistent device priority so an installer reboot enters the
# installed system instead of returning to the network loader.
if (( guest_disk_mb > 0 )) || [[ -n "$guest_disk_file" ]]; then
  boot_transient=1
fi
command -v curl >/dev/null || fail "curl is required"
command -v shasum >/dev/null || fail "shasum is required"
command -v awk >/dev/null || fail "awk is required"
command -v python3 >/dev/null || fail "python3 is required"
command -v "$qemu_bin" >/dev/null 2>&1 || fail "QEMU executable not found: $qemu_bin"
qemu_bin="$(command -v "$qemu_bin")"
qemu_bin="${qemu_bin:A}"
if (( windows_qemu_lane )); then
  command -v "$swtpm_bin" >/dev/null 2>&1 || fail "Windows qualification requires a TPM 2.0 emulator: $swtpm_bin"
  swtpm_bin="$(command -v "$swtpm_bin")"
  swtpm_bin="${swtpm_bin:A}"
  [[ -x "$swtpm_bin" && -f "$swtpm_bin" && ! -L "$swtpm_bin" ]] || \
    fail "resolved swtpm executable is not a regular executable: $swtpm_bin"
  swtpm_sha256="$(shasum -a 256 "$swtpm_bin" | awk '{print $1}')"
  [[ "$swtpm_sha256" == "$expected_swtpm_sha256" ]] || \
    fail "swtpm executable SHA-256 does not match the pinned qualification tool"
  swtpm_version="$("$swtpm_bin" --version 2>&1 | head -n 1)"
else
  swtpm_sha256=""
  swtpm_version=""
fi
if (( EUID != 0 )); then
  fail "vmnet-bridged requires an attended root-authorized Terminal; rerun this launcher with sudo"
fi
# Package installation is deliberately outside the Q0 transaction.
if [[ "$firmware" == seabios ]]; then
  [[ -f "$seabios_code" && ! -L "$seabios_code" ]] || fail "SeaBIOS firmware image is missing or symbolic: $seabios_code"
fi
if [[ "$firmware" == uefi ]]; then
  [[ -f "$ovmf_code" ]] || fail "UEFI code image not found: $ovmf_code"
  [[ -f "$ovmf_vars" ]] || fail "UEFI vars template not found: $ovmf_vars"
  ovmf_code_sha256="$(shasum -a 256 "$ovmf_code" | awk '{print $1}')"
  ovmf_vars_sha256="$(shasum -a 256 "$ovmf_vars" | awk '{print $1}')"
  if (( ! ovmf_pair_explicit )); then
    [[ "$ovmf_code_sha256" == "$adopted_ovmf_code_sha256" ]] || \
      fail "default UEFI code is not the accepted PXE-capable OVMF fixture: $ovmf_code"
    [[ "$ovmf_vars_sha256" == "$adopted_ovmf_vars_sha256" ]] || \
      fail "default UEFI VARS is not the accepted PXE-capable OVMF fixture: $ovmf_vars"
  fi
fi

if [[ -z "$evidence_root" ]]; then
  evidence_root="$evidence_base/$(date -u +%Y-%m-%d)/q0-product-${firmware}-$(date -u +%Y%m%dT%H%M%SZ)"
fi
[[ ! -e "$evidence_root" ]] || fail "evidence root already exists; use one fresh unique destination: $evidence_root"
mkdir -p "$evidence_root"
evidence_root="${evidence_root:A}"
menu_file="$evidence_root/menu.ipxe"
health_file="$evidence_root/healthz.json"
protected_smb_app_health_file="$evidence_root/protected-smb-app-health.json"
serial_log="$evidence_root/serial.log"
manifest="$evidence_root/manifest.txt"
cleanup_log="$evidence_root/cleanup.txt"
topology_file="$evidence_root/data-plane-topology.txt"
topology_json="$evidence_root/data-plane-topology.json"
dnsmasq_config_evidence="$evidence_root/dnsmasq.conf"
dnsmasq_process_ledger_evidence="$evidence_root/dnsmasq-process.json"
mini_tftp_evidence_root="$evidence_root/mini-tftp-live"
installed_identity_file="$evidence_root/installed-identities.txt"
vars_copy="$evidence_root/OVMF_VARS.fd"
capture_app_log="$evidence_root/capture-app.log"
launcher_stderr="$evidence_root/launcher.stderr.log"
runtime_health_log="$evidence_root/runtime-health.log"
swtpm_log="$evidence_root/swtpm.log"
swtpm_launcher_log="$evidence_root/swtpm-launcher.log"
transaction_event_log="$evidence_root/transaction-events.log"
helper_restart_log="$evidence_root/helper-restart.log"
smb_helper_pre_qemu_log="$evidence_root/smb-helper-pre-qemu.log"
smb_helper_complete_log="$evidence_root/smb-helper-complete.log"
phase0_gate_directory="$evidence_root/phase0-gate"
phase0_gate_file="$phase0_gate_directory/phase0-preflight.ready"
/bin/mkdir -m 0755 "$phase0_gate_directory"
[[ ! -e "$phase0_gate_file" && ! -L "$phase0_gate_file" ]] || \
  fail "fresh phase-0 approval marker unexpectedly exists"
monotonic_probe_start_ns="$(monotonic_now_ns)"
/bin/sleep 0.05
monotonic_probe_end_ns="$(monotonic_now_ns)"
(( monotonic_probe_end_ns > monotonic_probe_start_ns )) || \
  fail "process-independent monotonic qualification clock did not advance"
transaction_monotonic_origin_ns="$monotonic_probe_end_ns"
transaction_last_monotonic_ns="$transaction_monotonic_origin_ns"
# `log show` accepts this exact local-time shape and rejects ISO T/Z input.
transaction_log_start_local="$(/bin/date '+%Y-%m-%d %H:%M:%S')"
: > "$transaction_event_log"
/bin/chmod 0644 "$transaction_event_log"

transaction_event() {
  local event="$*" now_ns offset_ms utc line
  now_ns="$(monotonic_now_ns)"
  if (( now_ns < transaction_monotonic_origin_ns ||
        now_ns < transaction_last_monotonic_ns )); then
    print -u2 -- \
      "q0-product-transaction: monotonic clock regressed origin=$transaction_monotonic_origin_ns previous=$transaction_last_monotonic_ns observed=$now_ns"
    return 1
  fi
  transaction_last_monotonic_ns="$now_ns"
  offset_ms=$(( (now_ns - transaction_monotonic_origin_ns) / 1000000 ))
  utc="$(/bin/date -u +%Y-%m-%dT%H:%M:%SZ)"
  line="transaction-event: utc=$utc monotonic-ns=$now_ns offset-ms=$offset_ms event=$event"
  print -r -- "$line"
  print -r -- "$line" >> "$transaction_event_log"
}

capture_smb_helper_log() {
  local destination="$1" end_local
  [[ "$windows_source_mode" == authenticated-smb ]] || return 0
  end_local="$(/bin/date '+%Y-%m-%d %H:%M:%S')"
  /usr/bin/log show --style compact \
    --start "$transaction_log_start_local" \
    --end "$end_local" \
    --predicate 'subsystem == "dev.pxestudio.smb"' \
    > "$destination" 2>&1
}

transaction_event "evidence-root-created server-offline-required"

# A package upgrade changes installed code; it must not inherit a still-running
# transaction from an older package. Supersede only an exact same
# image/profile/source tuple, and protect this q0 process and its ancestors.
stale_cleanup_script="$project_root/Scripts/cleanup-stale-q0-transactions.sh"
if [[ -n "$capture_profile_id" && -n "$capture_image_id" && -x "$stale_cleanup_script" ]]; then
  "$stale_cleanup_script" \
    --profile "$capture_profile_id" \
    --capture-image "$capture_image_id" \
    --source-mode "$windows_source_mode" \
    --evidence-base "$evidence_base" \
    --exclude-root "$evidence_root" \
    --exclude-pid "$$" \
    --log "$evidence_root/stale-transaction-cleanup.txt"
fi

# Retain launcher diagnostics from the first post-root failure onward while
# still mirroring them to the attended terminal. The app's own stderr remains
# separately captured in capture-app.log.
exec 2> >(tee "$launcher_stderr" >&2)

qemu_pid=""
qmp_pid=""
qmp_runtime_dir=""
qmp_socket=""
swtpm_pid=""
tpm_runtime_dir=""
tpm_socket=""
tpm_state_dir=""
swtpm_args=()
cleanup_done=0
transaction_failure_reason=""
capture_app_pid=""
capture_app_pids=""
capture_app_ruid=""
capture_app_euid=""
capture_app_uid=""
capture_app_user=""
capture_launcher_pid=""
capture_console_user=""
capture_console_uid=""
capture_console_gid=""
capture_started=0
capture_owned_pids=""
helper_restart_pid=""
capture_dnsmasq_source_sha256=""
capture_dnsmasq_listener_pid=""
# The in-process lane spawns PXEHTTPServer as a child of the capture app; the
# launcher reaps any survivor of that executable as part of the owned set.
capture_http_child_executable="$capture_app/Contents/Library/LaunchServices/PXEHTTPServer"
phase0_preflight_root="$evidence_root/preflight"

smb_role_accounts() {
  /usr/bin/dscl . -list /Users 2>/dev/null | \
    /usr/bin/awk 'index($1, "_pxesmb") == 1 { print $1 }' | \
    /usr/bin/sort
}

smb_verification_mounts() {
  /sbin/mount | /usr/bin/awk \
    -v prefix=" on /Users/Shared/PXEase/WindowsSMB-Verify/" \
    'index($0, prefix) > 0 { print }'
}

smbd_loaded_state() {
  if /bin/launchctl print system/com.apple.smbd >/dev/null 2>&1; then
    print loaded
  else
    print unloaded
  fi
}

smbd_disabled_state() {
  /bin/launchctl print-disabled system 2>/dev/null | \
    /usr/bin/awk '/"com\.apple\.smbd"/ { print $NF; exit }'
}

smbd_port_state() {
  if /usr/bin/nc -G 1 -z 127.0.0.1 445 >/dev/null 2>&1; then
    print listening
  else
    print closed
  fi
}

smb_role_accounts_before="not-applicable"
smb_verification_mounts_before=""
smbd_loaded_before="not-applicable"
smbd_disabled_before="not-applicable"
smbd_port_before="not-applicable"
if [[ "$windows_source_mode" == authenticated-smb ]]; then
  smb_role_accounts_before="$(smb_role_accounts)"
  smb_verification_mounts_before="$(smb_verification_mounts)"
  [[ -z "$smb_verification_mounts_before" ]] || \
    fail "an SMB verification mount exists before the authenticated transaction"
  smbd_loaded_before="$(smbd_loaded_state)"
  smbd_disabled_before="$(smbd_disabled_state)"
  smbd_port_before="$(smbd_port_state)"
  [[ -n "$smbd_disabled_before" ]] || \
    fail "could not capture the native SMB launchd disabled-state baseline"
fi

menu_contains_boot_entry() {
  awk '$1 == "item" && $2 != "--gap" && $2 != "local" { found = 1; exit }
       $1 == "chain" && $2 ~ /^https?:/ && $2 ~ /\/boot\/(profile|image)\/[^[:space:]]+$/ { found = 1; exit }
       END { exit(found ? 0 : 1) }' "$menu_file"
}

menu_contains_required_boot_entry() {
  menu_contains_boot_entry || return 1
  [[ -z "$capture_profile_id" ]] && return 0
  /usr/bin/awk -v target="${capture_profile_id:l}" '
    $1 == "chain" && $2 ~ /^https?:\/\/[^[:space:]]+\/boot\/profile\/[0-9A-Fa-f-]+[.]ipxe$/ {
      profile = $2
      sub(/^https?:\/\/[^\/]+\/boot\/profile\//, "", profile)
      sub(/[.]ipxe$/, "", profile)
      if (tolower(profile) == target) count++
    }
    END { exit(count == 1 ? 0 : 1) }
  ' "$menu_file"
}

authenticated_smb_boundary_ready() {
  [[ "$windows_source_mode" != authenticated-smb ]] && return 0
  /usr/bin/nc -G 3 -z "$server_address" 445 >/dev/null 2>&1 &&
    /usr/bin/nc -G 3 -z "$server_address" "$windows_smb_broker_port" >/dev/null 2>&1
}

protected_smb_app_health_ready() {
  [[ "$windows_source_mode" != authenticated-smb ]] && return 0
  # The visible app card and its XPC-fed service snapshot are journaled in the
  # console user's PXEase data root. The helper journal is retained separately
  # at cleanup, but it is not the UI health authority this gate is proving.
  [[ -n "${capture_home:-}" ]] || return 1
  local events_db="$capture_home/Library/Application Support/PXEase/State/service-events.sqlite3"
  local destination="$1" payload
  [[ -r "$events_db" ]] || return 1
  payload="$(/usr/bin/sqlite3 -readonly -cmd '.timeout 3000' "$events_db" \
    "SELECT CAST(payload AS TEXT) FROM service_event WHERE CAST(payload AS TEXT) LIKE '%\"kind\":\"smb\"%' ORDER BY sequence DESC LIMIT 1;" \
    2>/dev/null || true)"
  [[ -n "$payload" ]] || return 1
  /usr/bin/python3 - "$payload" "$windows_smb_broker_port" <<'PYEOF' || return 1
import json
import sys

try:
    payload = json.loads(sys.argv[1])
    service = payload["serviceChanged"]["_0"]
except (IndexError, KeyError, TypeError, ValueError):
    raise SystemExit(1)

if service.get("kind") != "smb" or service.get("lifecycle") != "running":
    raise SystemExit(1)
ports = {
    endpoint.get("port")
    for endpoint in service.get("bindEndpoints", [])
    if endpoint.get("transport") == "tcp"
}
if not {445, int(sys.argv[2])}.issubset(ports):
    raise SystemExit(1)
summaries = "\n".join(
    item.get("summary", "")
    for item in service.get("healthEvidence", [])
)
required = [
    "native SMB daemon lease acquisition",
    "PXEase-owned protected share/lease",
    "credential broker is available",
    "signed/encrypted read-only SMB3 verification complete",
]
if any(marker not in summaries for marker in required):
    raise SystemExit(1)
if "no owned SMB shares" in summaries:
    raise SystemExit(1)
PYEOF
  if [[ -n "$destination" ]]; then
    print -r -- "$payload" > "$destination"
  fi
}

capture_process_pids() {
  [[ -n "${capture_executable:-}" && -n "${capture_console_uid:-}" ]] || return 0
  "$project_root/Scripts/q0-capture-process-pids.sh" \
    "$capture_executable" "$capture_console_uid" "$capture_http_child_executable"
}

capture_app_process_pids() {
  [[ -n "${capture_executable:-}" && -n "${capture_console_uid:-}" ]] || return 0
  "$project_root/Scripts/q0-capture-process-pids.sh" \
    "$capture_executable" "$capture_console_uid"
}

capture_app_identity_ready() {
  local app_only_pids app_only_count
  app_only_pids="$(capture_app_process_pids || true)"
  app_only_count="$(print -r -- "$app_only_pids" | /usr/bin/awk 'NF { count++ } END { print count + 0 }')"
  (( app_only_count == 1 )) && [[ "$app_only_pids" == "$capture_app_pid" ]]
}

capture_dnsmasq_pid_for_readiness() {
  [[ -n "${capture_image_id:-}" && -n "${capture_dnsmasq_source_sha256:-}" ]] || return 1
  [[ -f "$dnsmasq_process_ledger_live" && ! -L "$dnsmasq_process_ledger_live" ]] || return 1
  [[ "$(/usr/bin/stat -f '%u|%g|%Lp|%HT|%l' "$dnsmasq_process_ledger_live" 2>/dev/null || true)" == \
    "0|0|600|Regular File|1" ]] || return 1

  local expected_executable="$dnsmasq_executable_installation_root/dnsmasq-$capture_dnsmasq_source_sha256"
  local ledger_pid
  ledger_pid="$(/usr/bin/python3 - "$dnsmasq_process_ledger_live" "$expected_executable" <<'PYEOF'
import json
import pathlib
import sys

try:
    path = pathlib.Path(sys.argv[1])
    expected = sys.argv[2]
    record = json.loads(path.read_text(encoding="utf-8"))
    if set(record) != {"role", "processIdentifier", "startTimeSeconds", "executablePath"}:
        raise ValueError
    pid = record["processIdentifier"]
    if (
        record["role"] != "dnsmasq"
        or type(pid) is not int
        or pid <= 1
        or type(record["startTimeSeconds"]) is not int
        or record["startTimeSeconds"] <= 0
        or record["executablePath"] != expected
    ):
        raise ValueError
except (OSError, UnicodeError, ValueError, TypeError, json.JSONDecodeError):
    raise SystemExit(1)

print(pid)
PYEOF
  )" || return 1
  [[ "$ledger_pid" =~ '^[0-9]+$' ]] || return 1

  local process_identity process_command
  process_identity="$(/bin/ps -ww -p "$ledger_pid" -o ruid= -o uid= -o ppid= 2>/dev/null | \
    /usr/bin/awk '{$1=$1; print; exit}')"
  if [[ "$helper_restart_pid" =~ '^[0-9]+$' ]]; then
    [[ "$process_identity" == "$capture_console_uid $capture_console_uid $helper_restart_pid" ]] || return 1
  else
    [[ "$process_identity" == "$capture_console_uid $capture_console_uid "* ]] || return 1
  fi
  process_command="$(/bin/ps -ww -p "$ledger_pid" -o command= 2>/dev/null | \
    /usr/bin/awk '{$1=$1; print; exit}')"
  [[ "$process_command" == "$expected_executable" || "$process_command" == "$expected_executable "* ]] || return 1
  print -r -- "$ledger_pid"
}

proxydhcp_listener_ready() {
  if [[ -n "${capture_image_id:-}" ]]; then
    capture_dnsmasq_listener_pid="$(capture_dnsmasq_pid_for_readiness || true)"
    [[ "$capture_dnsmasq_listener_pid" =~ '^[0-9]+$' ]] || return 1
    udp_listener_ready 4011 "$capture_dnsmasq_listener_pid"
  else
    udp_listener_ready 4011
  fi
}

tftp_listener_ready() {
  if [[ -n "${capture_image_id:-}" && "$helper_restart_pid" =~ '^[0-9]+$' ]]; then
    udp_listener_ready 69 "$helper_restart_pid"
  else
    udp_listener_ready 69
  fi
}

capture_pid_is_owned() {
  local pid="$1" executable="$2" uid="$3" extra_executable="${4:-}"
  [[ "$pid" =~ '^[0-9]+$' ]] || return 1
  # The app/HTTP pair is a single owned set for capture cleanup. Other exact
  # identities, especially the root helper, must not inherit that extra path.
  if [[ -z "$extra_executable" && "$executable" == "${capture_executable:-}" ]]; then
    extra_executable="$capture_http_child_executable"
  fi
  if [[ -n "$extra_executable" ]]; then
    "$project_root/Scripts/q0-capture-process-pids.sh" "$executable" "$uid" "$extra_executable"
  else
    "$project_root/Scripts/q0-capture-process-pids.sh" "$executable" "$uid"
  fi |
    /usr/bin/awk -v expected_pid="$pid" '$1 == expected_pid { found = 1 } END { exit(found ? 0 : 1) }'
}

swtpm_pid_is_owned() {
  local pid="$1" observed prefix
  [[ "$pid" =~ '^[0-9]+$' && -n "$swtpm_bin" ]] || return 1
  observed="$(/bin/ps -p "$pid" -o ruid= -o uid= -o command= 2>/dev/null | /usr/bin/awk '{$1=$1; print}')"
  prefix="0 0 $swtpm_bin socket "
  [[ "$observed" == "$prefix"* ]]
}

terminate_owned_process_pid() {
  local pid="$1" executable="$2" uid="$3" extra_executable="${4:-}"
  [[ "$pid" =~ '^[0-9]+$' ]] || return 0
  if kill -0 "$pid" >/dev/null 2>&1; then
    capture_pid_is_owned "$pid" "$executable" "$uid" "$extra_executable" || return 0
    kill -TERM "$pid" >/dev/null 2>&1 || true
    sleep 2
    if kill -0 "$pid" >/dev/null 2>&1; then
      capture_pid_is_owned "$pid" "$executable" "$uid" "$extra_executable" || return 0
      kill -KILL "$pid" >/dev/null 2>&1 || true
    fi
  fi
}

# launchd removes a booted-out system service asynchronously. A bootstrap
# issued during that removal window fails with "Operation already in
# progress" even after `launchctl print` has stopped exposing the old job.
# Keep this final prerequisite bounded, retry bootstrap until launchd settles,
# and do not release the app launch until the exact root helper is running.
restart_installed_helper() {
  local context="${1:-transaction}"
  local helper_label="dev.pxestudio.daemon"
  local helper_domain="system/$helper_label"
  local helper_plist="/Library/LaunchDaemons/$helper_label.plist"
  local helper_executable="/Applications/PXE Studio.app/Contents/Library/LaunchServices/PXEStudioDaemon"
  local helper_expected_identity="0|0|$helper_executable --runner-only"
  local helper_restart_deadline=$(( SECONDS + 45 ))
  local helper_bootstrap_output=""
  local helper_kickstart_output=""
  local helper_snapshot=""
  local helper_pid=""
  local helper_identity=""
  local orphan_helper_pids=""
  local remaining_orphan_helper_pids=""
  local helper_bootstrapped=0
  local helper_ready=0

  [[ -f "$helper_plist" && ! -L "$helper_plist" ]] || {
    print -u2 -- "q0-product-transaction: helper restart refused missing or symbolic plist: $helper_plist"
    return 1
  }
  {
    print "helper-restart: utc=$(/bin/date -u +%Y-%m-%dT%H:%M:%SZ) context=$context phase=begin label=$helper_label"
  } >> "$helper_restart_log"

  /bin/launchctl bootout "$helper_domain" >/dev/null 2>&1 || true
  while /bin/launchctl print "$helper_domain" >/dev/null 2>&1; do
    if (( SECONDS >= helper_restart_deadline )); then
      print -u2 -- "q0-product-transaction: helper removal did not settle within 45 seconds: $helper_domain"
      return 1
    fi
    /bin/sleep 0.25
  done
  print "helper-restart: utc=$(/bin/date -u +%Y-%m-%dT%H:%M:%SZ) context=$context phase=old-job-absent" >> "$helper_restart_log"

  # A prior helper can survive launchd bootout as an orphaned process (the
  # previous run proved this on the installed macOS host). launchctl no longer
  # exposes that process, so remove only exact root-owned instances of the
  # installed helper before bootstrapping the new job. The matcher verifies
  # both credentials and the helper's open text path before every signal.
  orphan_helper_pids="$("$project_root/Scripts/q0-capture-process-pids.sh" \
    "$helper_executable" 0 || true)"
  print "helper-restart: utc=$(/bin/date -u +%Y-%m-%dT%H:%M:%SZ) context=$context phase=orphan-scan pids=$orphan_helper_pids" >> "$helper_restart_log"
  for orphan_helper_pid in $(print -r -- "$orphan_helper_pids"); do
    [[ "$orphan_helper_pid" =~ '^[0-9]+$' ]] || continue
    print "helper-restart: utc=$(/bin/date -u +%Y-%m-%dT%H:%M:%SZ) context=$context phase=orphan-terminate pid=$orphan_helper_pid" >> "$helper_restart_log"
    terminate_owned_process_pid "$orphan_helper_pid" "$helper_executable" 0
  done
  remaining_orphan_helper_pids="$("$project_root/Scripts/q0-capture-process-pids.sh" \
    "$helper_executable" 0 || true)"
  [[ -z "$remaining_orphan_helper_pids" ]] || {
    print -u2 -- "q0-product-transaction: exact orphaned helper survived bounded cleanup: $remaining_orphan_helper_pids"
    return 1
  }
  print "helper-restart: utc=$(/bin/date -u +%Y-%m-%dT%H:%M:%SZ) context=$context phase=orphan-clean" >> "$helper_restart_log"

  /bin/launchctl enable "$helper_domain" || {
    print -u2 -- "q0-product-transaction: could not enable helper before bootstrap: $helper_domain"
    return 1
  }
  while (( SECONDS < helper_restart_deadline )); do
    if helper_bootstrap_output="$(/bin/launchctl bootstrap system "$helper_plist" 2>&1)"; then
      helper_bootstrapped=1
      break
    fi
    /bin/sleep 0.25
  done
  if (( ! helper_bootstrapped )); then
    print -u2 -- "q0-product-transaction: helper bootstrap did not settle within 45 seconds: ${helper_bootstrap_output:-no diagnostic}"
    return 1
  fi
  print "helper-restart: utc=$(/bin/date -u +%Y-%m-%dT%H:%M:%SZ) context=$context phase=bootstrapped" >> "$helper_restart_log"

  # RunAtLoad normally starts the freshly bootstrapped job. A non-destructive
  # kickstart covers a launchd job that is loaded but still waiting; never use
  # -k here because that would introduce a second asynchronous teardown.
  helper_kickstart_output="$(/bin/launchctl kickstart "$helper_domain" 2>&1)" || true
  while (( SECONDS < helper_restart_deadline )); do
    helper_snapshot="$(/bin/launchctl print "$helper_domain" 2>/dev/null || true)"
    if print -r -- "$helper_snapshot" | /usr/bin/grep -q '^[[:space:]]*state = running$'; then
      helper_pid="$(
        print -r -- "$helper_snapshot" | \
          /usr/bin/awk '$1 == "pid" && $2 == "=" { print $3; exit }'
      )"
      if [[ "$helper_pid" =~ '^[0-9]+$' ]]; then
        helper_identity="$(
          /bin/ps -ww -p "$helper_pid" -o ruid= -o uid= -o command= 2>/dev/null | \
            /usr/bin/awk 'NF >= 3 {
              ruid = $1
              uid = $2
              $1 = ""
              $2 = ""
              sub(/^[[:space:]]+/, "")
              print ruid "|" uid "|" $0
              exit
            }'
        )"
        if [[ "$helper_identity" == "$helper_expected_identity" ]]; then
          helper_ready=1
          helper_restart_pid="$helper_pid"
          break
        fi
      fi
    fi
    /bin/sleep 0.25
  done
  if (( ! helper_ready )); then
    print -u2 -- \
      "q0-product-transaction: helper was not running with exact root identity within 45 seconds; pid=${helper_pid:-none} identity=${helper_identity:-none} kickstart=${helper_kickstart_output:-none}"
    return 1
  fi
  print "helper-restart: utc=$(/bin/date -u +%Y-%m-%dT%H:%M:%SZ) context=$context phase=ready pid=$helper_restart_pid identity=$helper_expected_identity" >> "$helper_restart_log"
}

cleanup() {
  (( cleanup_done )) && return
  cleanup_done=1
  transaction_event "cleanup-begin failure=${transaction_failure_reason:-none}" || true
  local cleanup_state="not-running"
  local qmp_cleanup_result="PASS"
  local qmp_socket_removed="not-created"
  local qmp_runtime_directory_removed="not-created"
  local tpm_cleanup_result="PASS"
  local tpm_process_cleanup="not-started"
  local tpm_socket_removed="not-created"
  local tpm_runtime_directory_removed="not-created"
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
  if [[ -n "$swtpm_pid" ]]; then
    for _ in {1..20}; do
      kill -0 "$swtpm_pid" >/dev/null 2>&1 || break
      /bin/sleep 0.1
    done
    if kill -0 "$swtpm_pid" >/dev/null 2>&1; then
      if swtpm_pid_is_owned "$swtpm_pid"; then
        kill -TERM "$swtpm_pid" >/dev/null 2>&1 || true
        for _ in {1..20}; do
          kill -0 "$swtpm_pid" >/dev/null 2>&1 || break
          /bin/sleep 0.1
        done
        if kill -0 "$swtpm_pid" >/dev/null 2>&1; then
          if swtpm_pid_is_owned "$swtpm_pid"; then
            kill -KILL "$swtpm_pid" >/dev/null 2>&1 || true
            tpm_process_cleanup="forced"
          else
            tpm_process_cleanup="refused-reused-pid"
            tpm_cleanup_result="FAIL"
          fi
        else
          tpm_process_cleanup="terminated"
        fi
      else
        tpm_process_cleanup="refused-unowned-process"
        tpm_cleanup_result="FAIL"
      fi
    else
      tpm_process_cleanup="already-exited"
    fi
    wait "$swtpm_pid" 2>/dev/null || true
    if kill -0 "$swtpm_pid" >/dev/null 2>&1 && swtpm_pid_is_owned "$swtpm_pid"; then
      tpm_cleanup_result="FAIL"
    fi
  fi
  if [[ -n "$tpm_runtime_dir" ]]; then
    tpm_socket_removed="no"
    tpm_runtime_directory_removed="no"
    if [[ "${tpm_runtime_dir:h}" != "/private/tmp" || "${tpm_runtime_dir:t}" != pxe-q0-tpm.* ]]; then
      tpm_cleanup_result="FAIL"
      tpm_socket_removed="refused-unsafe-path"
      tpm_runtime_directory_removed="refused-unsafe-path"
    elif [[ -e "$tpm_runtime_dir" || -L "$tpm_runtime_dir" ]]; then
      if [[ ! -d "$tpm_runtime_dir" || -L "$tpm_runtime_dir" || "$tpm_socket" != "$tpm_runtime_dir/swtpm.sock" ]]; then
        tpm_cleanup_result="FAIL"
        tpm_socket_removed="refused-unsafe-path"
        tpm_runtime_directory_removed="refused-unsafe-path"
      else
        /bin/rm -f -- "$tpm_socket" 2>/dev/null || true
        if [[ ! -e "$tpm_socket" && ! -L "$tpm_socket" ]]; then
          tpm_socket_removed="yes"
        else
          tpm_cleanup_result="FAIL"
        fi
        /bin/rmdir -- "$tpm_runtime_dir" 2>/dev/null || true
        if [[ ! -e "$tpm_runtime_dir" && ! -L "$tpm_runtime_dir" ]]; then
          tpm_runtime_directory_removed="yes"
        else
          tpm_cleanup_result="FAIL"
        fi
      fi
    else
      tpm_socket_removed="yes"
      tpm_runtime_directory_removed="yes"
    fi
  fi
  if [[ -n "$qmp_runtime_dir" ]]; then
    qmp_socket_removed="no"
    qmp_runtime_directory_removed="no"
    if [[ "${qmp_runtime_dir:h}" != "/private/tmp" || "${qmp_runtime_dir:t}" != pxe-q0-qmp.* ]]; then
      qmp_cleanup_result="FAIL"
      qmp_socket_removed="refused-unsafe-path"
      qmp_runtime_directory_removed="refused-unsafe-path"
    elif [[ -e "$qmp_runtime_dir" || -L "$qmp_runtime_dir" ]]; then
      if [[ ! -d "$qmp_runtime_dir" || -L "$qmp_runtime_dir" || "$qmp_socket" != "$qmp_runtime_dir/qmp.sock" ]]; then
        qmp_cleanup_result="FAIL"
        qmp_socket_removed="refused-unsafe-path"
        qmp_runtime_directory_removed="refused-unsafe-path"
      else
        /bin/rm -f -- "$qmp_socket" 2>/dev/null || true
        if [[ ! -e "$qmp_socket" && ! -L "$qmp_socket" ]]; then
          qmp_socket_removed="yes"
        else
          qmp_cleanup_result="FAIL"
        fi
        /bin/rmdir -- "$qmp_runtime_dir" 2>/dev/null || true
        if [[ ! -e "$qmp_runtime_dir" && ! -L "$qmp_runtime_dir" ]]; then
          qmp_runtime_directory_removed="yes"
        else
          qmp_cleanup_result="FAIL"
        fi
      fi
    else
      qmp_socket_removed="yes"
      qmp_runtime_directory_removed="yes"
    fi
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
  local remaining_listeners=""
  local remaining_capture_processes=""
  local remaining_qemu_processes=""
  local new_smb_role_accounts=""
  local remaining_smb_verification_mounts=""
  local smbd_loaded_after="not-applicable"
  local smbd_disabled_after="not-applicable"
  local smbd_port_after="not-applicable"
  local smbd_state_restored="not-applicable"
  local smb_helper_log_status="not-applicable"
  # Observe cleanup for a full 180 seconds without changing helper lifecycle.
  # The harness cannot see when a bounded helper command began, so any timed
  # recycle could orphan a command that is still inside its valid deadline.
  # Unresolved boundaries remain a retained, fail-closed transaction result.
  for cleanup_attempt in {1..360}; do
    remaining_listeners="$(/usr/sbin/lsof -nP -iTCP:"$http_port" -iUDP:4011 -iUDP:69 2>/dev/null || true)"
    remaining_capture_processes="$(if [[ "$capture_started" == 1 ]]; then capture_process_pids || true; fi)"
    remaining_qemu_processes="$(pgrep -af "qemu-system-x86_64.*$client_mac" || true)"
    if [[ "$windows_source_mode" == authenticated-smb ]]; then
      new_smb_role_accounts="$(
        /usr/bin/comm -13 \
          <(print -r -- "$smb_role_accounts_before" | /usr/bin/awk 'NF' | /usr/bin/sort) \
          <(smb_role_accounts)
      )"
      remaining_smb_verification_mounts="$(smb_verification_mounts)"
      smbd_loaded_after="$(smbd_loaded_state)"
      smbd_disabled_after="$(smbd_disabled_state)"
      smbd_port_after="$(smbd_port_state)"
      smbd_state_restored="FAIL"
      if [[ "$smbd_loaded_after" == "$smbd_loaded_before" && \
            "$smbd_disabled_after" == "$smbd_disabled_before" && \
            "$smbd_port_after" == "$smbd_port_before" ]]; then
        smbd_state_restored="PASS"
      fi
    fi
    if [[ -z "$remaining_listeners" && -z "$remaining_capture_processes" && \
          -z "$remaining_qemu_processes" && -z "$new_smb_role_accounts" && \
          -z "$remaining_smb_verification_mounts" && \
          "$smbd_state_restored" != FAIL ]]; then
      break
    fi
    sleep 0.5
  done
  local transaction_cleanup_result="FAIL"
  local smb_verification_cleanup_state="none"
  [[ -n "$remaining_smb_verification_mounts" ]] && smb_verification_cleanup_state="present"
  if [[ -z "$remaining_listeners" && -z "$remaining_capture_processes" && \
        -z "$remaining_qemu_processes" && -z "$new_smb_role_accounts" && \
        -z "$remaining_smb_verification_mounts" && \
        "$qmp_cleanup_result" == "PASS" && "$tpm_cleanup_result" == "PASS" && \
        "$smbd_state_restored" != FAIL ]]; then
    transaction_cleanup_result="PASS"
  fi
  if [[ "$windows_source_mode" == authenticated-smb ]]; then
    smb_helper_log_status="failed"
    if capture_smb_helper_log "$smb_helper_complete_log"; then
      smb_helper_log_status="retained"
    fi
  fi
  {
    print "ended-utc: $(date -u)"
    print "qemu-pid: ${qemu_pid:-none}"
    print "cleanup-status: $cleanup_state"
    print "owned-mac: $client_mac"
    print "remaining-owned-processes: ${remaining_qemu_processes:-none}"
    print "qmp-runtime-socket: ${qmp_socket:-none}"
    print "qmp-socket-removed: $qmp_socket_removed"
    print "qmp-runtime-directory: ${qmp_runtime_dir:-none}"
    print "qmp-runtime-directory-removed: $qmp_runtime_directory_removed"
    print "tpm-required: $([[ "$windows_qemu_lane" == 1 ]] && print yes || print no)"
    print "swtpm-pid: ${swtpm_pid:-none}"
    print "swtpm-process-cleanup: $tpm_process_cleanup"
    print "tpm-runtime-socket: ${tpm_socket:-none}"
    print "tpm-socket-removed: $tpm_socket_removed"
    print "tpm-runtime-directory: ${tpm_runtime_dir:-none}"
    print "tpm-runtime-directory-removed: $tpm_runtime_directory_removed"
    print "tpm-state-directory-retained: ${tpm_state_dir:-none}"
    print "tpm-cleanup-result: $tpm_cleanup_result"
    print "capture-app-pid: ${capture_app_pid:-none}"
    print "capture-app-ruid: ${capture_app_ruid:-none}"
    print "capture-app-euid: ${capture_app_euid:-none}"
    print "capture-app-uid: ${capture_app_uid:-none}"
    print "capture-app-user: ${capture_app_user:-none}"
    print "capture-launcher-pid: ${capture_launcher_pid:-none}"
    print "capture-console-user: ${capture_console_user:-none}"
    print "capture-console-uid: ${capture_console_uid:-none}"
    print "capture-profile-id: ${capture_profile_id:-none}"
    print "launcher-stderr: ${launcher_stderr:-none}"
    print "failure-reason: ${transaction_failure_reason:-none}"
    if [[ "$firmware" == uefi ]]; then
      print "ovmf-vars-runtime-sha256-after: $(shasum -a 256 "$vars_copy" 2>/dev/null | awk '{print $1}')"
    fi
    print "remaining-capture-app-processes: ${remaining_capture_processes:-none}"
    print "remaining-transaction-listeners: ${remaining_listeners:-none}"
    print "smb-role-accounts-before: ${smb_role_accounts_before:-none}"
    print "new-smb-role-accounts-after: ${new_smb_role_accounts:-none}"
    print "smb-verification-mounts-before: ${smb_verification_mounts_before:-none}"
    print "remaining-smb-verification-mounts: ${remaining_smb_verification_mounts:-none}"
    print "smbd-loaded-before: $smbd_loaded_before"
    print "smbd-loaded-after: $smbd_loaded_after"
    print "smbd-disabled-before: $smbd_disabled_before"
    print "smbd-disabled-after: $smbd_disabled_after"
    print "smbd-port-before: $smbd_port_before"
    print "smbd-port-after: $smbd_port_after"
    print "smbd-state-restored: $smbd_state_restored"
    print "smb-helper-log: $smb_helper_complete_log"
    print "smb-helper-log-status: $smb_helper_log_status"
    print "helper-cleanup-policy: observe-only-never-recycle"
    print "transaction-cleanup-result: $transaction_cleanup_result"
  } > "$cleanup_log"
  {
    print "captured-utc: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    print "transaction-listeners:"
    print -r -- "${remaining_listeners:-none}"
    print "transaction-processes:"
    print -r -- "${remaining_capture_processes:-none}"
    print -r -- "${remaining_qemu_processes:-none}"
    print "smb-verification-mounts:"
    print -r -- "${remaining_smb_verification_mounts:-none}"
    print "persistent-helper:"
    /bin/ps -axo pid,ppid,ruid,uid,user,command 2>&1 | \
      /usr/bin/grep -F "PXEStudioDaemon --runner-only" | \
      /usr/bin/grep -v grep || print none
    print "result: $transaction_cleanup_result"
  } > "$evidence_root/post-stop-topology.txt"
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
  # The current app owns HTTP telemetry in its user data root. Retain that
  # same-run ledger separately so exact menu/profile/kernel/initrd transfer
  # observations are not confused with the runner's service-state ledger.
  local app_events_db="${capture_home:-}/Library/Application Support/PXEase/State/service-events.sqlite3"
  if [[ -n "${capture_home:-}" && -r "$app_events_db" ]] && command -v sqlite3 >/dev/null 2>&1; then
    sqlite3 -readonly "$app_events_db" ".tables" > "$evidence_root/app-service-events.tables" 2>/dev/null || true
    for table_name in $(sqlite3 -readonly "$app_events_db" ".tables" 2>/dev/null); do
      sqlite3 -readonly "$app_events_db" \
        "SELECT * FROM \"$table_name\" ORDER BY rowid DESC LIMIT 120;" \
      > "$evidence_root/app-service-events-${table_name}.tail" 2>/dev/null || true
    done
  fi
  transaction_event "cleanup-complete result=$transaction_cleanup_result smb-helper-log=$smb_helper_log_status smb-verification-mounts=$smb_verification_cleanup_state" || true
}
trap cleanup EXIT INT TERM HUP

if [[ -n "$capture_image_id" ]]; then
  capture_firmware="bios"
  [[ "$firmware" == uefi ]] && capture_firmware="uefi"
  capture_executable="$capture_app/Contents/MacOS/PXE Studio"
  [[ -x "$capture_executable" ]] || fail "capture app executable not found: $capture_executable"
  capture_helper_executable="$capture_app/Contents/Library/LaunchServices/PXEStudioDaemon"
  capture_http_executable="$capture_app/Contents/Library/LaunchServices/PXEHTTPServer"
  capture_dnsmasq_executable="$capture_app/Contents/Resources/ThirdParty/dnsmasq"
  [[ -x "$capture_dnsmasq_executable" && ! -L "$capture_dnsmasq_executable" ]] || \
    fail "capture dnsmasq executable is missing or symbolic: $capture_dnsmasq_executable"
  capture_dnsmasq_source_sha256="$(shasum -a 256 "$capture_dnsmasq_executable" | awk '{print $1}')"

  capture_console_user="$(stat -f '%Su' /dev/console)"
  [[ -n "$capture_console_user" && "$capture_console_user" != root && "$capture_console_user" != loginwindow ]] || \
    fail "capture requires an active non-root console user"
  capture_console_uid="$(id -u "$capture_console_user" 2>/dev/null)" || \
    fail "could not resolve console user UID: $capture_console_user"
  capture_console_gid="$(id -g "$capture_console_user" 2>/dev/null)" || \
    fail "could not resolve console user GID: $capture_console_user"
  capture_home="$(dscl . -read "/Users/$capture_console_user" NFSHomeDirectory 2>/dev/null | awk '{print $2}')"
  [[ -n "$capture_home" && -d "$capture_home" ]] || fail "could not resolve console user home: $capture_console_user"
  [[ -x "$project_root/Scripts/q0-capture-process-pids.sh" ]] || fail "capture process matcher is unavailable"

  # Close only exact prior console-user app/HTTP processes selected by the
  # reviewed matcher. All integrity, firmware, stale-transaction, account, and
  # process prerequisites complete before the optional helper restart below.
  prior_capture_pids="$(capture_process_pids || true)"
  for prior_capture_pid in ${(f)prior_capture_pids}; do
    [[ -n "$prior_capture_pid" ]] || continue
    terminate_owned_process_pid "$prior_capture_pid" "$capture_executable" "$capture_console_uid"
  done
  for _ in {1..20}; do
    [[ -z "$(capture_process_pids || true)" ]] && break
    sleep 0.5
  done
  [[ -z "$(capture_process_pids || true)" ]] || \
    fail "an exact prior capture app/HTTP process survived bounded cleanup"
  existing_qemu_pids="$(/usr/bin/pgrep -x qemu-system-x86_64 2>/dev/null || true)"
  [[ -z "$existing_qemu_pids" ]] || \
    fail "a QEMU client already exists before qualification launch: $existing_qemu_pids"

  # Complete every local QEMU prerequisite before the final helper restart.
  # After app launch, the runner is limited to readiness/preflight, Online
  # liveness, evidence retention, and the one final transaction-owned spawn.
  if [[ "$firmware" == uefi ]]; then
    cp -p "$ovmf_vars" "$vars_copy"
  fi

  nic_rom_path="$nic_rom_override"
  nic_rom_sha256=""
  seabios_sha256=""
  if [[ "$firmware" == seabios ]]; then
    # SeaBIOS has no built-in NIC PXE implementation in this fixture. Bind the
    # exact legacy iPXE NIC ROM at the QEMU device boundary so its origin is
    # retained and independently hashable in the canonical manifest.
    [[ -n "$nic_rom_path" ]] || nic_rom_path="/opt/homebrew/share/qemu/pxe-e1000.rom"
    [[ -f "$nic_rom_path" ]] || fail "SeaBIOS NIC option ROM not found: $nic_rom_path"
    nic_rom_sha256="$(shasum -a 256 "$nic_rom_path" | awk '{print $1}')"
    seabios_sha256="$(shasum -a 256 "$seabios_code" | awk '{print $1}')"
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

  # Microsoft WinPE includes an inbox Intel e1000e driver but the imported
  # Windows boot.wim has no VirtIO NetKVM driver. Bind e1000e so one adapter
  # survives firmware, iPXE, WinPE credential handoff, SMB reads, and Setup.
  if [[ "$windows_source_mode" == authenticated-smb && "$firmware" == uefi ]]; then
    [[ -n "$nic_rom_override" ]] || nic_rom_path="/opt/homebrew/share/qemu/efi-e1000e.rom"
    [[ -f "$nic_rom_path" ]] || fail "WinPE-compatible e1000e UEFI option ROM not found: $nic_rom_path"
    nic_rom_sha256="$(shasum -a 256 "$nic_rom_path" | awk '{print $1}')"
    nic_device_arg="e1000e,netdev=net0,mac=$client_mac,romfile=$nic_rom_path"
    (( boot_transient )) || nic_device_arg+=",bootindex=1"
  fi

  transaction_id="q0-${firmware}-$(/bin/date -u +%Y%m%dT%H%M%SZ)-$$"
  qmp_root_token="$(print -rn -- "$evidence_root" | /usr/bin/shasum -a 256 | /usr/bin/awk '{print substr($1, 1, 12)}')"
  qmp_runtime_dir="$(/usr/bin/mktemp -d "/private/tmp/pxe-q0-qmp.${qmp_root_token}.XXXXXXXX")" || \
    fail "could not create the transaction-bound QMP runtime directory"
  [[ "${qmp_runtime_dir:h}" == "/private/tmp" && "${qmp_runtime_dir:t}" == pxe-q0-qmp.${qmp_root_token}.* ]] || \
    fail "QMP runtime directory escaped the bounded private temporary root"
  [[ -d "$qmp_runtime_dir" && ! -L "$qmp_runtime_dir" ]] || \
    fail "QMP runtime directory is not a real directory"
  [[ "$(stat -f '%u:%Lp' "$qmp_runtime_dir")" == "0:700" ]] || \
    fail "QMP runtime directory does not have root-owned mode 0700"
  qmp_socket="$qmp_runtime_dir/qmp.sock"
  qmp_socket_byte_count="${#qmp_socket}"
  (( qmp_socket_byte_count < 104 )) || \
    fail "QMP runtime socket exceeds the macOS AF_UNIX path bound"

  if (( windows_qemu_lane )); then
    tpm_state_dir="$evidence_root/tpm-state"
    /bin/mkdir -m 0700 "$tpm_state_dir" || fail "could not create the retained TPM state directory"
    [[ -d "$tpm_state_dir" && ! -L "$tpm_state_dir" ]] || \
      fail "TPM state directory is not a real directory"
    [[ "$(stat -f '%u:%Lp' "$tpm_state_dir")" == "0:700" ]] || \
      fail "TPM state directory does not have root-owned mode 0700"
    tpm_runtime_dir="$(/usr/bin/mktemp -d "/private/tmp/pxe-q0-tpm.${qmp_root_token}.XXXXXXXX")" || \
      fail "could not create the transaction-bound TPM runtime directory"
    [[ "${tpm_runtime_dir:h}" == "/private/tmp" && "${tpm_runtime_dir:t}" == pxe-q0-tpm.${qmp_root_token}.* ]] || \
      fail "TPM runtime directory escaped the bounded private temporary root"
    [[ -d "$tpm_runtime_dir" && ! -L "$tpm_runtime_dir" ]] || \
      fail "TPM runtime directory is not a real directory"
    [[ "$(stat -f '%u:%Lp' "$tpm_runtime_dir")" == "0:700" ]] || \
      fail "TPM runtime directory does not have root-owned mode 0700"
    tpm_socket="$tpm_runtime_dir/swtpm.sock"
    (( ${#tpm_socket} < 104 )) || fail "TPM runtime socket exceeds the macOS AF_UNIX path bound"
    swtpm_args=(
      "$swtpm_bin" socket --tpm2
      --tpmstate "dir=$tpm_state_dir,mode=0600"
      --ctrl "type=unixio,path=$tpm_socket,mode=0600,terminate"
      --flags not-need-init
      --log "file=$swtpm_log,level=5,truncate"
    )
  fi

  qemu_args=(
    "$qemu_bin" -machine q35,accel=tcg -cpu "$guest_cpu_model" -m "$guest_memory_mb" -smp "$guest_smp_count"
    -netdev "vmnet-bridged,id=net0,ifname=$interface_name"
    -device "$nic_device_arg"
    -qmp "unix:$qmp_socket,server=on,wait=off"
  )
  if (( windows_qemu_lane )); then
    qemu_args+=(
      -chardev "socket,id=chrtpm,path=$tpm_socket"
      -tpmdev "emulator,id=tpm0,chardev=chrtpm"
      -device "tpm-crb,tpmdev=tpm0"
    )
  fi
  if [[ "$firmware" == seabios ]]; then
    qemu_args+=(-bios "$seabios_code")
  fi
  if (( boot_transient )); then
    qemu_args+=(-boot once=n)
  fi
  if [[ "$display_mode" == cocoa ]]; then
    qemu_args+=(-vga std -display cocoa -serial mon:stdio -monitor none)
  else
    qemu_args+=(-vga std -display none -nographic -serial mon:stdio -monitor none)
  fi
  if [[ -n "$local_source_iso" ]]; then
    qemu_args+=(
      -drive "if=ide,format=raw,media=cdrom,readonly=on,file=$local_source_iso"
    )
  fi
  install_disk=""
  disk_device_arg=""
  has_install_disk=0
  if (( guest_disk_mb > 0 )) || [[ -n "$guest_disk_file" ]]; then
    has_install_disk=1
    if [[ -n "$guest_disk_file" ]]; then
      install_disk="$guest_disk_file"
      [[ -r "$install_disk" ]] || fail "reused install disk not readable: $install_disk"
    else
      install_disk="$evidence_root/install-disk.img"
      /usr/bin/mkfile -n "${guest_disk_mb}m" "$install_disk" 2>/dev/null \
        || /usr/bin/truncate -s "${guest_disk_mb}m" "$install_disk"
    fi
    if [[ "$install_disk_controller" == nvme ]]; then
      disk_serial="PXE${client_mac//:/}"
      disk_device_arg="nvme,drive=install,serial=$disk_serial"
    else
      disk_device_arg="virtio-blk-pci,drive=install"
    fi
    qemu_args+=(
      -drive "if=none,id=install,format=raw,file=$install_disk,cache=unsafe"
      -device "$disk_device_arg"
    )
  fi
  if (( has_install_disk )); then
    (( boot_transient )) || fail "attended install requires transient network boot"
    [[ "$nic_device_arg" != *bootindex=* ]] || fail "attended install NIC retains a persistent bootindex"
    [[ "$disk_device_arg" != *bootindex=* ]] || fail "attended install disk retains a device bootindex"
  fi
  if [[ "$firmware" == uefi ]]; then
    qemu_args+=(
      -drive "if=pflash,format=raw,file=$ovmf_code,readonly=on"
      -drive "if=pflash,format=raw,file=$vars_copy"
    )
  fi
  sleep 1

  capture_launch_args=(
    -PXEaseQualificationCapture "$capture_image_id" "$capture_firmware"
    "$interface_name" "$server_address" "$http_port" "$capture_duration_seconds"
  )
  [[ -z "$capture_profile_id" ]] || capture_launch_args+=("$capture_profile_id")
  [[ "$windows_source_mode" == profile ]] || capture_launch_args+=(
    "$([[ "$windows_source_mode" == local ]] && print local || print authenticated)"
  )
  capture_launch_args+=("client=${${client_mac//:/}:l}")
  # Give the already-launched app the configured bounded settle to finish its
  # first catalog and token presentation before its in-app preflight starts. The separate full
  # server-online stabilization happens after all listeners and the
  # exact publication are live, immediately before evidence capture/QEMU.
  capture_launch_args+=("stabilization=$capture_startup_stabilization_seconds")
  capture_launch_args+=("phase0-ready-file=$phase0_gate_file")

  # This is the final prerequisite boundary. Once restart begins, no phase-0
  # preflight, integrity sweep, firmware hashing, or other long operation may
  # occur before the one transaction-owned app is launched.
  if (( restart_helper_before_launch )); then
    daemon_plist="/Library/LaunchDaemons/dev.pxestudio.daemon.plist"
    [[ -f "$daemon_plist" && ! -L "$daemon_plist" ]] || \
      fail "privileged helper launch daemon plist is missing or symbolic"
    transaction_event "helper-restart-begin label=dev.pxestudio.daemon"
    restart_installed_helper launch || \
      fail "privileged helper restart did not reach exact running identity"
    transaction_event "helper-restart-complete label=dev.pxestudio.daemon pid=$helper_restart_pid"
  fi
  transaction_event "launch-request exactly-one-app-required"
  launchctl asuser "$capture_console_uid" /usr/bin/sudo -n -u "$capture_console_user" -H -- \
    "$capture_executable" "${capture_launch_args[@]}" \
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
  transaction_event "app-identity-ready pid=$capture_app_pid count=1 uid=$capture_app_uid"

  # The capture executable is launched directly so the transaction can bind
  # its exact arguments and identity. Its model still needs one authoritative
  # helper snapshot before the requested image/profile exists in memory. Wait
  # for that explicit handshake instead of racing app construction and
  # misclassifying a valid profile as absent.
  capture_catalog_ready=0
  for _ in {1..45}; do
    if /usr/bin/grep -q "qualification-capture: catalog-ready" "$capture_app_log" 2>/dev/null; then
      capture_catalog_ready=1
      break
    fi
    if /usr/bin/grep -q "qualification-capture: catalog-load-failed" "$capture_app_log" 2>/dev/null; then
      transaction_failure_reason="$(/usr/bin/grep "qualification-capture: catalog-load-failed" "$capture_app_log" | /usr/bin/tail -n 1)"
      fail "$transaction_failure_reason"
    fi
    kill -0 "$capture_app_pid" >/dev/null 2>&1 || \
      fail "capture app exited before its catalog became ready"
    sleep 1
  done
  (( capture_catalog_ready )) || \
    fail "capture app did not report an authoritative catalog within 45 seconds"
  transaction_event "catalog-ready observed=1"

  # Let the app finish loading for the configured bounded interval after the authoritative catalog
  # handshake, then permit its in-app preflight and server-start request.
  transaction_event "startup-stabilization-wait seconds=$capture_startup_stabilization_seconds"
  capture_startup_stabilized=0
  for (( second = 1; second <= capture_startup_stabilization_seconds + 15; second++ )); do
    if /usr/bin/grep -q \
      "qualification-capture: startup-stabilization-complete seconds=$capture_startup_stabilization_seconds" \
      "$capture_app_log" 2>/dev/null; then
      capture_startup_stabilized=1
      break
    fi
    if /usr/bin/grep -q \
      "qualification-capture: startup-stabilization-failed=" \
      "$capture_app_log" 2>/dev/null; then
      transaction_failure_reason="$(/usr/bin/grep \
        "qualification-capture: startup-stabilization-failed=" \
        "$capture_app_log" | /usr/bin/tail -n 1)"
      fail "$transaction_failure_reason"
    fi
    kill -0 "$capture_app_pid" >/dev/null 2>&1 || \
      fail "capture app exited during its ${capture_startup_stabilization_seconds}-second preflight delay"
    sleep 1
  done
  (( capture_startup_stabilized )) || \
    fail "capture app did not complete its ${capture_startup_stabilization_seconds}-second preflight delay"
  transaction_event "startup-stabilization-complete seconds=$capture_startup_stabilization_seconds"

  # Require the app to be blocked on the explicit outer-preflight gate before
  # running phase 0. Any in-app preflight or server-start marker before the
  # root-owned approval file exists is an ordering violation.
  capture_outer_preflight_waiting=0
  for _ in {1..15}; do
    if /usr/bin/grep -q "qualification-capture: outer-preflight-wait-begin" "$capture_app_log" 2>/dev/null; then
      capture_outer_preflight_waiting=1
      break
    fi
    kill -0 "$capture_app_pid" >/dev/null 2>&1 || \
      fail "capture app exited before waiting for outer preflight"
    sleep 0.2
  done
  (( capture_outer_preflight_waiting )) || \
    fail "capture app did not enter the outer-preflight wait gate"
  if /usr/bin/grep -Eq \
    'qualification-capture: (preflight-begin|preflight-approved server-start-begin|service-started)' \
    "$capture_app_log" 2>/dev/null; then
    fail "capture app advanced past the outer-preflight gate before approval"
  fi
  transaction_event "outer-preflight-wait-begin app-blocked=1"

  transaction_event "phase0-preflight-begin server=offline"
  "$project_root/Scripts/run-phase0-evidence.sh" \
    --interface "$interface_name" \
    --root "$phase0_preflight_root" \
    preflight
  transaction_event "phase0-preflight-complete state=passed server=offline"
  kill -0 "$capture_app_pid" >/dev/null 2>&1 || \
    fail "capture app exited during outer phase-0 preflight"
  if /usr/bin/grep -Eq \
    'qualification-capture: (preflight-begin|preflight-approved server-start-begin|service-started)' \
    "$capture_app_log" 2>/dev/null; then
    fail "capture app advanced before the successful phase-0 preflight was released"
  fi

  phase0_gate_temporary="$phase0_gate_directory/.phase0-preflight.ready.$$"
  print -r -- 'phase0-preflight-complete' > "$phase0_gate_temporary"
  /bin/chmod 0444 "$phase0_gate_temporary"
  /bin/mv "$phase0_gate_temporary" "$phase0_gate_file"
  transaction_event "phase0-preflight-gate-released owner=root mode=0444"

  capture_outer_preflight_approved=0
  for _ in {1..30}; do
    if /usr/bin/grep -q "qualification-capture: outer-preflight-approved" "$capture_app_log" 2>/dev/null; then
      capture_outer_preflight_approved=1
      break
    fi
    if /usr/bin/grep -q "qualification-capture: outer-preflight-wait-failed=" "$capture_app_log" 2>/dev/null; then
      transaction_failure_reason="$(/usr/bin/grep "qualification-capture: outer-preflight-wait-failed=" "$capture_app_log" | /usr/bin/tail -n 1)"
      fail "$transaction_failure_reason"
    fi
    kill -0 "$capture_app_pid" >/dev/null 2>&1 || \
      fail "capture app exited while consuming outer-preflight approval"
    sleep 0.2
  done
  (( capture_outer_preflight_approved )) || \
    fail "capture app did not consume the successful outer-preflight approval"
  transaction_event "outer-preflight-approved observed=1"
else
  # Non-capture invocations retain a read-only baseline snapshot of the
  # already-running service.
  "$project_root/Scripts/run-phase0-evidence.sh" \
    --interface "$interface_name" \
    --root "$phase0_preflight_root" \
    preflight
fi

menu_url="http://${server_address}:${http_port}/boot/menu.ipxe"
health_url="http://${server_address}:${http_port}/healthz"

require_online_boundary() {
  local stage="$1" terminal_failure app_only_pids app_only_count
  terminal_failure="$(/usr/bin/grep -E \
    'qualification-capture: (outer-preflight-wait-failed|preflight-failed|server-start-refused|service-start-failed)' \
    "$capture_app_log" 2>/dev/null | /usr/bin/tail -n 1 || true)"
  [[ -z "$terminal_failure" ]] || fail "$terminal_failure"
  kill -0 "$capture_app_pid" >/dev/null 2>&1 || \
    fail "capture app exited during $stage"
  app_only_pids="$(capture_app_process_pids || true)"
  app_only_count="$(print -r -- "$app_only_pids" | /usr/bin/awk 'NF { count++ } END { print count + 0 }')"
  (( app_only_count == 1 )) && [[ "$app_only_pids" == "$capture_app_pid" ]] || \
    fail "transaction-owned app identity changed during $stage (count=$app_only_count pids=${app_only_pids:-none})"
  /usr/bin/grep -q "qualification-capture: service-started phase=online" "$capture_app_log" 2>/dev/null || \
    fail "service-started phase=online disappeared during $stage"
  curl --fail --silent --show-error --max-time 8 "$health_url" > "$health_file" || \
    fail "PXEase health endpoint disappeared during $stage"
  curl --fail --silent --show-error --max-time 8 "$menu_url" > "$menu_file" || \
    fail "PXEase menu disappeared during $stage"
  menu_contains_required_boot_entry || \
    fail "exact profile disappeared during $stage"
  proxydhcp_listener_ready || \
    fail "ProxyDHCP disappeared during $stage"
  tftp_listener_ready || \
    fail "TFTP disappeared during $stage"
  authenticated_smb_boundary_ready || \
    fail "authenticated SMB or its protected credential broker disappeared during $stage"
  protected_smb_app_health_ready "$protected_smb_app_health_file" || \
    fail "the app service snapshot contradicted protected SMB readiness during $stage"
}

ready=0
server_readiness_timeout_seconds=360
# The guest's iPXE performs its ProxyDHCP exchange immediately after the
# address DHCP, so the launcher must not start QEMU until the PXEase
# ProxyDHCP listener (UDP 4011) and TFTP listener (UDP 69) are bound AND
# the app has fully completed qualification setup (service-started).
transaction_event "server-readiness-wait seconds=$server_readiness_timeout_seconds"
for (( attempt = 1; attempt <= server_readiness_timeout_seconds; attempt++ )); do
  terminal_capture_failure="$(/usr/bin/grep -E \
    'qualification-capture: (smb-profile-token-refused|preflight-failed|server-start-refused|service-start-failed)' \
    "$capture_app_log" 2>/dev/null | /usr/bin/tail -n 1 || true)"
  if [[ -n "$terminal_capture_failure" ]]; then
    transaction_failure_reason="$terminal_capture_failure"
    print -u2 -- "q0-product-transaction: closing the transaction-owned capture app after startup failure; this is bounded cleanup, not an application crash"
    fail "$terminal_capture_failure"
  fi
  if [[ -n "$capture_image_id" ]]; then
    server_readiness_app_pids="$(capture_app_process_pids || true)"
    server_readiness_app_count="$(print -r -- "$server_readiness_app_pids" | \
      /usr/bin/awk 'NF { count++ } END { print count + 0 }')"
    if (( server_readiness_app_count > 1 )) || \
       (( server_readiness_app_count == 1 && server_readiness_app_pids != "$capture_app_pid" )); then
      fail "transaction-owned app identity changed during server startup (count=$server_readiness_app_count pids=$server_readiness_app_pids)"
    fi
  fi
  if [[ -z "$capture_image_id" || -f "$capture_app_log" ]] \
    && grep -q "qualification-capture: service-started phase=online" "$capture_app_log" 2>/dev/null \
    && capture_app_identity_ready \
    && curl --fail --silent --show-error --max-time 8 "$health_url" > "$health_file" \
    && curl --fail --silent --show-error --max-time 8 "$menu_url" > "$menu_file" \
    && menu_contains_required_boot_entry \
    && proxydhcp_listener_ready \
    && tftp_listener_ready \
    && authenticated_smb_boundary_ready \
    && protected_smb_app_health_ready "$protected_smb_app_health_file"; then
    ready=1
    break
  fi
  sleep 1
done
(( ready )) || fail "PXEase did not expose the exact bootable menu and required ProxyDHCP, TFTP, HTTP, SMB, and credential-broker listeners within the ${server_readiness_timeout_seconds}-second startup window"
transaction_event "server-readiness-complete seconds=$attempt"

# Prove the app's internal half of the transaction order exactly once before
# starting the four-minute clock. The root-owned gate above supplies the
# cross-process ordering edge between startup stabilization, outer phase 0,
# and this in-app preflight sequence.
/usr/bin/python3 - \
  "$capture_app_log" "$evidence_root/app-order-pre-qemu.json" \
  "$windows_source_mode" "$capture_startup_stabilization_seconds" <<'PYEOF'
import json
import pathlib
import re
import sys

log_path = pathlib.Path(sys.argv[1])
output_path = pathlib.Path(sys.argv[2])
source_mode = sys.argv[3]
startup_seconds = int(sys.argv[4])
lines = log_path.read_text(encoding="utf-8", errors="strict").splitlines()
markers = [
    "qualification-capture: launch-request",
    "qualification-capture: catalog-ready",
    "qualification-capture: startup-stabilization-begin seconds=%d" % startup_seconds,
    "qualification-capture: startup-stabilization-complete seconds=%d" % startup_seconds,
    "qualification-capture: outer-preflight-wait-begin",
    "qualification-capture: outer-preflight-approved",
    "qualification-capture: preflight-begin phase=offline",
    "qualification-capture: preflight-complete state=passed checks=10",
]
if source_mode == "authenticated-smb":
    markers.append("qualification-capture: smb-profile-token-consumed")
server_start_marker = "qualification-capture: server-start-complete phase="
markers.extend([
    "qualification-capture: preflight-approved server-start-begin",
    server_start_marker,
    "qualification-capture: service-started phase=online status=none",
])
observations = []
for marker in markers:
    matches = [index for index, line in enumerate(lines) if marker in line]
    if len(matches) != 1:
        raise SystemExit("expected exactly one app marker %r, found %d" % (marker, len(matches)))
    line = lines[matches[0]]
    uptime_match = re.search(r"(?:^| )uptime-ns=([0-9]+)(?: |$)", line)
    if not uptime_match:
        raise SystemExit("app marker has no monotonic uptime: " + marker)
    observation = {
        "marker": marker,
        "line": matches[0] + 1,
        "uptime_ns": int(uptime_match.group(1)),
    }
    if marker == server_start_marker:
        server_start_match = re.fullmatch(
            r"qualification-capture: server-start-complete "
            r"phase=([a-z]+) status=(.+) event-utc=([^ ]+) uptime-ns=([0-9]+)",
            line,
        )
        if not server_start_match:
            raise SystemExit("server-start-complete marker has an unsupported shape")
        server_start_phase = server_start_match.group(1)
        if server_start_phase not in {"starting", "degraded", "online"}:
            raise SystemExit(
                "server-start-complete marker has an unsupported interim phase: "
                + server_start_phase
            )
        observation["marker"] = (
            "qualification-capture: server-start-complete phase=" + server_start_phase
        )
        observation["phase"] = server_start_phase
        observation["status"] = server_start_match.group(2)
    observations.append(observation)
indices = [item["line"] for item in observations]
if indices != sorted(indices) or len(indices) != len(set(indices)):
    raise SystemExit("qualification app markers are out of order")
uptimes = [item["uptime_ns"] for item in observations]
if uptimes != sorted(uptimes):
    raise SystemExit("qualification app monotonic uptimes regressed")
for forbidden in (
    "qualification-capture: outer-preflight-wait-failed=",
    "qualification-capture: preflight-failed=",
    "qualification-capture: server-start-refused=",
    "qualification-capture: service-start-failed=",
):
    if any(forbidden in line for line in lines):
        raise SystemExit("terminal app failure marker is present: " + forbidden)
output_path.write_text(json.dumps({
    "schema_version": "1.0",
    "result": "PASS",
    "source_mode": source_mode,
    "markers": observations,
}, indent=2, sort_keys=True) + "\n", encoding="utf-8")
PYEOF
transaction_event "in-app-order-verified state=passed"

# The app has now completed preflight and server start. Keep the exact Online
# publication and its owning app stable for the configured continuous window before QEMU can
# request the image, as required by the Pass 07 operator sequence.
require_online_boundary "four-minute timer start boundary"
stabilization_start_ns="$(monotonic_now_ns)"
stabilization_duration_ns=$(( server_online_stabilization_seconds * 1000000000 ))
stabilization_deadline_ns=$(( stabilization_start_ns + stabilization_duration_ns ))
transaction_event "server-online-stabilization-wait seconds=$server_online_stabilization_seconds start-ns=$stabilization_start_ns deadline-ns=$stabilization_deadline_ns"
while true; do
  stabilization_now_ns="$(monotonic_now_ns)"
  (( stabilization_now_ns < stabilization_deadline_ns )) || break
  require_online_boundary "Online stabilization"
  stabilization_after_check_ns="$(monotonic_now_ns)"
  stabilization_remaining_ns=$(( stabilization_deadline_ns - stabilization_after_check_ns ))
  (( stabilization_remaining_ns > 0 )) || continue
  if (( stabilization_remaining_ns >= 1000000000 )); then
    /bin/sleep 1
  else
    /usr/bin/python3 - "$stabilization_remaining_ns" <<'PYEOF'
import sys
import time
time.sleep(max(0, int(sys.argv[1])) / 1_000_000_000)
PYEOF
  fi
done

# This is the explicit deadline health check required by the operator order.
# It is separate from all periodic liveness checks above.
require_online_boundary "240-second deadline final health check"
stabilization_complete_ns="$(monotonic_now_ns)"
stabilization_elapsed_ms=$(( (stabilization_complete_ns - stabilization_start_ns) / 1000000 ))
(( stabilization_complete_ns >= stabilization_deadline_ns )) || \
  fail "monotonic Online stabilization ended before its deadline"
transaction_event "server-online-stabilization-final-health state=passed elapsed-ms=$stabilization_elapsed_ms"
transaction_event "server-online-stabilization-complete seconds=$server_online_stabilization_seconds elapsed-ms=$stabilization_elapsed_ms"

capture_smb_helper_log "$smb_helper_pre_qemu_log" || \
  fail "could not retain the SMB helper's same-transaction pre-QEMU unified log"
if [[ "$windows_source_mode" == authenticated-smb ]]; then
  for required_smb_log_marker in \
    'Windows SMB APFS snapshot completed' \
    'client-enforced SMB mount evidence verified' \
    'authenticated SMB Setup topology verified' \
    'authenticated SMB Setup source read permission verified' \
    'authenticated boot/BCD one-byte read verified' \
    'authenticated SMB read-only write rejection verified'; do
    /usr/bin/grep -Fq "$required_smb_log_marker" "$smb_helper_pre_qemu_log" || \
      fail "retained SMB helper log is missing: $required_smb_log_marker"
  done
  protected_smb_app_health_ready "$protected_smb_app_health_file" || \
    fail "authoritative app SMB health did not survive through the pre-QEMU boundary"
  transaction_event "protected-smb-app-health-retained file=$protected_smb_app_health_file"
fi
transaction_event "smb-helper-pre-qemu-log-retained bytes=$(wc -c < "$smb_helper_pre_qemu_log" | tr -d ' ')"

# Freeze the exact active ProxyDHCP configuration while its owning process is
# still live. In the current split architecture this config must explicitly
# omit dnsmasq TFTP; UDP 69 belongs to the privileged first-party mini-TFTP
# server instead.
[[ -f "$dnsmasq_config_live" && ! -L "$dnsmasq_config_live" ]] || \
  fail "live dnsmasq configuration is missing or symbolic: $dnsmasq_config_live"
cp -p "$dnsmasq_config_live" "$dnsmasq_config_evidence"
/usr/bin/python3 - \
  "$dnsmasq_config_live" "$dnsmasq_config_evidence" \
  "$evidence_root/dnsmasq-config-validation.json" \
  "$interface_name" "$server_address" "$http_port" <<'PYEOF'
import datetime
import hashlib
import json
import pathlib
import re
import sys

live_path, captured_path, output_path, interface_name, server_address, http_port = sys.argv[1:]
live = pathlib.Path(live_path)
captured = pathlib.Path(captured_path)


def digest(path):
    value = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            value.update(chunk)
    return value.hexdigest()


live_digest = digest(live)
captured_digest = digest(captured)
if live_digest != captured_digest:
    raise SystemExit("captured dnsmasq config does not match the live bytes")
lines = [line.strip() for line in captured.read_text(encoding="utf-8").splitlines()]
required = [
    "interface=" + interface_name,
    "dhcp-match=set:ipxe,175",
    "dhcp-match=set:bios,option:client-arch,0",
    "dhcp-boot=tag:ipxe,http://%s:%s/boot/menu.ipxe,,%s"
    % (server_address, http_port, server_address),
]
missing = [line for line in required if line not in lines]
if missing:
    raise SystemExit("live dnsmasq config is missing required directives: " + ", ".join(missing))
if not any(line.startswith("dhcp-range=") and ",proxy," in line for line in lines):
    raise SystemExit("live dnsmasq config does not declare a proxy DHCP range")
forbidden = [
    line for line in lines
    if line == "enable-tftp" or line.startswith("tftp-root=")
]
if forbidden:
    raise SystemExit("dnsmasq unexpectedly owns TFTP: " + ", ".join(forbidden))
record = {
    "schema_version": "1.0",
    "capture_point": "LIVE_SERVICE_READY_PRE_QEMU",
    "captured_utc": datetime.datetime.now(datetime.timezone.utc).isoformat().replace("+00:00", "Z"),
    "live_path": str(live),
    "captured_path": captured.name,
    "sha256": captured_digest,
    "byte_count": captured.stat().st_size,
    "required_directives_present": required,
    "proxy_dhcp_range_present": True,
    "dnsmasq_tftp_directives_absent": True,
}
pathlib.Path(output_path).write_text(json.dumps(record, indent=2, sort_keys=True) + "\n", encoding="utf-8")
PYEOF

# The app emits the exact manifest sent over authenticated XPC and the
# privileged runner's post-bind receipt before service-started. Verify that
# receipt against the same live root and copy those bytes while UDP 69 remains
# owned by the runner. This is evidence of the actual serve allowlist, not a
# post-Stop reconstruction from installed bundle expectations.
mini_tftp_root="$mini_tftp_root_override"
if [[ -z "$mini_tftp_root" && -n "${capture_home:-}" ]]; then
  mini_tftp_root="$capture_home/Library/Application Support/PXEase/TFTP"
fi

[[ -n "$capture_image_id" ]] || fail "canonical mini-TFTP receipt capture requires --capture-image"
[[ -n "$mini_tftp_root" ]] || fail "could not resolve the live mini-TFTP payload root"
[[ -d "$mini_tftp_root" && ! -L "$mini_tftp_root" ]] || \
  fail "live mini-TFTP payload root is missing or symbolic: $mini_tftp_root"
/usr/bin/python3 - \
  "$capture_app_log" "$mini_tftp_root" "$mini_tftp_evidence_root" \
  "$project_root/Sources/PXECore/MiniTFTPPayloadManifest.swift" \
  "$project_root/Sources/PXEServiceKit/MiniTFTP.swift" \
  "$project_root/Sources/PXEStudioApp/InProcessStudioService.swift" <<'PYEOF'
import datetime
import hashlib
import json
import os
import pathlib
import shutil
import stat
import sys

log_path = pathlib.Path(sys.argv[1])
live_root = pathlib.Path(sys.argv[2])
output_root = pathlib.Path(sys.argv[3])
implementation_paths = [pathlib.Path(value) for value in sys.argv[4:]]
marker = "qualification-capture: mini-tftp-installed="
expected_names = {
    "undionly.kpxe",
    "snponly-unsigned.efi",
    "ipxe-unsigned.efi",
    "shimx64.efi",
    "ipxe.efi",
    "ipxe-signed.efi",
    "wimboot",
}


def digest(path):
    value = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            value.update(chunk)
    return value.hexdigest()


matches = [
    line[len(marker):]
    for line in log_path.read_text(encoding="utf-8", errors="strict").splitlines()
    if line.startswith(marker)
]
if len(matches) != 1:
    raise SystemExit("expected exactly one live mini-TFTP XPC receipt, found %d" % len(matches))
receipt_record = json.loads(matches[0])
if receipt_record.get("schemaVersion") != 1:
    raise SystemExit("unsupported mini-TFTP evidence receipt schema")
recorded_root = pathlib.Path(receipt_record.get("payloadRoot", ""))
if recorded_root.resolve(strict=True) != live_root.resolve(strict=True):
    raise SystemExit("mini-TFTP receipt payload root does not match the measured live root")
manifest = receipt_record.get("manifest", {})
receipt = receipt_record.get("receipt", {})
if manifest.get("schemaVersion") != 1:
    raise SystemExit("unsupported mini-TFTP payload manifest schema")
entries = manifest.get("entries")
if not isinstance(entries, list):
    raise SystemExit("mini-TFTP receipt has no entry list")
names = [entry.get("relativePath") for entry in entries]
if len(names) != len(set(names)):
    raise SystemExit("mini-TFTP manifest contains a duplicate path")
if set(names) != expected_names:
    raise SystemExit("mini-TFTP manifest does not equal the exact seven-file bootstrap allowlist")
if receipt.get("boundPort") != 69:
    raise SystemExit("mini-TFTP receipt did not bind UDP 69")
if receipt.get("entryCount") != len(entries):
    raise SystemExit("mini-TFTP receipt entry count does not match its manifest")
observed_names = set(os.listdir(live_root))
if observed_names != expected_names:
    raise SystemExit("live mini-TFTP root contains missing or unexpected objects")

payload_output = output_root / "payload"
payload_output.mkdir(parents=True, exist_ok=False)
verified_entries = []
total_bytes = 0
for entry in sorted(entries, key=lambda value: value["relativePath"]):
    name = entry["relativePath"]
    source = live_root / name
    metadata = os.lstat(source)
    if not stat.S_ISREG(metadata.st_mode) or metadata.st_nlink != 1:
        raise SystemExit("unsafe live mini-TFTP object: " + name)
    byte_count = metadata.st_size
    if byte_count <= 0 or byte_count > 16 * 1024 * 1024:
        raise SystemExit("mini-TFTP object size is outside the sealed bound: " + name)
    source_digest = digest(source)
    if entry.get("byteCount") != byte_count or entry.get("sha256") != source_digest:
        raise SystemExit("live mini-TFTP bytes do not match the XPC manifest: " + name)
    destination = payload_output / name
    shutil.copyfile(source, destination)
    if destination.stat().st_size != byte_count or digest(destination) != source_digest:
        raise SystemExit("retained mini-TFTP copy failed verification: " + name)
    total_bytes += byte_count
    verified_entries.append({
        "relative_path": name,
        "sha256": source_digest,
        "byte_count": byte_count,
        "live_uid": metadata.st_uid,
        "live_gid": metadata.st_gid,
        "live_mode": oct(stat.S_IMODE(metadata.st_mode)),
        "live_link_count": metadata.st_nlink,
    })
if total_bytes > 64 * 1024 * 1024:
    raise SystemExit("mini-TFTP payload exceeds the 64 MiB total bound")
if receipt.get("totalPayloadBytes") != total_bytes:
    raise SystemExit("mini-TFTP receipt byte total does not match the live payload")

(output_root / "xpc-install-receipt.json").write_text(
    json.dumps(receipt_record, indent=2, sort_keys=True) + "\n",
    encoding="utf-8",
)
verification = {
    "schema_version": "1.0",
    "capture_point": "LIVE_SERVICE_READY_PRE_QEMU",
    "captured_utc": datetime.datetime.now(datetime.timezone.utc).isoformat().replace("+00:00", "Z"),
    "source_root": str(live_root),
    "receipt_log_artifact": log_path.name,
    "bound_port": 69,
    "entry_count": len(entries),
    "total_payload_bytes": total_bytes,
    "expected_allowlist": sorted(expected_names),
    "observed_root_entries": sorted(observed_names),
    "no_missing_files": True,
    "no_unexpected_files": True,
    "no_symbolic_or_multiply_linked_files": True,
    "entries": verified_entries,
    "serve_boundary_implementation": [
        {"path": str(path), "sha256": digest(path), "byte_count": path.stat().st_size}
        for path in implementation_paths
    ],
    "serve_boundary_basis": "The installed mini-TFTP implementation resolves only exact manifest entries and refuses writes/unknown paths; this record preserves the actual XPC manifest, runner receipt, live root, and retained bytes before QEMU launch.",
}
(output_root / "verification.json").write_text(
    json.dumps(verification, indent=2, sort_keys=True) + "\n",
    encoding="utf-8",
)
PYEOF

profile_urls="$(awk -v target="$capture_profile_id" '
  $1 == "chain" && $2 ~ /^https?:\/\/[^[:space:]]+\/boot\/profile\/[0-9A-Fa-f-]+\.ipxe$/ {
    profile = $2
    sub(/^https?:\/\/[^\/]+\/boot\/profile\//, "", profile)
    sub(/\.ipxe$/, "", profile)
    if (target == "" || tolower(profile) == tolower(target)) print $2
  }
' "$menu_file")"
profile_url_count="$(print -r -- "$profile_urls" | /usr/bin/awk 'NF { count++ } END { print count + 0 }')"
if [[ -n "$capture_profile_id" ]]; then
  (( profile_url_count == 1 )) || fail "live capture menu did not expose exact profile $capture_profile_id exactly once (matches=$profile_url_count)"
else
  (( profile_url_count == 1 )) || fail "live capture menu did not select exactly one generated profile script"
fi
profile_url="$profile_urls"
curl --fail --silent --show-error --max-time 8 "$profile_url" > "$evidence_root/profile.ipxe"
publication_active="$(dirname "$mini_tftp_root")/Library/Boot/Active"
/usr/bin/python3 - \
  "$publication_active" "$menu_file" "$evidence_root/profile.ipxe" \
  "$capture_image_id" "$capture_profile_id" "$server_address" "$http_port" \
  "$evidence_root/publication-live" <<'PYEOF'
import datetime
import hashlib
import json
import os
import pathlib
import shlex
import shutil
import sys
import urllib.parse
import uuid

active_path, menu_path, profile_path, image_id, expected_profile_id, server_address, http_port, output_path = sys.argv[1:]
active = pathlib.Path(active_path)
menu = pathlib.Path(menu_path)
profile = pathlib.Path(profile_path)
output = pathlib.Path(output_path)
http_port = int(http_port)


def digest(path):
    value = hashlib.sha256()
    with pathlib.Path(path).open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            value.update(chunk)
    return value.hexdigest()


def manifest_uuid(value, field):
    if not isinstance(value, str):
        raise SystemExit("live publication " + field + " is not a UUID string")
    try:
        parsed = uuid.UUID(value)
    except ValueError:
        raise SystemExit("live publication " + field + " is not a UUID")
    if str(parsed).upper() != value:
        raise SystemExit("live publication " + field + " is not a canonical UUID")
    return parsed


if not active.is_symlink():
    raise SystemExit("active publication is not an atomic generation symlink")
generation = active.resolve(strict=True)
if generation.parent.name != "Generations" or generation.parent.parent != active.parent:
    raise SystemExit("active publication escapes the managed generation root")
manifest_path = generation / "manifest.json"
manifest_sha_path = generation / "manifest.sha256"
manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
manifest_digest = digest(manifest_path)
manifest_sha_fields = manifest_sha_path.read_text(encoding="utf-8").strip().split()
if not manifest_sha_fields or manifest_sha_fields[0] != manifest_digest:
    raise SystemExit("live publication manifest.sha256 does not authenticate manifest.json")
if manifest.get("schemaVersion") != 5:
    raise SystemExit("live qualification publication is not current manifest schema 5")
if manifest.get("catalogSchemaVersion") != 1:
    raise SystemExit("live qualification publication is not current catalog schema 1")
if manifest.get("publicationKind") != "qualificationCapture":
    raise SystemExit("live publication is not an isolated qualification capture")
if "catalogueSnapshot" in manifest:
    raise SystemExit("live qualification publication carries catalogue selection capabilities")
if manifest.get("qualificationRequiredProfileIDs") != []:
    raise SystemExit("live qualification publication carries normal-publication requirements")
if manifest.get("qualificationAdmissions") != []:
    raise SystemExit("live qualification publication carries durable campaign admissions")
if manifest.get("endpoint") != {"address": server_address, "port": http_port}:
    raise SystemExit("live publication endpoint does not match the approved server")
image_ids = manifest.get("imageIDs")
if not isinstance(image_ids, list) or len(image_ids) != 1:
    raise SystemExit("live qualification publication is not scoped to the selected image")
manifest_image_id = image_ids[0]
if manifest_uuid(manifest_image_id, "image identity") != uuid.UUID(image_id):
    raise SystemExit("live qualification publication is not scoped to the selected image")
profile_ids = manifest.get("profileIDs")
if not isinstance(profile_ids, list) or len(profile_ids) != 1:
    raise SystemExit("live qualification publication is not scoped to exactly one profile")
profile_id = profile_ids[0]
manifest_profile_uuid = manifest_uuid(profile_id, "profile identity")
if expected_profile_id and manifest_profile_uuid != uuid.UUID(expected_profile_id):
    raise SystemExit("live publication profile does not match the exact requested capture profile")
menu_entries = manifest.get("menuEntries", [])
if not isinstance(menu_entries, list) or len(menu_entries) != 1 or not isinstance(menu_entries[0], dict):
    raise SystemExit("live publication does not contain exactly one selected image entry")
menu_entry = menu_entries[0]
if manifest_uuid(menu_entry.get("imageID"), "menu image identity") != uuid.UUID(image_id):
    raise SystemExit("live publication menu does not match the exact requested capture image")
if manifest_uuid(menu_entry.get("profileID"), "menu profile identity") != manifest_profile_uuid:
    raise SystemExit("live publication menu does not match its exact capture profile")
expected_profile_path = "boot/profile/" + profile_id + ".ipxe"
if menu_entry.get("scriptPath") != expected_profile_path:
    raise SystemExit("live publication menu profile path does not match its exact capture profile")
if manifest.get("menuDefaultEntryID") != menu_entry.get("id"):
    raise SystemExit("live qualification publication does not default to its sole profile")
menu_timeout = manifest.get("menuTimeoutMilliseconds")
if type(menu_timeout) is not int or menu_timeout <= 0:
    raise SystemExit("live qualification publication has no bounded menu timeout")
published_menu = generation / "menu.ipxe"
published_profile = generation / "Profiles" / (profile_id + ".ipxe")
script_records = manifest.get("scripts")
if not isinstance(script_records, list) or not all(isinstance(item, dict) for item in script_records):
    raise SystemExit("live publication has malformed generated-script records")
scripts = {}
for item in script_records:
    route = item.get("route")
    if not isinstance(route, str) or route in scripts:
        raise SystemExit("live publication has a missing or duplicate generated-script route")
    scripts[route] = item
expected_profile_route = "/boot/profile/" + profile_id + ".ipxe"
if set(scripts) != {"/boot/menu.ipxe", expected_profile_route}:
    raise SystemExit("live qualification publication scripts escape its sole capture profile")
for route, live_copy, published in (
    ("/boot/menu.ipxe", menu, published_menu),
    (expected_profile_route, profile, published_profile),
):
    expected = scripts.get(route)
    if expected is None:
        raise SystemExit("publication manifest omits generated script " + route)
    for candidate in (live_copy, published):
        if candidate.stat().st_size != expected["byteCount"] or digest(candidate) != expected["sha256"]:
            raise SystemExit("generated script bytes do not match the live publication manifest: " + route)

boot_routes_by_kind = {"kernel": [], "initrd": []}
expected_asset_prefix = "/assets/" + manifest_image_id + "/"
for raw_line in published_profile.read_text(encoding="utf-8").splitlines():
    line = raw_line.strip()
    if not line or line.startswith("#"):
        continue
    try:
        fields = shlex.split(line, comments=False, posix=True)
    except ValueError as exc:
        raise SystemExit("generated profile contains an invalid iPXE command: " + str(exc))
    if not fields:
        continue
    command = fields[0].lower()
    if command not in boot_routes_by_kind:
        continue
    urls = []
    for field in fields[1:]:
        parsed = urllib.parse.urlsplit(field)
        if parsed.scheme in {"http", "https"}:
            urls.append(parsed)
    if len(urls) != 1:
        raise SystemExit("generated profile " + command + " command does not bind exactly one HTTP asset")
    parsed = urls[0]
    try:
        parsed_port = parsed.port
    except ValueError as exc:
        raise SystemExit("generated profile contains an invalid HTTP asset port: " + str(exc))
    if parsed.hostname != server_address or parsed_port != http_port:
        raise SystemExit("generated profile boot resource escapes the approved HTTP endpoint")
    if parsed.query or parsed.fragment:
        raise SystemExit("generated profile boot resource contains an unbound query or fragment")
    route = parsed.path
    if not route.startswith(expected_asset_prefix):
        raise SystemExit("generated profile boot resource escapes the selected image")
    boot_routes_by_kind[command].append(route)

if not boot_routes_by_kind["kernel"]:
    raise SystemExit("live publication profile omits its selected kernel")
if not boot_routes_by_kind["initrd"]:
    raise SystemExit("live publication profile omits its selected initrd payload")
required_asset_routes = {
    route
    for routes in boot_routes_by_kind.values()
    for route in routes
}

assets = []
observed_asset_routes = set()
for item in manifest.get("assets", []):
    route = item.get("route", "")
    if not route.startswith(expected_asset_prefix):
        continue
    source = generation / item["relativePath"]
    row = {
        "route": route,
        "source_path": str(source),
        "sha256": item["sha256"],
        "byte_count": item["byteCount"],
        "same_run_manifest_bound": True,
        "live_bytes_rehashed": False,
    }
    if route in required_asset_routes:
        if source.stat().st_size != item["byteCount"] or digest(source) != item["sha256"]:
            raise SystemExit("selected boot resource does not match the live publication manifest: " + route)
        row["live_bytes_rehashed"] = True
        row["boot_commands"] = sorted(
            command
            for command, routes in boot_routes_by_kind.items()
            if route in routes
        )
        observed_asset_routes.add(route)
    assets.append(row)
if observed_asset_routes != required_asset_routes:
    missing = sorted(required_asset_routes - observed_asset_routes)
    raise SystemExit("live publication manifest omits profile-bound boot resources: " + ", ".join(missing))

output.mkdir(parents=True, exist_ok=False)
for source, destination in (
    (manifest_path, output / "manifest.json"),
    (manifest_sha_path, output / "manifest.sha256"),
    (published_menu, output / "menu.ipxe"),
    (published_profile, output / "profile.ipxe"),
):
    shutil.copyfile(source, destination)
record = {
    "schema_version": "1.0",
    "capture_point": "LIVE_SERVICE_READY_PRE_QEMU",
    "captured_utc": datetime.datetime.now(datetime.timezone.utc).isoformat().replace("+00:00", "Z"),
    "active_symlink": str(active),
    "generation_path": str(generation),
    "generation_id": manifest.get("generationID"),
    "operation_id": manifest.get("operationID"),
    "catalog_revision": manifest.get("catalogRevision"),
    "catalog_sha256": manifest.get("catalogSHA256"),
    "image_id": image_id,
    "profile_id": profile_id,
    "endpoint": manifest["endpoint"],
    "manifest_sha256": manifest_digest,
    "menu_sha256": digest(output / "menu.ipxe"),
    "profile_sha256": digest(output / "profile.ipxe"),
    "boot_resources": {
        command: sorted(set(routes))
        for command, routes in boot_routes_by_kind.items()
    },
    "assets": assets,
}
(output / "verification.json").write_text(
    json.dumps(record, indent=2, sort_keys=True) + "\n",
    encoding="utf-8",
)
PYEOF

# Retain the live current-tip service ownership immediately before QEMU starts.
# This is intentionally raw host evidence; the manifest maps the observed rows
# to HTTP, ProxyDHCP and TFTP roles without substituting historical topology.
{
  print "captured-utc: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  print "listeners:"
  /usr/sbin/lsof -nP -iTCP:"$http_port" -iUDP:4011 -iUDP:69 2>&1 || true
  print "processes:"
  /bin/ps -axo pid,ppid,ruid,uid,user,command 2>&1 | \
    /usr/bin/grep -E 'PXEHTTPServer|PXEStudioDaemon|dnsmasq' | \
    /usr/bin/grep -v grep || true
} > "$topology_file"

http_listener_pid="$(/usr/sbin/lsof -nP -t -iTCP:"$http_port" -sTCP:LISTEN 2>/dev/null | \
  /usr/bin/sort -u | /usr/bin/awk 'NF { value=$1; count++ } END { if (count == 1) print value; else exit 1 }')" || \
  fail "HTTP listener did not resolve to exactly one live PID"
proxydhcp_listener_ready || fail "ProxyDHCP listener did not resolve to the transaction-owned live PID"
tftp_listener_ready || fail "mini-TFTP listener did not resolve to the transaction-owned live PID"
if [[ -n "$capture_image_id" ]]; then
  proxydhcp_listener_pid="$capture_dnsmasq_listener_pid"
  tftp_listener_pid="$helper_restart_pid"
else
  proxydhcp_listener_pid="$(/usr/sbin/lsof -nP -t -iUDP:4011 2>/dev/null | \
    /usr/bin/sort -u | /usr/bin/awk 'NF { value=$1; count++ } END { if (count == 1) print value; else exit 1 }')" || \
    fail "ProxyDHCP listener did not resolve to exactly one live PID"
  tftp_listener_pid="$(/usr/sbin/lsof -nP -t -iUDP:69 2>/dev/null | \
    /usr/bin/sort -u | /usr/bin/awk 'NF { value=$1; count++ } END { if (count == 1) print value; else exit 1 }')" || \
    fail "mini-TFTP listener did not resolve to exactly one live PID"
fi

capture_helper_executable="$capture_app/Contents/Library/LaunchServices/PXEStudioDaemon"
capture_http_executable="$capture_app/Contents/Library/LaunchServices/PXEHTTPServer"
capture_dnsmasq_executable="$capture_app/Contents/Resources/ThirdParty/dnsmasq"
for required_executable in \
  "$capture_executable" "$capture_helper_executable" \
  "$capture_http_executable" "$capture_dnsmasq_executable"; do
  [[ -x "$required_executable" && ! -L "$required_executable" ]] || \
    fail "installed executable is missing or symbolic: $required_executable"
done
[[ -f "$dnsmasq_process_ledger_live" && ! -L "$dnsmasq_process_ledger_live" ]] || \
  fail "live dnsmasq ownership ledger is missing or symbolic: $dnsmasq_process_ledger_live"
/bin/cp -p "$dnsmasq_process_ledger_live" "$dnsmasq_process_ledger_evidence"

{
  print "captured-utc: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  print "source-head: $(resolved_source_head)"
  /usr/bin/codesign -dv --verbose=4 "$capture_app" 2>&1 | \
    /usr/bin/grep -E '^(Identifier|CDHash|TeamIdentifier)=' | \
    /usr/bin/sed 's/^/app-/'
  print "app-executable-sha256: $(shasum -a 256 "$capture_executable" | awk '{print $1}')"
  /usr/bin/codesign -dv --verbose=4 "$capture_helper_executable" 2>&1 | \
    /usr/bin/grep -E '^(Identifier|CDHash|TeamIdentifier)=' | \
    /usr/bin/sed 's/^/helper-/'
  print "helper-executable-sha256: $(shasum -a 256 "$capture_helper_executable" | awk '{print $1}')"
  print "http-executable-sha256: $(shasum -a 256 "$capture_http_executable" | awk '{print $1}')"
  print "dnsmasq-executable-sha256: $(shasum -a 256 "$capture_dnsmasq_executable" | awk '{print $1}')"
  print "dnsmasq-runtime-executable-root: $dnsmasq_executable_installation_root"
  print "dnsmasq-process-ledger-sha256: $(shasum -a 256 "$dnsmasq_process_ledger_evidence" | awk '{print $1}')"
  /usr/sbin/pkgutil --pkg-info dev.pxestudio.local-helper.component 2>&1 | \
    /usr/bin/sed 's/^/package-receipt-/'
} > "$installed_identity_file"

/usr/bin/python3 - \
  "$topology_json" "$topology_file" "$interface_name" "$server_address" "$http_port" \
  "$client_mac" "$http_listener_pid" "$proxydhcp_listener_pid" "$tftp_listener_pid" \
  "$capture_app_pid" "$capture_console_uid" \
  "$capture_http_executable" "$capture_dnsmasq_executable" \
  "$dnsmasq_executable_installation_root" \
  "$dnsmasq_process_ledger_live" "$dnsmasq_process_ledger_evidence" \
  "$capture_helper_executable" \
  "$dnsmasq_config_live" "$dnsmasq_config_evidence" \
  "$mini_tftp_evidence_root/xpc-install-receipt.json" <<'PYEOF'
import datetime
import hashlib
import json
import os
import pathlib
import stat
import subprocess
import sys
import time

(
    output_path,
    raw_topology_path,
    interface_name,
    server_address,
    http_port,
    client_mac,
    http_pid,
    proxy_pid,
    tftp_pid,
    app_pid,
    console_uid,
    http_executable,
    proxy_executable,
    proxy_installation_root,
    live_proxy_ledger,
    retained_proxy_ledger,
    helper_executable,
    live_dnsmasq_config,
    dnsmasq_config,
    tftp_receipt,
) = sys.argv[1:]
http_port = int(http_port)
http_pid, proxy_pid, tftp_pid, app_pid, console_uid = map(
    int, (http_pid, proxy_pid, tftp_pid, app_pid, console_uid)
)


def digest(path):
    value = hashlib.sha256()
    with pathlib.Path(path).open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            value.update(chunk)
    return value.hexdigest()


def validate_retained_proxy_executable(
    installed_executable,
    installation_root,
    live_ledger_path,
    retained_ledger_path,
    expected_pid,
    expected_owner,
    expected_group,
):
    installed_executable = pathlib.Path(installed_executable)
    installation_root = pathlib.Path(installation_root)
    live_ledger_path = pathlib.Path(live_ledger_path)
    retained_ledger_path = pathlib.Path(retained_ledger_path)
    expected_ledger_path = installation_root.parent / "dnsmasq-process.json"
    if live_ledger_path != expected_ledger_path:
        raise SystemExit("dnsmasq ownership ledger escapes the fixed runner state root")

    for directory in (installation_root.parent, installation_root):
        try:
            metadata = os.lstat(directory)
        except OSError as exc:
            raise SystemExit("could not inspect the fixed dnsmasq installation root: " + str(exc))
        if (
            not stat.S_ISDIR(metadata.st_mode)
            or metadata.st_uid != expected_owner
            or metadata.st_gid != expected_group
            or stat.S_IMODE(metadata.st_mode) != 0o700
        ):
            raise SystemExit("dnsmasq installation root is not an exact root-owned 0700 directory")

    for ledger_path in (live_ledger_path, retained_ledger_path):
        try:
            metadata = os.lstat(ledger_path)
        except OSError as exc:
            raise SystemExit("could not inspect the dnsmasq ownership ledger: " + str(exc))
        if (
            not stat.S_ISREG(metadata.st_mode)
            or metadata.st_nlink != 1
            or metadata.st_uid != expected_owner
            or metadata.st_gid != expected_group
            or stat.S_IMODE(metadata.st_mode) != 0o600
        ):
            raise SystemExit("dnsmasq ownership ledger is not an exact root-owned 0600 file")

    live_ledger_bytes = live_ledger_path.read_bytes()
    retained_ledger_bytes = retained_ledger_path.read_bytes()
    if not live_ledger_bytes or len(live_ledger_bytes) > 16 * 1024:
        raise SystemExit("dnsmasq ownership ledger exceeds its product bound")
    if live_ledger_bytes != retained_ledger_bytes:
        raise SystemExit("retained dnsmasq ownership ledger changed during capture")
    try:
        ledger = json.loads(live_ledger_bytes)
    except (UnicodeDecodeError, json.JSONDecodeError) as exc:
        raise SystemExit("dnsmasq ownership ledger is malformed: " + str(exc))
    if set(ledger) != {
        "role", "processIdentifier", "startTimeSeconds", "executablePath"
    }:
        raise SystemExit("dnsmasq ownership ledger has an unsupported shape")
    if (
        ledger.get("role") != "dnsmasq"
        or type(ledger.get("processIdentifier")) is not int
        or ledger.get("processIdentifier") != expected_pid
        or type(ledger.get("startTimeSeconds")) is not int
        or ledger.get("startTimeSeconds") <= 0
    ):
        raise SystemExit("dnsmasq ownership ledger does not bind the live listener PID")

    source_digest = digest(installed_executable)
    retained_executable = installation_root / ("dnsmasq-" + source_digest)
    if ledger.get("executablePath") != str(retained_executable):
        raise SystemExit("dnsmasq ownership ledger does not bind the digest-named runner copy")
    try:
        metadata = os.lstat(retained_executable)
    except OSError as exc:
        raise SystemExit("could not inspect the retained dnsmasq executable: " + str(exc))
    if (
        not stat.S_ISREG(metadata.st_mode)
        or metadata.st_nlink != 1
        or metadata.st_uid != expected_owner
        or metadata.st_gid != expected_group
        or stat.S_IMODE(metadata.st_mode) != 0o500
    ):
        raise SystemExit("retained dnsmasq executable is not an exact root-owned 0500 file")
    if digest(retained_executable) != source_digest:
        raise SystemExit("retained dnsmasq executable does not match the installed bundle digest")
    return (
        retained_executable,
        ledger,
        hashlib.sha256(live_ledger_bytes).hexdigest(),
    )


def process(pid, expected_executable, expected_uid, admitted_executable=None):
    output = subprocess.check_output(
        [
            "/bin/ps", "-p", str(pid),
            "-o", "pid=,ppid=,ruid=,uid=,rgid=,gid=,user=,command=",
        ],
        text=True,
    ).strip()
    fields = output.split(None, 7)
    if len(fields) != 8:
        raise SystemExit("could not parse process identity for PID %d" % pid)
    parsed = {
        "pid": int(fields[0]),
        "ppid": int(fields[1]),
        "real_uid": int(fields[2]),
        "effective_uid": int(fields[3]),
        "real_gid": int(fields[4]),
        "effective_gid": int(fields[5]),
        "user": fields[6],
        "command": fields[7],
    }
    if parsed["pid"] != pid or parsed["effective_uid"] != expected_uid:
        raise SystemExit("unexpected credentials for PID %d" % pid)
    start_time_text = subprocess.check_output(
        ["/bin/ps", "-p", str(pid), "-o", "lstart="],
        text=True,
        env={**os.environ, "LC_ALL": "C"},
    ).strip()
    try:
        parsed["start_time_seconds"] = int(time.mktime(datetime.datetime.strptime(
            start_time_text,
            "%a %b %d %H:%M:%S %Y",
        ).timetuple()))
    except ValueError:
        raise SystemExit("could not parse kernel start time for PID %d" % pid)
    process_executable = admitted_executable or expected_executable
    if not (
        parsed["command"] == process_executable
        or parsed["command"].startswith(process_executable + " ")
    ):
        raise SystemExit("PID %d does not execute the expected admitted binary" % pid)
    parsed["executable"] = process_executable
    parsed["executable_sha256"] = digest(process_executable)
    if admitted_executable is not None:
        parsed["installed_source_executable"] = expected_executable
        parsed["installed_source_executable_sha256"] = digest(expected_executable)
    return parsed


http = process(http_pid, http_executable, console_uid)
proxy_runtime, proxy_ledger, proxy_ledger_sha = validate_retained_proxy_executable(
    proxy_executable,
    proxy_installation_root,
    live_proxy_ledger,
    retained_proxy_ledger,
    proxy_pid,
    0,
    0,
)
proxy = process(
    proxy_pid,
    proxy_executable,
    console_uid,
    admitted_executable=str(proxy_runtime),
)
proxy["executable_installation"] = "root-owned-digest-named-runner-copy"
proxy["ownership_ledger_artifact"] = pathlib.Path(retained_proxy_ledger).name
proxy["ownership_ledger_sha256"] = proxy_ledger_sha
proxy["ownership_ledger_start_time_seconds"] = proxy_ledger["startTimeSeconds"]
if proxy["start_time_seconds"] != proxy_ledger["startTimeSeconds"]:
    raise SystemExit("dnsmasq ownership ledger does not bind the live process start time")
tftp = process(tftp_pid, helper_executable, 0)
if http["ppid"] != app_pid:
    raise SystemExit("HTTP service is not a child of the exact capture app")
if proxy["ppid"] != tftp_pid:
    raise SystemExit("ProxyDHCP is not a child of the privileged runner")
if "--conf-file=" + live_dnsmasq_config not in proxy["command"]:
    raise SystemExit("ProxyDHCP command does not bind the measured dnsmasq config")
if "--runner-only" not in tftp["command"]:
    raise SystemExit("UDP 69 owner is not the launchd runner-only helper")

config_sha = digest(dnsmasq_config)
tftp_receipt_sha = digest(tftp_receipt)
record = {
    "schema_version": "1.0",
    "capture_point": "LIVE_SERVICE_READY_PRE_QEMU",
    "captured_utc": datetime.datetime.now(datetime.timezone.utc).isoformat().replace("+00:00", "Z"),
    "interface": interface_name,
    "server_address": server_address,
    "client_mac": client_mac,
    "raw_topology_artifact": pathlib.Path(raw_topology_path).name,
    "services": [
        {
            "role": "HTTP",
            "protocol": "TCP",
            "address": server_address,
            "port": http_port,
            "owner_kind": "IN_PROCESS_USER_CHILD",
            "spawn_boundary": "capture app -> PXEHTTPServer",
            **http,
            "config_sha256": None,
        },
        {
            "role": "PROXY_DHCP",
            "protocol": "UDP",
            "address": "0.0.0.0",
            "port": 4011,
            "owner_kind": "RUNNER_SPAWNED_USER_CHILD",
            "spawn_boundary": "launchd helper -> dnsmasq (drops to console user)",
            **proxy,
            "config_sha256": config_sha,
            "config_artifact": pathlib.Path(dnsmasq_config).name,
        },
        {
            "role": "TFTP",
            "protocol": "UDP",
            "address": "0.0.0.0",
            "port": 69,
            "owner_kind": "PRIVILEGED_RUNNER_IN_PROCESS",
            "spawn_boundary": "launchd helper in-process MiniTFTPServer",
            **tftp,
            "config_sha256": tftp_receipt_sha,
            "config_artifact": "mini-tftp-live/xpc-install-receipt.json",
        },
    ],
}
pathlib.Path(output_path).write_text(
    json.dumps(record, indent=2, sort_keys=True) + "\n",
    encoding="utf-8",
)
PYEOF

{
  print "PXEase Slice J product transaction"
  print "started-utc: $(date -u)"
  print "project-root: $project_root"
  print "git-head: $(resolved_source_head)"
  print "interface: $interface_name"
  print "server: $server_address"
  print "http-port: $http_port"
  print "firmware: $firmware"
  print "client-mac: $client_mac"
  print "guest-cpu-model: $guest_cpu_model"
  print "windows-qemu-lane: $windows_qemu_lane"
  print "install-disk-controller: $install_disk_controller"
  if (( has_install_disk )); then
    print "boot-policy: TRANSIENT_NETWORK_FIRST_THEN_LOCAL_DISK"
    print "boot-first: -boot once=n (network PXE only)"
    print "boot-after-reboot: one-shot PXE expires; OVMF must select the installed disk without manual intervention"
    print "bootindex-policy: none on NIC or disk; observed post-install boot source required"
    print "install-disk: $install_disk"
    print "install-disk-device: $disk_device_arg"
  elif (( boot_transient )); then
    print "boot-policy: TRANSIENT_NETWORK_FIRST_NO_DISK"
    print "boot-first: -boot once=n (network PXE only)"
    print "boot-after-reboot: none (diskless acquisition lane)"
  else
    print "boot-policy: PERSISTENT_NIC_BOOT"
    print "boot-first: NIC bootindex=1; no -boot order/once"
  fi
  print "timeout-seconds: $timeout_seconds"
  print "helper-state: external PXEase server reported healthy via $health_url"
  print "healthz-sha256: $(shasum -a 256 "$health_file" | awk '{print $1}')"
  print "menu-url: $menu_url"
  print "menu-sha256: $(shasum -a 256 "$menu_file" | awk '{print $1}')"
  print "profile-url: $profile_url"
  print "profile-sha256: $(shasum -a 256 "$evidence_root/profile.ipxe" | awk '{print $1}')"
  print "publication-verification: $evidence_root/publication-live/verification.json"
  print "publication-verification-sha256: $(shasum -a 256 "$evidence_root/publication-live/verification.json" | awk '{print $1}')"
  print "publication-generation: not exposed by the HTTP health/menu contract"
  if menu_contains_required_boot_entry; then
    print "menu-eligibility: exact required boot entry present"
  else
    print "menu-eligibility: no boot entry present"
  fi
  print "qemu-version: $("$qemu_bin" --version | head -n 1)"
  print "qemu-path: $(command -v "$qemu_bin")"
  print "qemu-sha256: $(shasum -a 256 "$(command -v "$qemu_bin")" | awk '{print $1}')"
  if (( windows_qemu_lane )); then
    print "tpm-policy: REQUIRED_REAL_TPM2_EMULATOR"
    print "swtpm-path: $swtpm_bin"
    print "swtpm-version: $swtpm_version"
    print "swtpm-sha256: $swtpm_sha256"
    print "tpm-model: tpm-crb"
    print "tpm-runtime-socket: $tpm_socket"
    print "tpm-state-directory: $tpm_state_dir"
    print "swtpm-effective-argv: $evidence_root/swtpm-effective-argv.json"
  else
    print "tpm-policy: not-required-for-non-Windows-lane"
  fi
  if [[ "$firmware" == seabios ]]; then
    print "seabios-code-path: $seabios_code"
    print "seabios-code-sha256: $seabios_sha256"
    print "seabios-code-byte-count: $(stat -f '%z' "$seabios_code")"
  else
    print "ovmf-code-path: $ovmf_code"
    print "ovmf-code-sha256: $ovmf_code_sha256"
    print "ovmf-code-expected-sha256: $adopted_ovmf_code_sha256"
    print "ovmf-vars-template-path: $ovmf_vars"
    print "ovmf-vars-template-sha256: $ovmf_vars_sha256"
    print "ovmf-vars-expected-sha256: $adopted_ovmf_vars_sha256"
    print "ovmf-capability-policy: default-is-hash-bound-network-capable-pass04-fixture; explicit-overrides-are-not-qualification"
    print "ovmf-vars-runtime-path: $vars_copy"
    print "ovmf-vars-runtime-sha256-before: $(shasum -a 256 "$vars_copy" | awk '{print $1}')"
  fi
  print "nic-rom-path: ${nic_rom_path:-none}"
  print "nic-rom-sha256: ${nic_rom_sha256:-none}"
  print "nic-rom-role: ${nic_rom_path:+NIC_BOOT_FIRMWARE}"
  print "dnsmasq-config-live-path: $dnsmasq_config_live"
  print "dnsmasq-config-artifact: $dnsmasq_config_evidence"
  print "dnsmasq-config-sha256: $(shasum -a 256 "$dnsmasq_config_evidence" | awk '{print $1}')"
  print "dnsmasq-process-ledger: $dnsmasq_process_ledger_evidence"
  print "dnsmasq-process-ledger-sha256: $(shasum -a 256 "$dnsmasq_process_ledger_evidence" | awk '{print $1}')"
  print "mini-tftp-xpc-receipt: $mini_tftp_evidence_root/xpc-install-receipt.json"
  print "mini-tftp-xpc-receipt-sha256: $(shasum -a 256 "$mini_tftp_evidence_root/xpc-install-receipt.json" | awk '{print $1}')"
  print "mini-tftp-verification: $mini_tftp_evidence_root/verification.json"
  print "mini-tftp-verification-sha256: $(shasum -a 256 "$mini_tftp_evidence_root/verification.json" | awk '{print $1}')"
  print "data-plane-topology-json: $topology_json"
  print "data-plane-topology-json-sha256: $(shasum -a 256 "$topology_json" | awk '{print $1}')"
  print "qmp-runtime-socket: $qmp_socket"
  print "qmp-runtime-socket-byte-count: $qmp_socket_byte_count"
  print -n "command:"
  printf ' %q' "${qemu_args[@]}"
  print
  if [[ "$firmware" == seabios ]]; then
    print "qualification-authority: PASS_03_Q0_SEABIOS_PRODUCT_TRANSACTION.md:45-51; S20 NIC_OPTION_ROM_PERMITTED branch selected for this acquisition-only SeaBIOS fixture"
  elif (( has_install_disk )); then
    print "qualification-authority: PASS_04_Q0_UEFI_AND_Q1_LINUX_MANUAL.md; canonical S21 NETWORK_NBP plus S22 attended install/local-disk lifecycle"
  else
    print "qualification-authority: PASS_04_Q0_UEFI_AND_Q1_LINUX_MANUAL.md; canonical S21 NETWORK_NBP acquisition-only lane"
  fi
  print "capture-mode: $([[ -n "$capture_image_id" ]] && print owner-authorized-bounded || print none)"
  print "capture-image-id: ${capture_image_id:-none}"
  print "capture-profile-id: ${capture_profile_id:-none}"
  print "windows-source-mode: $windows_source_mode"
  print "windows-smb-broker-port: $windows_smb_broker_port"
  print "local-source-iso: ${local_source_iso:-none}"
  print "local-source-iso-sha256: ${local_source_iso_sha256:-none}"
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
  print "launcher-stderr: ${launcher_stderr:-none}"
  print "transaction-events: $transaction_event_log"
  print "helper-restart-log: $helper_restart_log"
  print "app-order-pre-qemu: $evidence_root/app-order-pre-qemu.json"
  print "smb-helper-pre-qemu: $smb_helper_pre_qemu_log"
  print "server-online-stabilization-start-monotonic-ns: $stabilization_start_ns"
  print "server-online-stabilization-deadline-monotonic-ns: $stabilization_deadline_ns"
  print "server-online-stabilization-complete-monotonic-ns: $stabilization_complete_ns"
  print "server-online-stabilization-elapsed-ms: $stabilization_elapsed_ms"
} > "$manifest"

transaction_event "pre-qemu-evidence-retained manifest=$manifest"
require_online_boundary "pre-QEMU evidence completion boundary"
transaction_event "pre-qemu-final-boundary state=passed"

/usr/bin/python3 - \
  "$transaction_event_log" "$evidence_root/transaction-order-pre-qemu.json" \
  "$restart_helper_before_launch" <<'PYEOF'
import json
import pathlib
import re
import sys

event_path = pathlib.Path(sys.argv[1])
output_path = pathlib.Path(sys.argv[2])
restart_helper = sys.argv[3] == "1"
lines = event_path.read_text(encoding="utf-8", errors="strict").splitlines()
clock_observations = []
for line_number, line in enumerate(lines, 1):
    match = re.search(
        r"monotonic-ns=([0-9]+) offset-ms=([0-9]+)(?: |$)",
        line,
    )
    if not match:
        raise SystemExit("runner event has no valid monotonic clock at line %d" % line_number)
    clock_observations.append({
        "line": line_number,
        "monotonic_ns": int(match.group(1)),
        "offset_ms": int(match.group(2)),
    })
monotonic_values = [item["monotonic_ns"] for item in clock_observations]
offset_values = [item["offset_ms"] for item in clock_observations]
if monotonic_values != sorted(monotonic_values):
    raise SystemExit("runner monotonic clock regressed")
if offset_values != sorted(offset_values):
    raise SystemExit("runner monotonic offsets regressed")
markers = ["event=evidence-root-created"]
if restart_helper:
    markers.extend([
        "event=helper-restart-begin",
        "event=helper-restart-complete",
    ])
markers.extend([
    "event=launch-request",
    "event=app-identity-ready",
    "event=catalog-ready",
    "event=startup-stabilization-wait",
    "event=startup-stabilization-complete",
    "event=outer-preflight-wait-begin",
    "event=phase0-preflight-begin",
    "event=phase0-preflight-complete",
    "event=phase0-preflight-gate-released",
    "event=outer-preflight-approved",
    "event=server-readiness-wait",
    "event=server-readiness-complete",
    "event=in-app-order-verified",
    "event=server-online-stabilization-wait",
    "event=server-online-stabilization-final-health",
    "event=server-online-stabilization-complete",
    "event=smb-helper-pre-qemu-log-retained",
    "event=pre-qemu-evidence-retained",
    "event=pre-qemu-final-boundary",
])
observations = []
for marker in markers:
    matches = [index for index, line in enumerate(lines) if marker in line]
    if len(matches) != 1:
        raise SystemExit("expected exactly one runner marker %r, found %d" % (marker, len(matches)))
    observations.append({"marker": marker, "line": matches[0] + 1})
indices = [item["line"] for item in observations]
if indices != sorted(indices) or len(indices) != len(set(indices)):
    raise SystemExit("qualification runner markers are out of order")
output_path.write_text(json.dumps({
    "schema_version": "1.0",
    "result": "PASS",
    "helper_restart_required": restart_helper,
    "clock": clock_observations,
    "markers": observations,
}, indent=2, sort_keys=True) + "\n", encoding="utf-8")
PYEOF

existing_qemu_pids="$(/usr/bin/pgrep -x qemu-system-x86_64 2>/dev/null || true)"
[[ -z "$existing_qemu_pids" ]] || \
  fail "a QEMU client appeared before the transaction-owned launch: $existing_qemu_pids"
require_online_boundary "immediate pre-QEMU launch boundary"
if (( windows_qemu_lane )); then
  transaction_event "tpm-emulator-start-begin model=tpm2-device-tpm-crb"
  "${swtpm_args[@]}" > "$swtpm_launcher_log" 2>&1 &
  swtpm_pid=$!
  tpm_ready=0
  for _ in {1..100}; do
    if kill -0 "$swtpm_pid" >/dev/null 2>&1 && swtpm_pid_is_owned "$swtpm_pid" && \
       [[ -S "$tpm_socket" ]] && [[ "$(stat -f '%u:%Lp' "$tpm_socket" 2>/dev/null)" == "0:600" ]]; then
      tpm_ready=1
      break
    fi
    /bin/sleep 0.1
  done
  (( tpm_ready )) || fail "the transaction-bound TPM 2.0 emulator did not become ready"
  /usr/bin/python3 - \
    "$evidence_root/swtpm-effective-argv.json" "$swtpm_pid" "$transaction_id" \
    "$tpm_socket" "$tpm_state_dir" "${swtpm_args[@]}" <<'PYEOF'
import datetime
import json
import sys

path, pid, transaction_id, socket_path, state_directory = sys.argv[1:6]
argv = sys.argv[6:]
with open(path, "w", encoding="utf-8") as handle:
    json.dump(
        {
            "schema_version": "1.0",
            "capture_point": "TPM_EMULATOR_READY_PRE_QEMU",
            "captured_utc": datetime.datetime.now(datetime.timezone.utc).isoformat().replace("+00:00", "Z"),
            "transaction_id": transaction_id,
            "pid": int(pid),
            "executable": argv[0],
            "argv": argv,
            "socket_path": socket_path,
            "state_directory": state_directory,
        },
        handle,
        indent=2,
        sort_keys=True,
    )
    handle.write("\n")
PYEOF
  require_online_boundary "TPM emulator ready pre-QEMU boundary"
  transaction_event "tpm-emulator-started pid=$swtpm_pid socket=$tpm_socket"
fi
transaction_event "Starting bounded QEMU client exactly-one-required serial=$serial_log"
"${qemu_args[@]}" > >(tee "$serial_log") 2>&1 &
qemu_pid=$!
transaction_event "qemu-started pid=$qemu_pid"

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
  /usr/bin/python3 - "$qmp_socket" "$evidence_root/qemu-runtime-qmp.json" "$qemu_pid" "$transaction_id" "$timeout_seconds" "$guest_cpu_model" <<'PYEOF'
import datetime
import json
import socket
import sys
import time

sock_path, out_path, pid, transaction_id, timeout_seconds, cpu_model = (
    sys.argv[1],
    sys.argv[2],
    int(sys.argv[3]),
    sys.argv[4],
    int(sys.argv[5]),
    sys.argv[6],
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
for command in ("query-status", "query-version", "query-block", "query-pci", "query-tpm"):
    stream.write(json.dumps({"execute": command}).encode("utf-8") + b"\n")
    stream.flush()
    queries[command] = read_response(stream)

cpu_command = "query-cpu-model-expansion"
stream.write(
    json.dumps(
        {
            "execute": cpu_command,
            "arguments": {"type": "full", "model": {"name": cpu_model}},
        }
    ).encode("utf-8")
    + b"\n"
)
stream.flush()
queries[cpu_command] = read_response(stream)

rom_command = "query-option-roms"
rom_response = None
for attempt in range(8):
    stream.write(json.dumps({"execute": rom_command}).encode("utf-8") + b"\n")
    stream.flush()
    candidate = read_response(stream)
    returned = candidate.get("return")
    if returned not in (None, {}, [], ""):
        rom_response = candidate
        break
    if "error" in candidate:
        rom_command = "x-query-roms"
        continue
    time.sleep(2.0)
queries[rom_command] = rom_response if rom_response is not None else candidate

with open(out_path, "w", encoding="utf-8") as handle:
    json.dump(
        {
            "schema_version": "1.0",
            "capture_point": "QEMU_RUNNING_QMP",
            "captured_utc": datetime.datetime.now(datetime.timezone.utc).isoformat().replace("+00:00", "Z"),
            "transaction_id": transaction_id,
            "pid": pid,
            "transport": {"kind": "unix", "socket_path": sock_path},
            "queries": queries,
        },
        handle,
        indent=2,
    )

# Bounded periodic screendumps for terminal-outcome evidence while the guest
# runs. The VGA console is present even with -display none. The loop ends when
# the socket closes (QEMU exited) or after the exact declared transaction
# bound, including the full four-hour slow-TCG lane.
# A slow QMP response under TCG load skips that interval instead of ending the
# whole capture loop.
import os
screenshot_dir = os.path.join(os.path.dirname(out_path), "screenshots")
os.makedirs(screenshot_dir, exist_ok=True)
screenshot_interval_seconds = 15
screenshot_count = max(
    1,
    (timeout_seconds + screenshot_interval_seconds - 1) // screenshot_interval_seconds,
)
sock.settimeout(10.0)
for _ in range(screenshot_count):
    # End the capture promptly once the QEMU client exits; otherwise a
    # vanished peer would keep this loop sleeping for the full 15-minute
    # bound and stall the launcher's cleanup.
    try:
        os.kill(pid, 0)
    except OSError:
        break
    time.sleep(float(screenshot_interval_seconds))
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

qemu_wait_elapsed=0
runtime_health_failed=0
qemu_exited_before_timeout=0
qemu_runtime_bound_reached=0
: > "$runtime_health_log"
while (( qemu_wait_elapsed < timeout_seconds )); do
  if ! kill -0 "$qemu_pid" >/dev/null 2>&1; then
    qemu_exited_before_timeout=1
    break
  fi
  sleep 1
  (( qemu_wait_elapsed += 1 ))
  if ! kill -0 "$qemu_pid" >/dev/null 2>&1; then
    qemu_exited_before_timeout=1
    break
  fi
  if [[ "$windows_source_mode" == authenticated-smb ]] && (( qemu_wait_elapsed % 10 == 0 )); then
    runtime_health_state="PASS"
    runtime_health_reason="all-transaction-services-ready"
    if ! kill -0 "$capture_app_pid" >/dev/null 2>&1; then
      runtime_health_state="FAIL"
      runtime_health_reason="capture-app-exited"
    elif ! curl --fail --silent --max-time 5 "$health_url" >/dev/null 2>&1; then
      runtime_health_state="FAIL"
      runtime_health_reason="http-health-unavailable"
    elif ! proxydhcp_listener_ready; then
      runtime_health_state="FAIL"
      runtime_health_reason="proxydhcp-unavailable"
    elif ! tftp_listener_ready; then
      runtime_health_state="FAIL"
      runtime_health_reason="tftp-unavailable"
    elif ! /usr/bin/nc -G 3 -z "$server_address" 445 >/dev/null 2>&1; then
      runtime_health_state="FAIL"
      runtime_health_reason="authenticated-smb-unavailable"
    elif ! /usr/bin/nc -G 3 -z "$server_address" "$windows_smb_broker_port" >/dev/null 2>&1; then
      runtime_health_state="FAIL"
      runtime_health_reason="credential-broker-unavailable"
    elif ! protected_smb_app_health_ready "$protected_smb_app_health_file"; then
      runtime_health_state="FAIL"
      runtime_health_reason="app-smb-health-contradiction"
    fi
    print "$(date -u +%Y-%m-%dT%H:%M:%SZ) elapsed=$qemu_wait_elapsed state=$runtime_health_state reason=$runtime_health_reason" \
      >> "$runtime_health_log"
    if [[ "$runtime_health_state" == FAIL ]]; then
      runtime_health_failed=1
      transaction_failure_reason="authenticated SMB transaction health failed: $runtime_health_reason"
      break
    fi
  fi
done
if (( runtime_health_failed )); then
  print "runtime-health-failed: stopping owned QEMU client"
elif (( qemu_exited_before_timeout )); then
  print "qemu-exited-before-timeout"
else
  qemu_runtime_bound_reached=1
  print "timeout-reached: stopping owned QEMU client"
fi
guest_exit_contract_result="NOT_REQUIRED"
if (( require_guest_exit )); then
  if (( qemu_exited_before_timeout )); then
    guest_exit_contract_result="PASS"
  else
    guest_exit_contract_result="FAIL"
  fi
fi
transaction_event "qemu-terminal-boundary exited-before-timeout=$qemu_exited_before_timeout runtime-bound-reached=$qemu_runtime_bound_reached required=$require_guest_exit"
# Seal transaction-only cleanup before post-run validation in both cases. A
# guest shutdown or closed Cocoa window must not leave PXE listeners exposed
# until the original declared transaction deadline.
cleanup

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
if (( runtime_health_failed )); then
  print -u2 -- "q0-product-transaction: $transaction_failure_reason"
  exit 65
fi
/usr/bin/python3 - \
  "$evidence_root/qemu-runtime-qmp.json" "$evidence_root/qemu-effective-argv.json" \
  "$evidence_root/qmp-validation.json" "$transaction_id" "$qemu_pid" \
  "$qemu_bin" "$interface_name" "$client_mac" "$nic_rom_path" "$seabios_code" "$qmp_socket" \
  "$firmware" "$boot_transient" "$has_install_disk" "$display_mode" \
  "$ovmf_code" "$vars_copy" "$install_disk" "$local_source_iso" \
  "$guest_cpu_model" "$install_disk_controller" "$windows_source_mode" "$disk_device_arg" \
  "$windows_qemu_lane" "$tpm_socket" "$evidence_root/swtpm-effective-argv.json" \
  "$swtpm_bin" "$swtpm_pid" "$tpm_state_dir" <<'PYEOF'
import datetime
import json
import pathlib
import sys

(
    qmp_path,
    argv_path,
    output_path,
    transaction_id,
    qemu_pid,
    qemu_executable,
    interface_name,
    client_mac,
    nic_rom_path,
    seabios_path,
    qmp_socket_path,
    firmware,
    boot_transient_raw,
    has_install_disk_raw,
    display_mode,
    ovmf_code_path,
    ovmf_vars_runtime_path,
    install_disk_path,
    local_source_iso_path,
    guest_cpu_model,
    install_disk_controller,
    windows_source_mode,
    expected_install_device,
    windows_qemu_lane_raw,
    tpm_socket_path,
    swtpm_argv_path,
    swtpm_executable,
    swtpm_pid_raw,
    tpm_state_directory,
) = sys.argv[1:]
qemu_pid = int(qemu_pid)
boot_transient = boot_transient_raw == "1"
has_install_disk = has_install_disk_raw == "1"
windows_qemu_lane = windows_qemu_lane_raw == "1"
qmp = json.loads(pathlib.Path(qmp_path).read_text(encoding="utf-8"))
effective = json.loads(pathlib.Path(argv_path).read_text(encoding="utf-8"))
if qmp.get("capture_point") != "QEMU_RUNNING_QMP":
    raise SystemExit("QMP artifact has the wrong capture point")
if qmp.get("transaction_id") != transaction_id or qmp.get("pid") != qemu_pid:
    raise SystemExit("QMP artifact is not bound to the spawned transaction")
if effective.get("transaction_id") != transaction_id or effective.get("pid") != qemu_pid:
    raise SystemExit("effective argv artifact is not bound to the spawned transaction")
if qmp.get("transport") != {"kind": "unix", "socket_path": qmp_socket_path}:
    raise SystemExit("QMP artifact does not identify the effective Unix transport")
socket_path = pathlib.Path(qmp_socket_path)
if (
    socket_path.parent.parent != pathlib.Path("/private/tmp")
    or not socket_path.parent.name.startswith("pxe-q0-qmp.")
    or socket_path.name != "qmp.sock"
    or len(qmp_socket_path.encode("utf-8")) >= 104
):
    raise SystemExit("QMP socket path is outside the bounded macOS runtime contract")
queries = qmp.get("queries", {})
for required in ("query-status", "query-version", "query-block", "query-pci", "query-tpm", "query-cpu-model-expansion"):
    if required not in queries or "return" not in queries[required]:
        raise SystemExit("QMP artifact is missing a successful " + required)
status = queries["query-status"]["return"]
if status.get("status") != "running" or status.get("running") is not True:
    raise SystemExit("QMP query-status was not captured while the guest was running")

tpm_entries = queries["query-tpm"]["return"]
if windows_qemu_lane:
    if len(tpm_entries) != 1:
        raise SystemExit("Windows QMP state does not contain exactly one TPM")
    tpm = tpm_entries[0]
    tpm_options = tpm.get("options", {})
    if (
        tpm.get("id") != "tpm0"
        or tpm.get("model") != "tpm-crb"
        or tpm_options.get("type") != "emulator"
        or tpm_options.get("data", {}).get("chardev") != "chrtpm"
    ):
        raise SystemExit("Windows QMP state does not bind the declared TPM 2.0 CRB emulator")
    swtpm = json.loads(pathlib.Path(swtpm_argv_path).read_text(encoding="utf-8"))
    swtpm_pid = int(swtpm_pid_raw)
    if (
        swtpm.get("capture_point") != "TPM_EMULATOR_READY_PRE_QEMU"
        or swtpm.get("transaction_id") != transaction_id
        or swtpm.get("pid") != swtpm_pid
        or swtpm.get("executable") != swtpm_executable
        or swtpm.get("socket_path") != tpm_socket_path
        or swtpm.get("state_directory") != tpm_state_directory
    ):
        raise SystemExit("swtpm spawn evidence is not bound to the QEMU transaction")
    swtpm_argv = swtpm.get("argv")
    if not isinstance(swtpm_argv, list) or not swtpm_argv or swtpm_argv[0] != swtpm_executable:
        raise SystemExit("swtpm spawn evidence has an invalid effective argv")
    tpm_socket = pathlib.Path(tpm_socket_path)
    if (
        tpm_socket.parent.parent != pathlib.Path("/private/tmp")
        or not tpm_socket.parent.name.startswith("pxe-q0-tpm.")
        or tpm_socket.name != "swtpm.sock"
        or len(tpm_socket_path.encode("utf-8")) >= 104
    ):
        raise SystemExit("TPM socket path is outside the bounded macOS runtime contract")
else:
    if tpm_entries:
        raise SystemExit("non-Windows QMP state unexpectedly contains a TPM")

argv = effective.get("argv")
if not isinstance(argv, list) or not argv or argv[0] != qemu_executable:
    raise SystemExit("effective QEMU argv does not start with the measured executable")


def flag_values(flag):
    values = []
    for index, value in enumerate(argv):
        if value == flag:
            if index + 1 >= len(argv):
                raise SystemExit("effective QEMU argv ends after " + flag)
            values.append(argv[index + 1])
    return values


for prohibited in ("-kernel", "-initrd", "-append", "-cdrom", "-shim"):
    if prohibited in argv:
        raise SystemExit("effective QEMU argv contains prohibited host shortcut " + prohibited)
semantic_argv = " ".join(argv).lower()
for prohibited_fragment in (
    "tftp=",
    "bootfile=",
    "if=floppy",
    "guest-loader",
):
    if prohibited_fragment in semantic_argv:
        raise SystemExit("effective QEMU argv contains prohibited shortcut " + prohibited_fragment)
if "media=cdrom" in semantic_argv:
    if not local_source_iso_path:
        raise SystemExit("effective QEMU argv contains an undeclared CD source")
    expected_local_source_drive = (
        "if=ide,format=raw,media=cdrom,readonly=on,file=" + local_source_iso_path
    )
    if expected_local_source_drive not in flag_values("-drive"):
        raise SystemExit("effective QEMU argv does not bind the exact read-only local ISO source")

if flag_values("-machine") != ["q35,accel=tcg"]:
    raise SystemExit("effective QEMU argv does not bind q35 TCG")
if flag_values("-cpu") != [guest_cpu_model]:
    raise SystemExit("effective QEMU argv does not bind the declared CPU model")
cpu_expansion = queries["query-cpu-model-expansion"]["return"].get("model", {})
cpu_props = cpu_expansion.get("props", {})
if windows_source_mode in {"local", "authenticated-smb"}:
    if guest_cpu_model != "max":
        raise SystemExit("Windows transaction does not bind the qualified TCG CPU model")
    missing_cpu_features = [
        name for name in ("sse4.2", "popcnt")
        if cpu_props.get(name) is not True
    ]
    if missing_cpu_features:
        raise SystemExit(
            "Windows CPU model omits required WinPE instructions: "
            + ", ".join(missing_cpu_features)
        )
if flag_values("-netdev") != ["vmnet-bridged,id=net0,ifname=" + interface_name]:
    raise SystemExit("effective QEMU argv does not bind the approved bridged interface")
if "-nic" in argv:
    raise SystemExit("effective QEMU argv contains an undeclared implicit NIC backend")
if flag_values("-qmp") != ["unix:" + qmp_socket_path + ",server=on,wait=off"]:
    raise SystemExit("effective QEMU argv does not bind the retained QMP transport")
if flag_values("-display") != [display_mode]:
    raise SystemExit("effective QEMU argv does not bind the declared display mode")
if display_mode == "none" and "-nographic" not in argv:
    raise SystemExit("headless display is missing -nographic")
if display_mode == "cocoa" and "-nographic" in argv:
    raise SystemExit("Cocoa display is mixed with -nographic")

device_values = flag_values("-device")
if windows_qemu_lane:
    if flag_values("-chardev") != ["socket,id=chrtpm,path=" + tpm_socket_path]:
        raise SystemExit("Windows QEMU argv does not bind the private TPM socket")
    if flag_values("-tpmdev") != ["emulator,id=tpm0,chardev=chrtpm"]:
        raise SystemExit("Windows QEMU argv does not bind the TPM emulator backend")
    if device_values.count("tpm-crb,tpmdev=tpm0") != 1:
        raise SystemExit("Windows QEMU argv does not contain exactly one TPM 2.0 CRB device")
else:
    if flag_values("-chardev") or flag_values("-tpmdev") or any(value.startswith("tpm-") for value in device_values):
        raise SystemExit("non-Windows QEMU argv unexpectedly contains a TPM device")
nic_devices = [
    value
    for value in device_values
    if "netdev=net0" in value and "mac=" + client_mac in value
]
if len(nic_devices) != 1:
    raise SystemExit("effective QEMU argv does not contain exactly one declared NIC")
nic_device = nic_devices[0]
if nic_rom_path and "romfile=" + nic_rom_path not in nic_device:
    raise SystemExit("effective QEMU NIC argument does not bind the measured option ROM")
if nic_device.startswith("e1000,"):
    nic_model = "e1000"
    expected_pci_vendor = 0x8086
    expected_pci_device = 0x100E
elif nic_device.startswith("virtio-net-pci,"):
    nic_model = "virtio-net-pci"
    expected_pci_vendor = 0x1AF4
    expected_pci_device = 0x1000
elif nic_device.startswith("e1000e,"):
    nic_model = "e1000e"
    expected_pci_vendor = 0x8086
    expected_pci_device = 0x10D3
else:
    raise SystemExit("effective QEMU argv contains an unsupported NIC model")
if firmware == "seabios" and nic_model != "e1000":
    raise SystemExit("SeaBIOS transaction does not use the declared e1000 NIC")

boot_values = flag_values("-boot")
if boot_transient:
    if boot_values != ["once=n"]:
        raise SystemExit("transient transaction does not use exactly -boot once=n")
    if any("bootindex=" in value for value in argv):
        raise SystemExit("transient transaction mixes -boot once=n with a device bootindex")
else:
    if boot_values:
        raise SystemExit("acquisition-only transaction unexpectedly uses -boot order/once")
    if "bootindex=1" not in nic_device:
        raise SystemExit("acquisition-only NIC is missing bootindex=1")

drive_values = flag_values("-drive")
expected_install_drive = (
    "if=none,id=install,format=raw,file=" + install_disk_path + ",cache=unsafe"
)
if has_install_disk:
    if not boot_transient:
        raise SystemExit("install transaction does not use transient network priority")
    if not install_disk_path:
        raise SystemExit("install transaction has no retained target disk path")
    if expected_install_drive not in drive_values:
        raise SystemExit("effective QEMU argv does not bind the retained install disk")
    if expected_install_device not in device_values:
        raise SystemExit("effective QEMU argv does not bind the declared install-disk device")
    if windows_source_mode in {"local", "authenticated-smb"}:
        if install_disk_controller != "nvme" or not expected_install_device.startswith("nvme,drive=install,"):
            raise SystemExit("Windows transaction does not use the inbox-supported NVMe install disk")
else:
    if any("id=install" in value or "drive=install" in value for value in argv):
        raise SystemExit("diskless acquisition unexpectedly contains an install disk")

if firmware == "seabios":
    if flag_values("-bios") != [seabios_path]:
        raise SystemExit("effective QEMU argv does not bind the measured SeaBIOS image")
    if any("if=pflash" in value for value in drive_values):
        raise SystemExit("SeaBIOS transaction unexpectedly contains pflash firmware")
elif firmware == "uefi":
    if "-bios" in argv:
        raise SystemExit("UEFI transaction unexpectedly contains -bios")
    expected_code_drive = (
        "if=pflash,format=raw,file=" + ovmf_code_path + ",readonly=on"
    )
    expected_vars_drive = "if=pflash,format=raw,file=" + ovmf_vars_runtime_path
    if expected_code_drive not in drive_values or expected_vars_drive not in drive_values:
        raise SystemExit("effective QEMU argv does not bind the exact OVMF CODE/VARS pair")
else:
    raise SystemExit("unsupported firmware classification " + firmware)

pci_buses = queries["query-pci"]["return"]
pci_devices = [
    device
    for bus in pci_buses
    for device in bus.get("devices", [])
]
if not any(
    device.get("class_info", {}).get("desc") == "Ethernet controller"
    and device.get("id", {}).get("vendor") == expected_pci_vendor
    and device.get("id", {}).get("device") == expected_pci_device
    for device in pci_devices
):
    raise SystemExit("QMP PCI state does not contain the configured " + nic_model + " NIC")

block_devices = queries["query-block"]["return"]
block_files = []
for block in block_devices:
    inserted = block.get("inserted")
    if block.get("removable") and inserted:
        filename = inserted.get("file")
        if not filename:
            filename = inserted.get("image", {}).get("filename")
        if not local_source_iso_path or filename != local_source_iso_path:
            raise SystemExit("QMP block state contains undeclared removable media")
    if not isinstance(inserted, dict):
        continue
    filename = inserted.get("file")
    if not filename:
        filename = inserted.get("image", {}).get("filename")
    if filename:
        block_files.append(filename)
if firmware == "uefi":
    if ovmf_code_path not in block_files or ovmf_vars_runtime_path not in block_files:
        raise SystemExit("QMP block state does not bind the exact OVMF CODE/VARS pair")
if has_install_disk and install_disk_path not in block_files:
    raise SystemExit("QMP block state does not bind the retained install disk")
if local_source_iso_path and local_source_iso_path not in block_files:
    raise SystemExit("QMP block state does not bind the exact local ISO source")

rom_queries = [name for name in ("query-option-roms", "x-query-roms") if name in queries]
if len(rom_queries) != 1 or "return" not in queries[rom_queries[0]]:
    raise SystemExit("QMP artifact does not retain a successful firmware ROM query")
rom_state = json.dumps(queries[rom_queries[0]]["return"], sort_keys=True)
if firmware == "seabios" and pathlib.Path(seabios_path).name not in rom_state:
    raise SystemExit("QMP firmware ROM map does not identify the selected SeaBIOS image")

for required in ("netdev=net0", "mac=" + client_mac):
    if required not in nic_device:
        raise SystemExit("effective QEMU NIC argument is missing " + required)

record = {
    "schema_version": "1.0",
    "validated_utc": datetime.datetime.now(datetime.timezone.utc).isoformat().replace("+00:00", "Z"),
    "transaction_id": transaction_id,
    "pid": qemu_pid,
    "firmware": firmware,
    "query_status": status,
    "required_qmp_queries": ["query-status", "query-version", "query-block", "query-pci", "query-tpm", "query-cpu-model-expansion", rom_queries[0]],
    "cpu": {
        "model": guest_cpu_model,
        "sse4_2": cpu_props.get("sse4.2"),
        "popcnt": cpu_props.get("popcnt"),
    },
    "tpm": {
        "required": windows_qemu_lane,
        "model": "tpm-crb" if windows_qemu_lane else None,
        "backend": "swtpm-tpm2" if windows_qemu_lane else None,
        "qmp_state": tpm_entries[0] if windows_qemu_lane else None,
        "runtime_socket_path": tpm_socket_path if windows_qemu_lane else None,
        "state_directory": tpm_state_directory if windows_qemu_lane else None,
    },
    "nic": {
        "model": nic_model,
        "pci_vendor": f"{expected_pci_vendor:04x}",
        "pci_device": f"{expected_pci_device:04x}",
        "rom_path": nic_rom_path or None,
        "bootindex": None if boot_transient else 1,
    },
    "boot_priority": {
        "mode": "TRANSIENT" if boot_transient else "PERSISTENT_NIC",
        "mechanism": "-boot once=n" if boot_transient else "NIC bootindex=1",
        "device_bootindex_present": any("bootindex=" in value for value in argv),
    },
    "destination_disk": install_disk_path if has_install_disk else None,
    "destination_disk_controller": install_disk_controller if has_install_disk else None,
    "destination_disk_device": expected_install_device if has_install_disk else None,
    "local_source_iso_path": local_source_iso_path or None,
    "display_mode": display_mode,
    "seabios_rom_name": pathlib.Path(seabios_path).name if firmware == "seabios" else None,
    "ovmf_code_path": ovmf_code_path if firmware == "uefi" else None,
    "ovmf_vars_runtime_path": ovmf_vars_runtime_path if firmware == "uefi" else None,
    "qmp_transport": qmp["transport"],
    "qmp_socket_path_byte_count": len(qmp_socket_path.encode("utf-8")),
    "effective_argv_fail_closed": True,
    "direct_host_shortcut_present": False,
}
pathlib.Path(output_path).write_text(
    json.dumps(record, indent=2, sort_keys=True) + "\n",
    encoding="utf-8",
)
PYEOF
if ! /usr/bin/grep -q '^transaction-cleanup-result: PASS$' "$cleanup_log"; then
  print -u2 -- "q0-product-transaction: transaction-owned process/listener cleanup did not pass"
  exit 65
fi
print "qemu-exit-status: $qemu_status" >> "$manifest"
print "guest-exit-required: $require_guest_exit" >> "$manifest"
print "qemu-exited-before-timeout: $qemu_exited_before_timeout" >> "$manifest"
print "qemu-runtime-bound-reached: $qemu_runtime_bound_reached" >> "$manifest"
print "guest-exit-contract-result: $guest_exit_contract_result" >> "$manifest"
print "qmp-validation: $evidence_root/qmp-validation.json" >> "$manifest"
print "qmp-validation-sha256: $(shasum -a 256 "$evidence_root/qmp-validation.json" | awk '{print $1}')" >> "$manifest"
transaction_completed_utc="$(date -u)"
print "transaction-completed-utc: $transaction_completed_utc" >> "$manifest"
print "evidence-owner-handoff: uid=$capture_console_uid gid=$capture_console_gid root=$evidence_root" >> "$cleanup_log"
/usr/sbin/chown -R "$capture_console_uid:$capture_console_gid" "$evidence_root" || \
  fail "could not hand the exact evidence root back to the console user"
if (( require_guest_exit && ! qemu_exited_before_timeout )); then
  transaction_event "guest-exit-contract-result state=FAIL cleanup=complete"
  print -u2 -- "q0-product-transaction: the required guest/QEMU exit was not observed before the declared runtime bound; cleanup completed and the lane is not a PASS"
  exit 65
fi
transaction_event "guest-exit-contract-result state=$guest_exit_contract_result cleanup=complete"
print "transaction-finished: $transaction_completed_utc"
