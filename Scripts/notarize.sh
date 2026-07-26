#!/bin/zsh
set -euo pipefail

if [[ -z "${NOTARY_PROFILE:-}" ]]; then
  echo "Set NOTARY_PROFILE to a keychain profile created with 'xcrun notarytool store-credentials'." >&2
  exit 64
fi

project_root="${0:A:h:h}"
app_bundle="${APP_PATH:-$project_root/dist/PXE Studio.app}"
output_root="${OUTPUT_ROOT:-$project_root/dist/notarization}"
timestamp="$(/bin/date -u +%Y%m%dT%H%M%SZ)"
archive="$output_root/PXEStudio-${timestamp}-$$.zip"

if [[ ! -d "$app_bundle" ]]; then
  echo "Signed app not found: $app_bundle" >&2
  echo "Build it with SIGN_IDENTITY set before notarizing." >&2
  exit 66
fi

app_version="$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$app_bundle/Contents/Info.plist")"
source_offer_archive="${SOURCE_OFFER_ARCHIVE:-}"
if [[ -z "$source_offer_archive" ]]; then
  source_offer_candidates=(
    "$project_root"/dist/source-offer/PXEStudio-${app_version}-corresponding-source-*.zip(Nom)
  )
  if (( ${#source_offer_candidates[@]} == 0 )); then
    echo "No corresponding-source archive exists for PXE Studio $app_version." >&2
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
if [[ "$source_offer_listing" != *"PXEStudio-${app_version}-corresponding-source/"* ]]; then
  echo "Corresponding-source archive does not match app version $app_version." >&2
  exit 65
fi
for required_entry in \
  source/dnsmasq-2.93.tar.gz \
  source/ipxe-2.0.0.tar.gz \
  source/wimboot-2.9.0.tar.gz \
  runtime-manifest.json \
  SOURCE_SHA256SUMS; do
  if [[ "$source_offer_listing" != *"/$required_entry"* ]]; then
    echo "Corresponding-source archive is incomplete: missing $required_entry" >&2
    exit 65
  fi
done

source_manifest_hash="$(/usr/bin/unzip -p "$source_offer_archive" \
  "PXEStudio-${app_version}-corresponding-source/runtime-manifest.json" | \
  /usr/bin/shasum -a 256 | /usr/bin/awk '{print $1}')"
app_manifest_hash="$(/usr/bin/shasum -a 256 \
  "$app_bundle/Contents/Resources/ThirdParty/manifest.json" | /usr/bin/awk '{print $1}')"
if [[ "$source_manifest_hash" != "$app_manifest_hash" ]]; then
  echo "Corresponding-source runtime manifest does not match the sealed app." >&2
  exit 65
fi

expected_dnsmasq_sha="$(/usr/bin/plutil -extract components.dnsmasq.binarySHA256 raw -o - \
  "$app_bundle/Contents/Resources/ThirdParty/manifest.json")"
actual_dnsmasq_sha="$(/usr/bin/shasum -a 256 \
  "$app_bundle/Contents/Resources/ThirdParty/dnsmasq" | /usr/bin/awk '{print $1}')"
if [[ "$expected_dnsmasq_sha" != "$actual_dnsmasq_sha" ]]; then
  echo "Sealed dnsmasq does not match the app runtime manifest." >&2
  exit 65
fi

if ! /usr/bin/codesign --verify --deep --strict --verbose=2 "$app_bundle"; then
  echo "The application does not have a valid sealed code signature." >&2
  exit 65
fi

signature_details="$(/usr/bin/codesign -dv --verbose=4 "$app_bundle" 2>&1)"
if [[ "$signature_details" != *"Authority=Developer ID Application:"* ]]; then
  echo "Notarization requires a Developer ID Application signature; ad-hoc and Apple Development signatures are rejected." >&2
  exit 65
fi

/bin/mkdir -p "$output_root"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$app_bundle" "$archive"
/usr/bin/xcrun notarytool submit "$archive" --keychain-profile "$NOTARY_PROFILE" --wait
/usr/bin/xcrun stapler staple "$app_bundle"
/usr/bin/xcrun stapler validate "$app_bundle"
/usr/sbin/spctl --assess --type execute --verbose=4 "$app_bundle"

echo "Notarized app: $app_bundle"
echo "Submitted archive retained at: $archive"
echo "Publish corresponding source beside the binary: $source_offer_archive"
