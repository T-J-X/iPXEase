#!/bin/zsh

set -euo pipefail

if (( $# != 1 )); then
    print -u2 "usage: $0 /path/to/PXE\\ Studio.app"
    exit 64
fi

app_path=$1
executable_path="$app_path/Contents/MacOS/PXE Studio"

if [[ ! -f "$executable_path" ]]; then
    print -u2 "production app executable not found: $executable_path"
    exit 66
fi

fixture_markers=(
    LocalStudioService
    PXE_STUDIO_DEMO_MODE
    PXE_STUDIO_FIXTURE_STATE
    PXE_STUDIO_FIXTURE_REMOVAL
    "Local preview · no network changes"
    "ASUS Zephyrus"
    "ThinkPad T14"
    "2C:F0:5D:8A:14:7E"
    "98:FA:9B:31:0C:52"
)

executable_strings=$(mktemp -t pxe-production-strings.XXXXXX)
trap 'rm -f "$executable_strings"' EXIT
/usr/bin/strings "$executable_path" > "$executable_strings"

for marker in "${fixture_markers[@]}"; do
    if /usr/bin/grep -Fq -- "$marker" "$executable_strings"; then
        print -u2 "shipping fixture marker found in production executable: $marker"
        exit 1
    fi
done

print "Production app fixture guard passed: $executable_path"
