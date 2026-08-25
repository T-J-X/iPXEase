#!/bin/zsh
set -euo pipefail

# Remove only superseded Q0 process trees for one exact transaction identity.
# Package installation and live transaction ownership are deliberately separate:
# installing a helper must not silently kill a running session, while starting
# a new session must not inherit an older session for the same image/profile.

profile_id=""
image_id=""
source_mode=""
evidence_base="/Users/terry/Documents/PXE-Evidence"
exclude_root=""
exclude_pid="$$"
current_log=""
dry_run=0

usage() {
  cat <<'EOF'
Usage:
  cleanup-stale-q0-transactions.sh \
    --profile <uuid> --capture-image <uuid> --source-mode <mode> [options]

Options:
  --evidence-base <directory>  Only roots below this directory are logged
  --exclude-root <directory>   Never select this transaction root
  --exclude-pid <pid>          Protect this process and its ancestors
  --log <file>                 Also append the result to the new transaction
  --dry-run                    Report matches without signalling processes
EOF
}

fail() {
  print -u2 -- "stale-q0-cleanup: $*"
  exit 64
}

while (($#)); do
  case "$1" in
    --profile) profile_id="${2:?missing profile UUID}"; shift 2 ;;
    --capture-image) image_id="${2:?missing image UUID}"; shift 2 ;;
    --source-mode) source_mode="${2:?missing source mode}"; shift 2 ;;
    --evidence-base) evidence_base="${2:?missing evidence base}"; shift 2 ;;
    --exclude-root) exclude_root="${2:?missing excluded root}"; shift 2 ;;
    --exclude-pid) exclude_pid="${2:?missing excluded PID}"; shift 2 ;;
    --log) current_log="${2:?missing log path}"; shift 2 ;;
    --dry-run) dry_run=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) usage; fail "unknown option: $1" ;;
  esac
done

[[ "$profile_id" =~ '^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$' ]] ||
  fail "profile must be a UUID"
[[ "$image_id" =~ '^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$' ]] ||
  fail "capture image must be a UUID"
[[ "$source_mode" == profile || "$source_mode" == local || "$source_mode" == authenticated-smb ]] ||
  fail "source mode is not supported: $source_mode"
[[ "$exclude_pid" =~ '^[0-9]+$' ]] || fail "excluded PID is not numeric"

evidence_base="${evidence_base:A}"
[[ -d "$evidence_base" ]] || fail "evidence base does not exist: $evidence_base"
if [[ -n "$exclude_root" ]]; then
  exclude_root="${exclude_root:A}"
fi

typeset -A ppid_by_pid command_by_pid excluded selected root_by_pid
ps_snapshot="$(/bin/ps -axo pid=,ppid=,command=)"
while IFS= read -r line; do
  [[ "$line" =~ '^[[:space:]]*([0-9]+)[[:space:]]+([0-9]+)[[:space:]]+(.*)$' ]] || continue
  pid="${match[1]}"
  ppid_by_pid[$pid]="${match[2]}"
  command_by_pid[$pid]="${match[3]}"
done <<< "$ps_snapshot"

# Protect the cleanup process, its q0 parent, and any wrapper that launched it.
cursor="$exclude_pid"
while [[ -n "$cursor" && "$cursor" != 0 ]]; do
  excluded[$cursor]=1
  cursor="${ppid_by_pid[$cursor]-0}"
done

for pid in ${(k)command_by_pid}; do
  command_line="${command_by_pid[$pid]}"
  [[ -z "${excluded[$pid]-}" ]] || continue
  [[ "$command_line" == *"/Scripts/run-q0-product-transaction.sh"* ]] || continue
  [[ "$command_line" == *"--profile $profile_id"* ]] || continue
  [[ "$command_line" == *"--capture-image $image_id"* ]] || continue
  [[ "$command_line" == *"--source-mode $source_mode"* ]] || continue

  transaction_root=""
  if [[ "$command_line" =~ --root[[:space:]]+([^[:space:]]+) ]]; then
    transaction_root="${match[1]}"
  fi
  if [[ -n "$transaction_root" ]]; then
    case "$transaction_root" in
      "$evidence_base"/*) ;;
      *) transaction_root="" ;;
    esac
  fi
  [[ -n "$transaction_root" && "$transaction_root" != "$exclude_root" ]] || continue
  selected[$pid]=1
  root_by_pid[$pid]="$transaction_root"
done

collect_descendants() {
  local parent="$1" child
  for child in ${(k)ppid_by_pid}; do
    [[ "${ppid_by_pid[$child]}" == "$parent" ]] || continue
    [[ -z "${excluded[$child]-}" && -z "${selected[$child]-}" ]] || continue
    selected[$child]=1
    root_by_pid[$child]="${root_by_pid[$parent]-}"
    collect_descendants "$child"
  done
}

for pid in ${(k)selected}; do
  collect_descendants "$pid"
done

selected_pids=($(printf '%s\n' ${(k)selected} | sort -n))
timestamp="$(/bin/date -u +%Y-%m-%dT%H:%M:%SZ)"
summary="stale-q0-cleanup: timestamp=$timestamp profile=$profile_id image=$image_id source=$source_mode dry-run=$dry_run matched=${#selected_pids}"
print -- "$summary"

append_log() {
  local destination="$1"
  local message="$2"
  [[ -n "$destination" ]] || return 0
  /bin/mkdir -p "${destination:h}" 2>/dev/null || true
  print -- "$message" >> "$destination" 2>/dev/null || true
}

append_log "$current_log" "$summary"
for pid in "${selected_pids[@]}"; do
  transaction_root="${root_by_pid[$pid]-}"
  command_line="${command_by_pid[$pid]-unknown}"
  line="stale-q0-cleanup: pid=$pid root=$transaction_root command=$command_line"
  print -- "$line"
  if [[ -n "$transaction_root" ]]; then
    append_log "$transaction_root/stale-transaction-cleanup.txt" "$line"
  fi
done

if (( dry_run || ${#selected_pids} == 0 )); then
  exit 0
fi

# Signal descendants and q0 roots as one bounded ownership tree. The selected
# set is already restricted by exact profile/image/source arguments and cannot
# include the current process or its ancestors.
for pid in "${selected_pids[@]}"; do
  /bin/kill -TERM "$pid" 2>/dev/null || true
done
for _ in {1..30}; do
  alive=0
  for pid in "${selected_pids[@]}"; do
    if /bin/kill -0 "$pid" 2>/dev/null; then
      alive=1
      break
    fi
  done
  (( alive == 0 )) && break
  /bin/sleep 0.1
done
for pid in "${selected_pids[@]}"; do
  /bin/kill -KILL "$pid" 2>/dev/null || true
done

remaining=0
for pid in "${selected_pids[@]}"; do
  /bin/kill -0 "$pid" 2>/dev/null && remaining=1
done
result="stale-q0-cleanup: result=$([[ $remaining == 0 ]] && print PASS || print FAIL) matched=${#selected_pids}"
print -- "$result"
append_log "$current_log" "$result"
for pid in "${selected_pids[@]}"; do
  transaction_root="${root_by_pid[$pid]-}"
  if [[ -n "$transaction_root" ]]; then
    append_log "$transaction_root/stale-transaction-cleanup.txt" "$result pid=$pid"
  fi
done
(( remaining == 0 )) || exit 1
