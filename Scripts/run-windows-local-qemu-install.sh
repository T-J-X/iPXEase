#!/bin/zsh
set -euo pipefail

# Pass 07 local Windows source lane.
#
# This filename is retained for the Pass 07 handover, but the old local-media
# implementation is intentionally gone. Windows boots through the product's
# canonical bridged iPXE transaction. The ISO is attached read-only as the
# WinPE/Setup source after iPXE delivery; it is never the boot device. The
# profile-bound unattended payload is published over the same iPXE/HTTP route;
# no FAT seed disk, USB controller, or SMB session is created here.

project_root="${0:A:h:h}"
product_launcher="$project_root/Scripts/run-q0-product-transaction.sh"

iso_path=""
mode=""
evidence_root=""
disk_file=""
profile_id=""
image_id="B6F0B93D-374A-4E28-B4AF-5C02B5B1B49B"
interface_name="${PXE_WINDOWS_LOCAL_INTERFACE:-en7}"
server_address="${PXE_WINDOWS_LOCAL_SERVER:-192.168.68.107}"
http_port="${PXE_WINDOWS_LOCAL_HTTP_PORT:-9090}"
client_mac="${PXE_WINDOWS_LOCAL_MAC:-}"
memory_mb="20480"
smp_count="4"
disk_mb="61440"
timeout_seconds="14400"
qemu_bin="${PXE_WINDOWS_QEMU:-/opt/homebrew/bin/qemu-system-x86_64}"
qemu_img_bin="${PXE_WINDOWS_QEMU_IMG:-}"
ovmf_code=""
ovmf_vars=""
capture_app="/Applications/PXE Studio.app"
legacy_seed_dir=""
accepted_ovmf_code_sha256="b44425a582c7ca4f92662942c63d4ed94cbb365d04f62b7428e048cc88cfc22d"
accepted_ovmf_vars_sha256="5d2ac383371b408398accee7ec27c8c09ea5b74a0de0ceea6513388b15be5d1e"

usage() {
  cat <<'EOF'
Usage:
  run-windows-local-qemu-install.sh [options]

Required:
  --iso <path>             Exact local Windows ISO source
  --mode <attended|unattended>
  --profile <uuid>         Exact profile whose payload is published by iPXE

Options:
  --image <uuid>           Windows image UUID (default: B6F0B93D-374A-4E28-B4AF-5C02B5B1B49B)
  --interface <name>       Bridged PXE interface (default: en7)
  --server <ipv4>          PXEase server address (default: 192.168.68.107)
  --http-port <port>       PXEase HTTP port (default: 9090)
  --mac <mac>              Fresh QEMU client MAC; generated if omitted
  --root <directory>       Fresh retained evidence root
  --disk <MiB>             Install disk size (default: 61440)
  --disk-file <path>       Existing raw install disk to resume
  --memory <MiB>            Guest RAM (default: 20480)
  --smp <count>             Guest vCPU count (default: 4)
  --timeout <seconds>       Bounded runtime (default: 14400)
  --qemu <path>             QEMU executable
  --qemu-img <path>         Accepted for old invocations; not used by the iPXE launcher
  --capture-app <path>      Paired PXEase app (default: /Applications/PXE Studio.app)
  --ovmf-code <path>        Accepted OVMF_CODE_4M image
  --ovmf-vars <path>        Accepted OVMF_VARS_4M template
  --seed-dir <directory>    Rejected legacy USB option; omit it
  --help                    Show this help

Attended mode uses Cocoa and standard VGA. Unattended mode uses a headless
display with the same VGA device. Both modes boot the NIC through iPXE first,
then use the read-only local ISO as the Windows Setup source. Neither mode
uses SMB or a USB/FAT seed.
EOF
}

fail() {
  print -u2 -- "windows-local-qemu-install: $*"
  exit 64
}

fresh_mac() {
  local bytes=($(od -An -N3 -tu1 /dev/urandom))
  (( ${#bytes} == 3 )) || fail "could not generate a fresh client MAC"
  printf '52:54:00:%02x:%02x:%02x' "$bytes[1]" "$bytes[2]" "$bytes[3]"
}

while (($#)); do
  case "$1" in
    --iso) iso_path="${2:?missing ISO path}"; shift 2 ;;
    --mode) mode="${2:?missing mode}"; shift 2 ;;
    --profile) profile_id="${2:?missing profile UUID}"; shift 2 ;;
    --image) image_id="${2:?missing image UUID}"; shift 2 ;;
    --interface) interface_name="${2:?missing interface}"; shift 2 ;;
    --server) server_address="${2:?missing server}"; shift 2 ;;
    --http-port) http_port="${2:?missing HTTP port}"; shift 2 ;;
    --mac) client_mac="${2:?missing MAC}"; shift 2 ;;
    --root) evidence_root="${2:?missing evidence root}"; shift 2 ;;
    --disk) disk_mb="${2:?missing disk size}"; shift 2 ;;
    --disk-file) disk_file="${2:?missing disk path}"; shift 2 ;;
    --memory) memory_mb="${2:?missing memory}"; shift 2 ;;
    --smp) smp_count="${2:?missing vCPU count}"; shift 2 ;;
    --timeout) timeout_seconds="${2:?missing timeout}"; shift 2 ;;
    --qemu) qemu_bin="${2:?missing QEMU path}"; shift 2 ;;
    --qemu-img) qemu_img_bin="${2:?missing qemu-img path}"; shift 2 ;;
    --capture-app) capture_app="${2:?missing capture app path}"; shift 2 ;;
    --ovmf-code) ovmf_code="${2:?missing OVMF code path}"; shift 2 ;;
    --ovmf-vars) ovmf_vars="${2:?missing OVMF vars path}"; shift 2 ;;
    --seed-dir) legacy_seed_dir="${2:?missing seed directory}"; shift 2 ;;
    --help|-h) usage; exit 0 ;;
    *) usage; fail "unknown option: $1" ;;
  esac
done

[[ -n "$iso_path" ]] || fail "--iso is required"
[[ "$mode" == attended || "$mode" == unattended ]] || fail "--mode must be attended or unattended"
[[ -n "$profile_id" ]] || fail "--profile is required so iPXE can publish the exact profile payload"
[[ -x "$product_launcher" ]] || fail "canonical product launcher not found: $product_launcher"
[[ -f "$iso_path" ]] || fail "ISO not found: $iso_path"
[[ -z "$legacy_seed_dir" ]] || fail "--seed-dir is obsolete: the profile-bound payload is delivered by iPXE; no USB/FAT seed is used"
[[ "$memory_mb" =~ '^[0-9]+$' ]] && (( memory_mb >= 512 && memory_mb <= 20480 )) || fail "memory must be 512..20480 MiB"
[[ "$smp_count" =~ '^[0-9]+$' ]] && (( smp_count >= 1 && smp_count <= 8 )) || fail "smp must be 1..8"
[[ "$disk_mb" =~ '^[0-9]+$' ]] && (( disk_mb >= 0 && disk_mb <= 262144 )) || fail "disk must be 0..262144 MiB"
[[ "$timeout_seconds" =~ '^[0-9]+$' ]] && (( timeout_seconds >= 5 && timeout_seconds <= 14400 )) || fail "timeout must be 5..14400 seconds"
[[ "$profile_id" =~ '^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$' ]] || fail "profile must be a UUID"
[[ "$image_id" =~ '^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$' ]] || fail "image must be a UUID"
[[ -n "$client_mac" ]] || client_mac="$(fresh_mac)"

iso_path="${iso_path:A}"
[[ -n "$disk_file" ]] && disk_file="${disk_file:A}"
iso_sha256="$(shasum -a 256 "$iso_path" | awk '{print $1}')"
if [[ -n "$ovmf_code" || -n "$ovmf_vars" ]]; then
  [[ -n "$ovmf_code" && -n "$ovmf_vars" ]] || fail "--ovmf-code and --ovmf-vars must be supplied together"
  [[ -f "$ovmf_code" && -f "$ovmf_vars" ]] || fail "the supplied OVMF pair is incomplete"
  [[ "$(shasum -a 256 "$ovmf_code" | awk '{print $1}')" == "$accepted_ovmf_code_sha256" ]] || \
    fail "OVMF_CODE is not the accepted hash-bound Pass 05 fixture"
  [[ "$(shasum -a 256 "$ovmf_vars" | awk '{print $1}')" == "$accepted_ovmf_vars_sha256" ]] || \
    fail "OVMF_VARS is not the accepted hash-bound Pass 05 fixture"
fi

args=(
  --interface "$interface_name"
  --server "$server_address"
  --http-port "$http_port"
  --mac "$client_mac"
  --firmware uefi
  --profile "$profile_id"
  --display "$([[ "$mode" == attended ]] && print cocoa || print none)"
  --timeout "$timeout_seconds"
  --memory "$memory_mb"
  --smp "$smp_count"
  --disk "$disk_mb"
  --capture-image "$image_id"
  --capture-duration "$timeout_seconds"
  --capture-app "$capture_app"
  --source-mode local
  --local-source-iso "$iso_path"
  --local-source-sha256 "$iso_sha256"
)
[[ -z "$evidence_root" ]] || args+=(--root "$evidence_root")
[[ -z "$disk_file" ]] || args+=(--disk-file "$disk_file")
[[ -z "$qemu_bin" ]] || args+=(--qemu "$qemu_bin")
[[ -z "$ovmf_code" ]] || args+=(--ovmf-code "$ovmf_code")
[[ -z "$ovmf_vars" ]] || args+=(--ovmf-vars "$ovmf_vars")

print "windows-local-qemu-install: iPXE transport selected"
print "windows-local-qemu-install: source=read-only-local-ISO"
print "windows-local-qemu-install: smb=not-required"
print "windows-local-qemu-install: USB/FAT seed=not-attached"
print "windows-local-qemu-install: client-mac=$client_mac"
exec "$product_launcher" "${args[@]}"
