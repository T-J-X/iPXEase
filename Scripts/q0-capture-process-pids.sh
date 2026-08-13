#!/bin/zsh
set -euo pipefail

capture_executable="${1:-}"
capture_uid="${2:-}"
[[ "$capture_executable" == /* ]] || exit 64
[[ "$capture_uid" =~ '^[0-9]+$' ]] || exit 64
[[ -x /bin/ps && -x /usr/bin/awk && -x /usr/sbin/lsof ]] || exit 1

candidate_pids="$(
  /bin/ps -ww -axo pid=,ruid=,uid=,comm= |
    /usr/bin/awk -v expected_uid="$capture_uid" -v expected_executable="$capture_executable" '
    {
      pid = $1
      real_uid = $2
      effective_uid = $3
      process_executable = $0
      sub(/^[[:space:]]*[0-9]+[[:space:]]+[0-9]+[[:space:]]+[0-9]+[[:space:]]+/, "", process_executable)
      if (real_uid == expected_uid && effective_uid == expected_uid && process_executable == expected_executable) print pid
    }'
)"

for pid in ${(f)candidate_pids}; do
  [[ "$pid" =~ '^[0-9]+$' ]] || continue
  if process_executable="$(
    /usr/sbin/lsof -nP -a -p "$pid" -d txt -Fn 2>/dev/null |
      /usr/bin/awk '/^n/ { print substr($0, 2); exit }'
  )"; then
    :
  else
    process_executable=""
  fi
  if [[ "$process_executable" == "$capture_executable" ]]; then
    print "$pid"
  fi
done
