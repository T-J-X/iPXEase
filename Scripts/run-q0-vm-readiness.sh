#!/bin/zsh
set -euo pipefail

project_repo="$(cd "${0:A:h}/.." && pwd)"
timestamp_utc="$(date -u +%Y%m%dT%H%M%SZ)"
evidence_base="${PXE_Q0_EVIDENCE_BASE:-/Users/terry/Documents/PXE-Evidence}"
evidence_root="${PXE_Q0_EVIDENCE_ROOT:-$evidence_base/$(date -u +%Y-%m-%d)/q0-vm-readiness-$timestamp_utc}"
log_dir="$evidence_root/logs"
mkdir -p "$log_dir"

iso_path="/Users/terry/Documents/ISOS/ubuntu-24.04.4-desktop-amd64.iso"
ovmf_code="${PXE_Q0_OVMF_CODE:-/opt/homebrew/share/qemu/edk2-i386-code.fd}"
ovmf_vars="${PXE_Q0_OVMF_VARS:-/opt/homebrew/share/qemu/edk2-i386-vars.fd}"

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
  echo
  echo "QEMU:"
  qemu-system-x86_64 --version | head -n 1
  echo
  echo "host-interface: en7"
  ifconfig en7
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

cat > "$evidence_root/README.md" <<'EOF'
# Q0 VM readiness evidence bundle

This bundle contains read-only emulator path checks used to advance Goal Mode
toward Q0. It intentionally does not perform physical client booting and does
not attempt packet capture or client-side media mutation.

Generated artifacts:

- `manifest.txt`: host, git, QEMU, interface, ISO, and firmware checks.
- `README.md`: this file.
- `next-actions.txt`: blocked-path follow-up.
- `logs/*.log`: per-probe command output.

Expected interpretation:

- vmnet-bridged commands may fail outside a privileged session.
- user-net SeaBIOS and OVMF dry-runs should still boot into firmware boot stages.
- successful Q0-A/B/C capture still needs an authorized full PXE Studio run against en7.
EOF

cat > "$evidence_root/next-actions.txt" <<EOF
1. Run this script from a privileged/authorized context when authorized for vmnet bridge provisioning.
2. When vmnet probe succeeds, run Q0-A and Q0-B matrix captures with a real PXE menu path and PCAP.
3. Reuse the same evidence root format under /Users/terry/Documents/PXE-Evidence/$(date -u +%Y-%m-%d)/ for Q1 and Q2 planning.
EOF

run_probe "qemu-vmnet-bridged-e1000-en7" 6 \
  qemu-system-x86_64 \
  -machine q35,accel=tcg \
  -m 1024 \
  -smp 2 \
  -boot n \
  -netdev vmnet-bridged,id=net0,ifname=en7 \
  -device e1000,netdev=net0,mac=52:54:00:12:34:58 \
  -display none \
  -nographic \
  -serial mon:stdio \
  -monitor none

run_probe "qemu-seabios-usernet-e1000-en7" 10 \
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

run_probe "qemu-ovmf-e1000e-usernet-en7" 10 \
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
  -serial mon:stdio \
  -monitor none \
  -name q0-ovmf-dryrun

echo "Evidence root: $evidence_root"
