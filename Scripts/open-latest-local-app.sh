#!/bin/zsh
set -euo pipefail
setopt null_glob

repo_root="${0:A:h:h}"
typeset -a candidates

if [[ "${1:-}" == "--print" ]]; then
    print_only=1
else
    print_only=0
fi

for app in \
    "$repo_root"/.build/validation/*/'PXE Studio.app' \
    "$repo_root"/.build/xcode-*/Build/Products/*/'PXE Studio.app' \
    "$repo_root"/dist/'PXE Studio.app' \
    "$repo_root"/dist/local-helper/'PXE Studio.app'; do
    [[ -d "$app" ]] || continue
    [[ -f "$app/Contents/Info.plist" ]] || continue
    [[ -x "$app/Contents/MacOS/PXE Studio" ]] || continue
    candidates+=("$app")
done

if (( ${#candidates} == 0 )); then
    print -u2 "No built PXEase application was found. Build an arm64 Debug or local-helper artifact first."
    exit 1
fi

latest="${candidates[1]}"
latest_mtime=$(stat -f %m "$latest")
for app in "${candidates[@]:1}"; do
    mtime=$(stat -f %m "$app")
    if (( mtime > latest_mtime )); then
        latest="$app"
        latest_mtime=$mtime
    fi
done

if (( print_only )); then
    print "Latest local PXEase build: $latest"
else
    print "Opening latest local PXEase build: $latest"
    open "$latest"
fi
