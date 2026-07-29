#!/bin/zsh
set -euo pipefail

project_root="${0:A:h:h}"
release_security="$project_root/Scripts/release-security.sh"
if [[ ! -f "$release_security" ]]; then
  echo "Release identity helper is missing: $release_security" >&2
  exit 66
fi
source "$release_security"
app_bundle="${APP_PATH:-$project_root/dist/PXE Studio.app}"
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
  echo "Stapled PXE Studio app not found: $app_bundle" >&2
  exit 66
fi

for installer_script in preinstall postinstall; do
  if [[ ! -x "$project_root/Scripts/Installer/$installer_script" ]]; then
    echo "Installer script is missing or not executable: Scripts/Installer/$installer_script" >&2
    exit 66
  fi
done

/bin/mkdir -p "$output_root"
work_root="$(/usr/bin/mktemp -d "$output_root/.pxestudio-installer.XXXXXX")"

cleanup() {
  case "$work_root" in
    "$output_root"/.pxestudio-installer.*)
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

staged_app="$work_root/PXE Studio.app"
/usr/bin/ditto "$app_bundle" "$staged_app"
pxe_verify_app_identity "$staged_app" "$team_id" true "${STAPLER_BIN:-}" true
app_version="$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - \
  "$staged_app/Contents/Info.plist")"
app_build="$(/usr/bin/plutil -extract CFBundleVersion raw -o - \
  "$staged_app/Contents/Info.plist")"

component_package="$work_root/PXEStudio-component.pkg"
distribution_package="$output_root/PXEStudio-${app_version}-${app_build}-${timestamp}.pkg"
installer_scripts="$work_root/scripts"
package_verification_root="$work_root/package-verification"

/bin/mkdir -p "$installer_scripts"
/usr/bin/ditto "$project_root/Scripts/Installer/preinstall" "$installer_scripts/preinstall"
/usr/bin/sed "s/__PXE_STUDIO_TEAM_ID__/$team_id/g" \
  "$project_root/Scripts/Installer/postinstall" > "$installer_scripts/postinstall"
/bin/chmod 0755 "$installer_scripts/preinstall" "$installer_scripts/postinstall"
if /usr/bin/grep -q '__PXE_STUDIO_TEAM_ID__' "$installer_scripts/postinstall"; then
  echo "The installer postinstall team identity was not rendered." >&2
  exit 65
fi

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
