#!/bin/zsh
set -euo pipefail

project_root="${0:A:h:h}"
source "$project_root/Scripts/distribution-config.zsh"
mode="local"
dry_run=false
publish_github=false
app_version="${MARKETING_VERSION:-}"
app_build="${BUILD_NUMBER:-}"
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

usage() {
  /bin/cat << 'EOF'
Usage: ./Scripts/publish-update.sh [options]

  --mode <local|release>  Build a private paired installer and unsigned DMG
                          (default) or stage a signed, notarized release.
  --dry-run               Print the plan only. No builds, key checks or writes.
  --publish-github        Publish a signed release to GITHUB_RELEASE_REPOSITORY
                          (owner/repo). Requires --mode release.
  --version <version>     Override MARKETING_VERSION. Required for release unless set.
  --build <build>         Override BUILD_NUMBER. Required for release unless set.
  -h, --help              Show this help message and exit.

Release metadata requires SPARKLE_FEED_URL, DOWNLOAD_URL_PREFIX and
CASK_HOMEPAGE_URL. For GitHub publishing, set the feed to the latest release's
appcast.xml and the download prefix to the v<version> release asset directory.
Actual releases also require TEAM_ID, SIGN_IDENTITY, INSTALLER_SIGN_IDENTITY,
NOTARY_PROFILE and SPARKLE_PRIVATE_KEY_FILE matching the project public key.
EOF
}

while (( $# > 0 )); do
  case "$1" in
    --mode)
      [[ $# -ge 2 && -n "$2" ]] || { echo "Missing value for --mode" >&2; exit 64; }
      mode="$2"
      shift 2
      ;;
    --dry-run)
      dry_run=true
      shift
      ;;
    --publish-github)
      publish_github=true
      shift
      ;;
    --version)
      [[ $# -ge 2 && -n "$2" ]] || { echo "Missing value for --version" >&2; exit 64; }
      app_version="$2"
      shift 2
      ;;
    --build)
      [[ $# -ge 2 && -n "$2" ]] || { echo "Missing value for --build" >&2; exit 64; }
      app_build="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 64
      ;;
  esac
done

if [[ "$mode" != "local" && "$mode" != "release" ]]; then
  echo "Invalid --mode '$mode'. Expected 'local' or 'release'." >&2
  exit 64
fi

# XcodeGen development defaults may be older than the installed app.
if [[ "$mode" == release && ( -z "$app_version" || -z "$app_build" ) ]]; then
  echo "Release requires explicit MARKETING_VERSION and BUILD_NUMBER or --version and --build." >&2
  exit 64
fi
ipxease_distribution_version "$project_root/project.yml" "$app_version" "$app_build"
app_version="${reply[1]}"
app_build="${reply[2]}"

if [[ "$mode" == "local" ]]; then
  if [[ "$publish_github" == true ]]; then
    echo "Private local-helper artifacts cannot be published. Use --mode release." >&2
    exit 64
  fi
  if [[ "$dry_run" == true ]]; then
    echo "[dry-run] Local paired installer and unsigned DMG for IPXease $app_version ($app_build)."
    exit 0
  fi
  MARKETING_VERSION="$app_version" BUILD_NUMBER="$app_build" \
    "$project_root/Scripts/build-dmg.sh" --mode local
  exit 0
fi

ipxease_release_urls
repository="${GITHUB_RELEASE_REPOSITORY:-}"
if [[ "$publish_github" == true ]]; then
  if [[ ! "$repository" =~ '^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9_][A-Za-z0-9._-]*$' ||
        "$SPARKLE_FEED_URL" != "https://github.com/$repository/releases/latest/download/appcast.xml" ||
        "${DOWNLOAD_URL_PREFIX%/}" != "https://github.com/$repository/releases/download/v$app_version" ]]; then
    echo "Set GITHUB_RELEASE_REPOSITORY and matching GitHub feed and versioned asset URLs." >&2
    exit 64
  fi
fi
if [[ "$dry_run" == true ]]; then
  echo "[dry-run] Signed IPXease $app_version ($app_build) with notarized ZIP, source, PKG, DMG, appcast and Cask."
  if [[ "$publish_github" == true ]]; then
    echo "[dry-run] Would publish v$app_version to $repository."
  fi
  exit 0
fi

source "$project_root/Scripts/release-security.sh"
pxe_require_team_id "${TEAM_ID:-}"
if [[ -z "${SIGN_IDENTITY:-}" || -z "${INSTALLER_SIGN_IDENTITY:-}" ||
      -z "${NOTARY_PROFILE:-}" || -z "${SPARKLE_PRIVATE_KEY_FILE:-}" ]]; then
  echo "Release requires SIGN_IDENTITY, INSTALLER_SIGN_IDENTITY, NOTARY_PROFILE and SPARKLE_PRIVATE_KEY_FILE." >&2
  exit 64
fi
if [[ "$publish_github" == true ]] && ! command -v gh >/dev/null; then
  echo "GitHub CLI (gh) is required for --publish-github." >&2
  exit 69
fi
ipxease_require_release_source "$project_root"
commit="$REPLY"

# Check the existing key without initializing one or changing the project.
SPARKLE_PUBLIC_ED_KEY="$("$project_root/Scripts/setup-sparkle-keys.sh" --check \
  --project-yml "$project_root/project.yml" --key-file "$SPARKLE_PRIVATE_KEY_FILE")"
export SPARKLE_PUBLIC_ED_KEY

# Keep every handoff within this run. Never select a prior build by timestamp.
export MARKETING_VERSION="$app_version" BUILD_NUMBER="$app_build"
/bin/mkdir -p "$project_root/dist/releases"
run_root="$(/usr/bin/mktemp -d "$project_root/dist/releases/IPXease-$app_version-$app_build.XXXXXX")"
echo "Release working directory: $run_root"
assets="$run_root/assets"
app="$run_root/build/IPXease.app"
# This Cask supports both architectures. A local arm64 fallback must never
# select an arm64-only package for an unrestricted release.
CONFIGURATION=Release ARCHS="arm64 x86_64" IPXEASE_REQUIRE_UNIVERSAL=1 OUTPUT_ROOT="$run_root/build" \
  "$project_root/Scripts/build-app.sh"
ipxease_require_release_source "$project_root" "$commit"
sources=("$run_root/build/source-offer"/IPXease-"$app_version"-corresponding-source-*.zip(N.))
(( ${#sources} == 1 )) || { echo "Expected one corresponding-source archive." >&2; exit 65; }
APP_PATH="$app" OUTPUT_ROOT="$run_root/notarization" RELEASE_OUTPUT_ROOT="$assets" \
  SOURCE_OFFER_ARCHIVE="${sources[1]}" "$project_root/Scripts/notarize.sh"
archives=("$assets"/IPXease-"$app_version-$app_build"-*-notarized.zip(N.))
(( ${#archives} == 1 )) || { echo "Expected one notarized update archive." >&2; exit 65; }

APP_PATH="$app" OUTPUT_ROOT="$assets" "$project_root/Scripts/build-installer.sh"
packages=("$assets"/IPXease-"$app_version-$app_build"-*.pkg(N.))
(( ${#packages} == 1 )) || { echo "Expected one signed installer package." >&2; exit 65; }
pkg="${packages[1]}"
PKG_PATH="$pkg" INPUT_SHA256_FILE="$pkg.pre-notarization.sha256" OUTPUT_ROOT="$assets" \
  "$project_root/Scripts/notarize-installer.sh"
"$project_root/Scripts/build-dmg.sh" --mode release --pkg "$pkg" --output-dir "$assets"
dmg="$assets/IPXease-$app_version-$app_build.dmg"

appcast="$assets/appcast.xml"
ARCHIVE_DIRECTORY="$assets" APPCAST_OUTPUT_PATH="$appcast" "$project_root/Scripts/generate-appcast.sh"
pxe_verify_appcast_signatures "$appcast" 1
"$project_root/Scripts/generate-homebrew-cask.sh" --version "$app_version" --build "$app_build" \
  --dmg-path "$dmg" --verify --output "$assets/ipxease.rb"

# Publish only these files, excluding diagnostics and pre-notarization evidence.
files=("$assets/${sources[1]:t}" "$assets/ipxease.rb")
for artifact in "${archives[1]}" "$pkg" "$dmg" "$appcast"; do
  files+=("$artifact" "$artifact.sha256")
done
for file in "${files[@]}"; do
  [[ -f "$file" && ! -L "$file" && -s "$file" ]] || { echo "Missing release file: $file" >&2; exit 66; }
done
if ! /usr/bin/cmp -s "${sources[1]}" "$assets/${sources[1]:t}"; then
  echo "Staged corresponding source differs from the verified source offer." >&2
  exit 65
fi
for artifact in "${archives[1]}" "$pkg" "$dmg" "$appcast"; do
  digest="$(/usr/bin/shasum -a 256 "$artifact" | /usr/bin/awk '{print $1}')"
  if [[ "$(<"$artifact.sha256")" != "$digest  ${artifact:t}" ]]; then
    echo "Release digest mismatch: $artifact" >&2
    exit 65
  fi
done
# Presence of an XML signature attribute does not authenticate the ZIP.
# Check the exact bytes selected for publication with the pinned public key.
/usr/bin/swift "$project_root/Scripts/verify-update-archive.swift" \
  "$appcast" "${archives[1]}" "${DOWNLOAD_URL_PREFIX%/}/${archives[1]:t}" \
  "$SPARKLE_PUBLIC_ED_KEY" "$app_version" "$app_build"
ipxease_require_release_source "$project_root" "$commit"
if [[ "$publish_github" == true ]]; then
  GH_HOST=github.com gh release create "v$app_version" --repo "$repository" --target "$commit" \
    --title "IPXease $app_version (Build $app_build)" \
    --notes "IPXease $app_version (Build $app_build) release." "${files[@]}"
fi
printf 'Release artifact: %s\n' "${files[@]}"
