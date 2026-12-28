#!/bin/zsh
set -euo pipefail

# Scripts/build-dmg.sh — Dual-mode UDZO DMG builder for IPXease
project_root="${0:A:h:h}"
source "$project_root/Scripts/distribution-config.zsh"
output_root="${OUTPUT_ROOT:-$project_root/dist/installers}"
mode="local"
pkg_path=""
sign_identity="${SIGN_IDENTITY:-${DEVELOPER_ID_APPLICATION:-}}"
team_id="${TEAM_ID:-}"
notary_profile="${NOTARY_PROFILE:-}"
staging_dir=""

cleanup() {
  if [[ -n "$staging_dir" && -d "$staging_dir" ]]; then
    case "$staging_dir" in
      /private/tmp/ipxease-dmg.*|/tmp/ipxease-dmg.*)
        /bin/chmod -R u+rwX -- "$staging_dir" 2>/dev/null || true
        /bin/rm -rf -- "$staging_dir"
        ;;
    esac
  fi
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

usage() {
  /bin/cat << 'EOF'
Usage: ./Scripts/build-dmg.sh [options]

Build a compressed UDZO disk image (.dmg) containing the canonical
IPXease .pkg installer, README.txt, and Uninstall IPXease.command companion.

Options:
  --mode <local|release>  Build mode: 'local' (ad-hoc/unsigned DMG) or 'release'
                          (requires SIGN_IDENTITY, TEAM_ID and NOTARY_PROFILE).
  --pkg <path>            Required for release. Without it, local mode builds
                          a fresh paired installer.
  --output-dir <path>     Output directory for the generated .dmg and .sha256
                          (default: dist/installers).
  -h, --help              Show this help message and exit.
EOF
}

while (( $# > 0 )); do
  case "$1" in
    --mode)
      [[ $# -ge 2 && -n "$2" ]] || { echo "Missing value for --mode" >&2; exit 64; }
      mode="$2"
      shift 2
      ;;
    --pkg)
      [[ $# -ge 2 && -n "$2" ]] || { echo "Missing value for --pkg" >&2; exit 64; }
      pkg_path="$2"
      shift 2
      ;;
    --output-dir)
      [[ $# -ge 2 && -n "$2" ]] || { echo "Missing value for --output-dir" >&2; exit 64; }
      output_root="$2"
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

if [[ "$mode" == "release" ]]; then
  if [[ -z "$team_id" || -z "$sign_identity" || -z "$notary_profile" || -z "$pkg_path" ]]; then
    echo "Release mode requires Developer ID SIGN_IDENTITY, TEAM_ID, NOTARY_PROFILE and --pkg." >&2
    exit 64
  fi
  source "$project_root/Scripts/release-security.sh"
  pxe_require_team_id "$team_id"
fi

if [[ -n "$pkg_path" && ( "$pkg_path" != *.pkg || ! -f "$pkg_path" || -L "$pkg_path" || ! -s "$pkg_path" ) ]]; then
  echo "Expected a nonempty regular .pkg installer: $pkg_path" >&2
  exit 66
fi

ipxease_distribution_version "$project_root/project.yml" "${MARKETING_VERSION:-}" "${BUILD_NUMBER:-}"
app_version="${reply[1]}"
app_build="${reply[2]}"
dmg_path="$output_root/IPXease-${app_version}-${app_build}.dmg"
if [[ -e "$dmg_path" || -L "$dmg_path" || -e "$dmg_path.sha256" || -L "$dmg_path.sha256" ]]; then
  echo "Refusing to replace an existing image or digest. Choose a fresh --output-dir." >&2
  exit 65
fi

if ! /bin/mkdir -p "$output_root" 2>/dev/null || [[ ! -w "$output_root" ]]; then
  echo "Output directory is not writable: $output_root" >&2
  exit 73
fi

if [[ -z "$pkg_path" ]]; then
  /bin/mkdir -p "$project_root/dist/local-helper"
  local_root="$(/usr/bin/mktemp -d "$project_root/dist/local-helper/IPXease.XXXXXX")"
  MARKETING_VERSION="$app_version" BUILD_NUMBER="$app_build" OUTPUT_ROOT="$local_root" \
    "$project_root/Scripts/build-local-helper-installer.sh"
  candidates=("$local_root"/IPXease-local-helper-"$app_version-$app_build"-*.pkg(N.))
  if (( ${#candidates} != 1 )) || [[ ! -s "${candidates[1]}" ]]; then
    echo "Expected one new paired local-helper installer." >&2
    exit 66
  fi
  pkg_path="${candidates[1]}"
fi

staging_dir="$(/usr/bin/mktemp -d /private/tmp/ipxease-dmg.XXXXXX)"
volume_root="$staging_dir/Volume"
/bin/mkdir "$volume_root"
canonical_pkg_name="IPXease-${app_version}-${app_build}.pkg"
staged_pkg="$volume_root/$canonical_pkg_name"
/usr/bin/ditto --noextattr --noqtn --noacl "$pkg_path" "$staged_pkg"
if [[ "$mode" == "release" ]]; then
  # Verify the bytes going into the image. Keep expanded payloads off the volume.
  pxe_verify_package_contents "$staged_pkg" "$team_id" "$staging_dir/expanded" "$project_root/Scripts/Installer"
  /usr/bin/xcrun stapler validate "$staged_pkg"
  /usr/sbin/spctl --assess --type install --verbose=4 "$staged_pkg"
  plists=("$staging_dir/expanded"/**/Payload/IPXease.app/Contents/Info.plist(N.))
  if (( ${#plists} != 1 )) ||
     [[ "$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - "${plists[1]}")" != "$app_version" ||
        "$(/usr/bin/plutil -extract CFBundleVersion raw -o - "${plists[1]}")" != "$app_build" ]]; then
    echo "Installer payload does not match the requested IPXease version and build." >&2
    exit 65
  fi
fi
/bin/ln -s "$canonical_pkg_name" "$volume_root/IPXease.pkg"

# Ship the reviewed, self-contained script. The app bundle does not contain
# a Scripts/uninstall.sh entry point. Never elevate a file looked up in it.
uninstaller="$project_root/Scripts/uninstall.sh"
if [[ ! -f "$uninstaller" || -L "$uninstaller" || ! -x "$uninstaller" ]]; then
  echo "Missing or unsafe IPXease uninstaller." >&2
  exit 66
fi
/usr/bin/install -m 0755 "$uninstaller" "$volume_root/Uninstall IPXease.command"
/usr/bin/cmp "$uninstaller" "$volume_root/Uninstall IPXease.command"

/bin/cat << 'EOF' > "$volume_root/README.txt"
IPXease installation
====================

Open the installer package and approve the paired app and privileged helper
when macOS asks. Launching IPXease leaves PXE stopped. Use Start in the app
only on a network you manage. The existing router still assigns addresses.

Before uninstalling, use Stop and wait for cleanup. In Settings → Security
choose Remove Privileged Runner if offered. For an installer-managed helper,
ask an administrator to verify that its registered job has been removed.
Quit IPXease before continuing.

The uninstaller refuses to proceed while the job is registered or cleanup
is incomplete. Resolve any reported issue first. From a verified disk image,
type sudo followed by a space in Terminal, drag Uninstall IPXease.command
into Terminal and press Return. The default uninstall retains managed data.
EOF

/usr/bin/find "$volume_root" -exec /usr/bin/touch -h -t 202601010000.00 {} +
image="$staging_dir/${dmg_path:t}"
/usr/bin/hdiutil create -volname "IPXease" \
  -srcfolder "$volume_root" \
  -format UDZO \
  -fs HFS+ \
  "$image"
/usr/bin/hdiutil verify "$image"

if [[ "$mode" == "release" ]]; then
  /usr/bin/codesign --force --sign "$sign_identity" --timestamp "$image"
  requirement="anchor apple generic and certificate leaf[subject.OU] = \"$team_id\" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
  /usr/bin/codesign --verify --strict -R="$requirement" "$image"
  result="$staging_dir/notary-result.json"
  /usr/bin/xcrun notarytool submit "$image" --keychain-profile "$notary_profile" --wait --output-format json > "$result"
  if [[ "$(/usr/bin/plutil -extract status raw -o - "$result")" != "Accepted" ]]; then
    echo "Apple did not accept the disk image." >&2
    exit 65
  fi
  /usr/bin/xcrun stapler staple "$image"
  /usr/bin/xcrun stapler validate "$image"
  /usr/sbin/spctl --assess --type open --context context:primary-signature --verbose=4 "$image"
fi

dmg_hash="$(/usr/bin/shasum -a 256 "$image" | /usr/bin/awk '{print $1}')"
/bin/mv -n "$image" "$dmg_path"
[[ ! -e "$image" ]] || { echo "Refusing to replace an existing disk image." >&2; exit 65; }
setopt noclobber
printf '%s  %s\n' "$dmg_hash" "${dmg_path:t}" > "$dmg_path.sha256"

echo "DMG build complete: $dmg_path"
echo "DMG SHA-256: $dmg_hash"
