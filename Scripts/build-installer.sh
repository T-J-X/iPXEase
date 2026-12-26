#!/bin/zsh
set -euo pipefail

project_root="${0:A:h:h}"
release_security="$project_root/Scripts/release-security.sh"
if [[ ! -f "$release_security" ]]; then
  echo "Release identity helper is missing: $release_security" >&2
  exit 66
fi
source "$release_security"
app_bundle="${APP_PATH:-$project_root/dist/IPXease.app}"
output_root="${OUTPUT_ROOT:-$project_root/dist/installers}"
installer_identity="${INSTALLER_SIGN_IDENTITY:-}"
team_id="${TEAM_ID:-}"
timestamp="$(/bin/date -u +%Y%m%dT%H%M%SZ)"

pxe_require_team_id "$team_id"
if [[ -z "$installer_identity" ]]; then
  echo "Set INSTALLER_SIGN_IDENTITY to a Developer ID Installer identity." >&2
  exit 64
fi
if [[ ! -d "$app_bundle" ]]; then
  echo "Stapled IPXease app not found: $app_bundle" >&2
  exit 66
fi

installer_lifecycle_scripts=(preinstall postinstall)
installer_companion_scripts=(product-migration.zsh rollback-product-rename.sh installed-product.zsh)
if [[ ! -d "$project_root/Scripts/Installer" || -L "$project_root/Scripts/Installer" ||
      ! -d "$project_root/Scripts" || -L "$project_root/Scripts" ]]; then
  echo "Installer script source directories are missing or unsafe." >&2
  exit 66
fi
for installer_script in "${installer_lifecycle_scripts[@]}" "${installer_companion_scripts[@]}"; do
  case "$installer_script" in
    preinstall|postinstall) installer_source="$project_root/Scripts/Installer/$installer_script" ;;
    *) installer_source="$project_root/Scripts/$installer_script" ;;
  esac
  if [[ ! -f "$installer_source" || -L "$installer_source" || ! -x "$installer_source" ]]; then
    echo "Installer script source is missing or unsafe: $installer_source" >&2
    exit 66
  fi
done
native_builder="$project_root/Scripts/build-product-migration-native.sh"
if [[ ! -f "$native_builder" || -L "$native_builder" || ! -x "$native_builder" ]]; then
  echo "The native product migration builder is missing or unsafe: $native_builder" >&2
  exit 66
fi

/bin/mkdir -p "$output_root"
output_root="$(cd "$output_root" && /bin/pwd -P)"
work_root="$(/usr/bin/mktemp -d "$output_root/.ipxease-installer.XXXXXX")"

cleanup() {
  case "$work_root" in
    "$output_root"/.ipxease-installer.*)
      /bin/rm -rf -- "$work_root"
      ;;
    *)
      echo "Refusing to remove unexpected installer work path: $work_root" >&2
      ;;
  esac
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

staged_app="$work_root/IPXease.app"
/usr/bin/ditto "$app_bundle" "$staged_app"
pxe_verify_app_identity "$staged_app" "$team_id" true "${STAPLER_BIN:-}" true
app_version="$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - \
  "$staged_app/Contents/Info.plist")"
pxe_installer_release_build "$staged_app"
app_build="$REPLY"

component_package="$work_root/IPXease-component.pkg"
distribution_package="$output_root/IPXease-${app_version}-${app_build}-${timestamp}.pkg"
installer_scripts="$work_root/scripts"
package_verification_root="$work_root/package-verification"

/bin/mkdir -p "$installer_scripts"
"$native_builder" \
  --output "$installer_scripts" \
  --team-id "$team_id" \
  --sign-identity "${SIGN_IDENTITY:-}"
pxe_installer_catalog_reader "$staged_app"
incoming_catalog_reader="$REPLY"
pxe_installer_native_digest "$installer_scripts/product-migration-native"
packaged_native_sha256="$REPLY"
for installer_script in "${installer_lifecycle_scripts[@]}"; do
  pxe_render_installer_script "$project_root/Scripts/Installer/$installer_script" "$team_id" \
    "$incoming_catalog_reader" "$packaged_native_sha256" "$app_build" > "$installer_scripts/$installer_script"
done
for installer_script in "${installer_companion_scripts[@]}"; do
  /usr/bin/ditto "$project_root/Scripts/$installer_script" "$installer_scripts/$installer_script"
done
for installer_script in "${installer_lifecycle_scripts[@]}" "${installer_companion_scripts[@]}"; do
  /bin/chmod 0555 "$installer_scripts/$installer_script"
done
/usr/bin/pkgbuild \
  --component "$staged_app" \
  --install-location /Applications \
  --ownership recommended \
  --identifier dev.pxestudio.app.component \
  --version "$app_build" \
  --scripts "$installer_scripts" \
  "$component_package"

/usr/bin/productbuild \
  --package "$component_package" \
  --identifier dev.pxestudio.installer \
  --version "$app_build" \
  --sign "$installer_identity" \
  "$distribution_package"

pxe_verify_package_contents \
  "$distribution_package" \
  "$team_id" \
  "$package_verification_root" \
  "$project_root/Scripts/Installer"
package_hash="$(/usr/bin/shasum -a 256 "$distribution_package" | /usr/bin/awk '{print $1}')"
input_hash_file="$distribution_package.pre-notarization.sha256"
printf '%s  %s\n' "$package_hash" "${distribution_package:t}" > "$input_hash_file"

echo "Signed installer: $distribution_package"
echo "Pre-notarization installer SHA-256: $package_hash"
echo "Notarization input evidence: $input_hash_file"
