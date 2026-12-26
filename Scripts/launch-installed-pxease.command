#!/bin/zsh

set -euo pipefail

source "${0:A:h}/installed-product.zsh"
pxease_installed_app=""
pxease_local_helper_receipt="dev.pxestudio.local-helper.component"

if (( $# > 0 )); then
    case "$1" in
        -h|--help)
            print "Usage: ./Scripts/run.sh"
            print "Opens the installed IPXease application. No sudo is needed."
            print "Start PXE services explicitly with Start inside the app."
            exit 0
            ;;
        *)
            print -u2 "This launcher takes no arguments. Use --help for usage."
            exit 64
            ;;
    esac
fi

if (( EUID == 0 )); then
    print -u2 -- "Launch the installed app from your own account without sudo."
    exit 64
fi
if ! ipxease_select_installed_app; then
    print -u2 "Install or repair a current paired package with macOS Installer, then rerun ./Scripts/run.sh."
    print -u2 "For development, use ./Scripts/launch-latest-debug.command."
    print -u2 "Package and rollback instructions are in README.md and Docs/Development.md."
    exit 1
fi
pxease_installed_app="$REPLY"

if ! /usr/sbin/pkgutil --pkg-info "$pxease_local_helper_receipt" >/dev/null 2>&1; then
    print "IPXease is installed, but the local-helper package receipt was not found."
    print "Opening the app anyway; helper state may report unavailable until the package is installed."
    print
fi

print "Opening $pxease_installed_app"
/usr/bin/open "$pxease_installed_app"
