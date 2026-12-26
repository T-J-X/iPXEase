#!/bin/zsh

# Shared fail-closed identity checks for IPXease release artifacts.
# This file is sourced by release entrypoints and intentionally performs no
# work by itself.

source "${${(%):-%x}:A:h}/installer-rendering.zsh" || return

pxe_expected_bundle_identifier="dev.pxestudio.app"
pxe_expected_installer_identifier="dev.pxestudio.installer"
pxe_expected_component_identifier="dev.pxestudio.app.component"

pxe_require_team_id() {
  local team_id="${1:-}"
  if [[ ! "$team_id" =~ '^[A-Z0-9]{10}$' ]]; then
    echo "TEAM_ID must be the exact 10-character Apple Developer team identifier." >&2
    return 64
  fi
}

pxe_verify_app_identity() {
  local app_bundle="$1"
  local team_id="$2"
  local require_stapled_ticket="${3:-false}"
  local stapler_bin="${4:-}"
  local require_gatekeeper="${5:-true}"
  local bundle_identifier
  local signature_details
  local designated_requirement

  pxe_require_team_id "$team_id" || return
  if [[ ! -d "$app_bundle" || -L "$app_bundle" ||
        ! -f "$app_bundle/Contents/Info.plist" ]]; then
    echo "Expected a regular IPXease application bundle: $app_bundle" >&2
    return 65
  fi

  bundle_identifier="$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - \
    "$app_bundle/Contents/Info.plist")"
  if [[ "$bundle_identifier" != "$pxe_expected_bundle_identifier" ]]; then
    echo "Release artifact bundle identifier is not $pxe_expected_bundle_identifier: $bundle_identifier" >&2
    return 65
  fi

  /usr/bin/codesign --verify --deep --strict --verbose=2 "$app_bundle"
  signature_details="$(/usr/bin/codesign -dv --verbose=4 "$app_bundle" 2>&1)"
  if [[ "$signature_details" != *"Authority=Developer ID Application:"* ||
        "$signature_details" != *"TeamIdentifier=$team_id"* ||
        "$signature_details" != *"Identifier=$pxe_expected_bundle_identifier"* ]]; then
    echo "Release artifact is not the expected Developer ID Application for team $team_id." >&2
    return 65
  fi

  designated_requirement="identifier \"$pxe_expected_bundle_identifier\" and anchor apple generic and certificate leaf[subject.OU] = \"$team_id\""
  if ! /usr/bin/codesign --verify --deep --strict \
    -R="$designated_requirement" "$app_bundle"; then
    echo "Release artifact does not satisfy IPXease's exact designated requirement." >&2
    return 65
  fi
  if [[ "$require_gatekeeper" == true ]]; then
    /usr/sbin/spctl --assess --type execute --verbose=4 "$app_bundle"
  fi

  if [[ "$require_stapled_ticket" == true ]]; then
    if [[ -n "$stapler_bin" ]]; then
      "$stapler_bin" validate "$app_bundle"
    else
      /usr/bin/xcrun stapler validate "$app_bundle"
    fi
  fi
}

pxe_verify_release_archive_structure() {
  local release_archive="$1"
  local archive_listing
  local archive_entry
  local normalized_entry
  local archive_root
  local app_bundle_name=""
  typeset -A seen_archive_entries

  if [[ ! -f "$release_archive" || -L "$release_archive" ]]; then
    echo "Expected a regular IPXease release archive: $release_archive" >&2
    return 65
  fi
  if ! /usr/bin/unzip -tq "$release_archive"; then
    echo "IPXease release archive failed ZIP integrity validation: $release_archive" >&2
    return 65
  fi
  if ! archive_listing="$(/usr/bin/unzip -Z1 "$release_archive")"; then
    echo "IPXease release archive contents could not be inspected: $release_archive" >&2
    return 65
  fi
  if [[ -z "$archive_listing" ]]; then
    echo "IPXease release archive is empty: $release_archive" >&2
    return 65
  fi

  for archive_entry in "${(@f)archive_listing}"; do
    if [[ -z "$archive_entry" ||
          "$archive_entry" == /* ||
          "$archive_entry" == *\\* ||
          "$archive_entry" == *[[:cntrl:]]* ||
          "$archive_entry" == *"//"* ||
          "$archive_entry" == *"/./"* ||
          "$archive_entry" == *"/." ||
          "$archive_entry" == *"/../"* ||
          "$archive_entry" == "../"* ||
          "$archive_entry" == *"/.." ]]; then
      echo "Release archive contains an unsafe path: $archive_entry" >&2
      return 65
    fi
    archive_root="${archive_entry%%/*}"
    case "$archive_root" in
      "IPXease.app"|"PXE Studio.app")
        if [[ -n "$app_bundle_name" && "$app_bundle_name" != "$archive_root" ]]; then
          echo "Release archive contains more than one application root." >&2
          return 65
        fi
        app_bundle_name="$archive_root"
        ;;
    esac
    normalized_entry="${archive_entry%/}"
    normalized_entry="${normalized_entry:l}"
    if [[ -n "${seen_archive_entries[$normalized_entry]-}" ]]; then
      echo "Release archive contains a duplicate or case-colliding path: $archive_entry" >&2
      return 65
    fi
    seen_archive_entries[$normalized_entry]=1
  done

  if [[ -z "$app_bundle_name" ]]; then
    echo "Release archive does not contain one known IPXease application root." >&2
    return 65
  fi
  for archive_entry in "${(@f)archive_listing}"; do
    case "$archive_entry" in
      "$app_bundle_name"|"$app_bundle_name/"*|\
      "__MACOSX"|"__MACOSX/"|"__MACOSX/$app_bundle_name"|"__MACOSX/$app_bundle_name/"*) ;;
      *)
        echo "Release archive contains content outside the single IPXease app: $archive_entry" >&2
        return 65
        ;;
    esac
  done
  # The caller uses only this verified basename, including for legacy input.
  REPLY="$app_bundle_name"
}

pxe_verify_release_archive() {
  local release_archive="$1"
  local team_id="$2"
  local extraction_root="$3"
  local stapler_bin="${4:-}"
  local extracted_app
  local REPLY

  pxe_verify_release_archive_structure "$release_archive" || return
  extracted_app="$extraction_root/$REPLY"
  /bin/mkdir -p "$extraction_root"
  /usr/bin/ditto -x -k "$release_archive" "$extraction_root"
  pxe_verify_app_identity "$extracted_app" "$team_id" true "$stapler_bin"
}

pxe_stage_immutable_release_archive() {
  local source_archive="$1"
  local staged_archive="$2"
  local expected_sha256="$3"
  local actual_sha256
  local link_count

  if [[ ! -f "$source_archive" || -L "$source_archive" ||
        ! "$expected_sha256" =~ '^[a-f0-9]{64}$' ||
        -e "$staged_archive" || -L "$staged_archive" ]]; then
    echo "Release archive cannot be staged from the trusted digest handoff." >&2
    return 65
  fi
  /usr/bin/ditto "$source_archive" "$staged_archive"
  if [[ ! -f "$staged_archive" || -L "$staged_archive" ]]; then
    echo "Release archive staging did not produce one private regular file." >&2
    return 65
  fi
  link_count="$(/usr/bin/stat -f '%l' "$staged_archive")"
  if [[ "$link_count" != 1 ]]; then
    echo "Release archive staging must not share a hard-link inode." >&2
    return 65
  fi
  actual_sha256="$(/usr/bin/shasum -a 256 "$staged_archive" | /usr/bin/awk '{print $1}')"
  if [[ "$actual_sha256" != "$expected_sha256" ]]; then
    echo "Privately staged release archive does not match the captured release digest." >&2
    return 65
  fi
  /bin/chmod 0400 "$staged_archive"
}

pxe_verify_appcast_signatures() {
  local appcast_path="$1"
  local expected_enclosure_count="$2"
  local enclosure_count
  local signed_enclosure_count

  if [[ ! -f "$appcast_path" || -L "$appcast_path" ]]; then
    echo "Expected a regular generated appcast: $appcast_path" >&2
    return 65
  fi
  if [[ ! "$expected_enclosure_count" =~ '^[1-9][0-9]*$' ]]; then
    echo "Expected appcast enclosure count must be a positive integer." >&2
    return 64
  fi
  if ! /usr/bin/xmllint --noout "$appcast_path"; then
    echo "Generated appcast is not well-formed XML." >&2
    return 65
  fi
  if ! enclosure_count="$(/usr/bin/xmllint --xpath \
      'count(//*[local-name()="item"]/*[local-name()="enclosure"])' \
      "$appcast_path")"; then
    echo "Generated appcast enclosures could not be inspected." >&2
    return 65
  fi
  if ! signed_enclosure_count="$(/usr/bin/xmllint --xpath \
      'count(//*[local-name()="item"]/*[local-name()="enclosure"][@*[local-name()="edSignature" and namespace-uri()="http://www.andymatuschak.org/xml-namespaces/sparkle" and normalize-space(.) != ""]])' \
      "$appcast_path")"; then
    echo "Generated appcast signatures could not be inspected." >&2
    return 65
  fi
  if [[ "$enclosure_count" != "$expected_enclosure_count" ||
        "$signed_enclosure_count" != "$expected_enclosure_count" ]]; then
    echo "Generated appcast must contain exactly one nonempty Sparkle Ed25519 signature for every release archive." >&2
    return 65
  fi
}

pxe_verify_package_signature() {
  local package_path="$1"
  local team_id="$2"
  local signature_details

  pxe_require_team_id "$team_id" || return
  if [[ ! -f "$package_path" || -L "$package_path" ]]; then
    echo "Expected a regular IPXease installer package: $package_path" >&2
    return 65
  fi
  if ! signature_details="$(/usr/sbin/pkgutil --check-signature "$package_path" 2>&1)"; then
    echo "Installer package signature inspection failed." >&2
    echo "$signature_details" >&2
    return 65
  fi
  if [[ "$signature_details" != *"Developer ID Installer:"*"($team_id)"* ]]; then
    echo "Installer package is not signed by the expected Developer ID Installer team $team_id." >&2
    return 65
  fi
}

pxe_verify_migration_native_identity() {
  local native_tool="$1"
  local team_id="$2"
  local native_source="$3"
  local architecture_set
  local architecture
  local signature_details
  local entitlements
  local source_sha256
  local identity_output
  local expected_identity
  local designated_requirement

  pxe_require_team_id "$team_id" || return
  if [[ ! -f "$native_tool" || -L "$native_tool" || ! -x "$native_tool" ]]; then
    echo "Installer package does not contain a regular executable native migration tool." >&2
    return 65
  fi
  if ! architecture_set="$(/usr/bin/lipo -archs "$native_tool")"; then
    echo "Native migration tool architectures could not be inspected." >&2
    return 65
  fi
  case "$architecture_set" in
    "arm64 x86_64"|"x86_64 arm64") ;;
    *)
      echo "Native migration tool must contain exactly arm64 and x86_64 slices." >&2
      return 65
      ;;
  esac
  designated_requirement="identifier \"dev.pxestudio.productmigration\" and anchor apple generic and certificate leaf[subject.OU] = \"$team_id\""
  if ! /usr/bin/codesign --verify --strict --all-architectures \
      -R="$designated_requirement" "$native_tool"; then
    echo "Native migration tool does not satisfy the exact product and team requirement." >&2
    return 65
  fi
  for architecture in arm64 x86_64; do
    if ! signature_details="$(/usr/bin/codesign -dv --verbose=4 --arch "$architecture" "$native_tool" 2>&1)" ||
        [[ "$signature_details" != *"Authority=Developer ID Application:"* ||
           "$signature_details" != *"Identifier=dev.pxestudio.productmigration"* ||
           "$signature_details" != *"TeamIdentifier=$team_id"* ||
           "$signature_details" != *" flags=0x10000(runtime)"* ]]; then
      echo "Native migration tool does not have the pinned hardened Developer ID identity: $architecture" >&2
      return 65
    fi
    if ! entitlements="$(/usr/bin/codesign -d --arch "$architecture" --entitlements - --xml "$native_tool" 2>/dev/null)" ||
        [[ -n "$entitlements" ]]; then
      echo "Native migration tool must not carry entitlements: $architecture" >&2
      return 65
    fi
  done
  if [[ ! -d "${native_source:h}" || -L "${native_source:h}" ||
        ! -f "$native_source" || -L "$native_source" ]]; then
    echo "The expected native migration source is missing or unsafe." >&2
    return 66
  fi
  source_sha256="$(/usr/bin/shasum -a 256 "$native_source" | /usr/bin/awk '{print $1}')"
  if [[ ! "$source_sha256" =~ '^[a-f0-9]{64}$' ]]; then
    echo "The native migration source digest could not be verified." >&2
    return 66
  fi
  # Only verified production code may answer this read-only query. Bound its
  # output and lifetime, and require physical exit before accepting the bytes.
  if ! identity_output="$(/usr/bin/perl -e '
      my $pid = open my $child, "-|", @ARGV;
      defined $pid or exit 65;
      $SIG{ALRM} = sub { kill "KILL", $pid; waitpid $pid, 0; exit 65; };
      alarm 5;
      my $output = "";
      while (1) {
        my $count = read $child, my $block, 256;
        if (!defined $count || length($output) + $count > 256) {
          kill "KILL", $pid; close $child; exit 65;
        }
        last if $count == 0;
        $output .= $block;
      }
      close $child or exit 65;
      alarm 0;
      print $output, "__PXE_IDENTITY_END__";
    ' "$native_tool" --identity)"; then
    echo "Native migration tool did not finish its bounded identity query." >&2
    return 65
  fi
  expected_identity="$(printf 'schemaVersion=1\nsourceSHA256=%s\nfixtureMode=false\n__PXE_IDENTITY_END__' "$source_sha256")"
  if [[ "$identity_output" != "$expected_identity" ]]; then
    echo "Native migration tool is not bound to the expected production source." >&2
    return 65
  fi
}

pxe_verify_installer_scripts() {
  local component_root="$1"
  local team_id="$2"
  local expected_scripts_root="$3"
  local payload_app="$4"
  local expected_companion_root="${expected_scripts_root:h}"
  local packaged_scripts_root="$component_root/Scripts"
  local script_name
  local expected_script
  local packaged_script
  local incoming_catalog_reader incoming_release_build
  local packaged_native_sha256
  local -a script_entries

  pxe_require_team_id "$team_id" || return
  if [[ ! -d "$expected_scripts_root" || -L "$expected_scripts_root" ||
        ! -d "$expected_companion_root" || -L "$expected_companion_root" ]]; then
    echo "IPXease's expected installer script sources are missing or unsafe." >&2
    return 66
  fi
  if [[ ! -d "$packaged_scripts_root" || -L "$packaged_scripts_root" ]]; then
    echo "Installer package does not contain the exact executable installer scripts." >&2
    return 65
  fi

  script_entries=("$packaged_scripts_root"/**/*(ND))
  if (( ${#script_entries[@]} != 6 )); then
    echo "Installer package contains unexpected lifecycle script content." >&2
    return 65
  fi
  # Authenticate before hashing or asking the native tool for its source identity.
  # The caller has already authenticated this exact payload app.
  pxe_verify_migration_native_identity \
    "$packaged_scripts_root/product-migration-native" "$team_id" \
    "$expected_companion_root/InstallerNative/product-migration-native.c" || return
  pxe_installer_catalog_reader "$payload_app" || return
  incoming_catalog_reader="$REPLY"
  pxe_installer_release_build "$payload_app" || return
  incoming_release_build="$REPLY"
  pxe_installer_native_digest "$packaged_scripts_root/product-migration-native" || return
  packaged_native_sha256="$REPLY"
  for script_name in preinstall postinstall product-migration.zsh rollback-product-rename.sh installed-product.zsh; do
    case "$script_name" in
      preinstall|postinstall) expected_script="$expected_scripts_root/$script_name" ;;
      *) expected_script="$expected_companion_root/$script_name" ;;
    esac
    packaged_script="$packaged_scripts_root/$script_name"
    if [[ ! -f "$expected_script" || -L "$expected_script" || ! -x "$expected_script" ]]; then
      echo "IPXease's expected installer script source is missing or unsafe: $script_name" >&2
      return 66
    fi
    if [[ ! -f "$packaged_script" || -L "$packaged_script" || ! -x "$packaged_script" ]]; then
      echo "Installer package does not contain the exact executable installer script: $script_name" >&2
      return 65
    fi
    case "$script_name" in
      preinstall|postinstall)
        if ! /usr/bin/cmp -s "$packaged_script" \
            <(pxe_render_installer_script "$expected_script" "$team_id" \
              "$incoming_catalog_reader" "$packaged_native_sha256" "$incoming_release_build"); then
          echo "Installer package $script_name script does not match the team-pinned IPXease release source." >&2
          return 65
        fi
        ;;
      *)
        if ! /usr/bin/cmp -s "$packaged_script" "$expected_script"; then
          echo "Installer package $script_name script does not match IPXease's release source." >&2
          return 65
        fi
        ;;
    esac
  done
}

pxe_verify_payload_bom() {
  local package_bom="$1"
  local expected_app_name="${2:-}"
  local bom_listing
  local payload_entry
  local payload_root
  local app_bundle_name=""
  local normalized_entry
  typeset -A seen_payload_entries

  case "$expected_app_name" in
    ""|"IPXease.app"|"PXE Studio.app") ;;
    *)
      echo "Installer component has an unknown application basename." >&2
      return 65
      ;;
  esac

  if ! bom_listing="$(/usr/bin/lsbom -s "$package_bom" 2>&1)"; then
    echo "Installer component BOM could not be inspected." >&2
    echo "$bom_listing" >&2
    return 65
  fi
  for payload_entry in "${(@f)bom_listing}"; do
    if [[ -z "$payload_entry" || "$payload_entry" == /* ||
          "$payload_entry" == *\\* || "$payload_entry" == *[[:cntrl:]]* ||
          "$payload_entry" == *"//"* || "$payload_entry" == *"/./"* ||
          "$payload_entry" == *"/." ||
          "$payload_entry" == *"/../"* || "$payload_entry" == "../"* ||
          "$payload_entry" == *"/.." ]]; then
      echo "Installer component contains an unsafe payload path: $payload_entry" >&2
      return 65
    fi
    payload_root="${payload_entry#./}"
    payload_root="${payload_root%%/*}"
    case "$payload_root" in
      "IPXease.app"|"PXE Studio.app")
        if [[ -n "$app_bundle_name" && "$app_bundle_name" != "$payload_root" ]]; then
          echo "Installer component contains more than one application root." >&2
          return 65
        fi
        app_bundle_name="$payload_root"
        ;;
    esac
    normalized_entry="${payload_entry%/}"
    normalized_entry="${normalized_entry:l}"
    if [[ -n "${seen_payload_entries[$normalized_entry]-}" ]]; then
      echo "Installer component contains a duplicate or case-colliding payload path: $payload_entry" >&2
      return 65
    fi
    seen_payload_entries[$normalized_entry]=1
  done
  if [[ -z "$app_bundle_name" ||
        ( -n "$expected_app_name" && "$app_bundle_name" != "$expected_app_name" ) ]]; then
    echo "Installer component does not contain the selected IPXease application root." >&2
    return 65
  fi
  for payload_entry in "${(@f)bom_listing}"; do
    case "$payload_entry" in
      "."|"./$app_bundle_name"|"./$app_bundle_name/"*|"./._$app_bundle_name") ;;
      *)
        echo "Installer component contains a payload outside the IPXease application payload: $payload_entry" >&2
        return 65
        ;;
    esac
  done
}

pxe_verify_installer_versions() {
  local distribution_file="$1"
  local package_info="$2"
  local payload_app="$3"
  local product_version
  local component_version
  local payload_build
  local payload_marketing_version

  product_version="$(/usr/bin/xmllint --xpath \
    'string(//*[local-name()="product"]/@version)' "$distribution_file")"
  component_version="$(/usr/bin/xmllint --xpath \
    'string(/*[local-name()="pkg-info"]/@version)' "$package_info")"
  payload_build="$(/usr/bin/plutil -extract CFBundleVersion raw -o - \
    "$payload_app/Contents/Info.plist")"
  payload_marketing_version="$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - \
    "$payload_app/Contents/Info.plist")"
  if [[ -z "$payload_marketing_version" ||
        ! "$payload_build" =~ '^[1-9][0-9]*$' ||
        "$product_version" != "$payload_build" ||
        "$component_version" != "$payload_build" ]]; then
    echo "Installer package and payload versions do not identify the same IPXease build." >&2
    return 65
  fi
}

pxe_verify_package_contents() {
  local package_path="$1"
  local team_id="$2"
  local expansion_root="$3"
  local expected_scripts_root="$4"
  local distribution_file
  local package_info
  local package_bom
  local product_identifier
  local component_identifier
  local payload_app
  local distribution_files
  local package_infos
  local package_boms
  local payload_apps

  pxe_verify_package_signature "$package_path" "$team_id" || return
  /usr/sbin/pkgutil --expand-full "$package_path" "$expansion_root"

  distribution_files=("$expansion_root"/**/Distribution(N))
  package_infos=("$expansion_root"/**/PackageInfo(N))
  package_boms=("$expansion_root"/**/Bom(N))
  if (( ${#distribution_files[@]} != 1 ||
        ${#package_infos[@]} != 1 ||
        ${#package_boms[@]} != 1 )); then
    echo "Installer package does not contain one exact distribution, component, BOM, and IPXease payload." >&2
    return 65
  fi

  distribution_file="${distribution_files[1]}"
  package_info="${package_infos[1]}"
  package_bom="${package_boms[1]}"
  payload_apps=("${package_info:h}/Payload"/*(ND/))
  if (( ${#payload_apps[@]} != 1 )); then
    echo "Installer package does not contain one exact IPXease application payload." >&2
    return 65
  fi
  payload_app="${payload_apps[1]}"
  case "${payload_app:t}" in
    "IPXease.app"|"PXE Studio.app") ;;
    *)
      echo "Installer package does not contain the exact IPXease application basename." >&2
      return 65
      ;;
  esac
  if [[ "${payload_app:h}" != "${package_info:h}/Payload" ||
        "${package_bom:h}" != "${package_info:h}" ]]; then
    echo "Installer package payload and BOM do not belong to its single component." >&2
    return 65
  fi
  product_identifier="$(/usr/bin/xmllint --xpath \
    'string(//*[local-name()="product"]/@id)' "$distribution_file")"
  component_identifier="$(/usr/bin/xmllint --xpath \
    'string(/*[local-name()="pkg-info"]/@identifier)' "$package_info")"
  if [[ "$product_identifier" != "$pxe_expected_installer_identifier" ||
        "$component_identifier" != "$pxe_expected_component_identifier" ]]; then
    echo "Installer package identifiers do not match IPXease's release contract." >&2
    return 65
  fi

  pxe_verify_payload_bom "$package_bom" "${payload_app:t}" || return

  pxe_verify_installer_versions "$distribution_file" "$package_info" "$payload_app" || return

  pxe_verify_app_identity "$payload_app" "$team_id" true "${STAPLER_BIN:-}" || return

  pxe_verify_installer_scripts "${package_info:h}" "$team_id" "$expected_scripts_root" "$payload_app"
}
