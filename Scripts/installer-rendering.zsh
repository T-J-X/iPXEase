#!/bin/zsh

# Packaging-only rendering. Callers authenticate the app and final signed native
# tool before deriving this contract; this helper never executes either input.
pxe_installer_catalog_reader() {
  local info_plist="$1/Contents/Info.plist" reader_type reader
  if [[ ! -f "$info_plist" || -L "$info_plist" ]] ||
      ! reader_type="$(/usr/bin/plutil -type IPXeaseCatalogSchemaVersion "$info_plist" 2>/dev/null)" ||
      [[ "$reader_type" != integer ]] ||
      ! reader="$(/usr/bin/plutil -extract IPXeaseCatalogSchemaVersion raw -o - "$info_plist" 2>/dev/null)" ||
      [[ ! "$reader" =~ '^[1-9][0-9]{0,9}$' ]] ||
      (( reader > 2147483647 )); then
    echo "The incoming app has no valid integer IPXeaseCatalogSchemaVersion (1...2147483647)." >&2
    return 65
  fi
  REPLY="$reader"
}

pxe_installer_release_build() {
  local info_plist="$1/Contents/Info.plist" build
  if [[ ! -f "$info_plist" || -L "$info_plist" ]] ||
      ! build="$(/usr/bin/plutil -extract CFBundleVersion raw -o - "$info_plist")" ||
      [[ ! "$build" =~ '^[1-9][0-9]*$' ]]; then
    echo "The incoming release has no positive integer CFBundleVersion." >&2
    return 65
  fi
  REPLY="$build"
}

pxe_installer_native_digest() {
  local native_tool="$1" digest
  if [[ ! -f "$native_tool" || -L "$native_tool" || ! -x "$native_tool" ]] ||
      ! digest="$(/usr/bin/shasum -a 256 "$native_tool" | /usr/bin/awk '{print $1}')" ||
      [[ ! "$digest" =~ '^[0-9a-f]{64}$' ]]; then
    echo "The final signed native migration bytes could not be pinned." >&2
    return 65
  fi
  REPLY="$digest"
}

pxe_render_installer_script() {
  local template="$1" team_id="$2" reader="$3" native_digest="$4" release_build="${5:-}"
  # Empty team identity belongs exclusively to the explicitly selected private
  # lane; public callers separately enforce their exact Developer ID team.
  if [[ ( -n "$team_id" && ( ! "$team_id" =~ '^[A-Z0-9]{10}$' || ! "$release_build" =~ '^[1-9][0-9]*$' ) ) ||
        ( -z "$team_id" && -n "$release_build" ) ||
        ! "$reader" =~ '^[1-9][0-9]{0,9}$' ||
        ! "$native_digest" =~ '^[0-9a-f]{64}$' ]] ||
      (( reader > 2147483647 )); then
    echo "The installer rendering contract is invalid." >&2
    return 65
  fi
  /usr/bin/sed \
    -e "s/__PXE_STUDIO_TEAM_ID__/$team_id/g" \
    -e "s/__IPXEASE_RELEASE_BUILD__/$release_build/g" \
    -e "s/__IPXEASE_CATALOG_SCHEMA_VERSION__/$reader/g" \
    -e "s/__IPXEASE_MIGRATION_NATIVE_SHA256__/$native_digest/g" "$template"
}
