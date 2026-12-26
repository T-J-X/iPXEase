#!/bin/zsh
set -euo pipefail

if [[ -z "${NOTARY_PROFILE:-}" ]]; then
  echo "Set NOTARY_PROFILE to a keychain profile created with 'xcrun notarytool store-credentials'." >&2
  exit 64
fi

project_root="${0:A:h:h}"
release_security="$project_root/Scripts/release-security.sh"
if [[ ! -f "$release_security" ]]; then
  echo "Release identity helper is missing: $release_security" >&2
  exit 66
fi
source "$release_security"
app_bundle="${APP_PATH:-$project_root/dist/IPXease.app}"
output_root="${OUTPUT_ROOT:-$project_root/dist/notarization}"
release_output_root="${RELEASE_OUTPUT_ROOT:-$project_root/dist/releases}"
team_id="${TEAM_ID:-}"
notarytool_bin="${NOTARYTOOL_BIN:-}"
stapler_bin="${STAPLER_BIN:-}"
timestamp="$(/bin/date -u +%Y%m%dT%H%M%SZ)"
archive="$output_root/IPXease-${timestamp}-$$.zip"

pxe_require_team_id "$team_id"
if [[ ! -d "$app_bundle" ]]; then
  echo "Signed app not found: $app_bundle" >&2
  echo "Build it with SIGN_IDENTITY set before notarizing." >&2
  exit 66
fi

app_version="$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$app_bundle/Contents/Info.plist")"
app_build="$(/usr/bin/plutil -extract CFBundleVersion raw -o - "$app_bundle/Contents/Info.plist")"
sparkle_feed_url="$(/usr/bin/plutil -extract SUFeedURL raw -o - "$app_bundle/Contents/Info.plist")"
sparkle_public_key="$(/usr/bin/plutil -extract SUPublicEDKey raw -o - "$app_bundle/Contents/Info.plist")"
if [[ "$sparkle_feed_url" != https://* ||
      "$sparkle_feed_url" == *[\@\?\#]* ||
      "$sparkle_feed_url" == *[[:space:]]* ]]; then
  echo "The signed app does not contain a valid production HTTPS Sparkle feed." >&2
  exit 65
fi
sparkle_key_size="$(printf '%s' "$sparkle_public_key" | /usr/bin/base64 -D 2>/dev/null | /usr/bin/wc -c | /usr/bin/tr -d ' ')"
if [[ "$sparkle_key_size" != 32 ]]; then
  echo "The signed app does not contain a valid 32-byte Sparkle Ed25519 public key." >&2
  exit 65
fi

/bin/mkdir -p "$output_root" "$release_output_root"
verification_root="$(/usr/bin/mktemp -d "$output_root/.ipxease-source-verify.XXXXXX")"

cleanup() {
  case "$verification_root" in
    "$output_root"/.ipxease-source-verify.*)
      /bin/rm -rf -- "$verification_root"
      ;;
    *)
      echo "Refusing to remove unexpected verification path: $verification_root" >&2
      ;;
  esac
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

source_offer_archive="${SOURCE_OFFER_ARCHIVE:-}"
if [[ -z "$source_offer_archive" ]]; then
  source_offer_candidates=(
    "$project_root"/dist/source-offer/IPXease-${app_version}-corresponding-source-*.zip(Nom)
  )
  if (( ${#source_offer_candidates[@]} == 0 )); then
    echo "No corresponding-source archive exists for IPXease $app_version." >&2
    echo "Run 'MARKETING_VERSION=$app_version make source-offer' before notarization." >&2
    exit 66
  fi
  source_offer_archive="${source_offer_candidates[1]}"
fi

if [[ ! -f "$source_offer_archive" ]]; then
  echo "Corresponding-source archive not found: $source_offer_archive" >&2
  exit 66
fi
/usr/bin/unzip -tq "$source_offer_archive"
source_offer_listing="$(/usr/bin/unzip -Z1 "$source_offer_archive")"
source_offer_root="IPXease-${app_version}-corresponding-source"
# Older source offers are accepted only through an explicit artifact path.
source_entries=("${(@f)source_offer_listing}")
if (( ${#source_entries[@]} > 0 )) &&
    [[ -n "${SOURCE_OFFER_ARCHIVE:-}" &&
       "${source_entries[1]%%/*}" == "PXEStudio-${app_version}-corresponding-source" ]]; then
  source_offer_root="PXEStudio-${app_version}-corresponding-source"
fi
typeset -A seen_source_entries
while IFS= read -r source_entry; do
  case "$source_entry" in
    "$source_offer_root"|"$source_offer_root"/*) ;;
    *)
      echo "Corresponding-source archive contains an entry outside its versioned root." >&2
      exit 65
      ;;
  esac
  if [[ -z "$source_entry" || "$source_entry" == /* ||
        "$source_entry" == *[[:cntrl:]]* || "$source_entry" == *"//"* ||
        "$source_entry" == *"/./"* || "$source_entry" == *"/." ||
        "$source_entry" == *"/../"* ||
        "$source_entry" == *"/.." || "$source_entry" == *\\* ]]; then
    echo "Corresponding-source archive contains an unsafe path." >&2
    exit 65
  fi
  normalized_source_entry="${source_entry%/}"
  normalized_source_entry="${normalized_source_entry:l}"
  if [[ -n "${seen_source_entries[$normalized_source_entry]-}" ]]; then
    echo "Corresponding-source archive contains a duplicate or case-colliding path." >&2
    exit 65
  fi
  seen_source_entries[$normalized_source_entry]=1
done <<< "$source_offer_listing"
for required_entry in \
  source/dnsmasq-2.93.tar.gz \
  source/ipxe-2.0.0.tar.gz \
  source/wimboot-2.9.0.tar.gz \
  runtime-manifest.json \
  SOURCE_SHA256SUMS; do
  required_source_path="$source_offer_root/$required_entry"
  if [[ -z "${seen_source_entries[${required_source_path:l}]-}" ]]; then
    echo "Corresponding-source archive is incomplete: missing $required_entry" >&2
    exit 65
  fi
done

source_manifest_hash="$(/usr/bin/unzip -p "$source_offer_archive" \
  "$source_offer_root/runtime-manifest.json" | \
  /usr/bin/shasum -a 256 | /usr/bin/awk '{print $1}')"
app_manifest_hash="$(/usr/bin/shasum -a 256 \
  "$app_bundle/Contents/Resources/ThirdParty/manifest.json" | /usr/bin/awk '{print $1}')"
if [[ "$source_manifest_hash" != "$app_manifest_hash" ]]; then
  echo "Corresponding-source runtime manifest does not match the sealed app." >&2
  exit 65
fi

/usr/bin/unzip -q "$source_offer_archive" -d "$verification_root"
source_bundle_root="$verification_root/$source_offer_root"
(
  cd "$source_bundle_root"
  /usr/bin/shasum -a 256 -c SOURCE_SHA256SUMS
)
fixed_source_expectations=(
  "source/dnsmasq-2.93.tar.gz:cc967771abdafeb43d10db18932d6b59fd4bed2c69c22acf8cb96aff6920d55f"
  "source/ipxe-2.0.0.tar.gz:9ed6d029be901a0ccc87cb2e5f9c774620f30f84ebdd507c6dd3e1e6229b7bd5"
  "source/wimboot-2.9.0.tar.gz:3b83be6d55cf49a4a997189dbbb048024c5232b0d7f8a45fc864b290dc04a4e5"
)
for expectation in "${fixed_source_expectations[@]}"; do
  source_path="${expectation%%:*}"
  expected_hash="${expectation##*:}"
  actual_hash="$(/usr/bin/shasum -a 256 "$source_bundle_root/$source_path" | /usr/bin/awk '{print $1}')"
  if [[ "$actual_hash" != "$expected_hash" ]]; then
    echo "Corresponding-source input does not match the pinned release source: $source_path" >&2
    exit 65
  fi
done

expected_dnsmasq_sha="$(/usr/bin/plutil -extract components.dnsmasq.binarySHA256 raw -o - \
  "$app_bundle/Contents/Resources/ThirdParty/manifest.json")"
actual_dnsmasq_sha="$(/usr/bin/shasum -a 256 \
  "$app_bundle/Contents/Resources/ThirdParty/dnsmasq" | /usr/bin/awk '{print $1}')"
if [[ "$expected_dnsmasq_sha" != "$actual_dnsmasq_sha" ]]; then
  echo "Sealed dnsmasq does not match the app runtime manifest." >&2
  exit 65
fi

pxe_verify_app_identity "$app_bundle" "$team_id" false "$stapler_bin" false

/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$app_bundle" "$archive"
notary_result="$output_root/IPXease-${app_version}-${app_build}-${timestamp}-notary-result.json"
if [[ -n "$notarytool_bin" ]]; then
  "$notarytool_bin" submit "$archive" \
    --keychain-profile "$NOTARY_PROFILE" \
    --wait \
    --output-format json > "$notary_result"
else
  /usr/bin/xcrun notarytool submit "$archive" \
    --keychain-profile "$NOTARY_PROFILE" \
    --wait \
    --output-format json > "$notary_result"
fi
notary_status="$(/usr/bin/plutil -extract status raw -o - "$notary_result")"
if [[ "$notary_status" != "Accepted" ]]; then
  echo "Apple notarization did not accept the submitted archive. See: $notary_result" >&2
  exit 65
fi

if [[ -n "$stapler_bin" ]]; then
  "$stapler_bin" staple "$app_bundle"
else
  /usr/bin/xcrun stapler staple "$app_bundle"
fi
pxe_verify_app_identity "$app_bundle" "$team_id" true "$stapler_bin" true

release_archive="$release_output_root/IPXease-${app_version}-${app_build}-${timestamp}-notarized.zip"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$app_bundle" "$release_archive"
/usr/bin/unzip -tq "$release_archive"
release_hash="$(/usr/bin/shasum -a 256 "$release_archive" | /usr/bin/awk '{print $1}')"
release_hash_file="$release_archive.sha256"
printf '%s  %s\n' "$release_hash" "${release_archive:t}" > "$release_hash_file"
identity_evidence="$release_archive.identity.txt"
designated_requirement="$(/usr/bin/codesign -dr - "$app_bundle" 2>&1)"
printf 'bundle_identifier=%s\nteam_identifier=%s\ndesignated_requirement=%s\nsha256=%s\n' \
  "$pxe_expected_bundle_identifier" \
  "$team_id" \
  "$designated_requirement" \
  "$release_hash" > "$identity_evidence"
/usr/bin/ditto "$notary_result" "$release_output_root/${notary_result:t}"
/usr/bin/ditto "$source_offer_archive" "$release_output_root/${source_offer_archive:t}"

echo "Notarized app: $app_bundle"
echo "Submitted archive retained at: $archive"
echo "Notary result: $notary_result"
echo "Stapled release archive: $release_archive"
echo "Release SHA-256: $release_hash"
echo "Release identity evidence: $identity_evidence"
echo "Publish corresponding source beside the binary: $source_offer_archive"
