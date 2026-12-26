#!/bin/zsh
set -euo pipefail

# Explicit administrator recovery. The companion admits only its protected
# current journal or a strict journal basename, never an arbitrary app path.
if (( EUID != 0 )); then
  print -u2 -- 'Run this recovery explicitly with administrator privileges.'
  exit 77
fi
if (( $# != 0 )); then
  if (( $# != 2 )) || [[ "$1" != --journal-id || ! "$2" =~ '^migration-[A-Za-z0-9_-]{1,100}$' ]]; then
    print -u2 -- 'Usage: rollback-product-rename.sh [--journal-id migration-ID]'
    exit 64
  fi
fi
companion_script="${0:A:h}/product-migration.zsh"
[[ -f "$companion_script" && ! -L "$companion_script" ]] || {
  print -u2 -- 'The reviewed product-migration.zsh companion is missing.'
  exit 66
}
exec /bin/zsh "$companion_script" rollback "$@"
