#!/bin/zsh
set -euo pipefail

# Scripts/generate-homebrew-cask.sh — Generate and validate a staged IPXease Cask
project_root="${0:A:h:h}"
source "$project_root/Scripts/distribution-config.zsh"
template="$project_root/Packaging/Homebrew/Casks/ipxease.rb.in"
output_path="${CASK_OUTPUT_PATH:-$project_root/dist/releases/ipxease.rb}"
app_version=""
app_build=""
sha256=""
sha256_explicit=false
dmg_path=""
do_verify=false
temp_cask=""

cleanup() {
  if [[ -n "$temp_cask" && -f "$temp_cask" ]]; then
    /bin/rm -f -- "$temp_cask"
  fi
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

usage() {
  /bin/cat << 'EOF'
Usage: ./Scripts/generate-homebrew-cask.sh [options]

Render the Cask from explicit DOWNLOAD_URL_PREFIX, CASK_HOMEPAGE_URL and
SPARKLE_FEED_URL values. Supply --dmg-path or a known --sha256 digest.

Options:
  --version <version>   Marketing version string (e.g. 0.1.0 or 1.0.0-rc.1).
  --build <build>       Build number string (e.g. 1 or 142).
  --sha256 <digest>     Explicit 64-character hexadecimal SHA-256 digest.
  --dmg-path <path>     Path to the built .dmg file to compute/verify SHA-256.
  --output <path>       Output path for the Cask ruby file
                        (default: dist/releases/ipxease.rb).
  --verify              Require a matching --dmg-path. Ruby syntax is always checked.
  -h, --help            Show this help message and exit.
EOF
}

while (( $# > 0 )); do
  case "$1" in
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
    --sha256)
      [[ $# -ge 2 && -n "$2" ]] || { echo "Missing value for --sha256" >&2; exit 64; }
      sha256="$2"
      sha256_explicit=true
      shift 2
      ;;
    --dmg-path)
      [[ $# -ge 2 && -n "$2" ]] || { echo "Missing value for --dmg-path" >&2; exit 64; }
      dmg_path="$2"
      shift 2
      ;;
    --output)
      [[ $# -ge 2 && -n "$2" ]] || { echo "Missing value for --output" >&2; exit 64; }
      output_path="$2"
      shift 2
      ;;
    --verify)
      do_verify=true
      shift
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

ipxease_distribution_version "$project_root/project.yml" "$app_version" "$app_build"
app_version="${reply[1]}"
app_build="${reply[2]}"
ipxease_release_urls

if [[ -z "$dmg_path" && ( "$do_verify" == true || "$sha256_explicit" == false ) ]]; then
  echo "Provide --dmg-path to verify the digest or --sha256 for a known artifact." >&2
  exit 64
fi

if [[ "$sha256_explicit" == true ]]; then
  if [[ "$sha256" =~ '^0+$' || ! "$sha256" =~ '^[a-fA-F0-9]{64}$' ]]; then
    echo "Invalid --sha256 digest: expected a 64-character hexadecimal SHA-256 string." >&2
    exit 64
  fi
  sha256="${sha256:l}"
fi

if [[ -n "$dmg_path" ]]; then
  if [[ ! -f "$dmg_path" || -L "$dmg_path" || ! -s "$dmg_path" ]]; then
    echo "DMG file not found at --dmg-path: $dmg_path" >&2
    exit 66
  fi
  if [[ "${dmg_path:t}" != "IPXease-$app_version-$app_build.dmg" ]]; then
    echo "DMG filename does not match the requested version and build." >&2
    exit 65
  fi
  actual_dmg_sha256="$(/usr/bin/shasum -a 256 "$dmg_path" | /usr/bin/awk '{print $1}')"
  if [[ "$sha256_explicit" == true && "$actual_dmg_sha256" != "$sha256" ]]; then
    echo "SHA-256 mismatch for $dmg_path: expected $sha256, actual $actual_dmg_sha256" >&2
    exit 65
  fi
  sha256="$actual_dmg_sha256"
fi

if [[ ! -f "$template" || -L "$template" || "$output_path" != *.rb || -L "$output_path" || -d "$output_path" ]]; then
  echo "Expected an IPXease Cask template and regular .rb output path." >&2
  exit 66
fi
/bin/mkdir -p "${output_path:h}"
temp_cask="$(/usr/bin/mktemp "${output_path}.XXXXXX")"
# Only validated version, digest and URL characters reach the replacements.
/usr/bin/sed \
  -e "s|@VERSION@|$app_version|g" \
  -e "s|@BUILD@|$app_build|g" \
  -e "s|@SHA256@|$sha256|g" \
  -e "s|@DOWNLOAD_URL_PREFIX@|${DOWNLOAD_URL_PREFIX%/}|g" \
  -e "s|@SPARKLE_FEED_URL@|$SPARKLE_FEED_URL|g" \
  -e "s|@CASK_HOMEPAGE_URL@|$CASK_HOMEPAGE_URL|g" \
  "$template" > "$temp_cask"

/usr/bin/ruby -c "$temp_cask" >/dev/null
/bin/mv "$temp_cask" "$output_path"
temp_cask=""

echo "Homebrew Cask written: $output_path (version ${app_version},${app_build}, sha256 ${sha256})"
