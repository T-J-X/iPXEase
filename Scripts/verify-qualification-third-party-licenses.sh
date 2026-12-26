#!/bin/zsh

set -euo pipefail

if (( $# != 1 )); then
  print -u2 -- "usage: $0 /path/to/Qualification/ThirdParty"
  exit 64
fi

# :A would follow the very symlink this check must reject.
qualification_root="${1:a}"
manifest="$qualification_root/manifest.json"

if [[ ! -d "$qualification_root" || -L "$qualification_root" ]]; then
  print -u2 -- "Qualification third-party root is missing or symbolic: $qualification_root"
  exit 66
fi
if [[ ! -d "$qualification_root/licenses" || -L "$qualification_root/licenses" ]]; then
  print -u2 -- "Qualification license directory is missing or symbolic: $qualification_root/licenses"
  exit 66
fi
if [[ ! -f "$manifest" || -L "$manifest" ]]; then
  print -u2 -- "Qualification third-party manifest is missing or symbolic: $manifest"
  exit 66
fi

manifest_value() {
  /usr/bin/plutil -extract "$1" raw -o - "$manifest"
}

verify_hash() {
  local component="$1"
  local relative_path
  local expected
  local candidate
  local observed

  relative_path="$(manifest_value "components.${component}.licensePath")"
  expected="$(manifest_value "components.${component}.licenseSHA256")"
  case "$relative_path" in
    licenses/*/*|*..*)
      print -u2 -- "Unsafe qualification license path: $relative_path"
      exit 65
      ;;
    licenses/*) ;;
    *)
      print -u2 -- "Expected qualification license under licenses/: $relative_path"
      exit 65
      ;;
  esac
  candidate="$qualification_root/$relative_path"
  if [[ ! -f "$candidate" || -L "$candidate" ]]; then
    print -u2 -- "Qualification license file is missing or symbolic: $candidate"
    exit 66
  fi
  observed="$(/usr/bin/shasum -a 256 "$candidate" | /usr/bin/awk '{print $1}')"
  if [[ "$observed" != "$expected" ]]; then
    print -u2 -- "Qualification license SHA-256 mismatch: $relative_path"
    print -u2 -- "  expected: $expected"
    print -u2 -- "  observed: $observed"
    exit 65
  fi
}

/usr/bin/plutil -convert binary1 -o /dev/null "$manifest"
[[ "$(manifest_value schemaVersion)" == "1" ]]
[[ "$(manifest_value scope)" == "qualification-host-only" ]]
[[ "$(manifest_value distributedWithPXEase)" == "false" ]]
[[ "$(manifest_value components.swtpm.version)" == "0.10.2" ]]
[[ "$(manifest_value components.swtpm.arm64ExecutableSHA256)" == \
  "538a2dbbadcf907fb3910aa69e11b7c80d333950731809ade67129eda80c9a7a" ]]

verify_hash swtpm
verify_hash libtpms
verify_hash json-glib

print -- "Qualification-only third-party notices passed exact hash verification: $qualification_root"
