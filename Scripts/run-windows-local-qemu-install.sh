#!/bin/zsh
set -euo pipefail

# Pass 07 local-media lane. This is the Rufus-style route: the ISO and the
# profile-bound Autounattend.xml are delivered from a private local seed disk,
# and the guest has no network device. It deliberately does not qualify the
# authenticated SMB/Q2 route.

iso_path=""
seed_dir=""
mode=""
evidence_root=""
disk_file=""
profile_id=""
memory_mb="20480"
smp_count="4"
timeout_seconds="14400"
qemu_bin="${PXE_WINDOWS_QEMU:-qemu-system-x86_64}"
qemu_img_bin="${PXE_WINDOWS_QEMU_IMG:-qemu-img}"
ovmf_code=""
ovmf_vars=""
original_argv=("$@")

usage() {
  cat <<'EOF'
Usage:
  run-windows-local-qemu-install.sh [options]

Required:
  --iso <path>             Qualified Windows ISO
  --seed-dir <directory>  Private seed directory containing Autounattend.xml
  --mode <attended|unattended>

Options:
  --root <directory>       Fresh retained evidence root
  --disk-file <path>       Existing raw disk to resume; otherwise create one
  --profile <uuid>         Profile UUID to bind into the evidence manifest
  --memory <MiB>           Guest RAM, 512..20480 (default: 20480)
  --smp <count>            Guest vCPU count, 1..8 (default: 4)
  --timeout <seconds>      Bounded runtime, 5..14400 (default: 14400)
  --qemu <path>            QEMU executable
  --qemu-img <path>        qemu-img executable
  --ovmf-code <path>       OVMF_CODE firmware image
  --ovmf-vars <path>       OVMF_VARS template
  --help                   Show this help

Attended mode opens a Cocoa window with an explicit standard VGA device.
Unattended mode is headless but keeps the same VGA device for a deterministic
guest configuration. Both modes use -net none and never use SMB.
EOF
}

fail() {
  print -u2 -- "windows-local-qemu-install: $*"
  exit 64
}

while (($#)); do
  case "$1" in
    --iso) iso_path="${2:?missing ISO path}"; shift 2 ;;
    --seed-dir) seed_dir="${2:?missing seed directory}"; shift 2 ;;
    --mode) mode="${2:?missing mode}"; shift 2 ;;
    --root) evidence_root="${2:?missing evidence root}"; shift 2 ;;
    --disk-file) disk_file="${2:?missing disk path}"; shift 2 ;;
    --profile) profile_id="${2:?missing profile UUID}"; shift 2 ;;
    --memory) memory_mb="${2:?missing memory}"; shift 2 ;;
    --smp) smp_count="${2:?missing vCPU count}"; shift 2 ;;
    --timeout) timeout_seconds="${2:?missing timeout}"; shift 2 ;;
    --qemu) qemu_bin="${2:?missing QEMU path}"; shift 2 ;;
    --qemu-img) qemu_img_bin="${2:?missing qemu-img path}"; shift 2 ;;
    --ovmf-code) ovmf_code="${2:?missing OVMF code path}"; shift 2 ;;
    --ovmf-vars) ovmf_vars="${2:?missing OVMF vars path}"; shift 2 ;;
    --help|-h) usage; exit 0 ;;
    *) usage; fail "unknown option: $1" ;;
  esac
done

[[ -n "$iso_path" ]] || fail "--iso is required"
[[ -n "$seed_dir" ]] || fail "--seed-dir is required"
[[ "$mode" == attended || "$mode" == unattended ]] || fail "--mode must be attended or unattended"
[[ -f "$iso_path" ]] || fail "ISO not found: $iso_path"
[[ -d "$seed_dir" ]] || fail "seed directory not found: $seed_dir"
[[ -f "$seed_dir/Autounattend.xml" ]] || fail "seed directory must contain Autounattend.xml"
[[ "$memory_mb" =~ '^[0-9]+$' ]] && (( memory_mb >= 512 && memory_mb <= 20480 )) || fail "memory must be 512..20480 MiB"
[[ "$smp_count" =~ '^[0-9]+$' ]] && (( smp_count >= 1 && smp_count <= 8 )) || fail "smp must be 1..8"
[[ "$timeout_seconds" =~ '^[0-9]+$' ]] && (( timeout_seconds >= 5 && timeout_seconds <= 14400 )) || fail "timeout must be 5..14400 seconds"
if [[ -n "$profile_id" ]]; then
  [[ "$profile_id" =~ '^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$' ]] || fail "profile must be a UUID"
fi

command -v shasum >/dev/null || fail "shasum is required"
command -v awk >/dev/null || fail "awk is required"
command -v ps >/dev/null || fail "ps is required"
command -v "$qemu_bin" >/dev/null 2>&1 || fail "QEMU executable not found: $qemu_bin"
command -v "$qemu_img_bin" >/dev/null 2>&1 || fail "qemu-img executable not found: $qemu_img_bin"
qemu_bin="$(command -v "$qemu_bin")"
qemu_img_bin="$(command -v "$qemu_img_bin")"
qemu_bin="${qemu_bin:A}"
qemu_img_bin="${qemu_img_bin:A}"
[[ -n "$ovmf_code" && -f "$ovmf_code" ]] || fail "--ovmf-code must name an existing OVMF_CODE image"
[[ -n "$ovmf_vars" && -f "$ovmf_vars" ]] || fail "--ovmf-vars must name an existing OVMF_VARS template"

iso_path="${iso_path:A}"
seed_dir="${seed_dir:A}"
ovmf_code="${ovmf_code:A}"
ovmf_vars="${ovmf_vars:A}"
if [[ -z "$evidence_root" ]]; then
  evidence_root="/Users/terry/Documents/PXE-Evidence/$(date -u +%Y-%m-%d)/pass07-windows-${mode}-local-$(date -u +%Y%m%dT%H%M%SZ)"
fi
[[ ! -e "$evidence_root" ]] || fail "evidence root already exists: $evidence_root"
mkdir -p "$evidence_root"
evidence_root="${evidence_root:A}"

if [[ -z "$disk_file" ]]; then
  disk_file="$evidence_root/windows-install.raw"
  "$qemu_img_bin" create -f raw "$disk_file" 60G > "$evidence_root/disk-create.log"
else
  [[ -f "$disk_file" ]] || fail "existing disk file not found: $disk_file"
  disk_file="${disk_file:A}"
fi

vars_runtime="$evidence_root/OVMF_VARS.fd"
cp "$ovmf_vars" "$vars_runtime"
chmod 600 "$vars_runtime" "$disk_file"
serial_log="$evidence_root/serial.log"
qemu_log="$evidence_root/qemu-console.log"
qmp_socket="$evidence_root/qmp.sock"
outcome_file="$evidence_root/outcome.txt"

{
  print "route=pass07-windows-local-rufus-style"
  print "mode=$mode"
  print "display=$([[ "$mode" == attended ]] && print cocoa || print none)"
  print "vga=std"
  print "network=none"
  print "smb=not-required-local-source"
  print "memory_mib=$memory_mb"
  print "smp=$smp_count"
  print "timeout_seconds=$timeout_seconds"
  print "profile_id=${profile_id:-UNBOUND_OPERATOR_MUST_BIND}"
  print "qemu=$qemu_bin"
  print "qemu_sha256=$(shasum -a 256 "$qemu_bin" | awk '{print $1}')"
  print "qemu_img=$qemu_img_bin"
  print "iso=$iso_path"
  print "iso_sha256=$(shasum -a 256 "$iso_path" | awk '{print $1}')"
  print "seed_dir=$seed_dir"
  print "autounattend_sha256=$(shasum -a 256 "$seed_dir/Autounattend.xml" | awk '{print $1}')"
  print "ovmf_code=$ovmf_code"
  print "ovmf_code_sha256=$(shasum -a 256 "$ovmf_code" | awk '{print $1}')"
  print "ovmf_vars_template=$ovmf_vars"
  print "ovmf_vars_template_sha256=$(shasum -a 256 "$ovmf_vars" | awk '{print $1}')"
  print "disk=$disk_file"
  print "disk_size_bytes=$(stat -f '%z' "$disk_file")"
  print "argv=$0 ${original_argv[*]}"
} > "$evidence_root/transaction-identity.txt"

qemu_args=(
  -name "pxease-windows-$mode"
  -machine q35,accel=tcg
  -m "$memory_mb"
  -smp "$smp_count"
  -drive "if=pflash,format=raw,readonly=on,file=$ovmf_code"
  -drive "if=pflash,format=raw,file=$vars_runtime"
  -cdrom "$iso_path"
  -drive "file=$disk_file,format=raw,if=virtio"
  -drive "file=fat:rw:$seed_dir,format=raw,if=none,id=seed"
  -device usb-storage,drive=seed
  -boot order=d
  -vga std
  -net none
  -qmp "unix:$qmp_socket,server=on,wait=off"
  -serial "file:$serial_log"
)
if [[ "$mode" == attended ]]; then
  qemu_args+=( -display cocoa )
else
  qemu_args+=( -display none )
fi

{
  print "qemu_command=$qemu_bin ${qemu_args[*]}"
  print "started_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
} > "$evidence_root/qemu-invocation.txt"

"$qemu_bin" "${qemu_args[@]}" > "$qemu_log" 2>&1 &
qemu_pid=$!
print "qemu_pid=$qemu_pid" >> "$evidence_root/qemu-invocation.txt"

started_epoch="$(date +%s)"
while :; do
  if ! kill -0 "$qemu_pid" 2>/dev/null; then
    break
  fi
  qemu_state="$(ps -p "$qemu_pid" -o state= 2>/dev/null || true)"
  if [[ "$qemu_state" == *Z* ]]; then
    break
  fi
  now_epoch="$(date +%s)"
  elapsed=$(( now_epoch - started_epoch ))
  if (( elapsed >= timeout_seconds )); then
    kill -TERM "$qemu_pid" 2>/dev/null || true
    sleep 2
    kill -KILL "$qemu_pid" 2>/dev/null || true
    wait "$qemu_pid" 2>/dev/null || true
    print "outcome=TIMEOUT_BOUND_${timeout_seconds}s" > "$outcome_file"
    print "qemu_exit=timeout" >> "$outcome_file"
    exit 124
  fi
  sleep 5
done

set +e
wait "$qemu_pid"
qemu_status=$?
set -e
print "outcome=QEMU_EXITED" > "$outcome_file"
print "qemu_exit_status=$qemu_status" >> "$outcome_file"
print "finished_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$outcome_file"
print "disk_size_bytes=$(stat -f '%z' "$disk_file")" >> "$outcome_file"
exit "$qemu_status"
