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

print -- "Developer directory: $developer_dir"
print -- "$(DEVELOPER_DIR="$developer_dir" /usr/bin/xcodebuild -version | tr '\n' ' ')"

if [[ -n "$log_path" ]]; then
  log_parent="${log_path:h}"
  mkdir -p "$log_parent"
  set +e
  DEVELOPER_DIR="$developer_dir" "$project_root/Scripts/check.sh" 2>&1 | tee "$log_path"
  check_exit="${pipestatus[1]}"
  set -e
else
  set +e
  DEVELOPER_DIR="$developer_dir" "$project_root/Scripts/check.sh"
  check_exit=$?
  set -e
fi

if (( check_exit == 0 )); then
  print -- "Canonical check passed (exit 0)."
else
  print -u2 -- "Canonical check failed (exit $check_exit)."
fi
exit "$check_exit"
