#!/bin/zsh
set -euo pipefail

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
evidence_base="${PXE_PHASE0_EVIDENCE_BASE:-/Users/terry/Documents/PXE-Evidence}"
explicit_root=""
phase0_interface="${PXE_PHASE0_INTERFACE:-en7}"
capture_file_base="${PXE_PHASE0_CAPTURE_NAME:-phase0-${phase0_interface}}"
pcap_filter="${PXE_PHASE0_PCAP_FILTER:-udp port 67 or udp port 68 or udp port 69 or udp port 4011 or tcp port 9090 or tcp port 8080 or tcp port 445}"
pcap_rotate="${PXE_PHASE0_PCAP_ROTATE:-4}"
pcap_size_mb="${PXE_PHASE0_PCAP_SIZE_MB:-100}"
allow_without_sudo="${PXE_PHASE0_CAPTURE_NO_SUDO:-0}"
live_fixture_seconds="${PXE_PHASE0_LIVE_SECONDS:-5}"
required_pcap_terms=(
  "udp port 67"
  "udp port 68"
  "udp port 69"
  "udp port 4011"
  "tcp port 9090"
  "tcp port 8080"
  "tcp port 445"
)

usage() {
  cat <<EOF
Usage:
  run-phase0-evidence.sh [options] preflight [evidence_root]
  run-phase0-evidence.sh [options] snapshot <label> [evidence_root]
  run-phase0-evidence.sh [options] filter-compile [evidence_root]
  run-phase0-evidence.sh [options] privileged-snapshot <label> [evidence_root]
  run-phase0-evidence.sh [options] live-fixture [evidence_root]
  run-phase0-evidence.sh [options] capture-start [evidence_root]
  run-phase0-evidence.sh [options] capture-stop [evidence_root]
  run-phase0-evidence.sh [options] full [evidence_root]

Subcommands:
  preflight       Capture baseline host/system manifest and snapshot.
  snapshot <tag>  Capture a timestamped operational snapshot under snapshots/.
  filter-compile   Compile the configured BPF filter with tcpdump -d and -ddd.
  privileged-snapshot
                  Capture the approved redacted installed-state snapshot.
  live-fixture    Run one bounded tcpdump rotation and record pcap metadata.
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

validate_capture_filter() {
  local term
  for term in "${required_pcap_terms[@]}"; do
    if [[ "$pcap_filter" != *"$term"* ]]; then
      echo "capture-filter-missing-required-term: $term"
      return 1
    fi
  done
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

run_root_capture_command() {
  local label="$1"
  local target_file="$2"
  shift 2

  local run_exit_code=0
  {
    echo "## $label"
    echo "started-utc: $(date -u)"
    printf 'command:'
    for token in "$@"; do
      printf ' %q' "$token"
    done
    echo
    as_root_if_needed "$@" || run_exit_code=$?
    echo
    echo "result: exit=$run_exit_code"
    echo "ended-utc: $(date -u)"
  } > "$target_file" 2>&1
  return "$run_exit_code"
}

run_bounded_root_capture_command() {
  local label="$1"
  local target_file="$2"
  local duration_seconds="$3"
  shift 3

  local run_exit_code=0
  local capture_pid=0
  local child_pid=""
  {
    echo "## $label"
    echo "started-utc: $(date -u)"
    echo "duration-seconds: $duration_seconds"
    printf 'command:'
    for token in "$@"; do
      printf ' %q' "$token"
    done
    echo

    if [[ "$allow_without_sudo" == "1" ]]; then
      "$@" &
    else
      sudo "$@" &
    fi
    capture_pid=$!
    sleep "$duration_seconds"

    if kill -0 "$capture_pid" >/dev/null 2>&1; then
      if [[ "$allow_without_sudo" == "1" ]]; then
        kill -INT "$capture_pid" >/dev/null 2>&1 || true
      else
        child_pid="$(/usr/bin/pgrep -P "$capture_pid" -x tcpdump | /usr/bin/head -n 1 || true)"
        if [[ -n "$child_pid" ]]; then
          sudo /bin/kill -INT "$child_pid" >/dev/null 2>&1 || true
        fi
        kill -INT "$capture_pid" >/dev/null 2>&1 || true
      fi
    fi

    wait "$capture_pid" || run_exit_code=$?
    echo
    echo "capture-pid: $capture_pid"
    [[ -n "$child_pid" ]] && echo "capture-child-pid: $child_pid"
    echo "result: exit=$run_exit_code"
    echo "ended-utc: $(date -u)"
  } > "$target_file" 2>&1
  return "$run_exit_code"
}

capture_process_matches() {
  local pid="$1"
  local pcap_file="$2"
  local command_line
  command_line="$(ps -p "$pid" -o command= 2>/dev/null || true)"
  [[ -n "$command_line" ]] || return 1
  [[ "$command_line" == *tcpdump* ]] || return 1
  [[ "$command_line" == *"-i $phase0_interface"* ]] || return 1
  [[ "$command_line" == *"-w $pcap_file"* ]] || return 1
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
  validate_capture_filter

  local manifest_file="$snapshot_dir/${label}-manifest.txt"
  {
    echo "Q0/Q1 phase-0 snapshot: $label"
    echo "date-utc: $(date -u)"
    echo "host: $(hostname)"
    echo "project-root: $project_root"
    echo "git-head: $(resolved_source_head)"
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
  validate_capture_filter
  mkdir -p "$evidence_root"

  {
    echo "Q0/Q1 phase-0 preflight evidence"
    echo "date-utc: $(date -u)"
    echo "host: $(hostname)"
    echo "project-root: $project_root"
    echo "git-head: $(resolved_source_head)"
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
  validate_capture_filter
  mkdir -p "$capture_dir"

  if [[ -f "$pid_file" ]]; then
    local existing_pid
    existing_pid="$(cat "$pid_file")"
    local existing_pcap="$capture_dir/${capture_file_base}.pcap"
    if capture_process_matches "$existing_pid" "$existing_pcap"; then
      echo "already-running-owned-pid=$existing_pid"
      return 0
    fi
    local existing_child_pid=""
    existing_child_pid="$(/usr/bin/pgrep -P "$existing_pid" -x tcpdump 2>/dev/null | /usr/bin/head -n 1 || true)"
    if [[ -n "$existing_child_pid" ]] && capture_process_matches "$existing_child_pid" "$existing_pcap"; then
      echo "already-running-owned-child-pid=$existing_child_pid parent=$existing_pid"
      return 0
    fi
    if ps -p "$existing_pid" >/dev/null 2>&1; then
      echo "capture-start-refused-unowned-pid: $existing_pid" >&2
      return 64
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
    "$pcap_filter"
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

  local capture_child_pid=""
  capture_child_pid="$(/usr/bin/pgrep -P "$capture_pid" -x tcpdump 2>/dev/null | /usr/bin/head -n 1 || true)"
  if capture_process_matches "$capture_pid" "$pcap_file" ||
     [[ -n "$capture_child_pid" ]] && capture_process_matches "$capture_child_pid" "$pcap_file"; then
    capture_started=1
  fi
  echo "$capture_pid" > "$pid_file"

  {
    if (( capture_started == 1 )); then
      echo "capture-started: $capture_pid"
      [[ -n "$capture_child_pid" ]] && echo "capture-child-pid: $capture_child_pid"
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

compile_filter() {
  local evidence_root="$1"
  local filter_dir="$evidence_root/filter"
  mkdir -p "$filter_dir"
  validate_capture_filter
  require_cmd tcpdump

  # On macOS, tcpdump -d/-ddd without -r can still open the default capture
  # device and request capture privileges. Static filter validation does not
  # need a live device, so compile against a retained read-only pcap instead.
  # The link type is recorded because it affects generated BPF instructions.
  local compile_pcap="${PXE_PHASE0_COMPILE_PCAP:-}"
  if [[ -z "$compile_pcap" ]]; then
    compile_pcap="$(rg --files "$evidence_base" 2>/dev/null | rg '\.pcap$' | head -n 1 || true)"
  fi
  if [[ -z "$compile_pcap" || ! -r "$compile_pcap" ]]; then
    {
      echo "capture-filter: $pcap_filter"
      echo "interface: $phase0_interface"
      echo "compile-source: unavailable-read-only-pcap"
      echo "compile-result: INCONCLUSIVE_OR_FAIL"
      echo "action-required: set PXE_PHASE0_COMPILE_PCAP to a readable retained pcap"
    } > "$filter_dir/manifest.txt"
    echo "filter-compile-missing-read-only-pcap" >&2
    return 1
  fi

  local result=0
  local mode
  for mode in d ddd; do
    local target_file="$filter_dir/tcpdump-$mode.txt"
    local -a tcpdump_cmd=(tcpdump "-$mode" -r "$compile_pcap" -n "$pcap_filter")
    run_capture_command "tcpdump-$mode" "$target_file" "${tcpdump_cmd[@]}" || result=1
  done

  {
    echo "capture-filter: $pcap_filter"
    echo "interface: $phase0_interface"
    echo "compile-source-pcap: $compile_pcap"
    echo "compile-source-sha256: $(shasum -a 256 "$compile_pcap" | awk '{print $1}')"
    echo "compile-source-mode: read-only-offline-pcap"
    echo "compile-result: $([[ "$result" == "0" ]] && echo PASS || echo INCONCLUSIVE_OR_FAIL)"
    echo "fixtures: $filter_dir/tcpdump-d.txt $filter_dir/tcpdump-ddd.txt"
  } > "$filter_dir/manifest.txt"
  return "$result"
}

run_live_fixture() {
  local evidence_root="$1"
  local fixture_dir="$evidence_root/live-fixture"
  mkdir -p "$fixture_dir"
  validate_capture_filter
  require_cmd tcpdump

  local pcap_file="$fixture_dir/phase0-live-fixture.pcap"
  local -a tcpdump_cmd=(
    tcpdump -i "$phase0_interface"
    -n
    -s 0
    -U
    -w "$pcap_file"
    "$pcap_filter"
  )
  local capture_result=0
  run_bounded_root_capture_command "tcpdump-live-fixture" "$fixture_dir/tcpdump.log" "$live_fixture_seconds" "${tcpdump_cmd[@]}" || capture_result=$?
  run_capture_command "pcap-stat" "$fixture_dir/pcap-stat.txt" \
    stat -f 'mode=%Sp owner=%Su group=%Sg size=%z path=%N' "$pcap_file" || true
  {
    echo "interface: $phase0_interface"
    echo "duration-seconds: $live_fixture_seconds"
    echo "capture-filter: $pcap_filter"
    echo "capture-result: $([[ "$capture_result" == "0" ]] && echo PASS || echo FAIL)"
    echo "pcap: $pcap_file"
  } > "$fixture_dir/manifest.txt"
  return "$capture_result"
}

run_privileged_snapshot() {
  local label="$1"
  local evidence_root="$2"
  local snapshot_dir="$evidence_root/privileged-snapshots"
  mkdir -p "$snapshot_dir"

  local manifest_file="$snapshot_dir/${label}-manifest.txt"
  {
    echo "PXEase approved read-only privileged snapshot: $label"
    echo "date-utc: $(date -u)"
    echo "host: $(hostname)"
    echo "project-root: $project_root"
    echo "git-head: $(resolved_source_head)"
    echo "scope: installed-state/schema/listener paths only"
    echo "redaction: plist values redacted; no secrets copied"
    echo "mutation: none"
    echo "targets: /Applications/PXE Studio.app /Library/Application Support/PXEase /Library/LaunchDaemons/dev.pxestudio.daemon.plist dev.pxestudio.local-helper.component"
  } > "$manifest_file"

  run_root_capture_command "installed-path-stat" "$snapshot_dir/${label}-installed-path-stat.txt" \
    stat -f 'mode=%Sp owner=%Su group=%Sg size=%z path=%N' \
    "/Applications/PXE Studio.app" \
    "/Applications/PXE Studio.app/Contents/Library/LaunchServices/PXEStudioDaemon" \
    "/Library/Application Support/PXEase" \
    "/Library/LaunchDaemons/dev.pxestudio.daemon.plist" \
    "/var/db/receipts/dev.pxestudio.local-helper.component.plist" \
    "/var/db/receipts/dev.pxestudio.local-helper.component.bom" || true
  run_root_capture_command "app-codesign" "$snapshot_dir/${label}-app-codesign.txt" \
    codesign --display --verbose=4 "/Applications/PXE Studio.app" || true
  run_root_capture_command "daemon-codesign" "$snapshot_dir/${label}-daemon-codesign.txt" \
    codesign --display --verbose=4 "/Applications/PXE Studio.app/Contents/Library/LaunchServices/PXEStudioDaemon" || true
  run_root_capture_command "launchd-plist-redacted" "$snapshot_dir/${label}-launchd-plist-redacted.txt" \
    /bin/sh -c '/usr/bin/plutil -p "/Library/LaunchDaemons/dev.pxestudio.daemon.plist" 2>&1 | /usr/bin/sed -E "s/(=> ).*/\\1<redacted>/"' || true
  run_root_capture_command "peer-pair-redacted" "$snapshot_dir/${label}-peer-pair-redacted.txt" \
    /bin/sh -c '/usr/bin/plutil -p "/Library/Application Support/PXEase/peer-pair.plist" 2>&1 | /usr/bin/sed -E "s/(=> ).*/\\1<redacted>/"' || true
  run_root_capture_command "receipt-info" "$snapshot_dir/${label}-receipt-info.txt" \
    pkgutil --pkg-info dev.pxestudio.local-helper.component || true
  run_root_capture_command "launchd-runtime" "$snapshot_dir/${label}-launchd-runtime.txt" \
    launchctl print system/dev.pxestudio.daemon || true
  run_root_capture_command "listeners" "$snapshot_dir/${label}-listeners.txt" \
    /usr/sbin/lsof -nP -iUDP:67 -iUDP:68 -iUDP:69 -iUDP:4011 -iTCP:8080 -iTCP:445 -P || true

  run_capture_command "manifest" "$snapshot_dir/${label}-manifest-commands.txt" printf 'manifest-file=%s\\n' "$manifest_file"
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
  local pcap_file="$capture_dir/${capture_file_base}.pcap"
  local child_pid=""
  local process_was_owned=0
  if capture_process_matches "$pid" "$pcap_file"; then
    process_was_owned=1
    kill -INT "$pid" >/dev/null 2>&1 || true
  else
    child_pid="$(/usr/bin/pgrep -P "$pid" -x tcpdump 2>/dev/null | /usr/bin/head -n 1 || true)"
    if [[ -n "$child_pid" ]] && capture_process_matches "$child_pid" "$pcap_file"; then
      process_was_owned=1
      kill -INT "$child_pid" >/dev/null 2>&1 || true
      kill -INT "$pid" >/dev/null 2>&1 || true
    fi
  fi

  if (( process_was_owned == 0 )); then
    if ps -p "$pid" >/dev/null 2>&1; then
      {
        echo "capture-stop-refused: pid is not an owned PXEase tcpdump process"
        echo "refused-pid: $pid"
        echo "expected-interface: $phase0_interface"
        echo "expected-pcap: $pcap_file"
      } >> "$capture_log"
      echo "capture-stop-refused-unowned-pid: $pid" >&2
      return 64
    fi
  else
    sleep 1
    if kill -0 "$pid" >/dev/null 2>&1; then
      if capture_process_matches "$pid" "$pcap_file"; then
        kill -KILL "$pid" >/dev/null 2>&1 || true
      fi
    fi
  fi
  rm -f "$pid_file"
  {
    echo "capture-stop-utc: $(date -u)"
    echo "stopped-pid: $pid"
    echo "owned-process-verified: $process_was_owned"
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
    filter-compile)
      if [[ -n "${positional[2]-}" ]]; then
        evidence_root="${positional[2]}"
      elif [[ -n "$explicit_root" ]]; then
        evidence_root="$explicit_root"
      else
        evidence_root="$default_root"
      fi
      compile_filter "$evidence_root"
      echo "filter-evidence-root: $evidence_root"
      ;;
    privileged-snapshot)
      if [[ -z "${positional[2]-}" ]]; then
        usage
        echo
        echo "privileged-snapshot requires <label>"
        exit 2
      fi
      if [[ -n "${positional[3]-}" ]]; then
        evidence_root="${positional[3]}"
      elif [[ -n "$explicit_root" ]]; then
        evidence_root="$explicit_root"
      else
        evidence_root="$default_root"
      fi
      run_privileged_snapshot "${positional[2]}" "$evidence_root"
      echo "privileged-snapshot-root: $evidence_root"
      ;;
    live-fixture)
      if [[ -n "${positional[2]-}" ]]; then
        evidence_root="${positional[2]}"
      elif [[ -n "$explicit_root" ]]; then
        evidence_root="$explicit_root"
      else
        evidence_root="$default_root"
      fi
      run_live_fixture "$evidence_root"
      echo "live-fixture-root: $evidence_root"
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
