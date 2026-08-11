#!/bin/zsh

if [[ -z "${ZSH_VERSION-}" ]]; then
  exec /bin/zsh "$0" "$@"
fi

set -uo pipefail

project_root="${0:A:h:h}"
developer_dir="${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}"
log_path=""

usage() {
  cat <<'EOF'
Usage: Scripts/check-beta5.sh [--log PATH]

Runs the canonical PXEase check with Xcode beta 5 and preserves the real
Scripts/check.sh exit code. Without --log, output goes to the terminal only.
DEVELOPER_DIR may be set to override the beta-5 path explicitly.
EOF
}

while (( $# )); do
  case "$1" in
    --log)
      if (( $# < 2 )); then
        print -u2 -- "--log requires a path"
        exit 64
      fi
      log_path="$2"
      shift 2
      ;;
    --help|-h)
      usage
      exit 0
      ;;
    *)
      print -u2 -- "unknown argument: $1"
      usage >&2
      exit 64
      ;;
  esac
done

if [[ ! -x "$developer_dir/usr/bin/xcodebuild" ]]; then
  print -u2 -- "Xcode toolchain not found: $developer_dir"
  exit 69
fi

xcode_version_output="$(DEVELOPER_DIR="$developer_dir" /usr/bin/xcodebuild -version 2>&1)" || {
  print -u2 -- "Unable to query Xcode version from: $developer_dir"
  print -u2 -- "$xcode_version_output"
  exit 69
}
if ! print -r -- "$xcode_version_output" | /usr/bin/grep -Fqx "Xcode 27.0" ||
   ! print -r -- "$xcode_version_output" | /usr/bin/grep -Fqx "Build version 27A5237l"; then
  print -u2 -- "Expected Xcode beta 5 build 27A5237l. Received:"
  print -u2 -- "$xcode_version_output"
  exit 69
fi

print -- "Developer directory: $developer_dir"
print -- "$xcode_version_output"

if [[ -n "$log_path" ]]; then
  if [[ -e "$log_path" || -L "$log_path" ]]; then
    print -u2 -- "Refusing to overwrite existing evidence log: $log_path"
    exit 73
  fi
  log_parent="${log_path:h}"
  mkdir -p "$log_parent"
  set +e
  DEVELOPER_DIR="$developer_dir" "$project_root/Scripts/check.sh" 2>&1 | tee "$log_path"
  pipeline_status=("${pipestatus[@]}")
  check_exit="${pipeline_status[1]}"
  tee_exit="${pipeline_status[2]}"
  set -e
  if (( tee_exit != 0 )); then
    print -u2 -- "Evidence log retention failed (tee exit $tee_exit): $log_path"
  fi
else
  set +e
  DEVELOPER_DIR="$developer_dir" "$project_root/Scripts/check.sh"
  check_exit=$?
  tee_exit=0
  set -e
fi

final_exit="$check_exit"
if (( final_exit == 0 && tee_exit != 0 )); then
  final_exit=74
fi
if (( final_exit == 0 )); then
  print -- "Canonical check passed (exit 0)."
else
  print -u2 -- "Canonical check failed (check exit $check_exit, log exit $tee_exit)."
fi
exit "$final_exit"
