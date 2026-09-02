#!/bin/zsh
set -euo pipefail

# Build 116 is the repaired Pass 10 route. Keep the full implementation in
# the retained Build 115 launcher so both identities share one reviewed
# transaction implementation; this wrapper selects the installed bundle and
# supplies the new monotonic app identity.
project_root="${0:A:h:h}"
installed_bundle='/Applications/PXE Studio.app'
bundled_qualification_root="$installed_bundle/Contents/Resources/QualificationBundle"
if [[ "$project_root" != "$bundled_qualification_root" ]]; then
  bundled_launcher="$bundled_qualification_root/Scripts/run-pass10-windows-unattended-smb-build116.sh"
  [[ -f "$bundled_launcher" && ! -L "$bundled_launcher" ]] || {
    print -u2 -- "pass10-unattended-smb-build116: installed Build 116 launcher is unavailable"
    exit 64
  }
  exec "$bundled_launcher" "$@"
fi

export PXE_PASS10_BUILD=116
exec "$project_root/Scripts/run-pass10-windows-unattended-smb-build115.sh" "$@"
