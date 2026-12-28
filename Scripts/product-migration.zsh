#!/bin/zsh
set -euo pipefail
umask 077
export PATH=/usr/bin:/bin:/usr/sbin:/sbin LC_ALL=C
# In zsh, FUNCTION_ARGZERO changes $0 while a function executes. Bind the
# invoked companion once, before entering any verification/snapshot function.
migration_companion_path="${0:A}"
migration_companion_directory="${migration_companion_path:h}"

# Administrator-only, fixed-path product rename. This does not migrate user
# preferences, catalogs, source media, managed media, or authenticated XPC IDs.
# Installer callers run read-only preflight before quiesce, prepare under
# the migration lock after quiesce, and retire after new-pair checks.
legacy_app='/Applications/PXE Studio.app'
modern_app='/Applications/IPXease.app'
application_identifier='dev.pxestudio.app'
helper_identifier='dev.pxestudio.daemon'
helper_relative='Contents/Library/LaunchServices/PXEStudioDaemon'
pair_root='/Library/Application Support/PXEase'
pair_file="$pair_root/peer-pair.plist"
launch_root='/Library/LaunchDaemons'
launch_file="$launch_root/dev.pxestudio.daemon.plist"
journal_root="$pair_root/BrandingMigration"
active_file="$journal_root/active.plist"
operation_lock="$journal_root/operation.lock"
script_action="${1:-}"
team_identifier=''
requested_journal=''
journal_id=''
journal_dir=''
lock_identity=''
bootstrap_attempted=false
bootstrap_bundle_identity=''
registered_program=''
old_app_location=''
native_tool=''
native_binary_hash=''
native_source_hash=''
native_signing_identifier='dev.pxestudio.productmigration'
catalog_verifier=''

fail() { print -u2 -- "IPXease migration: $*"; exit 65; }
usage() {
  print -u2 -- 'Usage: product-migration.zsh preflight|prepare|retire [--team-id PINNED10CHAR]'
  print -u2 -- '       product-migration.zsh rollback [--journal-id migration-ID]'
  exit 64
}
(( EUID == 0 )) || { print -u2 -- 'Product migration requires an explicit administrator invocation.'; exit 77; }
[[ "$script_action" == preflight || "$script_action" == prepare || "$script_action" == retire || "$script_action" == rollback ]] || usage
shift
while (( $# > 0 )); do
  case "$1" in
    --team-id)
      (( $# >= 2 )) || usage
      [[ "$script_action" != rollback && -z "$team_identifier" && "$2" =~ '^[A-Z0-9]{10}$' ]] || usage
      team_identifier="$2"; shift 2 ;;
    --journal-id)
      (( $# >= 2 )) || usage
      [[ "$script_action" == rollback && -z "$requested_journal" && "$2" =~ '^migration-[A-Za-z0-9_-]{1,100}$' ]] || usage
      requested_journal="$2"; shift 2 ;;
    *) usage ;;
  esac
done

exists() { [[ -e "$1" || -L "$1" ]]; }
plist_value() { /usr/bin/plutil -extract "$2" raw -o - "$1"; }
file_digest() { /usr/bin/env -i /usr/bin/shasum -a 256 "$1" | /usr/bin/awk '{print $1}'; }

refuse_write_acl() {
  # Restrictive ACLs are allowed; a mode bit check alone cannot rule out an
  # ACL granting another account mutation authority over a protected parent.
  local acl_details
  acl_details="$(/bin/ls -lde "$1")"
  if /usr/bin/printf '%s\n' "$acl_details" | /usr/bin/awk '
    NR > 1 && / allow / && /(^|[ ,])(write|append|add_file|add_subdirectory|delete|delete_child|writeattr|writeextattr|writesecurity|chown)(,|$)/ {bad=1}
    END {exit !bad}'; then
    fail "A protected path grants writable ACL access: $1"
  fi
}
trusted_directory() {
  [[ -d "$1" && ! -L "$1" && "$(/usr/bin/stat -f '%u' "$1")" == 0 ]] || fail "Not a root-owned directory: $1"
  (( (8#$(/usr/bin/stat -f '%Lp' "$1") & 8#022) == 0 )) || fail "Writable protected directory: $1"
  refuse_write_acl "$1"
}
trusted_file() {
  [[ -f "$1" && ! -L "$1" && "$(/usr/bin/stat -f '%u' "$1")" == 0 && "$(/usr/bin/stat -f '%l' "$1")" == 1 ]] || fail "Not a singly linked root-owned regular file: $1"
  (( (8#$(/usr/bin/stat -f '%Lp' "$1") & 8#022) == 0 )) || fail "Writable protected file: $1"
  refuse_write_acl "$1"
}
applications_parent_facts_are_trusted() {
  # Kept pure so the coordinator can exercise 775/ownership/world-write
  # boundaries without touching the host's Applications directory.
  [[ "$1" == 0 && "$2" =~ '^[0-9]+$' && "$3" =~ '^[0-7]{3,4}$' ]] || return 1
  (( (8#$3 & 8#022) == 0 )) && return 0
  [[ "$2" == 80 && "$3" == 775 ]]
}
trusted_applications_parent() {
  [[ -d /Applications && ! -L /Applications ]] || fail 'Applications is not the expected physical directory.'
  applications_parent_facts_are_trusted "$(/usr/bin/stat -f '%u' /Applications)" \
    "$(/usr/bin/stat -f '%g' /Applications)" "$(/usr/bin/stat -f '%Lp' /Applications)" || fail 'Applications has an unexpected owner or writable mode.'
  refuse_write_acl /Applications
}
trusted_parents() {
  local item_path
  for item_path in / /Library '/Library/Application Support' "$launch_root"; do
    trusted_directory "$item_path"
  done
  trusted_applications_parent
  if ! exists "$pair_root"; then
    [[ "$script_action" != preflight ]] || return 0
    /bin/mkdir -m 0755 "$pair_root"
    /bin/chmod -N "$pair_root"
  fi
  trusted_directory "$pair_root"
}

signature_details() { /usr/bin/codesign -dv --verbose=4 --arch "$2" "$1" 2>&1; }
signature_hash() { signature_details "$1" "$2" | /usr/bin/awk -F= '/^CDHash=/{print $2; exit}'; }
verify_native_tool() {
  local tool_path="$1" authentication_lane="$2" pinned_team="$3" architecture details identity_output architecture_set
  trusted_directory "${tool_path:h}"
  trusted_file "$tool_path"
  [[ -x "$tool_path" ]] || fail 'The retained native migration tool is not executable.'
  architecture_set="$(/usr/bin/lipo -archs "$tool_path")"
  [[ "$architecture_set" == 'x86_64 arm64' || "$architecture_set" == 'arm64 x86_64' ]] || fail 'The native migration tool is not exactly universal.'
  /usr/bin/codesign --verify --strict --all-architectures "$tool_path"
  for architecture in arm64 x86_64; do
    details="$(signature_details "$tool_path" "$architecture")"
    [[ "$(/usr/bin/printf '%s\n' "$details" | /usr/bin/awk -F= '/^Identifier=/{print $2; exit}')" == "$native_signing_identifier" &&
       "$details" == *runtime* && "$details" != *linker-signed* ]] || fail 'Native tool signing identity is invalid.'
    if [[ "$authentication_lane" == privateExactPair ]]; then
      [[ -z "$pinned_team" && "$details" == *'Signature=adhoc'* && "$details" == *'TeamIdentifier=not set'* ]] || fail 'Native tool is outside the sealed private lane.'
    elif [[ "$authentication_lane" == developerID ]]; then
      [[ "$pinned_team" =~ '^[A-Z0-9]{10}$' && "$details" == *'Authority=Developer ID Application:'* &&
         "$(/usr/bin/printf '%s\n' "$details" | /usr/bin/awk -F= '/^TeamIdentifier=/{print $2; exit}')" == "$pinned_team" ]] || fail 'Native tool differs from the pinned release team.'
      /usr/bin/codesign --verify --strict --all-architectures \
        -R="identifier \"$native_signing_identifier\" and anchor apple generic and certificate leaf[subject.OU] = \"$pinned_team\"" "$tool_path"
    else
      fail 'Native tool has an unknown authentication lane.'
    fi
  done
  identity_output="$(/usr/bin/env -i "$tool_path" --identity < /dev/null)"
  native_source_hash="$(/usr/bin/printf '%s\n' "$identity_output" | /usr/bin/awk -F= '/^sourceSHA256=/{print $2}')"
  [[ "$native_source_hash" =~ '^[0-9a-f]{64}$' &&
     "$identity_output" == $'schemaVersion=1\nsourceSHA256='"$native_source_hash"$'\nfixtureMode=false' ]] || fail 'Native tool is not the pinned production-source build.'
  native_binary_hash="$(file_digest "$tool_path")"
  native_tool="$tool_path"
}
retain_native_tool() {
  local authentication_lane="$1" pinned_team="$2" packaged_tool="$migration_companion_directory/product-migration-native"
  verify_native_tool "$packaged_tool" "$authentication_lane" "$pinned_team"
  save_snapshot_file "$packaged_tool" "$journal_dir/product-migration-native"
  /bin/chmod 0555 "$journal_dir/product-migration-native"
  verify_native_tool "$journal_dir/product-migration-native" "$authentication_lane" "$pinned_team"
  save_snapshot_file "$migration_companion_path" "$journal_dir/product-migration.zsh"
  save_snapshot_file "$migration_companion_directory/rollback-product-rename.sh" "$journal_dir/rollback-product-rename.sh"
  /bin/chmod 0555 "$journal_dir/product-migration.zsh" "$journal_dir/rollback-product-rename.sh"
}
load_native_tool() {
  local identity_file="$journal_dir/old-identity.plist" authentication_lane pinned_team expected_source expected_binary
  trusted_file "$identity_file"
  [[ "$(plist_value "$identity_file" nativeSigningIdentifier)" == "$native_signing_identifier" ]] || fail 'Saved native tool signing identity differs.'
  expected_source="$(plist_value "$identity_file" nativeSourceSHA256)"
  expected_binary="$(plist_value "$identity_file" nativeBinarySHA256)"
  [[ "$expected_source" =~ '^[0-9a-f]{64}$' && "$expected_binary" =~ '^[0-9a-f]{64}$' ]] || fail 'Saved native tool pins are invalid.'
  trusted_file "$journal_dir/product-migration-native"
  [[ "$(file_digest "$journal_dir/product-migration-native")" == "$expected_binary" ]] || fail 'Retained native migration tool bytes changed.'
  authentication_lane="$(plist_value "$identity_file" authenticationLane)"
  pinned_team="$(plist_value "$identity_file" teamIdentifier)"
  verify_native_tool "$journal_dir/product-migration-native" "$authentication_lane" "$pinned_team"
  [[ "$native_source_hash" == "$expected_source" && "$native_binary_hash" == "$expected_binary" ]] || fail 'Retained native tool source identity changed.'
}
verify_pair_shape() {
  local manifest="$1" dictionary_key dictionary_xml key_count expected_count architecture digest
  trusted_file "$manifest"
  [[ "$(plist_value "$manifest" schemaVersion)" == 2 &&
     "$(plist_value "$manifest" applicationIdentifier)" == "$application_identifier" &&
     "$(plist_value "$manifest" helperIdentifier)" == "$helper_identifier" ]] || fail 'Unexpected exact-pair manifest identity.'
  for dictionary_key in applicationCDHashesByArchitecture helperCDHashesByArchitecture; do
    dictionary_xml="$(/usr/bin/plutil -extract "$dictionary_key" xml1 -o - "$manifest")"
    key_count="$(/usr/bin/printf '%s\n' "$dictionary_xml" | /usr/bin/grep -Ec '<key>[^<]+</key>' || true)"
    expected_count="$(/usr/bin/printf '%s\n' "$dictionary_xml" | /usr/bin/grep -Ec '<key>(arm64|x86_64)</key>' || true)"
    [[ "$key_count" == 2 && "$expected_count" == 2 ]] || fail 'Pairing must contain exactly arm64 and x86_64.'
    for architecture in arm64 x86_64; do
      digest="$(plist_value "$manifest" "$dictionary_key.$architecture")"
      [[ "$digest" =~ '^[0-9a-f]{40}$' ]] || fail 'Invalid exact-pair CDHash.'
    done
  done
}
verify_owned_tree() {
  local app_path="$1" unexpected_content
  trusted_directory "$app_path"
  unexpected_content="$(/usr/bin/find -P "$app_path" ! -user root -print -quit)"
  [[ -z "$unexpected_content" ]] || fail "App content has another owner: $unexpected_content"
  unexpected_content="$(/usr/bin/find -P "$app_path" ! -type l \( -perm -020 -o -perm -002 \) -print -quit)"
  [[ -z "$unexpected_content" ]] || fail "App content is writable by another account: $unexpected_content"
  unexpected_content="$(/usr/bin/find -P "$app_path" ! -type l -exec /bin/ls -lde {} + | /usr/bin/awk '
    /^[[:space:]]*[0-9]+:.* allow / && /(^|[ ,])(write|append|add_file|add_subdirectory|delete|delete_child|writeattr|writeextattr|writesecurity|chown)(,|$)/ {print}')"
  [[ -z "$unexpected_content" ]] || fail 'App content grants mutation through an ACL.'
}
verify_bundle() {
  local app_path="$1" executable_name="$2" authentication_lane="$3" pinned_team="$4" manifest="$5"
  local item_path details architecture code_path code_identifier cdhash hash_key resolved_link architecture_binary architecture_set
  verify_owned_tree "$app_path"
  while IFS= read -r -d '' item_path; do
    resolved_link="${item_path:A}"
    [[ -e "$item_path" && "$resolved_link" == "$app_path/"* ]] || fail "An app symlink leaves its owned bundle: $item_path"
  done < <(/usr/bin/find -P "$app_path" -type l -print0)
  trusted_file "$app_path/Contents/Info.plist"
  trusted_file "$app_path/Contents/MacOS/$executable_name"
  trusted_file "$app_path/$helper_relative"
  [[ "$(plist_value "$app_path/Contents/Info.plist" CFBundleIdentifier)" == "$application_identifier" &&
     "$(plist_value "$app_path/Contents/Info.plist" CFBundleExecutable)" == "$executable_name" ]] || fail 'Unexpected application identity or executable.'
  /usr/bin/codesign --verify --deep --strict --all-architectures "$app_path"
  if [[ "$authentication_lane" == privateExactPair ]]; then
    [[ -z "$pinned_team" ]] || fail 'An exact-pair snapshot cannot acquire a team override.'
    verify_pair_shape "$manifest"
  elif [[ "$authentication_lane" == developerID ]]; then
    [[ "$pinned_team" =~ '^[A-Z0-9]{10}$' ]] || fail 'Missing pinned Developer ID team.'
  else
    fail 'Unknown authentication lane.'
  fi
  for code_path code_identifier hash_key in \
    "$app_path" "$application_identifier" applicationCDHashesByArchitecture \
    "$app_path/$helper_relative" "$helper_identifier" helperCDHashesByArchitecture; do
    architecture_binary="$code_path"
    [[ "$code_path" != "$app_path" ]] || architecture_binary="$app_path/Contents/MacOS/$executable_name"
    architecture_set="$(/usr/bin/lipo -archs "$architecture_binary")"
    [[ "$architecture_set" == 'x86_64 arm64' || "$architecture_set" == 'arm64 x86_64' ]] || fail 'Migration requires an exact universal architecture set.'
    /usr/bin/codesign --verify --strict --all-architectures "$code_path"
    for architecture in arm64 x86_64; do
      details="$(signature_details "$code_path" "$architecture")"
      [[ "$(/usr/bin/printf '%s\n' "$details" | /usr/bin/awk -F= '/^Identifier=/{print $2; exit}')" == "$code_identifier" &&
         "$details" == *runtime* && "$details" != *linker-signed* ]] || fail 'Unexpected app/helper signing identity.'
      if [[ "$authentication_lane" == privateExactPair ]]; then
        [[ "$details" == *'Signature=adhoc'* && "$details" == *'TeamIdentifier=not set'* ]] || fail 'An exact-pair artifact is not sealed ad-hoc code.'
        cdhash="$(/usr/bin/printf '%s\n' "$details" | /usr/bin/awk -F= '/^CDHash=/{print $2; exit}')"
        [[ "$cdhash" == "$(plist_value "$manifest" "$hash_key.$architecture")" ]] || fail 'App/helper CDHash differs from its exact pair.'
      else
        [[ "$details" == *'Authority=Developer ID Application:'* &&
           "$(/usr/bin/printf '%s\n' "$details" | /usr/bin/awk -F= '/^TeamIdentifier=/{print $2; exit}')" == "$pinned_team" ]] || fail 'Developer ID code differs from the pinned team.'
        /usr/bin/codesign --verify --strict --all-architectures \
          -R="identifier \"$code_identifier\" and anchor apple generic and certificate leaf[subject.OU] = \"$pinned_team\"" "$code_path"
      fi
    done
  done
}

verify_launch_manifest() {
  local manifest="$1" expected_program="$2" mach_service escaped_identifier
  trusted_file "$manifest"
  [[ "$(plist_value "$manifest" Label)" == "$helper_identifier" &&
     "$(plist_value "$manifest" ProgramArguments.0)" == "$expected_program" &&
     "$(plist_value "$manifest" ProgramArguments.1)" == --runner-only ]] || fail 'Unexpected LaunchDaemon contract.'
  ! /usr/bin/plutil -extract ProgramArguments.2 raw -o - "$manifest" >/dev/null 2>&1 || fail 'Unexpected LaunchDaemon arguments.'
  if /usr/bin/plutil -extract Program raw -o - "$manifest" >/dev/null 2>&1; then
    [[ "$(plist_value "$manifest" Program)" == "$expected_program" ]] || fail 'Conflicting LaunchDaemon program.'
  fi
  escaped_identifier="${helper_identifier//./\\.}"
  mach_service="$(plist_value "$manifest" "MachServices.$escaped_identifier")"
  [[ "$mach_service" == 1 || "$mach_service" == true ]] || fail 'Unexpected LaunchDaemon Mach service.'
}
verify_allowed_launch_manifest() {
  local manifest="$1" manifest_program
  trusted_file "$manifest"
  manifest_program="$(plist_value "$manifest" ProgramArguments.0)"
  [[ "$manifest_program" == "$legacy_app/$helper_relative" || "$manifest_program" == "$modern_app/$helper_relative" ]] || fail 'LaunchDaemon path is outside the exact old/new allowlist.'
  verify_launch_manifest "$manifest" "$manifest_program"
}
read_registered_program() {
  local launch_output query_status
  registered_program=''
  if launch_output="$(/bin/launchctl print "system/$helper_identifier" 2>&1)"; then
    registered_program="$(/usr/bin/printf '%s\n' "$launch_output" | /usr/bin/awk '/^[[:space:]]*program = / {sub(/^[[:space:]]*program = /, ""); print; exit}')"
    [[ -n "$registered_program" ]] || fail 'Registered helper has no inspectable program.'
  else
    query_status=$?
    [[ "$query_status" != 0 && "$launch_output" == *'Could not find service'* &&
       "$launch_output" == *"$helper_identifier"* && "$launch_output" == *'domain for system'* ]] || fail 'Could not establish whether the helper is registered.'
  fi
}
assert_no_owned_processes() {
  local expression query_status
  local -a process_patterns=(
    '^/Applications/PXE Studio[.]app/Contents/MacOS/PXE Studio($| )'
    '^/Applications/IPXease[.]app/Contents/MacOS/IPXease($| )'
    '^/Applications/(PXE Studio|IPXease)[.]app/Contents/Library/LaunchServices/PXEHTTPServer($| )'
    '^/Applications/(PXE Studio|IPXease)[.]app/Contents/Library/LaunchServices/PXELocalModelRunner($| )'
    '^/Applications/(PXE Studio|IPXease)[.]app/Contents/Library/LaunchServices/PXEStudioDaemon --help($| )'
    '^/Applications/(PXE Studio|IPXease)[.]app/Contents/Resources/ThirdParty/dnsmasq($| )'
  )
  for expression in "${process_patterns[@]}"; do
    if /usr/bin/pgrep -f "$expression" >/dev/null 2>&1; then
      fail 'Stop services, finish recognition, and quit both application versions before migration.'
    else
      query_status=$?
      [[ "$query_status" == 1 ]] || fail 'Could not prove application-owned processes are offline.'
    fi
  done
}
assert_no_helper_processes() {
  local helper_scope="${1:-both}" expression query_status
  if [[ "$helper_scope" == legacy ]]; then
    expression='^/Applications/PXE Studio[.]app/Contents/Library/LaunchServices/PXEStudioDaemon($| )'
  else
    expression='^/Applications/(PXE Studio|IPXease)[.]app/Contents/Library/LaunchServices/PXEStudioDaemon($| )'
  fi
  if /usr/bin/pgrep -f "$expression" >/dev/null 2>&1; then
    fail 'An exact app-bundled helper process remains; finish quiesce before preserving or replacing its bundle.'
  else
    query_status=$?
    [[ "$query_status" == 1 ]] || fail 'Could not prove that exact helper processes have exited.'
  fi
}
assert_no_recovery_ledgers() {
  local support_path state_path ledger_path mount_root shares pending
  for support_path in '/Library/Application Support/PXE Studio' "$pair_root"; do
    exists "$support_path" || continue
    trusted_directory "$support_path"
    state_path="$support_path/State"
    exists "$state_path" || continue
    [[ -d "$state_path" && ! -L "$state_path" ]] || fail 'A recovery-state directory has an unexpected type.'
    for ledger_path in "$state_path/dnsmasq-process.json" "$state_path/http-process.json"; do
      ! exists "$ledger_path" || fail "Stop or repair services; an owned-process ledger remains: $ledger_path"
    done
    ledger_path="$state_path/smb-shares.json"
    if exists "$ledger_path"; then
      [[ -f "$ledger_path" && ! -L "$ledger_path" ]] &&
        shares="$(/usr/bin/tr -d '[:space:]' < "$ledger_path")" && [[ "$shares" == '[]' ]] ||
        fail 'Cannot confirm an empty SMB recovery ledger. Stop or repair services first.'
    fi
    mount_root="$state_path/windows-mounts"
    if exists "$mount_root"; then
      [[ -d "$mount_root" && ! -L "$mount_root" ]] || fail 'Unexpected Windows mount ledger type.'
      pending="$(/usr/bin/find -P "$mount_root" -mindepth 1 -maxdepth 1 -print -quit)" && [[ -z "$pending" ]] ||
        fail 'Cannot confirm an empty Windows mount ledger. Stop or repair services first.'
    fi
  done
}
assert_offline() { assert_no_owned_processes; assert_no_recovery_ledgers; }

cleanup() {
  local exit_status=$? launch_output observed_program
  trap - EXIT HUP INT TERM
  if (( exit_status != 0 )) && [[ "$bootstrap_attempted" == true ]]; then
    if launch_output="$(/bin/launchctl print "system/$helper_identifier" 2>&1)"; then
      observed_program="$(/usr/bin/printf '%s\n' "$launch_output" | /usr/bin/awk '/^[[:space:]]*program = / {sub(/^[[:space:]]*program = /, ""); print; exit}')"
      if [[ "$observed_program" == "$legacy_app/$helper_relative" && -n "$bootstrap_bundle_identity" &&
            -d "$legacy_app" && ! -L "$legacy_app" &&
            "$(/usr/bin/stat -f '%d:%i:%u:%Lp' "$legacy_app")" == "$bootstrap_bundle_identity" ]]; then
        /bin/launchctl bootout "system/$helper_identifier" >/dev/null 2>&1 || true
        print -u2 -- 'Rollback did not finish; only the exact attempted old helper was quiesced. Saved artifacts were retained.'
      else
        print -u2 -- 'Rollback cleanup refused to quiesce a changed or unrelated registered program. Saved artifacts were retained.'
      fi
    elif [[ "$launch_output" != *'Could not find service'* || "$launch_output" != *"$helper_identifier"* ]]; then
      print -u2 -- 'Rollback cleanup could not inspect the registered job and refused to quiesce it. Saved artifacts were retained.'
    fi
  fi
  if [[ -n "$lock_identity" && -f "$operation_lock" && ! -L "$operation_lock" &&
        "$(/usr/bin/stat -f '%d:%i:%u:%Lp' "$operation_lock")" == "$lock_identity" &&
        "$(/bin/cat "$operation_lock")" == "$$" ]]; then
    /bin/rm -f -- "$operation_lock"
  fi
  exit "$exit_status"
}
acquire_lock() {
  local owner_pid
  [[ -x /usr/bin/shlock ]] || fail 'The host lacks the native atomic shell-lock utility.'
  if exists "$operation_lock"; then
    trusted_file "$operation_lock"
    owner_pid="$(/bin/cat "$operation_lock")"
    [[ "$owner_pid" =~ '^[1-9][0-9]{0,9}$' ]] || fail 'Protected migration lock has an invalid owner; inspect it before retrying.'
  fi
  # Native shlock publishes by atomic link, detects dead owners, and leaves
  # reused live PIDs conservatively locked. The containing directory is 0700.
  /usr/bin/shlock -p "$$" -f "$operation_lock" || fail 'Another migration operation holds the protected lock.'
  trusted_file "$operation_lock"
  [[ "$(/bin/cat "$operation_lock")" == "$$" ]] || fail 'The migration lock does not belong to this operation.'
  lock_identity="$(/usr/bin/stat -f '%d:%i:%u:%Lp' "$operation_lock")"
}
initialize_journal_root() {
  trusted_parents
  if ! exists "$journal_root"; then
    [[ "$script_action" != preflight ]] || return 0
    /bin/mkdir -m 0700 "$journal_root"
    /bin/chmod -N "$journal_root"
  fi
  trusted_directory "$journal_root"
  [[ "$(/usr/bin/stat -f '%Lp' "$journal_root")" == 700 ]] || fail 'Migration journal root must be private (0700).'
  [[ "$script_action" != preflight ]] || return 0
  acquire_lock
}
load_journal() {
  local selected_id="${1:-}"
  if [[ -z "$selected_id" ]]; then
    trusted_file "$active_file"
    selected_id="$(plist_value "$active_file" journalID)"
  fi
  [[ "$selected_id" =~ '^migration-[A-Za-z0-9_-]{1,100}$' ]] || fail 'Invalid protected journal identifier.'
  journal_id="$selected_id"
  journal_dir="$journal_root/$journal_id"
  trusted_directory "$journal_dir"
  [[ "$(/usr/bin/stat -f '%Lp' "$journal_dir")" == 700 ]] || fail 'Journal directory must be private (0700).'
  trusted_file "$journal_dir/record.plist"
  trusted_file "$journal_dir/old-identity.plist"
  [[ "$(plist_value "$journal_dir/record.plist" schemaVersion)" == 1 &&
     "$(plist_value "$journal_dir/record.plist" journalID)" == "$journal_id" ]] || fail 'Unexpected migration record.'
  case "$(plist_value "$journal_dir/record.plist" status)" in
    prepared|retired|rolledBack) ;;
    *) fail 'Migration record has an unknown state.' ;;
  esac
  case "$(plist_value "$journal_dir/record.plist" phase)" in
    prepared|retiring|retired|preservingModern|preservingIncompleteModern|restoringOld|bootstrappingOld|rolledBack) ;;
    *) fail 'Migration record has an unknown recovery phase.' ;;
  esac
}
replace_record_value() {
  local scratch_file
  scratch_file="$(/usr/bin/mktemp "$journal_dir/.record.XXXXXXXX")"
  /bin/cp "$journal_dir/record.plist" "$scratch_file"
  while (( $# > 0 )); do
    (( $# >= 2 )) || fail 'Invalid internal journal update.'
    /usr/bin/plutil -replace "$1" -string "$2" "$scratch_file"
    shift 2
  done
  /bin/chmod 0600 "$scratch_file"
  /bin/mv -f -- "$scratch_file" "$journal_dir/record.plist"
  /bin/sync
}
save_snapshot_file() {
  local source_file="$1" snapshot_file="$2" scratch_file
  trusted_file "$source_file"
  if exists "$snapshot_file"; then
    trusted_file "$snapshot_file"
    [[ "$(file_digest "$source_file")" == "$(file_digest "$snapshot_file")" ]] || fail 'A retained snapshot differs; refusing to overwrite it.'
  else
    scratch_file="$(/usr/bin/mktemp "${snapshot_file:h}/.snapshot.XXXXXXXX")"
    /bin/cp -p -X "$source_file" "$scratch_file"
    /bin/chmod -N "$scratch_file"
    /bin/chmod 0400 "$scratch_file"
    /bin/sync
    /bin/mv -- "$scratch_file" "$snapshot_file"
    /bin/sync
    trusted_file "$snapshot_file"
  fi
}
write_identity() {
  local app_path="$1" executable_name="$2" authentication_lane="$3" pinned_team="$4" identity_file="$5"
  local pair_snapshot="${6:-}" launch_snapshot="${7:-}" architecture scratch_file
  local pair_digest='' launch_digest=''
  ! exists "$identity_file" || fail 'An immutable artifact identity already exists.'
  if [[ -n "$pair_snapshot" ]] && exists "$pair_snapshot"; then
    trusted_file "$pair_snapshot"
    pair_digest="$(file_digest "$pair_snapshot")"
  fi
  if [[ -n "$launch_snapshot" ]] && exists "$launch_snapshot"; then
    trusted_file "$launch_snapshot"
    launch_digest="$(file_digest "$launch_snapshot")"
  fi
  scratch_file="$(/usr/bin/mktemp "${identity_file:h}/.identity.XXXXXXXX")"
  /usr/bin/plutil -create xml1 "$scratch_file"
  /usr/bin/plutil -insert schemaVersion -integer 1 "$scratch_file"
  /usr/bin/plutil -insert applicationIdentifier -string "$application_identifier" "$scratch_file"
  /usr/bin/plutil -insert helperIdentifier -string "$helper_identifier" "$scratch_file"
  /usr/bin/plutil -insert applicationExecutable -string "$executable_name" "$scratch_file"
  /usr/bin/plutil -insert authenticationLane -string "$authentication_lane" "$scratch_file"
  /usr/bin/plutil -insert teamIdentifier -string "$pinned_team" "$scratch_file"
  [[ -n "$native_tool" && "$native_binary_hash" =~ '^[0-9a-f]{64}$' && "$native_source_hash" =~ '^[0-9a-f]{64}$' ]] || fail 'Missing retained native tool authority.'
  /usr/bin/plutil -insert nativeSigningIdentifier -string "$native_signing_identifier" "$scratch_file"
  /usr/bin/plutil -insert nativeBinarySHA256 -string "$native_binary_hash" "$scratch_file"
  /usr/bin/plutil -insert nativeSourceSHA256 -string "$native_source_hash" "$scratch_file"
  /usr/bin/plutil -insert migrationScriptSHA256 -string "$(file_digest "$journal_dir/product-migration.zsh")" "$scratch_file"
  /usr/bin/plutil -insert rollbackScriptSHA256 -string "$(file_digest "$journal_dir/rollback-product-rename.sh")" "$scratch_file"
  /usr/bin/plutil -insert bundleVersion -string "$(plist_value "$app_path/Contents/Info.plist" CFBundleVersion)" "$scratch_file"
  /usr/bin/plutil -insert bundleDevice -string "$(/usr/bin/stat -f '%d' "$app_path")" "$scratch_file"
  /usr/bin/plutil -insert bundleInode -string "$(/usr/bin/stat -f '%i' "$app_path")" "$scratch_file"
  /usr/bin/plutil -insert bundleOwner -string "$(/usr/bin/stat -f '%u' "$app_path")" "$scratch_file"
  /usr/bin/plutil -insert bundleGroup -string "$(/usr/bin/stat -f '%g' "$app_path")" "$scratch_file"
  /usr/bin/plutil -insert bundleMode -string "$(/usr/bin/stat -f '%Lp' "$app_path")" "$scratch_file"
  /usr/bin/plutil -insert applicationSHA256 -string "$(file_digest "$app_path/Contents/MacOS/$executable_name")" "$scratch_file"
  /usr/bin/plutil -insert helperSHA256 -string "$(file_digest "$app_path/$helper_relative")" "$scratch_file"
  /usr/bin/plutil -insert peerPairSHA256 -string "$pair_digest" "$scratch_file"
  /usr/bin/plutil -insert launchDaemonSHA256 -string "$launch_digest" "$scratch_file"
  /usr/bin/plutil -insert applicationCDHashesByArchitecture -dictionary "$scratch_file"
  /usr/bin/plutil -insert helperCDHashesByArchitecture -dictionary "$scratch_file"
  for architecture in arm64 x86_64; do
    /usr/bin/plutil -insert "applicationCDHashesByArchitecture.$architecture" -string "$(signature_hash "$app_path" "$architecture")" "$scratch_file"
    /usr/bin/plutil -insert "helperCDHashesByArchitecture.$architecture" -string "$(signature_hash "$app_path/$helper_relative" "$architecture")" "$scratch_file"
  done
  /bin/chmod 0400 "$scratch_file"
  /bin/sync
  /bin/mv -- "$scratch_file" "$identity_file"
  /bin/sync
}
verify_saved_identity() {
  local app_path="$1" executable_name="$2" identity_file="$3" manifest="$4"
  local authentication_lane pinned_team architecture
  trusted_file "$identity_file"
  [[ "$(plist_value "$identity_file" schemaVersion)" == 1 &&
     "$(plist_value "$identity_file" applicationIdentifier)" == "$application_identifier" &&
     "$(plist_value "$identity_file" helperIdentifier)" == "$helper_identifier" &&
     "$(plist_value "$identity_file" applicationExecutable)" == "$executable_name" ]] || fail 'Retained artifact identity is invalid.'
  authentication_lane="$(plist_value "$identity_file" authenticationLane)"
  pinned_team="$(plist_value "$identity_file" teamIdentifier)"
  verify_bundle "$app_path" "$executable_name" "$authentication_lane" "$pinned_team" "$manifest"
  [[ "$(/usr/bin/stat -f '%d' "$app_path")" == "$(plist_value "$identity_file" bundleDevice)" &&
     "$(/usr/bin/stat -f '%i' "$app_path")" == "$(plist_value "$identity_file" bundleInode)" &&
     "$(/usr/bin/stat -f '%u' "$app_path")" == "$(plist_value "$identity_file" bundleOwner)" &&
     "$(/usr/bin/stat -f '%g' "$app_path")" == "$(plist_value "$identity_file" bundleGroup)" &&
     "$(/usr/bin/stat -f '%Lp' "$app_path")" == "$(plist_value "$identity_file" bundleMode)" &&
     "$(plist_value "$app_path/Contents/Info.plist" CFBundleVersion)" == "$(plist_value "$identity_file" bundleVersion)" &&
     "$(file_digest "$app_path/Contents/MacOS/$executable_name")" == "$(plist_value "$identity_file" applicationSHA256)" &&
     "$(file_digest "$app_path/$helper_relative")" == "$(plist_value "$identity_file" helperSHA256)" ]] || fail 'Retained app/helper bytes changed.'
  for architecture in arm64 x86_64; do
    [[ "$(signature_hash "$app_path" "$architecture")" == "$(plist_value "$identity_file" "applicationCDHashesByArchitecture.$architecture")" &&
       "$(signature_hash "$app_path/$helper_relative" "$architecture")" == "$(plist_value "$identity_file" "helperCDHashesByArchitecture.$architecture")" ]] || fail 'Retained app/helper code identity changed.'
  done
}
verify_modern_snapshots() {
  local identity_file="$journal_dir/modern-identity.plist" snapshot_digest
  trusted_file "$identity_file"
  verify_pair_shape "$journal_dir/NewPeerPair.plist"
  snapshot_digest="$(plist_value "$identity_file" peerPairSHA256)"
  [[ -n "$snapshot_digest" && "$(file_digest "$journal_dir/NewPeerPair.plist")" == "$snapshot_digest" ]] || fail 'Saved modern pairing manifest changed.'
  snapshot_digest="$(plist_value "$identity_file" launchDaemonSHA256)"
  if [[ -n "$snapshot_digest" ]]; then
    verify_allowed_launch_manifest "$journal_dir/NewLaunchDaemon.plist"
    [[ "$(file_digest "$journal_dir/NewLaunchDaemon.plist")" == "$snapshot_digest" ]] || fail 'Saved modern launch manifest changed.'
  else
    ! exists "$journal_dir/NewLaunchDaemon.plist" || fail 'An unexpected modern launch snapshot appeared.'
  fi
}
write_quarantine_identity() {
  local identity_file="$journal_dir/quarantine-identity.plist" scratch_file field_name stat_format launch_digest=''
  ! exists "$identity_file" || fail 'An immutable quarantine identity already exists.'
  if exists "$launch_file"; then
    verify_allowed_launch_manifest "$launch_file"
    save_snapshot_file "$launch_file" "$journal_dir/QuarantinedLaunchDaemon.plist"
    launch_digest="$(file_digest "$journal_dir/QuarantinedLaunchDaemon.plist")"
  fi
  scratch_file="$(/usr/bin/mktemp "$journal_dir/.quarantine.XXXXXXXX")"
  /usr/bin/plutil -create xml1 "$scratch_file"
  /usr/bin/plutil -insert schemaVersion -integer 1 "$scratch_file"
  /usr/bin/plutil -insert artifactKind -string unverifiedIncompleteModernPayload "$scratch_file"
  /usr/bin/plutil -insert fixedOriginalPath -string "$modern_app" "$scratch_file"
  /usr/bin/plutil -insert launchDaemonSHA256 -string "$launch_digest" "$scratch_file"
  for field_name stat_format in device %d inode %i owner %u group %g mode %Lp; do
    /usr/bin/plutil -insert "$field_name" -string "$(/usr/bin/stat -f "$stat_format" "$modern_app")" "$scratch_file"
  done
  /bin/chmod 0400 "$scratch_file"
  /bin/sync
  /bin/mv -- "$scratch_file" "$identity_file"
  /bin/sync
}
verify_quarantine_identity() {
  local app_path="$1" identity_file="$journal_dir/quarantine-identity.plist" field_name stat_format snapshot_digest
  # This checks preservation authority only. No contained path is resolved,
  # no signature is accepted, and no quarantined executable can be launched.
  verify_owned_tree "$app_path"
  trusted_file "$identity_file"
  [[ "$(plist_value "$identity_file" schemaVersion)" == 1 &&
     "$(plist_value "$identity_file" artifactKind)" == unverifiedIncompleteModernPayload &&
     "$(plist_value "$identity_file" fixedOriginalPath)" == "$modern_app" ]] || fail 'Unexpected opaque quarantine identity.'
  for field_name stat_format in device %d inode %i owner %u group %g mode %Lp; do
    [[ "$(/usr/bin/stat -f "$stat_format" "$app_path")" == "$(plist_value "$identity_file" "$field_name")" ]] || fail 'Opaque quarantined root identity changed.'
  done
  snapshot_digest="$(plist_value "$identity_file" launchDaemonSHA256)"
  if [[ -n "$snapshot_digest" ]]; then
    verify_allowed_launch_manifest "$journal_dir/QuarantinedLaunchDaemon.plist"
    [[ "$(file_digest "$journal_dir/QuarantinedLaunchDaemon.plist")" == "$snapshot_digest" ]] || fail 'Quarantined launch snapshot changed.'
  else
    ! exists "$journal_dir/QuarantinedLaunchDaemon.plist" || fail 'Unexpected quarantined launch snapshot.'
  fi
}
quarantine_incomplete_modern() {
  local source_identity quarantine_app="$journal_dir/IncompleteModernApp.app"
  trusted_applications_parent
  trusted_directory "$journal_dir"
  ! exists "$quarantine_app" || fail 'An opaque quarantine destination already exists.'
  [[ "$(/usr/bin/stat -f '%d' "$modern_app")" == "$(/usr/bin/stat -f '%d' "$journal_dir")" ]] || fail 'Opaque quarantine requires an atomic move on the same filesystem.'
  verify_quarantine_identity "$modern_app"
  assert_offline
  read_registered_program
  [[ -z "$registered_program" ]] || fail 'Opaque interrupted-payload recovery cannot quiesce or adopt a registered job.'
  assert_no_helper_processes
  source_identity="$(/usr/bin/stat -f '%d:%i:%u:%Lp' "$modern_app")"
  [[ "$source_identity" == "$(plist_value "$journal_dir/quarantine-identity.plist" device):$(plist_value "$journal_dir/quarantine-identity.plist" inode):$(plist_value "$journal_dir/quarantine-identity.plist" owner):$(plist_value "$journal_dir/quarantine-identity.plist" mode)" ]] || fail 'Opaque payload changed immediately before quarantine.'
  "$native_tool" rename-directory "$modern_app" "$quarantine_app" \
    "$(plist_value "$journal_dir/quarantine-identity.plist" device)" "$(plist_value "$journal_dir/quarantine-identity.plist" inode)" \
    "$(plist_value "$journal_dir/quarantine-identity.plist" owner)" "$(plist_value "$journal_dir/quarantine-identity.plist" group)" \
    "$(plist_value "$journal_dir/quarantine-identity.plist" mode)"
  [[ ! -e "$modern_app" && ! -L "$modern_app" &&
     "$(/usr/bin/stat -f '%d:%i:%u:%Lp' "$quarantine_app")" == "$source_identity" ]] || fail 'Opaque payload identity changed around quarantine; all bytes were retained.'
  /bin/sync
  verify_quarantine_identity "$quarantine_app"
}
move_bundle() {
  local source_app="$1" destination_app="$2" executable_name="$3" identity_file="$4" manifest="$5" source_identity
  trusted_applications_parent
  if [[ "${destination_app:h}" == /Applications ]]; then
    trusted_applications_parent
  else
    trusted_directory "${destination_app:h}"
  fi
  ! exists "$destination_app" || fail 'The exact bundle destination already exists.'
  [[ "$(/usr/bin/stat -f '%d' "$source_app")" == "$(/usr/bin/stat -f '%d' "${destination_app:h}")" ]] || fail 'Bundle retirement/restoration requires an atomic move on the same filesystem.'
  verify_saved_identity "$source_app" "$executable_name" "$identity_file" "$manifest"
  source_identity="$(/usr/bin/stat -f '%d:%i:%u:%Lp' "$source_app")"
  "$native_tool" rename-directory "$source_app" "$destination_app" \
    "$(plist_value "$identity_file" bundleDevice)" "$(plist_value "$identity_file" bundleInode)" \
    "$(plist_value "$identity_file" bundleOwner)" "$(plist_value "$identity_file" bundleGroup)" "$(plist_value "$identity_file" bundleMode)"
  [[ ! -e "$source_app" && ! -L "$source_app" &&
     "$(/usr/bin/stat -f '%d:%i:%u:%Lp' "$destination_app")" == "$source_identity" ]] || fail 'Bundle identity changed around the exact move; all artifacts were retained.'
  /bin/sync
  verify_saved_identity "$destination_app" "$executable_name" "$identity_file" "$manifest"
}
verify_old_snapshots() {
  local authentication_lane snapshot_digest
  authentication_lane="$(plist_value "$journal_dir/old-identity.plist" authenticationLane)"
  if [[ "$authentication_lane" == privateExactPair ]]; then
    verify_pair_shape "$journal_dir/OldPeerPair.plist"
  fi
  snapshot_digest="$(plist_value "$journal_dir/old-identity.plist" peerPairSHA256)"
  if [[ -n "$snapshot_digest" ]]; then
    trusted_file "$journal_dir/OldPeerPair.plist"
    [[ "$(file_digest "$journal_dir/OldPeerPair.plist")" == "$snapshot_digest" ]] || fail 'Saved old pairing manifest changed.'
  fi
  snapshot_digest="$(plist_value "$journal_dir/old-identity.plist" launchDaemonSHA256)"
  if [[ -n "$snapshot_digest" ]]; then
    verify_launch_manifest "$journal_dir/OldLaunchDaemon.plist" "$legacy_app/$helper_relative"
    [[ "$(file_digest "$journal_dir/OldLaunchDaemon.plist")" == "$snapshot_digest" ]] || fail 'Saved old launch manifest changed.'
  fi
}
locate_old_app() {
  if exists "$legacy_app" && exists "$journal_dir/LegacyApp.app"; then
    fail 'Both old app locations exist; refusing an ambiguous recovery.'
  elif exists "$legacy_app"; then
    old_app_location="$legacy_app"
  elif exists "$journal_dir/LegacyApp.app"; then
    old_app_location="$journal_dir/LegacyApp.app"
  else
    fail 'The original old app is missing from both protected locations.'
  fi
  verify_old_snapshots
  verify_saved_identity "$old_app_location" 'PXE Studio' "$journal_dir/old-identity.plist" "$journal_dir/OldPeerPair.plist"
}

prepare_migration() {
  local authentication_lane active_status phase_value saved_team scratch_file
  if ! exists "$legacy_app" && ! exists "$journal_root"; then
    print -- 'No legacy application needs a branding snapshot.'
    return 0
  fi
  initialize_journal_root
  if exists "$legacy_app"; then
    ! exists "$modern_app" || fail 'Both application paths exist. Recover the previous installation before updating.'
    trusted_directory "$legacy_app"
  fi
  # A rollback changes phase before it changes status. Check both even when
  # the old app is still in the journal, before another package can replace
  # the installed pair or supersede the active recovery record.
  if exists "$active_file"; then
    load_journal
    active_status="$(plist_value "$journal_dir/record.plist" status)"
    phase_value="$(plist_value "$journal_dir/record.plist" phase)"
    case "$active_status:$phase_value" in
      retired:retired)
        ! exists "$legacy_app" || fail "A retired migration conflicts with the legacy path: $journal_id"
        trusted_directory "$journal_dir/LegacyApp.app"
        saved_team="$(plist_value "$journal_dir/old-identity.plist" teamIdentifier)" || fail 'Missing migration team identity.'
        [[ "$saved_team" == "$team_identifier" ]] || fail 'Retirement team differs from the prepared snapshot.'
        ;;
      rolledBack:rolledBack)
        exists "$legacy_app" && ! exists "$journal_dir/LegacyApp.app" || fail "A completed rollback has unexpected legacy paths: $journal_id"
        ;;
      *) fail "A previous migration needs recovery first: $journal_id" ;;
    esac
  fi
  if [[ "$script_action" == preflight ]] || ! exists "$legacy_app"; then
    return 0
  fi
  assert_offline
  read_registered_program
  [[ -z "$registered_program" ]] || fail 'Quiesce the exact helper before preparing the migration.'
  assert_no_helper_processes
  [[ -n "$team_identifier" ]] && authentication_lane=developerID || authentication_lane=privateExactPair
  verify_bundle "$legacy_app" 'PXE Studio' "$authentication_lane" "$team_identifier" "$pair_file"
  if exists "$launch_file"; then
    verify_launch_manifest "$launch_file" "$legacy_app/$helper_relative"
  elif [[ "$authentication_lane" == privateExactPair ]]; then
    fail 'An exact-pair migration requires the old protected launch manifest.'
  fi
  journal_dir="$(/usr/bin/mktemp -d "$journal_root/migration-$(/bin/date -u +%Y%m%dT%H%M%SZ)-XXXXXXXX")"
  journal_id="${journal_dir:t}"
  /bin/chmod -N "$journal_dir"
  /bin/chmod 0700 "$journal_dir"
  retain_native_tool "$authentication_lane" "$team_identifier"
  if exists "$pair_file"; then
    verify_pair_shape "$pair_file"
    save_snapshot_file "$pair_file" "$journal_dir/OldPeerPair.plist"
  fi
  if exists "$launch_file"; then
    save_snapshot_file "$launch_file" "$journal_dir/OldLaunchDaemon.plist"
  fi
  write_identity "$legacy_app" 'PXE Studio' "$authentication_lane" "$team_identifier" "$journal_dir/old-identity.plist" \
    "$journal_dir/OldPeerPair.plist" "$journal_dir/OldLaunchDaemon.plist"
  /usr/bin/plutil -create xml1 "$journal_dir/record.plist"
  /usr/bin/plutil -insert schemaVersion -integer 1 "$journal_dir/record.plist"
  /usr/bin/plutil -insert journalID -string "$journal_id" "$journal_dir/record.plist"
  /usr/bin/plutil -insert status -string prepared "$journal_dir/record.plist"
  /usr/bin/plutil -insert phase -string prepared "$journal_dir/record.plist"
  /bin/chmod 0600 "$journal_dir/record.plist"
  locate_old_app
  scratch_file="$(/usr/bin/mktemp "$journal_root/.active.XXXXXXXX")"
  /usr/bin/plutil -create xml1 "$scratch_file"
  /usr/bin/plutil -insert journalID -string "$journal_id" "$scratch_file"
  /bin/chmod 0600 "$scratch_file"
  /bin/sync
  /bin/mv -f -- "$scratch_file" "$active_file"
  /bin/sync
  print -- "Prepared protected migration snapshot: $journal_id"
}
retire_migration() {
  local authentication_lane active_status phase_value
  if ! exists "$active_file"; then
    ! exists "$legacy_app" || fail 'Legacy application exists without a prepared migration snapshot.'
    print -- 'No prepared legacy application needs retirement.'
    return
  fi
  initialize_journal_root
  load_journal
  load_native_tool
  active_status="$(plist_value "$journal_dir/record.plist" status)"
  [[ "$active_status" == prepared || "$active_status" == retired ]] || fail 'A rolled-back migration cannot be retired.'
  phase_value="$(plist_value "$journal_dir/record.plist" phase)"
  [[ "$phase_value" == prepared || "$phase_value" == retiring || "$phase_value" == retired ]] || fail 'An interrupted rollback must finish before retirement.'
  authentication_lane="$(plist_value "$journal_dir/old-identity.plist" authenticationLane)"
  [[ "$(plist_value "$journal_dir/old-identity.plist" teamIdentifier)" == "$team_identifier" ]] || fail 'Retirement team differs from the prepared snapshot.'
  locate_old_app
  verify_bundle "$modern_app" IPXease "$authentication_lane" "$team_identifier" "$pair_file"
  assert_offline
  read_registered_program
  if [[ "$authentication_lane" == privateExactPair ]]; then
    verify_launch_manifest "$launch_file" "$modern_app/$helper_relative"
    [[ "$registered_program" == "$modern_app/$helper_relative" ]] || fail 'The new exact-pair helper is not the registered program.'
  else
    [[ -z "$registered_program" || "$registered_program" == "$modern_app/$helper_relative" ]] || fail 'An old or unexpected helper remains registered.'
  fi
  if [[ "$old_app_location" == "$legacy_app" ]]; then
    [[ "$active_status" == prepared ]] || fail 'A retired migration unexpectedly has an application in the old path.'
    replace_record_value phase retiring
    assert_no_helper_processes legacy
    move_bundle "$legacy_app" "$journal_dir/LegacyApp.app" 'PXE Studio' "$journal_dir/old-identity.plist" "$journal_dir/OldPeerPair.plist"
  fi
  replace_record_value status retired phase retired
  print -- "Retired the legacy application into protected snapshot: $journal_id"
}

restore_snapshot_file() {
  local source_file="$1" destination_file="$2" final_mode="$3" scratch_file
  trusted_file "$source_file"
  ! exists "$destination_file" || trusted_file "$destination_file"
  scratch_file="$(/usr/bin/mktemp "${destination_file:h}/.branding-restore.XXXXXXXX")"
  /bin/cp "$source_file" "$scratch_file"
  /bin/chmod "$final_mode" "$scratch_file"
  /bin/mv -f -- "$scratch_file" "$destination_file"
  /bin/sync
}
bounded_helper_help() {
  local help_log
  help_log="$(/usr/bin/mktemp "$journal_dir/rollback-helper-help.XXXXXXXX")"
  trusted_file "$help_log"
  "$native_tool" helper-help "$legacy_app/$helper_relative" "$help_log"
}
require_rollback_catalog_compatibility() {
  # locate_old_app already authenticated this exact protected bundle/snapshot.
  # Historical builds did not declare capability. Do not infer it from a build
  # number: unknown is permitted only when no applicable catalog exists.
  local reader_capability=unknown reader_type
  if reader_type="$(/usr/bin/plutil -type IPXeaseCatalogSchemaVersion \
      "$old_app_location/Contents/Info.plist" 2>/dev/null)"; then
    [[ "$reader_type" == integer ]] || fail 'The authenticated rollback app catalog capability must be a plist integer.'
    reader_capability="$(/usr/bin/plutil -extract IPXeaseCatalogSchemaVersion raw -o - \
      "$old_app_location/Contents/Info.plist")"
    [[ "$reader_capability" =~ '^[1-9][0-9]{0,9}$' ]] && (( reader_capability <= 2147483647 )) || \
      fail 'The authenticated rollback app has malformed catalog capability.'
  fi
  /usr/bin/env -i "$catalog_verifier" catalog-preflight "$reader_capability" || \
    fail 'Rollback refused before replacing the app/helper: retain the current compatible pair and all later catalog writes.'
}
select_rollback_catalog_verifier() {
  # Historical journal tools retain ownership of their reviewed mutations.
  # A current explicitly-invoked companion may supply the read-only verifier;
  # never replace or rewrite the historical tool, its source pins, or journal.
  local retained_tool="$native_tool" retained_binary="$native_binary_hash" retained_source="$native_source_hash"
  local candidate="$migration_companion_directory/product-migration-native" lane team version
  exists "$candidate" || fail 'A current authenticated recovery companion and colocated catalog verifier are required; keep the historical journal and installed pair unchanged.'
  lane="$(plist_value "$journal_dir/old-identity.plist" authenticationLane)"
  team="$(plist_value "$journal_dir/old-identity.plist" teamIdentifier)"
  verify_native_tool "$candidate" "$lane" "$team"
  catalog_verifier="$native_tool"
  native_tool="$retained_tool"
  native_binary_hash="$retained_binary"
  native_source_hash="$retained_source"
  version="$(/usr/bin/env -i "$catalog_verifier" --catalog-preflight-version 2>/dev/null)" || \
    fail 'This historical recovery companion has no catalog verifier. Use a current authenticated recovery companion; retain the old journal and both app/helper pairs unchanged.'
  [[ "$version" == 1 ]] || fail 'The current recovery companion has an unsupported catalog verifier.'
}
rollback_migration() {
  local active_status current_program='' modern_location modern_identity quarantine_requested=false
  initialize_journal_root
  load_journal "$requested_journal"
  active_status="$(plist_value "$journal_dir/record.plist" status)"
  [[ "$active_status" == prepared || "$active_status" == retired || "$active_status" == rolledBack ]] || fail 'Unexpected rollback state.'
  [[ "$(plist_value "$journal_dir/old-identity.plist" authenticationLane)" == privateExactPair ]] || fail 'Public-lane rollback is not qualified; protected artifacts were retained for review.'
  load_native_tool
  locate_old_app
  [[ -n "$(plist_value "$journal_dir/old-identity.plist" launchDaemonSHA256)" ]] || fail 'The protected old LaunchDaemon snapshot is missing.'
  assert_offline
  select_rollback_catalog_verifier
  require_rollback_catalog_compatibility
  if exists "$pair_file"; then
    verify_pair_shape "$pair_file"
  fi
  if exists "$launch_file"; then
    verify_allowed_launch_manifest "$launch_file"
  fi
  if [[ "$active_status" == rolledBack ]]; then
    [[ "$old_app_location" == "$legacy_app" ]] && ! exists "$modern_app" || fail 'A completed rollback conflicts with the installed application paths.'
    [[ "$(file_digest "$pair_file")" == "$(file_digest "$journal_dir/OldPeerPair.plist")" &&
       "$(file_digest "$launch_file")" == "$(file_digest "$journal_dir/OldLaunchDaemon.plist")" ]] || fail 'A completed rollback no longer has the saved manifests.'
  fi
  if exists "$modern_app" && ( exists "$journal_dir/ModernApp.app" || exists "$journal_dir/IncompleteModernApp.app" ); then
    fail 'Both modern application locations exist; refusing ambiguous rollback.'
  fi
  if exists "$journal_dir/ModernApp.app" && exists "$journal_dir/IncompleteModernApp.app"; then
    fail 'Trusted and opaque modern payload slots conflict.'
  fi
  modern_identity="$journal_dir/modern-identity.plist"
  if exists "$modern_app" && [[ "$active_status" == prepared ]] && exists "$pair_file" &&
     [[ "$(file_digest "$pair_file")" == "$(file_digest "$journal_dir/OldPeerPair.plist")" ]]; then
    # Package copying may stop before the new pair arrives. The only recovery
    # allowed without a new exact identity is preserving an opaque owned tree
    # while the original exact pair remains authoritative and all jobs are off.
    verify_pair_shape "$pair_file"
    read_registered_program
    [[ -z "$registered_program" ]] || fail 'An incomplete payload has a live registered helper; automatic recovery is blocked.'
    assert_no_helper_processes
    verify_owned_tree "$modern_app"
    ! exists "$modern_identity" || fail 'A verified modern snapshot conflicts with opaque recovery.'
    if ! exists "$journal_dir/quarantine-identity.plist"; then
      write_quarantine_identity
    fi
    verify_quarantine_identity "$modern_app"
    quarantine_requested=true
    modern_location=''
  elif exists "$modern_app"; then
    verify_bundle "$modern_app" IPXease privateExactPair '' "$pair_file"
    if exists "$launch_file"; then
      verify_allowed_launch_manifest "$launch_file"
    fi
    if exists "$modern_identity"; then
      verify_modern_snapshots
      verify_saved_identity "$modern_app" IPXease "$modern_identity" "$journal_dir/NewPeerPair.plist"
    else
      save_snapshot_file "$pair_file" "$journal_dir/NewPeerPair.plist"
      if exists "$launch_file"; then
        save_snapshot_file "$launch_file" "$journal_dir/NewLaunchDaemon.plist"
      fi
      write_identity "$modern_app" IPXease privateExactPair '' "$modern_identity" \
        "$journal_dir/NewPeerPair.plist" "$journal_dir/NewLaunchDaemon.plist"
    fi
    modern_location="$modern_app"
  elif exists "$journal_dir/ModernApp.app"; then
    verify_modern_snapshots
    verify_saved_identity "$journal_dir/ModernApp.app" IPXease "$modern_identity" "$journal_dir/NewPeerPair.plist"
    modern_location="$journal_dir/ModernApp.app"
  elif exists "$journal_dir/IncompleteModernApp.app"; then
    [[ "$active_status" == prepared || "$active_status" == rolledBack ]] || fail 'Opaque quarantine is outside its original recovery state.'
    verify_pair_shape "$pair_file"
    [[ "$(file_digest "$pair_file")" == "$(file_digest "$journal_dir/OldPeerPair.plist")" ]] || fail 'Opaque recovery requires the saved old exact pair.'
    ! exists "$modern_identity" || fail 'Opaque bytes cannot acquire verified modern identity.'
    verify_quarantine_identity "$journal_dir/IncompleteModernApp.app"
    read_registered_program
    if [[ -n "$registered_program" ]]; then
      [[ "$registered_program" == "$legacy_app/$helper_relative" && "$old_app_location" == "$legacy_app" &&
         "$(file_digest "$launch_file")" == "$(file_digest "$journal_dir/OldLaunchDaemon.plist")" &&
         ( "$(plist_value "$journal_dir/record.plist" phase)" == bootstrappingOld || "$active_status" == rolledBack ) ]] || fail 'Opaque retry cannot quiesce an unverified or modern registered helper.'
    else
      assert_no_helper_processes
    fi
    modern_location=''
  else
    modern_location=''
    # An interrupted install may have replaced protected manifests before its
    # app appeared. Preserve them without pretending they identify a new app.
    if exists "$pair_file"; then
      verify_pair_shape "$pair_file"
      if ! exists "$journal_dir/NewPeerPair.plist"; then
        save_snapshot_file "$pair_file" "$journal_dir/NewPeerPair.plist"
      fi
    fi
    if exists "$launch_file"; then
      current_program="$(plist_value "$launch_file" ProgramArguments.0)"
      [[ "$current_program" == "$legacy_app/$helper_relative" || "$current_program" == "$modern_app/$helper_relative" ]] || fail 'Conflicting current LaunchDaemon path.'
      verify_launch_manifest "$launch_file" "$current_program"
      if ! exists "$journal_dir/NewLaunchDaemon.plist"; then
        save_snapshot_file "$launch_file" "$journal_dir/NewLaunchDaemon.plist"
      fi
    fi
  fi
  if exists "$pair_file"; then
    verify_pair_shape "$pair_file"
    [[ "$(file_digest "$pair_file")" == "$(file_digest "$journal_dir/OldPeerPair.plist")" ||
       ( -f "$journal_dir/NewPeerPair.plist" && "$(file_digest "$pair_file")" == "$(file_digest "$journal_dir/NewPeerPair.plist")" ) ]] || fail 'Current pairing manifest conflicts with the retained artifact sets.'
  fi
  if exists "$journal_dir/NewPeerPair.plist"; then
    verify_pair_shape "$journal_dir/NewPeerPair.plist"
  fi
  if exists "$journal_dir/NewLaunchDaemon.plist"; then
    verify_allowed_launch_manifest "$journal_dir/NewLaunchDaemon.plist"
  fi
  if exists "$launch_file"; then
    current_program="$(plist_value "$launch_file" ProgramArguments.0)"
    [[ "$current_program" == "$legacy_app/$helper_relative" || "$current_program" == "$modern_app/$helper_relative" ]] || fail 'Unexpected current helper path.'
    verify_launch_manifest "$launch_file" "$current_program"
    [[ "$(file_digest "$launch_file")" == "$(file_digest "$journal_dir/OldLaunchDaemon.plist")" ||
       ( -f "$journal_dir/NewLaunchDaemon.plist" && "$(file_digest "$launch_file")" == "$(file_digest "$journal_dir/NewLaunchDaemon.plist")" ) ||
       ( -f "$journal_dir/QuarantinedLaunchDaemon.plist" && "$(file_digest "$launch_file")" == "$(file_digest "$journal_dir/QuarantinedLaunchDaemon.plist")" ) ]] || fail 'Current launch manifest conflicts with the retained artifact sets.'
  fi
  read_registered_program
  if [[ -n "$registered_program" ]]; then
    exists "$launch_file" || fail 'A registered helper has no protected launch manifest.'
    [[ "$registered_program" == "$current_program" &&
       ( "$registered_program" == "$legacy_app/$helper_relative" || "$registered_program" == "$modern_app/$helper_relative" ) ]] || fail 'Registered helper differs from the protected allowlist.'
    /bin/launchctl bootout "system/$helper_identifier"
    read_registered_program
    [[ -z "$registered_program" ]] || fail 'The helper remained registered after quiesce.'
  fi
  assert_offline
  assert_no_helper_processes
  if [[ "$quarantine_requested" == true ]]; then
    replace_record_value phase preservingIncompleteModern
    quarantine_incomplete_modern
  fi
  replace_record_value phase preservingModern
  if [[ "$modern_location" == "$modern_app" ]]; then
    move_bundle "$modern_app" "$journal_dir/ModernApp.app" IPXease "$modern_identity" "$journal_dir/NewPeerPair.plist"
  fi
  replace_record_value phase restoringOld
  locate_old_app
  if [[ "$old_app_location" != "$legacy_app" ]]; then
    move_bundle "$journal_dir/LegacyApp.app" "$legacy_app" 'PXE Studio' "$journal_dir/old-identity.plist" "$journal_dir/OldPeerPair.plist"
  fi
  restore_snapshot_file "$journal_dir/OldPeerPair.plist" "$pair_file" 0444
  restore_snapshot_file "$journal_dir/OldLaunchDaemon.plist" "$launch_file" 0644
  verify_saved_identity "$legacy_app" 'PXE Studio' "$journal_dir/old-identity.plist" "$pair_file"
  verify_launch_manifest "$launch_file" "$legacy_app/$helper_relative"
  replace_record_value phase bootstrappingOld
  bootstrap_bundle_identity="$(/usr/bin/stat -f '%d:%i:%u:%Lp' "$legacy_app")"
  bootstrap_attempted=true
  /bin/launchctl bootstrap system "$launch_file"
  read_registered_program
  [[ "$registered_program" == "$legacy_app/$helper_relative" ]] || fail 'The restored old helper did not register at its exact path.'
  # This inert command cannot start PXE; the app still requires explicit Start.
  bounded_helper_help
  replace_record_value status rolledBack phase rolledBack
  bootstrap_attempted=false
  print -- "Restored the exact saved legacy app/helper pair: $journal_id"
  print -- 'Modern artifacts and all user state were retained. Launch the restored app explicitly when ready.'
}

# An EXIT trap installed inside a zsh function runs when that function returns.
# Own cleanup at script scope so journal initialization cannot exit before the
# migration records and action complete.
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

case "$script_action" in
  preflight|prepare) prepare_migration ;;
  retire) retire_migration ;;
  rollback) rollback_migration ;;
esac
