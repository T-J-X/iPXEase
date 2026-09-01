#!/bin/zsh
set -euo pipefail

app_path="/Applications/PXE Studio.app"
support_root="/Library/Application Support/PXE Studio"
local_pair_root="/Library/Application Support/PXEase"
local_pair_path="$local_pair_root/peer-pair.plist"
legacy_daemon_root="/Library/LaunchDaemons"
legacy_daemon_plist="$legacy_daemon_root/dev.pxestudio.daemon.plist"
expected_helper_identifier="dev.pxestudio.daemon"
expected_legacy_program="$app_path/Contents/Library/LaunchServices/PXEStudioDaemon"
service_name="_pxestudio"
component_receipt="dev.pxestudio.app.component"
local_component_receipt="dev.pxestudio.local-helper.component"
purge=false

usage() {
  echo "Usage: sudo ./Scripts/uninstall.sh [--purge-managed-library]"
  echo "Without --purge-managed-library, the managed library and service identity are retained for reinstall."
}

refuse_managed_mounts() {
  local mount_line
  local mount_point

  while IFS= read -r mount_line; do
    [[ "$mount_line" == *" on "*" ("* ]] || continue
    mount_point="${mount_line##* on }"
    mount_point="${mount_point% \(*}"
    if [[ "$mount_point" == "$support_root" ||
          "$mount_point" == "$support_root"/* ]]; then
      echo "Refusing to purge managed data containing a mounted filesystem: $mount_point" >&2
      return 65
    fi
  done < <(/sbin/mount)
}

if (( $# > 1 )); then
  usage >&2
  exit 64
fi
if (( $# == 1 )); then
  if [[ "$1" != "--purge-managed-library" ]]; then
    usage >&2
    exit 64
  fi
  purge=true
fi
if (( EUID != 0 )); then
  echo "PXEase uninstall must run as root." >&2
  exit 77
fi

if /bin/launchctl print system/dev.pxestudio.daemon >/dev/null 2>&1; then
  echo "The privileged helper is still registered or running." >&2
  echo "Open PXEase → Settings → Security, stop services, and remove the helper first." >&2
  exit 65
fi
if /usr/bin/pgrep -f '^/Applications/PXE Studio[.]app/' >/dev/null 2>&1; then
  echo "A PXEase process is still running. Quit the app and retry." >&2
  exit 65
fi
if [[ -d "$support_root" ]]; then
  if /usr/bin/hdiutil info | /usr/bin/grep -F "$support_root" >/dev/null 2>&1; then
    echo "A PXEase managed image is still mounted. Reinstall and run Stop/repair before uninstalling." >&2
    exit 65
  fi
  for active_ledger in \
    "$support_root/State/dnsmasq-process.json" \
    "$support_root/State/http-process.json"; do
    if [[ -e "$active_ledger" ]]; then
      echo "An owned-process ledger remains: $active_ledger" >&2
      echo "Reinstall and run helper repair so exact PID cleanup can complete." >&2
      exit 65
    fi
  done
  share_ledger="$support_root/State/smb-shares.json"
  if [[ -f "$share_ledger" &&
        "$(/bin/cat "$share_ledger" | /usr/bin/tr -d '[:space:]')" != "[]" ]]; then
    echo "The helper still records PXEase-owned SMB shares. Reinstall and run Stop/repair first." >&2
    exit 65
  fi
  mount_ledger_root="$support_root/State/windows-mounts"
  if [[ -d "$mount_ledger_root" &&
        -n "$(/usr/bin/find "$mount_ledger_root" -mindepth 1 -maxdepth 1 -print -quit)" ]]; then
    echo "Windows mount recovery ledgers remain. Reinstall and run Stop/repair first." >&2
    exit 65
  fi
fi

if [[ -e "$app_path" || -L "$app_path" ]]; then
  if [[ ! -d "$app_path" || -L "$app_path" ||
        "$(/usr/bin/stat -f '%Su' "$app_path")" != "root" ]]; then
    echo "Refusing to remove an unexpected or non-root-owned application path: $app_path" >&2
    exit 65
  fi
fi

if [[ -e "$local_pair_root" || -L "$local_pair_root" ]]; then
  local_pair_root_mode="$(/usr/bin/stat -f '%Lp' "$local_pair_root")"
  if [[ ! -d "$local_pair_root" || -L "$local_pair_root" ||
        "$(/usr/bin/stat -f '%Su' "$local_pair_root")" != "root" ]]; then
    echo "Refusing to remove an unexpected or non-root-owned local helper pair path: $local_pair_root" >&2
    exit 65
  fi
  if (( (8#$local_pair_root_mode & 8#022) != 0 )); then
    echo "Refusing to remove a writable local helper pair path: $local_pair_root" >&2
    exit 65
  fi
  local_pair_mode="$(/usr/bin/stat -f '%Lp' "$local_pair_path")"
  if [[ ! -f "$local_pair_path" || -L "$local_pair_path" ||
        "$(/usr/bin/stat -f '%Su' "$local_pair_path")" != "root" ||
        "$(/usr/bin/stat -f '%l' "$local_pair_path")" != "1" ]]; then
    echo "Refusing to remove an unexpected local helper pairing manifest." >&2
    exit 65
  fi
  if (( (8#$local_pair_mode & 8#022) != 0 )); then
    echo "Refusing to remove a writable local helper pairing manifest." >&2
    exit 65
  fi
  unexpected_pair_content="$(/usr/bin/find -P "$local_pair_root" -mindepth 1 -maxdepth 1 ! -name peer-pair.plist -print -quit)"
  if [[ -n "$unexpected_pair_content" ]]; then
    echo "Refusing to remove unexpected content beside the local helper pairing manifest." >&2
    exit 65
  fi
fi

user_exists=false
group_exists=false
if [[ "$purge" == true ]]; then
  /usr/bin/dscl . -read "/Users/$service_name" >/dev/null 2>&1 && user_exists=true
  /usr/bin/dscl . -read "/Groups/$service_name" >/dev/null 2>&1 && group_exists=true
  if [[ "$user_exists" != "$group_exists" ]]; then
    echo "A partial _pxestudio identity remains; it was not deleted automatically." >&2
    exit 65
  fi

  if [[ -e "$support_root" || -L "$support_root" ]]; then
    if [[ ! -d "$support_root" || -L "$support_root" ||
          "$(/usr/bin/stat -f '%Su' "$support_root")" != "root" ]]; then
      echo "Refusing to purge an unexpected or non-root-owned support path: $support_root" >&2
      exit 65
    fi
    refuse_managed_mounts
    if [[ -n "$(/usr/bin/find -P "$support_root" -type l -print -quit)" ]]; then
      echo "Refusing to purge managed data containing a symbolic link." >&2
      exit 65
    fi
    if [[ -n "$(/usr/bin/find -P "$support_root" -type f -links +1 -print -quit)" ]]; then
      echo "Refusing to purge managed data containing a hard-linked file." >&2
      exit 65
    fi
    if [[ "$user_exists" == true ]]; then
      unexpected_owner="$(/usr/bin/find -P "$support_root" ! -user root ! -user "$service_name" -print -quit)"
    else
      unexpected_owner="$(/usr/bin/find -P "$support_root" ! -user root -print -quit)"
    fi
    if [[ -n "$unexpected_owner" ]]; then
      echo "Refusing to purge managed data owned by an unexpected account." >&2
      exit 65
    fi
  fi

  if [[ "$user_exists" == true ]]; then
    uid="$(/usr/bin/dscl . -read "/Users/$service_name" UniqueID | /usr/bin/awk -F ': ' '{ print $2 }')"
    gid="$(/usr/bin/dscl . -read "/Groups/$service_name" PrimaryGroupID | /usr/bin/awk -F ': ' '{ print $2 }')"
    user_gid="$(/usr/bin/dscl . -read "/Users/$service_name" PrimaryGroupID | /usr/bin/awk -F ': ' '{ print $2 }')"
    home="$(/usr/bin/dscl . -read "/Users/$service_name" NFSHomeDirectory | /usr/bin/awk -F ': ' '{ print $2 }')"
    shell="$(/usr/bin/dscl . -read "/Users/$service_name" UserShell | /usr/bin/awk -F ': ' '{ print $2 }')"
    hidden="$(/usr/bin/dscl . -read "/Users/$service_name" IsHidden | /usr/bin/awk -F ': ' '{ print $2 }')"
    password="$(/usr/bin/dscl . -read "/Users/$service_name" Password | /usr/bin/awk -F ': ' '{ print $2 }')"
    group_members="$(/usr/bin/dscl . -read "/Groups/$service_name" GroupMembership 2>/dev/null | /usr/bin/awk -F ': ' '{ print $2 }')"
    explicit_groups="$(/usr/bin/dscl . -search /Groups GroupMembership "$service_name" 2>/dev/null |
      /usr/bin/awk -v service="$service_name" '$1 != service { print $1; exit }')"
    if [[ "$uid" != "$gid" || "$user_gid" != "$gid" ||
          "$home" != "/var/empty" || "$shell" != "/usr/bin/false" ||
          "$hidden" != "1" || "$password" != "*" ||
          (-n "$group_members" && "$group_members" != "$service_name") ||
          -n "$explicit_groups" ]]; then
      echo "The existing _pxestudio identity does not match PXEase's locked contract and was not deleted." >&2
      exit 65
    fi
    if [[ "$(/usr/bin/dscl . -search /Users UniqueID "$uid" | /usr/bin/awk '$2 == "UniqueID" { print $1 }')" != "$service_name" ||
          "$(/usr/bin/dscl . -search /Groups PrimaryGroupID "$gid" | /usr/bin/awk '$2 == "PrimaryGroupID" { print $1 }')" != "$service_name" ]]; then
      echo "The _pxestudio numeric identity is not unique and was not deleted." >&2
      exit 65
    fi
    for process_uid_selector in -U -u; do
      if /usr/bin/pgrep "$process_uid_selector" "$uid" >/dev/null 2>&1; then
        echo "A live process still uses the _pxestudio numeric identity; managed data and identity were retained." >&2
        exit 65
      else
        pgrep_status=$?
        if (( pgrep_status != 1 )); then
          echo "Could not prove that the _pxestudio numeric identity has no live processes; managed data and identity were retained." >&2
          exit 65
        fi
      fi
    done
  fi
fi

if [[ -e "$legacy_daemon_root" || -L "$legacy_daemon_root" ]]; then
  if [[ ! -d "$legacy_daemon_root" || -L "$legacy_daemon_root" ||
        "$(/usr/bin/stat -f '%Su' "$legacy_daemon_root")" != "root" ]]; then
    echo "Refusing to inspect an unexpected or non-root-owned launch daemon directory: $legacy_daemon_root" >&2
    exit 65
  fi
fi
if [[ -e "$legacy_daemon_plist" || -L "$legacy_daemon_plist" ]]; then
  if [[ ! -f "$legacy_daemon_plist" || -L "$legacy_daemon_plist" ||
        "$(/usr/bin/stat -f '%Su' "$legacy_daemon_plist")" != "root" ||
        "$(/usr/bin/stat -f '%l' "$legacy_daemon_plist")" != "1" ]]; then
    echo "Refusing to remove an unexpected or non-root-owned local launch daemon plist." >&2
    exit 65
  fi
  if (( (8#$(/usr/bin/stat -f '%Lp' "$legacy_daemon_plist") & 8#022) != 0 )); then
    echo "Refusing to remove a writable local launch daemon plist." >&2
    exit 65
  fi
  escaped_helper_identifier="${expected_helper_identifier//./\\.}"
  if [[ "$(/usr/bin/plutil -extract Label raw -o - "$legacy_daemon_plist")" != "$expected_helper_identifier" ||
        "$(/usr/bin/plutil -extract ProgramArguments.0 raw -o - "$legacy_daemon_plist")" != "$expected_legacy_program" ||
        "$(/usr/bin/plutil -extract "MachServices.${escaped_helper_identifier}" raw -o - "$legacy_daemon_plist")" != "true" ]]; then
    echo "Refusing to remove a local launch daemon plist with an unexpected contract." >&2
    exit 65
  fi
  if /usr/bin/plutil -extract ProgramArguments.1 raw -o - "$legacy_daemon_plist" >/dev/null 2>&1; then
    # The embedded SMAppService form has no explicit argument. The local
    # package form is the same authenticated data-plane runner with the exact
    # --runner-only spelling.
    if [[ "$(/usr/bin/plutil -extract ProgramArguments.1 raw -o - "$legacy_daemon_plist")" != "--runner-only" ]]; then
      echo "Refusing to remove a local launch daemon plist with unexpected extra arguments." >&2
      exit 65
    fi
  fi
  if /usr/bin/plutil -extract ProgramArguments.2 raw -o - "$legacy_daemon_plist" >/dev/null 2>&1; then
    echo "Refusing to remove a local launch daemon plist with unexpected extra arguments." >&2
    exit 65
  fi
fi

# Every refusal above is read-only. Mutations begin only after the complete
# retain or purge preflight has succeeded.
if [[ -e "$app_path" || -L "$app_path" ]]; then
  /bin/rm -rf -- "$app_path"
  echo "Removed: $app_path"
fi
if [[ -e "$local_pair_root" || -L "$local_pair_root" ]]; then
  /bin/rm -rf -- "$local_pair_root"
  echo "Removed: $local_pair_root"
fi
if [[ -e "$legacy_daemon_plist" || -L "$legacy_daemon_plist" ]]; then
  /bin/rm -f -- "$legacy_daemon_plist"
  echo "Removed: $legacy_daemon_plist"
fi

if [[ "$purge" != true ]]; then
  /usr/sbin/pkgutil --forget "$component_receipt" >/dev/null 2>&1 || true
  /usr/sbin/pkgutil --forget "$local_component_receipt" >/dev/null 2>&1 || true
  echo "Retained managed data and _pxestudio identity for a future reinstall: $support_root"
  exit 0
fi

if [[ -e "$support_root" || -L "$support_root" ]]; then
  /bin/rm -rf -- "$support_root"
  echo "Purged PXEase-managed data: $support_root"
fi

if [[ "$user_exists" == true ]]; then
  /usr/bin/dscl . -delete "/Users/$service_name"
  /usr/bin/dscl . -delete "/Groups/$service_name"
  /usr/bin/dscacheutil -flushcache
  echo "Removed the locked _pxestudio user and group."
fi

/usr/sbin/pkgutil --forget "$component_receipt" >/dev/null 2>&1 || true
/usr/sbin/pkgutil --forget "$local_component_receipt" >/dev/null 2>&1 || true

echo "PXEase full uninstall completed."
