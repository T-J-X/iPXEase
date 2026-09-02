#!/bin/zsh
set -euo pipefail

capture_executable="${1:-}"
capture_uid="${2:-}"
extra_executable="${3:-}"
[[ "$capture_executable" == /* ]] || exit 64
[[ "$capture_uid" =~ '^[0-9]+$' ]] || exit 64
if [[ -n "$extra_executable" ]]; then
  [[ "$extra_executable" == /* ]] || exit 64
fi
[[ -x /bin/ps && -x /usr/bin/awk && -x /usr/sbin/lsof ]] || exit 1
capture_executable_name="${capture_executable##*/}"
extra_executable_name=""
[[ -z "$extra_executable" ]] || extra_executable_name="${extra_executable##*/}"

candidate_pids="$(
  /bin/ps -ww -axo pid=,ruid=,uid=,comm= |
    /usr/bin/awk -v expected_uid="$capture_uid" \
                 -v expected_executable="$capture_executable" \
                 -v expected_name="$capture_executable_name" \
                 -v extra_executable="$extra_executable" \
                 -v extra_name="$extra_executable_name" '
    {
      pid = $1
      real_uid = $2
      effective_uid = $3
      process_executable = $0
      sub(/^[[:space:]]*[0-9]+[[:space:]]+[0-9]+[[:space:]]+[0-9]+[[:space:]]+/, "", process_executable)
      # macOS LaunchServices commonly reports an application bundle
      # executable through `comm` as its basename (for example `PXE Studio`),
      # while lsof still exposes the authoritative full path below. Keep the
      # basename as a candidate hint only; never accept it without the exact
      # open-text path check.
      matched = (process_executable == expected_executable || process_executable == expected_name)
      if (!matched && extra_executable != "" &&
          (process_executable == extra_executable || process_executable == extra_name)) matched = 1
      if (real_uid == expected_uid && effective_uid == expected_uid && matched) print pid
    }'
)"

for pid in ${(f)candidate_pids}; do
  [[ "$pid" =~ '^[0-9]+$' ]] || continue
  if process_executables="$(
    /usr/sbin/lsof -nP -a -p "$pid" -d txt -Fn 2>/dev/null |
      /usr/bin/awk '/^n/ { print substr($0, 2) }'
  )"; then
    :
  else
    process_executables=""
  fi
  if print -r -- "$process_executables" | /usr/bin/awk \
    -v expected_executable="$capture_executable" \
    -v extra_executable="$extra_executable" \
    '($0 == expected_executable || (extra_executable != "" && $0 == extra_executable)) { found = 1 }
     END { exit(found ? 0 : 1) }'; then
    print "$pid"
  fi
done
