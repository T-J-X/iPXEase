#!/bin/zsh
set -euo pipefail

project_repo="$(cd "${0:A:h}/.." && pwd)"
timestamp_utc="$(date -u +%Y%m%dT%H%M%SZ)"
evidence_base="${PXE_Q0_EVIDENCE_BASE:-/Users/terry/Documents/PXE-Evidence}"
evidence_root="${PXE_Q0_EVIDENCE_ROOT:-$evidence_base/$(date -u +%Y-%m-%d)/q0-vm-readiness-$timestamp_utc}"
log_dir="$evidence_root/logs"
run_iso_smoke=0
run_vmnet_probe=1

timeout_vmnet="${PXE_Q0_TIMEOUT_VMNET:-6}"
timeout_seabios="${PXE_Q0_TIMEOUT_SEABIOS:-10}"
timeout_ovmf="${PXE_Q0_TIMEOUT_OVMF:-10}"
timeout_smoke="${PXE_Q0_TIMEOUT_ISO_SMOKE:-18}"
host_interface="${PXE_Q0_INTERFACE:-en7}"

if [[ ! "$host_interface" =~ '^[A-Za-z0-9._-]+$' ]]; then
  echo "PXE_Q0_INTERFACE contains unsafe characters: $host_interface" >&2
  exit 64
fi

iso_path="/Users/terry/Documents/ISOS/ubuntu-24.04.4-desktop-amd64.iso"
default_ovmf_code="/opt/homebrew/share/qemu/edk2-x86_64-code.fd"
[[ -f "$default_ovmf_code" ]] || default_ovmf_code="/opt/homebrew/share/qemu/edk2-i386-code.fd"
default_ovmf_vars="/opt/homebrew/share/qemu/edk2-x86_64-vars.fd"
[[ -f "$default_ovmf_vars" ]] || default_ovmf_vars="/opt/homebrew/share/qemu/edk2-i386-vars.fd"
ovmf_code="${PXE_Q0_OVMF_CODE:-$default_ovmf_code}"
ovmf_vars="${PXE_Q0_OVMF_VARS:-$default_ovmf_vars}"

usage() {
  cat <<'EOF_USAGE'
Usage:
  run-q0-vm-readiness.sh [options]

Options:
  --iso-smoke             Add q0 user-net ISO smoke probes (SeaBIOS + OVMF with -boot d -cdrom).
  --no-vmnet              Skip vmnet-bridged probe.
  --vmnet-timeout <sec>   Override vmnet probe timeout seconds (default: from PXE_Q0_TIMEOUT_VMNET or 6).
  --seabios-timeout <sec> Override SeaBIOS user-net timeout seconds (default: from PXE_Q0_TIMEOUT_SEABIOS or 10).
  --ovmf-timeout <sec>    Override OVMF user-net timeout seconds (default: from PXE_Q0_TIMEOUT_OVMF or 10).
  --smoke-timeout <sec>   Override ISO smoke timeout seconds (default: from PXE_Q0_TIMEOUT_ISO_SMOKE or 18).
  --help                  Show this help text.

Environment:
  PXE_Q0_EVIDENCE_ROOT, PXE_Q0_EVIDENCE_BASE, PXE_Q0_INTERFACE, PXE_Q0_OVMF_CODE, PXE_Q0_OVMF_VARS.
EOF_USAGE
}

while (($#)); do
  case "$1" in
    --iso-smoke)
      run_iso_smoke=1
      shift
      ;;
    --no-vmnet)
      run_vmnet_probe=0
      shift
      ;;
    --vmnet-timeout)
      timeout_vmnet="${2:?missing --vmnet-timeout seconds}"
      shift 2
      ;;
    --seabios-timeout)
      timeout_seabios="${2:?missing --seabios-timeout seconds}"
      shift 2
      ;;
    --ovmf-timeout)
      timeout_ovmf="${2:?missing --ovmf-timeout seconds}"
      shift 2
      ;;
    --smoke-timeout)
      timeout_smoke="${2:?missing --smoke-timeout seconds}"
      shift 2
      ;;
    --help|-h)
      usage
      exit 0
      ;;
    *)
      echo "unknown argument: $1"
      usage
      exit 64
      ;;
  esac
done

mkdir -p "$log_dir"

run_probe() {
  local label="$1"
  local timeout_seconds="$2"
  shift 2
  local -a command=("$@")
  local log_file="$log_dir/$label.log"
  local pid
  local exit_status="N/A"
  local result_status="N/A"

  {
    printf '=== %s ===\n' "$label"
    printf 'started-utc: %s\n' "$(date -u)"
    printf 'timeout-seconds: %s\n' "$timeout_seconds"
    printf 'command:'
    for token in "${command[@]}"; do
      printf ' %q' "$token"
    done
    printf '\n'
  } > "$log_file"

  ("${command[@]}" >> "$log_file" 2>&1) &
  pid=$!
  sleep "$timeout_seconds"

  if kill -0 "$pid" >/dev/null 2>&1; then
    kill -INT "$pid" >/dev/null 2>&1 || true
    wait "$pid" >/dev/null 2>&1
    exit_status=$?
    result_status="timed-out_and_interrupted"
  else
    if wait "$pid" >/dev/null 2>&1; then
      exit_status=0
      result_status="completed_early"
    else
      exit_status=$?
      result_status="completed_with_error"
    fi
  fi

  {
    printf 'result-status: %s\n' "$result_status"
    printf 'result-exit-code: %s\n' "$exit_status"
    printf 'ended-utc: %s\n' "$(date -u)"
  } >> "$log_file"

  echo "[$label] $result_status exit=$exit_status (log=$log_file)"
}

{
  echo "Q0 VM readiness probe"
  echo "date-utc: $(date -u)"
  echo "host: $(hostname)"
  echo "project-root: $project_repo"
  echo "git-head: $(git -C "$project_repo" rev-parse HEAD)"
  echo "iso-smoke-enabled: $run_iso_smoke"
  echo "vmnet-probe-enabled: $run_vmnet_probe"
  echo "timeout-vmnet: $timeout_vmnet"
  echo "timeout-seabios: $timeout_seabios"
  echo "timeout-ovmf: $timeout_ovmf"
  echo "timeout-smoke: $timeout_smoke"
  echo
  echo "QEMU:"
  qemu-system-x86_64 --version | head -n 1
  echo
  echo "host-interface: $host_interface"
  ifconfig "$host_interface"
  echo
  echo "iso: $iso_path"
  if [[ -f "$iso_path" ]]; then
    shasum -a 256 "$iso_path"
    stat -f "bytes=%z path=%N" "$iso_path"
  else
    echo "iso-missing: $iso_path"
  fi
  echo
  echo "OVMF paths:"
  for candidate in "$ovmf_code" "$ovmf_vars"; do
    if [[ -f "$candidate" ]]; then
      echo "ok: $candidate"
    else
      echo "missing: $candidate"
    fi
  done
  echo
} > "$evidence_root/manifest.txt"

cat > "$evidence_root/README.md" <<'EOFREADME'
# Q0 VM readiness evidence bundle

This bundle contains read-only emulator path checks used to advance Goal Mode
toward Q0. It intentionally does not perform physical client booting and does
not attempt packet capture or client-side media mutation.

Generated artifacts:

- `manifest.txt`: host, git, QEMU, interface, ISO, and firmware checks.
- `README.md`: this file.
- `next-actions.txt`: blocked-path follow-up and scripted next steps.
- `logs/*.log`: per-probe command output.

Expected interpretation:

- vmnet-bridged commands may fail outside a privileged session.
- user-net SeaBIOS and OVMF dry-runs should still reach firmware boot stages.
- `--iso-smoke` also checks a local ISO handoff path with `-boot d -cdrom` for SeaBIOS + OVMF.
- successful Q0-A/B/C capture still needs an authorized full PXEase run against
  the explicitly configured physical interface.
EOFREADME

cat > "$evidence_root/next-actions.txt" <<EOF_ACTIONS
1. Run this script from a privileged/authorized context when authorized for vmnet bridge provisioning.
2. When vmnet probe succeeds, run Q0-A and Q0-B matrix captures with a real PXE menu path and PCAP.
3. Reuse the same evidence-root format under /Users/terry/Documents/PXE-Evidence/$(date -u +%Y-%m-%d)/ for Q1 and Q2 planning.
EOF_ACTIONS

if (( run_vmnet_probe )); then
  run_probe "qemu-vmnet-bridged-e1000-$host_interface" "$timeout_vmnet" \
    qemu-system-x86_64 \
    -machine q35,accel=tcg \
    -m 1024 \
    -smp 2 \
    -boot n \
    -netdev vmnet-bridged,id=net0,ifname="$host_interface" \
    -device e1000,netdev=net0,mac=52:54:00:12:34:58 \
    -display none \
    -nographic \
    -serial mon:stdio \
    -monitor none
fi

run_probe "qemu-seabios-usernet-e1000" "$timeout_seabios" \
  qemu-system-x86_64 \
  -machine q35,accel=tcg \
  -m 1024 \
  -smp 2 \
  -boot n \
  -netdev user,id=net0 \
  -device e1000,netdev=net0,mac=52:54:00:12:34:59 \
  -display none \
  -nographic \
  -serial mon:stdio \
  -monitor none \
  -name q0-seabios-dryrun

run_probe "qemu-ovmf-e1000e-usernet" "$timeout_ovmf" \
  qemu-system-x86_64 \
  -machine q35,accel=tcg \
  -m 1024 \
  -smp 2 \
  -boot n \
  -drive if=pflash,format=raw,file="$ovmf_code",readonly=on \
  -drive if=pflash,format=raw,file="$ovmf_vars",readonly=on \
  -netdev user,id=net0 \
  -device e1000e,netdev=net0,mac=52:54:00:12:34:5a \
  -display none \
  -nographic \
  -monitor none \
  -name q0-ovmf-dryrun

if (( run_iso_smoke )); then
  if [[ -f "$iso_path" ]]; then
    run_probe "qemu-seabios-usernet-e1000-iso" "$timeout_smoke" \
      qemu-system-x86_64 \
      -machine q35,accel=tcg \
      -m 1024 \
      -smp 2 \
      -boot d \
      -cdrom "$iso_path" \
      -netdev user,id=net0 \
      -device e1000,netdev=net0,mac=52:54:00:12:34:5b \
      -display none \
      -nographic \
      -serial mon:stdio \
      -monitor none \
      -name q0-seabios-iso-smoke

    run_probe "qemu-ovmf-e1000e-usernet-iso" "$timeout_smoke" \
      qemu-system-x86_64 \
      -machine q35,accel=tcg \
      -m 1024 \
      -smp 2 \
      -boot d \
      -cdrom "$iso_path" \
      -drive if=pflash,format=raw,file="$ovmf_code",readonly=on \
      -drive if=pflash,format=raw,file="$ovmf_vars",readonly=on \
      -netdev user,id=net0 \
      -device e1000e,netdev=net0,mac=52:54:00:12:34:5c \
      -display none \
      -nographic \
      -serial mon:stdio \
      -monitor none \
      -name q0-ovmf-iso-smoke
  else
    echo "qemu-iso-smoke skipped: iso-missing ($iso_path)" | tee -a "$evidence_root/manifest.txt"
  fi
fi

echo "Evidence root: $evidence_root"
