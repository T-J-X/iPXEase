#!/bin/zsh
# Read-only lookup shared by the operator launchers. Paths and signing identities
# remain fixed during the visible product rename; no launchd mutation occurs here.

ipxease_no_writable_acl() {
  setopt localoptions pipefail
  /bin/ls -lde "$1" | /usr/bin/awk '
    NR > 1 && / allow / && /(^|[ ,])(write|append|add_file|add_subdirectory|delete|delete_child|writeattr|writeextattr|writesecurity|chown)(,|$)/ {bad=1}
    END {exit (bad || NR == 0)}' || return 65
}

ipxease_stat_matches() {
  local value
  value="$(/usr/bin/stat -f "$2" "$1")" || return 65
  [[ "$value" == "$3" ]]
}

ipxease_read_mode() {
  local permissions
  permissions="$(/usr/bin/stat -f '%Lp' "$1")" || return 65
  # zsh interprets an empty octal operand as zero.
  [[ -n "$permissions" && "$permissions" != *[^0-7]* && ${#permissions} -le 4 ]] || return 65
  print -r -- "$permissions"
}

ipxease_applications_parent() {
  local applications_path="$1" parent_mode
  [[ -d "$applications_path" && ! -L "$applications_path" ]] || return 65
  ipxease_stat_matches "$applications_path" '%u' 0 || return 65
  parent_mode="$(ipxease_read_mode "$applications_path")" || return 65
  (( (8#$parent_mode & 8#002) == 0 )) || return 65
  if (( (8#$parent_mode & 8#020) != 0 )); then
    # macOS normally ships /Applications root:admin 0775. Its existing admin
    # write permission is not a reason to alter system directory policy.
    [[ "$parent_mode" == 775 ]] && ipxease_stat_matches "$applications_path" '%g' 80 || return 65
  fi
  ipxease_no_writable_acl "$applications_path"
}

ipxease_protected_entry() {
  local entry_mode
  ipxease_stat_matches "$1" '%Su' root || return 65
  entry_mode="$(ipxease_read_mode "$1")" || return 65
  (( (8#$entry_mode & 8#022) == 0 )) && ipxease_no_writable_acl "$1"
}

ipxease_protected_directory() {
  [[ -d "$1" && ! -L "$1" ]] && ipxease_protected_entry "$1"
}

ipxease_protected_file() {
  [[ -f "$1" && ! -L "$1" ]] && ipxease_stat_matches "$1" '%l' 1 && ipxease_protected_entry "$1"
}

ipxease_plist_matches() {
  local value
  value="$(/usr/bin/plutil -extract "$2" raw -o - "$1")" || return 65
  [[ "$value" == "$3" ]]
}

ipxease_select_installed_app() {
  setopt localoptions pipefail
  local modern_app="/Applications/IPXease.app"
  local previous_app="/Applications/PXE Studio.app"
  local pair_root="/Library/Application Support/PXEase"
  local pair_path="$pair_root/peer-pair.plist"
  local app executable helper job program details helper_details team architecture actual expected shape query_status
  local nonroot writable bundle_links bundle_link resolved_bundle_link
  REPLY=""

  if job="$(/bin/launchctl print system/dev.pxestudio.daemon 2>&1)"; then
    program="$(/usr/bin/printf '%s\n' "$job" | /usr/bin/awk -F ' = ' '/^[[:space:]]*program = / { print $2; exit }')"
    case "$program" in
      "$modern_app/Contents/Library/LaunchServices/PXEStudioDaemon") app="$modern_app" ;;
      "$previous_app/Contents/Library/LaunchServices/PXEStudioDaemon") app="$previous_app" ;;
      *) print -u2 "The installed helper has an unexpected application path; repair the paired installation before launching."; return 65 ;;
    esac
  else
    query_status=$?
    if [[ "$query_status" == 0 || "$job" != *'Could not find service "dev.pxestudio.daemon"'* || "$job" != *'domain for system'* ]]; then
      print -u2 "The installed helper state could not be verified; repair the installation before launching."
      return 65
    fi
    if [[ -e "$modern_app" || -L "$modern_app" ]]; then
      app="$modern_app"
    else
      app="$previous_app"
    fi
  fi

  if [[ ! -e "$app" && ! -L "$app" ]]; then
    print -u2 "IPXease is not installed at /Applications/IPXease.app or its supported previous path."
    return 66
  fi
  if ! ipxease_applications_parent /Applications || ! ipxease_protected_directory "$app" ||
     ! ipxease_protected_directory "$app/Contents" ||
     ! ipxease_protected_file "$app/Contents/Info.plist"; then
    print -u2 "The installed application path is not a protected root-owned bundle: $app"
    return 65
  fi
  # An empty result is evidence only after the complete scan succeeds.
  if ! nonroot="$(/usr/bin/find -P "$app" ! -user root -print -quit)" ||
     ! writable="$(/usr/bin/find -P "$app" ! -type l \( -perm -020 -o -perm -002 \) -print -quit)"; then
    print -u2 "Could not verify ownership and permissions throughout the installed application."
    return 65
  fi
  if [[ -n "$nonroot" || -n "$writable" ]]; then
    print -u2 "The installed bundle contains content writable by another account."
    return 65
  fi
  if ! bundle_links="$(/usr/bin/find -P "$app" -type l -print0)"; then
    print -u2 "Could not inspect all symbolic links in the installed application."
    return 65
  fi
  for bundle_link in "${(@0)bundle_links}"; do
    [[ -n "$bundle_link" ]] || continue
    resolved_bundle_link="${bundle_link:A}"
    if [[ ! -e "$bundle_link" || "$resolved_bundle_link" != "$app/"* ]]; then
      print -u2 "The installed bundle contains a dangling link or a target outside its sealed root."
      return 65
    fi
  done
  # Stream the listing so a large bundle cannot exceed the argument limit.
  if ! /usr/bin/find -P "$app" -exec /bin/ls -lde {} + | /usr/bin/awk '
    / allow / && /(^|[ ,])(write|append|add_file|add_subdirectory|delete|delete_child|writeattr|writeextattr|writesecurity|chown)(,|$)/ {bad=1}
    END {exit bad}'; then
    print -u2 "The installed bundle grants mutable access or its ACLs could not be verified."
    return 65
  fi
  executable="$(/usr/bin/plutil -extract CFBundleExecutable raw -o - "$app/Contents/Info.plist")" || return 65
  if ! ipxease_plist_matches "$app/Contents/Info.plist" CFBundleIdentifier dev.pxestudio.app ||
     [[ ( "$app" == "$modern_app" && "$executable" != IPXease ) ||
        ( "$app" == "$previous_app" && "$executable" != "PXE Studio" ) ||
        ! -x "$app/Contents/MacOS/$executable" || -L "$app/Contents/MacOS/$executable" ]]; then
    print -u2 "The installed application has an unexpected product identity: $app"
    return 65
  fi
  helper="$app/Contents/Library/LaunchServices/PXEStudioDaemon"
  if ! ipxease_protected_file "$helper" || [[ ! -x "$helper" ]]; then
    print -u2 "The installed helper is not a protected executable."
    return 65
  fi
  /usr/bin/codesign --verify --deep --strict --all-architectures "$app" || return 65
  /usr/bin/codesign --verify --strict --all-architectures "$helper" || return 65
  details="$(/usr/bin/codesign -dv --verbose=4 "$app" 2>&1)" || return 65
  helper_details="$(/usr/bin/codesign -dv --verbose=4 "$helper" 2>&1)" || return 65
  if ! /usr/bin/printf '%s\n' "$details" | /usr/bin/grep -Fxq 'Identifier=dev.pxestudio.app' ||
     ! /usr/bin/printf '%s\n' "$helper_details" | /usr/bin/grep -Fxq 'Identifier=dev.pxestudio.daemon'; then
    print -u2 "The installed app and helper do not have the fixed signing identifiers."
    return 65
  fi

  if [[ -e "$pair_path" || -L "$pair_path" ]]; then
    if ! ipxease_protected_directory /Library ||
       ! ipxease_protected_directory '/Library/Application Support' ||
       ! ipxease_protected_directory "$pair_root" || ! ipxease_protected_file "$pair_path" ||
       ! ipxease_plist_matches "$pair_path" schemaVersion 2 ||
       ! ipxease_plist_matches "$pair_path" applicationIdentifier dev.pxestudio.app ||
       ! ipxease_plist_matches "$pair_path" helperIdentifier dev.pxestudio.daemon; then
      print -u2 "The private helper pairing record is invalid; repair the installation before launching."
      return 65
    fi
    for shape in applicationCDHashesByArchitecture helperCDHashesByArchitecture; do
      details="$(/usr/bin/plutil -extract "$shape" xml1 -o - "$pair_path")" || return 65
      if [[ "$(/usr/bin/printf '%s\n' "$details" | /usr/bin/grep -Ec '<key>[^<]+</key>' || true)" != 2 ||
            "$(/usr/bin/printf '%s\n' "$details" | /usr/bin/grep -Ec '<key>(arm64|x86_64)</key>' || true)" != 2 ]]; then
        print -u2 "The private helper pairing record lacks its exact two architecture hashes."
        return 65
      fi
    done
    for architecture in arm64 x86_64; do
      actual="$(/usr/bin/codesign -dv --verbose=4 --arch "$architecture" "$app" 2>&1 | /usr/bin/awk -F= '/^CDHash=/{ print $2; exit }')" || return 65
      expected="$(/usr/bin/plutil -extract "applicationCDHashesByArchitecture.$architecture" raw -o - "$pair_path")" || return 65
      [[ "$actual" == "$expected" && "$actual" =~ '^[0-9a-f]{40}$' ]] || {
        print -u2 "The installed application is not paired with the protected helper; complete the upgrade or use the recorded rollback route."
        return 65
      }
      actual="$(/usr/bin/codesign -dv --verbose=4 --arch "$architecture" "$helper" 2>&1 | /usr/bin/awk -F= '/^CDHash=/{ print $2; exit }')" || return 65
      expected="$(/usr/bin/plutil -extract "helperCDHashesByArchitecture.$architecture" raw -o - "$pair_path")" || return 65
      [[ "$actual" == "$expected" && "$actual" =~ '^[0-9a-f]{40}$' ]] || {
        print -u2 "The installed helper is not the exact protected peer; repair or roll back the paired installation."
        return 65
      }
    done
  else
    team="$(/usr/bin/printf '%s\n' "$details" | /usr/bin/awk -F= '/^TeamIdentifier=/{ print $2; exit }')"
    if [[ ! "$team" =~ '^[A-Z0-9]{10}$' ]] ||
       ! /usr/bin/printf '%s\n' "$details" | /usr/bin/grep -Fq 'Authority=Developer ID Application:' ||
       ! /usr/bin/printf '%s\n' "$helper_details" | /usr/bin/grep -Fxq "TeamIdentifier=$team"; then
      print -u2 "The installed app and helper are neither a protected private pair nor the same Developer ID release."
      return 65
    fi
    /usr/bin/codesign --verify --deep --strict --all-architectures \
      -R="identifier \"dev.pxestudio.app\" and anchor apple generic and certificate leaf[subject.OU] = \"$team\"" "$app" || return 65
    /usr/bin/codesign --verify --strict --all-architectures \
      -R="identifier \"dev.pxestudio.daemon\" and anchor apple generic and certificate leaf[subject.OU] = \"$team\"" "$helper" || return 65
  fi
  REPLY="$app"
}
