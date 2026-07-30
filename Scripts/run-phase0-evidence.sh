#!/bin/zsh
set -euo pipefail

project_root="${0:A:h:h}"
evidence_base="${PXE_PHASE0_EVIDENCE_BASE:-/Users/terry/Documents/PXE-Evidence}"
explicit_root=""
phase0_interface="${PXE_PHASE0_INTERFACE:-en7}"
capture_file_base="${PXE_PHASE0_CAPTURE_NAME:-phase0-${phase0_interface}}"
pcap_filter="${PXE_PHASE0_PCAP_FILTER:-udp or tcp port 67 or udp or tcp port 69 or udp or tcp port 4011 or tcp port 8080}"
pcap_rotate="${PXE_PHASE0_PCAP_ROTATE:-4}"
pcap_size_mb="${PXE_PHASE0_PCAP_SIZE_MB:-100}"
allow_without_sudo="${PXE_PHASE0_CAPTURE_NO_SUDO:-0}"

usage() {
  cat <<EOF
Usage:
  run-phase0-evidence.sh [options] preflight [evidence_root]
  run-phase0-evidence.sh [options] snapshot <label> [evidence_root]
  run-phase0-evidence.sh [options] capture-start [evidence_root]
  run-phase0-evidence.sh [options] capture-stop [evidence_root]
  run-phase0-evidence.sh [options] full [evidence_root]

Subcommands:
  preflight       Capture baseline host/system manifest and snapshot.
  snapshot <tag>  Capture a timestamped operational snapshot under snapshots/.
  capture-start   Start bounded tcpdump capture on the selected interface.
  capture-stop    Stop a running tcpdump started by capture-start.
  full            Convenience command: preflight + capture-start + post-start snapshot.

Options:
  --interface <name>  Network interface to inspect/capture (default: en7)
  --capture-name <n>  Base name for pcap and pid artifacts (default: phase0-en7)
  --root <dir>        Set explicit evidence root for this invocation.
                      If omitted, a dated auto-root is used.
  --no-sudo           Run tcpdump without sudo and skip sudo checks.
  --help              Show this help text.
EOF
}

require_cmd() {
  local cmd="$1"
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "missing-command: $cmd"
    return 1
  fi
}

run_capture_command() {
  local label="$1"
  local target_file="$2"
  shift 2

  {
    echo "## $label"
    echo "started-utc: $(date -u)"
    printf 'command:'
    for token in "$@"; do
      printf ' %q' "$token"
    done
    echo
    "$@"
    local run_exit_code=$?
    echo
    echo "result: exit=$run_exit_code"
    echo "ended-utc: $(date -u)"
    return $run_exit_code
  } > "$target_file" 2>&1
}

safe_capture_command() {
  local label="$1"
  local target_file="$2"
  shift 2

  local bin="$1"
  if ! require_cmd "$bin"; then
    {
      echo "## $label"
      echo "result: missing-command"
      echo "missing: $bin"
    } > "$target_file"
    return 1
  fi

  run_capture_command "$label" "$target_file" "$@" || true
}

as_root_if_needed() {
  local -a cmd=("$@")
  if [[ "$allow_without_sudo" == "1" ]]; then
    "${cmd[@]}"
  else
    sudo "${cmd[@]}"
  fi
}

run_snapshot() {
  local label="$1"
  local evidence_root="$2"
  local snapshot_dir="$evidence_root/snapshots"
  mkdir -p "$snapshot_dir"

  local manifest_file="$snapshot_dir/${label}-manifest.txt"
  {
    echo "Q0/Q1 phase-0 snapshot: $label"
    echo "date-utc: $(date -u)"
    echo "host: $(hostname)"
    echo "project-root: $project_root"
    echo "git-head: $(git -C "$project_root" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "interface: $phase0_interface"
  } > "$manifest_file"

  safe_capture_command "ifconfig-$phase0_interface" "$snapshot_dir/${label}-ifconfig.txt" ifconfig "$phase0_interface"
  safe_capture_command "route-default" "$snapshot_dir/${label}-route-default.txt" /usr/sbin/netstat -rn
  safe_capture_command "dnsmasq-listeners" "$snapshot_dir/${label}-dnsmasq-listeners.txt" /usr/sbin/lsof -nP -iUDP:67 -iUDP:69 -iUDP:4011 -P
  safe_capture_command "pxe-processes" "$snapshot_dir/${label}-pxe-processes.txt" pgrep -fl 'PXEStudioDaemon|PXEHTTPServer|dnsmasq'
  safe_capture_command "sharing-state" "$snapshot_dir/${label}-sharing-state.json" /usr/sbin/sharing -l -f json
  safe_capture_command "state-dir" "$snapshot_dir/${label}-pxe-state-dir.txt" find "/Library/Application Support/PXE Studio/State" -maxdepth 2 -type f -print 2>/dev/null

  run_capture_command "manifest" "$snapshot_dir/${label}-manifest-commands.txt" printf 'manifest-file=%s\n' "$manifest_file"
}

run_preflight() {
  local evidence_root="$1"
  mkdir -p "$evidence_root"

  {
    echo "Q0/Q1 phase-0 preflight evidence"
    echo "date-utc: $(date -u)"
    echo "host: $(hostname)"
    echo "project-root: $project_root"
    echo "git-head: $(git -C "$project_root" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "interface: $phase0_interface"
    echo "capture-name: $capture_file_base"
    echo "capture-filter: $pcap_filter"
    echo "evidence-root: $evidence_root"
  } > "$evidence_root/manifest.txt"

  run_snapshot preflight "$evidence_root"
}

start_capture() {
  local evidence_root="$1"
  local capture_dir="$evidence_root/capture"
  local pid_file="$capture_dir/${capture_file_base}.pid"
  local pcap_file="$capture_dir/${capture_file_base}.pcap"
  local capture_log="$capture_dir/${capture_file_base}.log"
  local capture_started=0
  mkdir -p "$capture_dir"

  if [[ -f "$pid_file" ]]; then
    local existing_pid
    existing_pid="$(cat "$pid_file")"
    if ps -p "$existing_pid" >/dev/null 2>&1; then
      echo "already-running-pid=$existing_pid"
      return 0
    fi
    rm -f "$pid_file"
  fi

  require_cmd tcpdump || return 1

  local -a tcpdump_cmd=(
    tcpdump -i "$phase0_interface"
    -n
    -s 0
    -U
    -C "$pcap_size_mb"
    -W "$pcap_rotate"
    -w "$pcap_file"
    -c 0
    -f "$pcap_filter"
  )

  {
    echo "capture-start-utc: $(date -u)"
    echo "command:"
    for token in "${tcpdump_cmd[@]}"; do
      printf ' %q' "$token"
    done
    echo
  } > "$capture_log"

  if [[ "$allow_without_sudo" == "1" ]]; then
    as_root_if_needed "${tcpdump_cmd[@]}" >> "$capture_log" 2>&1 &
  else
    require_cmd sudo || return 1
    as_root_if_needed "${tcpdump_cmd[@]}" >> "$capture_log" 2>&1 &
  fi
  local capture_pid=$!
  sleep 0.25

  if ps -p "$capture_pid" >/dev/null 2>&1; then
    capture_started=1
  fi
  echo "$capture_pid" > "$pid_file"

  {
    if (( capture_started == 1 )); then
      echo "capture-started: $capture_pid"
      echo "pcap-file: $pcap_file"
      echo "pid-file: $pid_file"
      echo "capture-ready: true"
    else
      echo "capture-start-exited: $capture_pid"
      echo "pcap-file: $pcap_file"
      echo "pid-file: $pid_file"
      echo "capture-ready: false"
      echo "capture-start-error:"
      /usr/bin/tail -n 20 "$capture_log" 2>/dev/null || true
    fi
  } >> "$capture_log"

  if (( capture_started == 1 )); then
    echo "capture-started: $capture_pid"
    echo "pcap-file: $pcap_file"
  else
    echo "capture-start-failed: capture process did not remain running"
    echo "capture-log: $capture_log"
  fi
}

stop_capture() {
  local evidence_root="$1"
  local capture_dir="$evidence_root/capture"
  local pid_file="$capture_dir/${capture_file_base}.pid"
  local capture_log="$capture_dir/${capture_file_base}.log"

  if [[ ! -f "$pid_file" ]]; then
    echo "capture-not-running: pid-file-missing"
    return 0
  fi

  local pid
  pid="$(cat "$pid_file")"
  if ps -p "$pid" >/dev/null 2>&1; then
    kill -INT "$pid" >/dev/null 2>&1 || true
    sleep 1
    kill -0 "$pid" >/dev/null 2>&1 && kill -KILL "$pid" >/dev/null 2>&1 || true
  fi
  rm -f "$pid_file"
  {
    echo "capture-stop-utc: $(date -u)"
    echo "stopped-pid: $pid"
  } >> "$capture_log"
  echo "capture-stopped: $pid"
}

main() {
  local -a positional=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --interface)
        phase0_interface="$2"
        shift 2
        ;;
      --capture-name)
        capture_file_base="$2"
        shift 2
        ;;
      --root)
        explicit_root="$2"
        shift 2
        ;;
      --no-sudo)
        allow_without_sudo=1
        shift
        ;;
      --help|-h)
        usage
        exit 0
        ;;
      --*)
        usage
        echo
        echo "unknown option: $1"
        exit 2
        ;;
      *)
        positional+=("$1")
        shift
        ;;
    esac
  done

  local subcommand="${positional[1]-help}"
  local evidence_root
  local default_root="$evidence_base/$(date -u +%Y-%m-%d)/phase0-$(date -u +%Y%m%dT%H%M%SZ)"

  case "$subcommand" in
    preflight)
      if [[ -n "${positional[2]-}" ]]; then
        evidence_root="${positional[2]}"
      elif [[ -n "$explicit_root" ]]; then
        evidence_root="$explicit_root"
      else
        evidence_root="$default_root"
      fi
      run_preflight "$evidence_root"
      ;;
    snapshot)
      if [[ -z "${positional[2]-}" ]]; then
        usage
        echo
        echo "snapshot requires <label>"
        exit 2
      fi
      if [[ -n "${positional[3]-}" ]]; then
        evidence_root="${positional[3]}"
      elif [[ -n "$explicit_root" ]]; then
        evidence_root="$explicit_root"
      else
        evidence_root="$default_root"
      fi
      run_snapshot "${positional[2]}" "$evidence_root"
      echo "snapshot-root: $evidence_root"
      ;;
    capture-start)
      if [[ -n "${positional[2]-}" ]]; then
        evidence_root="${positional[2]}"
      elif [[ -n "$explicit_root" ]]; then
        evidence_root="$explicit_root"
      else
        evidence_root="$default_root"
      fi
      start_capture "$evidence_root"
      ;;
    capture-stop)
      if [[ -n "${positional[2]-}" ]]; then
        evidence_root="${positional[2]}"
      elif [[ -n "$explicit_root" ]]; then
        evidence_root="$explicit_root"
      else
        evidence_root="$default_root"
      fi
      stop_capture "$evidence_root"
      ;;
    full)
      if [[ -n "${positional[2]-}" ]]; then
        evidence_root="${positional[2]}"
      elif [[ -n "$explicit_root" ]]; then
        evidence_root="$explicit_root"
      else
        evidence_root="$default_root"
      fi
      run_preflight "$evidence_root"
      start_capture "$evidence_root"
      run_snapshot "after-start" "$evidence_root"
      echo "Phase0 full run started. Evidence root: $evidence_root"
      echo "After exercising boot and network capture, run:"
      echo "  ./Scripts/run-phase0-evidence.sh capture-stop --root \"$evidence_root\""
      echo "  ./Scripts/run-phase0-evidence.sh snapshot after \"$evidence_root\""
      ;;
    help|--help|-h|"")
      usage
      ;;
    *)
      usage
      echo
      echo "unknown subcommand: $subcommand"
      exit 2
      ;;
  esac
}

main "$@"
