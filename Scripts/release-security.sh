#!/bin/zsh

# Shared fail-closed identity checks for PXE Studio release artifacts.
# This file is sourced by release entrypoints and intentionally performs no
# work by itself.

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
    echo "Expected a regular PXE Studio application bundle: $app_bundle" >&2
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
    echo "Release artifact does not satisfy PXE Studio's exact designated requirement." >&2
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
  typeset -A seen_archive_entries

  if [[ ! -f "$release_archive" || -L "$release_archive" ]]; then
    echo "Expected a regular PXE Studio release archive: $release_archive" >&2
    return 65
  fi
  if ! /usr/bin/unzip -tq "$release_archive"; then
    echo "PXE Studio release archive failed ZIP integrity validation: $release_archive" >&2
    return 65
  fi
  if ! archive_listing="$(/usr/bin/unzip -Z1 "$release_archive")"; then
    echo "PXE Studio release archive contents could not be inspected: $release_archive" >&2
    return 65
  fi
  if [[ -z "$archive_listing" ]]; then
    echo "PXE Studio release archive is empty: $release_archive" >&2
    return 65
  fi

  while IFS= read -r archive_entry; do
    if [[ -z "$archive_entry" ||
          "$archive_entry" == /* ||
          "$archive_entry" == *\\* ||
          "$archive_entry" == *[[:cntrl:]]* ||
          "$archive_entry" == *"//"* ||
          "$archive_entry" == *"/./"* ||
          "$archive_entry" == *"/../"* ||
          "$archive_entry" == "../"* ||
          "$archive_entry" == *"/.." ]]; then
      echo "Release archive contains an unsafe path: $archive_entry" >&2
      return 65
    fi
    case "$archive_entry" in
      "PXE Studio.app"|"PXE Studio.app/"|"PXE Studio.app/"*|\
      "__MACOSX"|"__MACOSX/"|"__MACOSX/PXE Studio.app"|"__MACOSX/PXE Studio.app/"*)
        ;;
      *)
        echo "Release archive contains content outside the single PXE Studio app: $archive_entry" >&2
        return 65
        ;;
    esac
    normalized_entry="${archive_entry:l}"
    if [[ -n "${seen_archive_entries[$normalized_entry]-}" ]]; then
      echo "Release archive contains a duplicate or case-colliding path: $archive_entry" >&2
      return 65
    fi
    seen_archive_entries[$normalized_entry]=1
  done <<< "$archive_listing"
}

pxe_verify_release_archive() {
  local release_archive="$1"
  local team_id="$2"
  local extraction_root="$3"
  local stapler_bin="${4:-}"
  local extracted_app="$extraction_root/PXE Studio.app"

  pxe_verify_release_archive_structure "$release_archive" || return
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
    echo "Expected a regular PXE Studio installer package: $package_path" >&2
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

pxe_verify_installer_scripts() {
  local component_root="$1"
  local team_id="$2"
  local expected_scripts_root="$3"
  local packaged_scripts_root="$component_root/Scripts"
  local expected_preinstall="$expected_scripts_root/preinstall"
  local expected_postinstall="$expected_scripts_root/postinstall"
  local packaged_preinstall="$packaged_scripts_root/preinstall"
  local packaged_postinstall="$packaged_scripts_root/postinstall"
  local -a script_entries

  pxe_require_team_id "$team_id" || return
  if [[ ! -f "$expected_preinstall" || -L "$expected_preinstall" ||
        ! -x "$expected_preinstall" ||
        ! -f "$expected_postinstall" || -L "$expected_postinstall" ||
        ! -x "$expected_postinstall" ]]; then
    echo "PXE Studio's expected installer script sources are missing or unsafe." >&2
    return 66
  fi
  if [[ ! -d "$packaged_scripts_root" || -L "$packaged_scripts_root" ||
        ! -f "$packaged_preinstall" || -L "$packaged_preinstall" ||
        ! -x "$packaged_preinstall" ||
        ! -f "$packaged_postinstall" || -L "$packaged_postinstall" ||
        ! -x "$packaged_postinstall" ]]; then
    echo "Installer package does not contain the exact executable preinstall and postinstall scripts." >&2
    return 65
  fi

  script_entries=("$packaged_scripts_root"/**/*(ND))
  if (( ${#script_entries[@]} != 2 )); then
    echo "Installer package contains unexpected lifecycle script content." >&2
    return 65
  fi
  if ! /usr/bin/cmp -s "$packaged_preinstall" "$expected_preinstall"; then
    echo "Installer package preinstall script does not match PXE Studio's release source." >&2
    return 65
  fi
  if ! /usr/bin/cmp -s "$packaged_postinstall" \
      <(/usr/bin/sed "s/__PXE_STUDIO_TEAM_ID__/$team_id/g" "$expected_postinstall"); then
    echo "Installer package postinstall script does not match the team-pinned PXE Studio release source." >&2
    return 65
  fi
}

pxe_verify_payload_bom() {
  local package_bom="$1"
  local bom_listing
  local payload_entry

  if ! bom_listing="$(/usr/bin/lsbom -s "$package_bom" 2>&1)"; then
    echo "Installer component BOM could not be inspected." >&2
    echo "$bom_listing" >&2
    return 65
  fi
  while IFS= read -r payload_entry; do
    case "$payload_entry" in
      "."|"./PXE Studio.app"|"./PXE Studio.app/"*|"./._PXE Studio.app") ;;
      *)
        echo "Installer component contains a payload outside PXE Studio.app: $payload_entry" >&2
        return 65
        ;;
    esac
  done <<< "$bom_listing"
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
    echo "Installer package and payload versions do not identify the same PXE Studio build." >&2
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
  payload_apps=("$expansion_root"/**/Payload/**/"PXE Studio.app"(N/))
  if (( ${#distribution_files[@]} != 1 ||
        ${#package_infos[@]} != 1 ||
        ${#package_boms[@]} != 1 ||
        ${#payload_apps[@]} != 1 )); then
    echo "Installer package does not contain one exact distribution, component, BOM, and PXE Studio payload." >&2
    return 65
  fi

  distribution_file="${distribution_files[1]}"
  package_info="${package_infos[1]}"
  package_bom="${package_boms[1]}"
  payload_app="${payload_apps[1]}"
  product_identifier="$(/usr/bin/xmllint --xpath \
    'string(//*[local-name()="product"]/@id)' "$distribution_file")"
  component_identifier="$(/usr/bin/xmllint --xpath \
    'string(/*[local-name()="pkg-info"]/@identifier)' "$package_info")"
  if [[ "$product_identifier" != "$pxe_expected_installer_identifier" ||
        "$component_identifier" != "$pxe_expected_component_identifier" ]]; then
    echo "Installer package identifiers do not match PXE Studio's release contract." >&2
    return 65
  fi

  pxe_verify_installer_scripts "${package_info:h}" "$team_id" "$expected_scripts_root" || return

  pxe_verify_payload_bom "$package_bom" || return

  pxe_verify_installer_versions "$distribution_file" "$package_info" "$payload_app" || return

  pxe_verify_app_identity "$payload_app" "$team_id" true "${STAPLER_BIN:-}"
}
