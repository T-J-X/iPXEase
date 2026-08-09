#!/bin/zsh

set -euo pipefail

pxease_installed_app="/Applications/PXE Studio.app"
pxease_local_helper_receipt="dev.pxestudio.local-helper.component"

if [[ ! -d "$pxease_installed_app" ]]; then
    print -u2 "PXEase is not installed at $pxease_installed_app"
    print -u2 "Build and install the local-helper package first, then rerun this launcher."
    read -k 1 "?Press any key to close."
    exit 1
fi

if ! /usr/sbin/pkgutil --pkg-info "$pxease_local_helper_receipt" >/dev/null 2>&1; then
    print "PXEase is installed, but the local-helper package receipt was not found."
    print "Opening the app anyway; helper state may report unavailable until the package is installed."
    print
fi

print "Opening $pxease_installed_app"
/usr/bin/open -n "$pxease_installed_app"
