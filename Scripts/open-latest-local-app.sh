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

# Prefer the current product. The previous basename remains a bounded fallback
# for retained development artifacts, with its matching executable and identity.
for product in IPXease 'PXE Studio'; do
    for app in \
        "$repo_root"/.build/validation/*/"$product.app" \
        "$repo_root"/.build/xcode-*/Build/Products/*/"$product.app" \
        "$repo_root"/dist/"$product.app" \
        "$repo_root"/dist/local-helper/"$product.app"; do
        [[ -d "$app" && ! -L "$app" ]] || continue
        [[ -f "$app/Contents/Info.plist" && ! -L "$app/Contents/Info.plist" ]] || continue
        [[ "$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - "$app/Contents/Info.plist" 2>/dev/null)" == dev.pxestudio.app ]] || continue
        [[ "$(/usr/bin/plutil -extract CFBundleExecutable raw -o - "$app/Contents/Info.plist" 2>/dev/null)" == "$product" ]] || continue
        [[ -x "$app/Contents/MacOS/$product" && ! -L "$app/Contents/MacOS/$product" ]] || continue
        candidates+=("$app")
    done
    (( ${#candidates} == 0 )) || break
done

if (( ${#candidates} == 0 )); then
    print -u2 "No built IPXease application was found. Build an arm64 Debug or local-helper artifact first."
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
    print "Latest local IPXease build: $latest"
else
    print "Opening latest local IPXease build: $latest"
    open "$latest"
fi
