#!/bin/zsh
set -euo pipefail

project_root="${0:A:h:h}"
# The normal app entry point launches the installed app. Installation and
# attended/unattended network qualification each have explicit, separate scripts.
exec "$project_root/Scripts/launch-installed-pxease.command" "$@"
