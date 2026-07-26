#!/bin/zsh
set -euo pipefail

project_root="${0:A:h:h}"
output_root="${OUTPUT_ROOT:-$project_root/dist/source-offer}"
release_version="${MARKETING_VERSION:-0.1.0}"
timestamp="$(/bin/date -u +%Y%m%dT%H%M%SZ)"
runtime_manifest="${RUNTIME_MANIFEST_PATH:-$project_root/Resources/App/ThirdParty/manifest.json}"

if [[ ! -f "$runtime_manifest" ]]; then
  echo "Runtime manifest not found: $runtime_manifest" >&2
  exit 66
fi

/bin/mkdir -p "$output_root"
work_dir="$(/usr/bin/mktemp -d "$output_root/.pxestudio-source-offer.XXXXXX")"

cleanup() {
  case "$work_dir" in
    "$output_root"/.pxestudio-source-offer.*)
      /bin/rm -rf -- "$work_dir"
      ;;
    *)
      echo "Refusing to remove unexpected work path: $work_dir" >&2
      ;;
  esac
}
trap cleanup EXIT HUP INT TERM

verify_sha256() {
  local file="$1"
  local expected="$2"
  local actual
  actual="$(/usr/bin/shasum -a 256 "$file" | /usr/bin/awk '{print $1}')"
  if [[ "$actual" != "$expected" ]]; then
    echo "Source hash mismatch for $file" >&2
    echo "  expected: $expected" >&2
    echo "  received: $actual" >&2
    exit 65
  fi
}

download() {
  local url="$1"
  local destination="$2"
  /usr/bin/curl --fail --location --silent --show-error "$url" --output "$destination"
}

bundle_name="PXEStudio-${release_version}-corresponding-source"
bundle_root="$work_dir/$bundle_name"
source_root="$bundle_root/source"
/bin/mkdir -p "$source_root" "$bundle_root/build-scripts" "$bundle_root/licenses"

dnsmasq_source="$source_root/dnsmasq-2.93.tar.gz"
ipxe_source="$source_root/ipxe-2.0.0.tar.gz"
wimboot_source="$source_root/wimboot-2.9.0.tar.gz"

download "https://thekelleys.org.uk/dnsmasq/dnsmasq-2.93.tar.gz" "$dnsmasq_source"
download "https://github.com/ipxe/ipxe/archive/refs/tags/v2.0.0.tar.gz" "$ipxe_source"
download "https://github.com/ipxe/wimboot/archive/refs/tags/v2.9.0.tar.gz" "$wimboot_source"

verify_sha256 "$dnsmasq_source" "cc967771abdafeb43d10db18932d6b59fd4bed2c69c22acf8cb96aff6920d55f"
verify_sha256 "$ipxe_source" "9ed6d029be901a0ccc87cb2e5f9c774620f30f84ebdd507c6dd3e1e6229b7bd5"
verify_sha256 "$wimboot_source" "3b83be6d55cf49a4a997189dbbb048024c5232b0d7f8a45fc864b290dc04a4e5"

/usr/bin/ditto "$project_root/Scripts/build-dnsmasq.sh" "$bundle_root/build-scripts/build-dnsmasq.sh"
/usr/bin/ditto "$project_root/Scripts/fetch-boot-assets.sh" "$bundle_root/build-scripts/fetch-boot-assets.sh"
/usr/bin/ditto "$runtime_manifest" "$bundle_root/runtime-manifest.json"
/usr/bin/ditto "$project_root/THIRD_PARTY_NOTICES.md" "$bundle_root/THIRD_PARTY_NOTICES.md"
/usr/bin/ditto "$project_root/Docs/CorrespondingSource.md" "$bundle_root/README.md"
/usr/bin/ditto "$project_root/Resources/App/ThirdParty/licenses" "$bundle_root/licenses"

(
  cd "$bundle_root"
  /usr/bin/shasum -a 256 \
    source/dnsmasq-2.93.tar.gz \
    source/ipxe-2.0.0.tar.gz \
    source/wimboot-2.9.0.tar.gz \
    runtime-manifest.json \
    > SOURCE_SHA256SUMS
)

archive="$output_root/${bundle_name}-${timestamp}-$$.zip"
(
  cd "$work_dir"
  COPYFILE_DISABLE=1 /usr/bin/zip -q -r -X "$archive" "$bundle_name"
)
/usr/bin/unzip -tq "$archive"

echo "Corresponding-source bundle: $archive"
