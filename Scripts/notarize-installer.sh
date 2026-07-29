#!/bin/zsh
set -euo pipefail

if [[ -z "${NOTARY_PROFILE:-}" ]]; then
  echo "Set NOTARY_PROFILE to a notarytool keychain profile." >&2
  exit 64
fi

project_root="${0:A:h:h}"
release_security="$project_root/Scripts/release-security.sh"
if [[ ! -f "$release_security" ]]; then
  echo "Release identity helper is missing: $release_security" >&2
  exit 66
fi
source "$release_security"
package_path="${PKG_PATH:-}"
output_root="${OUTPUT_ROOT:-$project_root/dist/installers}"
team_id="${TEAM_ID:-}"
notarytool_bin="${NOTARYTOOL_BIN:-}"
stapler_bin="${STAPLER_BIN:-}"
timestamp="$(/bin/date -u +%Y%m%dT%H%M%SZ)"

pxe_require_team_id "$team_id"
if [[ -z "$package_path" ]]; then
  package_candidates=("$output_root"/PXEStudio-*.pkg(Nom))
  if (( ${#package_candidates[@]} == 0 )); then
    echo "No signed PXE Studio installer exists under: $output_root" >&2
    exit 66
  fi
  package_path="${package_candidates[1]}"
fi

if [[ ! -f "$package_path" || -L "$package_path" ]]; then
  echo "Signed PXE Studio installer not found: $package_path" >&2
  exit 66
fi
package_path="${package_path:A}"
input_hash_file="${INPUT_SHA256_FILE:-$package_path.pre-notarization.sha256}"
if [[ ! -f "$input_hash_file" || -L "$input_hash_file" ]]; then
  echo "Build-produced installer input digest not found: $input_hash_file" >&2
  exit 66
fi
input_hash_file="${input_hash_file:A}"
(
  cd "${package_path:h}"
  /usr/bin/shasum -a 256 -c "$input_hash_file"
)

/bin/mkdir -p "$output_root"
verification_root="$(/usr/bin/mktemp -d "$output_root/.pxestudio-installer-verify.XXXXXX")"

cleanup() {
  case "$verification_root" in
    "$output_root"/.pxestudio-installer-verify.*)
      /bin/rm -rf -- "$verification_root"
      ;;
    *)
      echo "Refusing to remove unexpected installer verification path: $verification_root" >&2
      ;;
  esac
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

pxe_verify_package_contents \
  "$package_path" \
  "$team_id" \
  "$verification_root/before" \
  "$project_root/Scripts/Installer"
notary_result="$output_root/${package_path:t:r}-${timestamp}-notary-result.json"
if [[ -n "$notarytool_bin" ]]; then
  "$notarytool_bin" submit "$package_path" --keychain-profile "$NOTARY_PROFILE" --wait --output-format json > "$notary_result"
else
  /usr/bin/xcrun notarytool submit "$package_path" --keychain-profile "$NOTARY_PROFILE" --wait --output-format json > "$notary_result"
fi
if [[ "$(/usr/bin/plutil -extract status raw -o - "$notary_result")" != "Accepted" ]]; then
  echo "Apple did not accept the installer package. See: $notary_result" >&2
  exit 65
fi

if [[ -n "$stapler_bin" ]]; then
  "$stapler_bin" staple "$package_path"
  "$stapler_bin" validate "$package_path"
else
  /usr/bin/xcrun stapler staple "$package_path"
  /usr/bin/xcrun stapler validate "$package_path"
fi
/usr/sbin/spctl --assess --type install --verbose=4 "$package_path"
pxe_verify_package_contents \
  "$package_path" \
  "$team_id" \
  "$verification_root/after" \
  "$project_root/Scripts/Installer"

package_hash="$(/usr/bin/shasum -a 256 "$package_path" | /usr/bin/awk '{print $1}')"
printf '%s  %s\n' "$package_hash" "${package_path:t}" > "$package_path.sha256"
identity_evidence="$package_path.identity.txt"
printf 'installer_identifier=%s\ncomponent_identifier=%s\nbundle_identifier=%s\nteam_identifier=%s\nsha256=%s\n' \
  "$pxe_expected_installer_identifier" \
  "$pxe_expected_component_identifier" \
  "$pxe_expected_bundle_identifier" \
  "$team_id" \
  "$package_hash" > "$identity_evidence"
echo "Notarized installer: $package_path"
echo "Notary result: $notary_result"
echo "Installer identity evidence: $identity_evidence"
