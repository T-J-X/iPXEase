#!/bin/zsh
set -euo pipefail

project_root="${0:A:h:h}"
release_security="$project_root/Scripts/release-security.sh"
if [[ ! -f "$release_security" ]]; then
  echo "Release identity helper is missing: $release_security" >&2
  exit 66
fi
source "$release_security"
archive_directory="${ARCHIVE_DIRECTORY:-$project_root/dist/releases}"
output_path="${APPCAST_OUTPUT_PATH:-$archive_directory/appcast.xml}"
download_url_prefix="${DOWNLOAD_URL_PREFIX:-}"
private_key_file="${SPARKLE_PRIVATE_KEY_FILE:-}"
team_id="${TEAM_ID:-}"
stapler_bin="${STAPLER_BIN:-}"
generate_appcast_bin="${GENERATE_APPCAST_BIN:-$project_root/.build/artifacts/sparkle/Sparkle/bin/generate_appcast}"

pxe_require_team_id "$team_id"
if [[ -z "$download_url_prefix" ||
      "$download_url_prefix" != https://* ||
      "$download_url_prefix" == *[\@\?\#]* ||
      "$download_url_prefix" == *[[:space:]]* ]]; then
  echo "Set DOWNLOAD_URL_PREFIX to an HTTPS release directory without credentials, query parameters, a fragment, or whitespace." >&2
  exit 64
fi
download_url_prefix="${download_url_prefix%/}/"

if [[ -z "$private_key_file" || ! -f "$private_key_file" ]]; then
  echo "Set SPARKLE_PRIVATE_KEY_FILE to the existing Sparkle Ed25519 private-key file." >&2
  echo "IPXease never creates or exports a production update key automatically." >&2
  exit 66
fi
private_key_mode="$(/usr/bin/stat -f '%Lp' "$private_key_file")"
if (( (8#$private_key_mode & 8#077) != 0 )); then
  echo "The Sparkle private key must not be readable or writable by group or other users." >&2
  exit 65
fi

if [[ ! -x "$generate_appcast_bin" ]]; then
  echo "Sparkle generate_appcast tool not found: $generate_appcast_bin" >&2
  echo "Run 'swift package resolve' before generating an appcast." >&2
  exit 69
fi
if [[ ! -d "$archive_directory" ]]; then
  echo "Release archive directory not found: $archive_directory" >&2
  exit 66
fi

release_archives=("$archive_directory"/IPXease-*-notarized.zip(N))
# A caller may explicitly select a retained legacy release directory. Each
# archive still passes the same single-root, digest, product, and team checks.
if (( ${#release_archives[@]} == 0 )) && [[ -n "${ARCHIVE_DIRECTORY:-}" ]]; then
  release_archives=("$archive_directory"/PXEStudio-*-notarized.zip(N))
fi
if (( ${#release_archives[@]} == 0 )); then
  echo "No stapled IPXease release archives exist in: $archive_directory" >&2
  exit 66
fi
release_archive_hashes=()
for release_archive in "${release_archives[@]}"; do
  if [[ ! -f "$release_archive.sha256" ]]; then
    echo "Release archive is missing its SHA-256 evidence: $release_archive.sha256" >&2
    exit 65
  fi
  if ! expected_release_hash="$(/usr/bin/awk \
      'NR == 1 { value = $1 } END { if (NR != 1) exit 1; print value }' \
      "$release_archive.sha256")" ||
      [[ ! "$expected_release_hash" =~ '^[a-f0-9]{64}$' ]]; then
    echo "Release archive SHA-256 evidence is malformed: $release_archive.sha256" >&2
    exit 65
  fi
  actual_release_hash="$(/usr/bin/shasum -a 256 "$release_archive" | /usr/bin/awk '{print $1}')"
  if [[ "$actual_release_hash" != "$expected_release_hash" ]]; then
    echo "Release archive does not match its captured SHA-256 evidence: $release_archive" >&2
    exit 65
  fi
  release_archive_hashes+=("$expected_release_hash")
  identity_evidence="$release_archive.identity.txt"
  if [[ ! -f "$identity_evidence" ||
        "$(/usr/bin/grep -Fxc "bundle_identifier=$pxe_expected_bundle_identifier" "$identity_evidence")" != 1 ||
        "$(/usr/bin/grep -Fxc "team_identifier=$team_id" "$identity_evidence")" != 1 ]]; then
    echo "Release archive is missing exact IPXease identity evidence: $identity_evidence" >&2
    exit 65
  fi
done

output_directory="${output_path:h}"
/bin/mkdir -p "$output_directory"
work_directory="$(/usr/bin/mktemp -d "$output_directory/.ipxease-appcast.XXXXXX")"

cleanup() {
  case "$work_directory" in
    "$output_directory"/.ipxease-appcast.*)
      /bin/rm -rf -- "$work_directory"
      ;;
    *)
      echo "Refusing to remove unexpected appcast path: $work_directory" >&2
      ;;
  esac
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

archive_index=0
for release_archive in "${release_archives[@]}"; do
  (( archive_index += 1 ))
  staged_archive="$work_directory/${release_archive:t}"
  pxe_stage_immutable_release_archive \
    "$release_archive" \
    "$staged_archive" \
    "${release_archive_hashes[$archive_index]}"
  verification_root="$work_directory/archive-verify-$archive_index"
  pxe_verify_release_archive \
    "$staged_archive" \
    "$team_id" \
    "$verification_root" \
    "$stapler_bin"
  case "$verification_root" in
    "$work_directory"/archive-verify-*)
      /bin/rm -rf -- "$verification_root"
      ;;
    *)
      echo "Refusing to remove unexpected archive verification path: $verification_root" >&2
      exit 65
      ;;
  esac
done

generated_appcast="$work_directory/appcast.xml"
"$generate_appcast_bin" \
  "$work_directory" \
  --ed-key-file "$private_key_file" \
  --download-url-prefix "$download_url_prefix" \
  -o "$generated_appcast"

expected_enclosure_count="${#release_archives[@]}"
pxe_verify_appcast_signatures "$generated_appcast" "$expected_enclosure_count"

/bin/mv "$generated_appcast" "$output_path"
appcast_hash="$(/usr/bin/shasum -a 256 "$output_path" | /usr/bin/awk '{print $1}')"
printf '%s  %s\n' "$appcast_hash" "${output_path:t}" > "$output_path.sha256"

echo "Appcast with Ed25519-signed archives: $output_path"
echo "Appcast SHA-256: $appcast_hash"
