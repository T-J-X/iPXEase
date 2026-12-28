#!/bin/zsh
set -euo pipefail

# Private universal local-helper lane. Developer ID signing and notarization must
# never silently fall back to this exact-pair ad-hoc path.
if (( $# != 0 )); then
  echo "This lane accepts no positional arguments; set OUTPUT_ROOT for a custom destination." >&2
  exit 64
fi
project_root="${0:A:h:h}"
output_root="${OUTPUT_ROOT:-$project_root/dist/local-helper}"
configuration="${CONFIGURATION:-Release}"
marketing_version="${MARKETING_VERSION:-0.1.0}"
build_number="${BUILD_NUMBER:-1}"
source "$project_root/Scripts/distribution-config.zsh"
ipxease_require_build_number "$build_number"
architectures="${ARCHS:-arm64 x86_64}"
timestamp="$(/bin/date -u +%Y%m%dT%H%M%SZ)"
toolchain_root="${DEVELOPER_DIR:-$(/usr/bin/xcode-select -p 2>/dev/null || true)}"
[[ -n "$toolchain_root" ]] || {
  echo "No selected Xcode developer directory. Set DEVELOPER_DIR or run xcode-select first." >&2
  exit 69
}
xcodebuild_bin="$toolchain_root/usr/bin/xcodebuild"
lipo_bin="$toolchain_root/Toolchains/XcodeDefault.xctoolchain/usr/bin/lipo"
[[ -x "$lipo_bin" ]] || lipo_bin="/usr/bin/lipo"

require_command() {
  local command_name="$1"
  if [[ "$command_name" == /* ]]; then
    [[ -x "$command_name" ]] || { echo "Required command not found: $command_name" >&2; exit 69; }
  else
    command -v "$command_name" >/dev/null 2>&1 || { echo "Required command not found: $command_name" >&2; exit 69; }
  fi
}
require_file() { [[ -f "$1" ]] || { echo "Required build input is missing: $1" >&2; exit 66; }; }
architecture_list=("${(z)architectures}")
if (( ${#architecture_list[@]} != 2 )) ||
   [[ " ${architecture_list[*]} " != *" arm64 "* || " ${architecture_list[*]} " != *" x86_64 "* ]]; then
  echo "The local-helper lane requires a universal arm64+x86_64 payload; got: $architectures" >&2
  exit 64
fi
for architecture in "${architecture_list[@]}"; do
  [[ "$architecture" == arm64 || "$architecture" == x86_64 ]] || {
    echo "Unsupported local-helper architecture: $architecture" >&2
    exit 64
  }
done
verify_architectures() {
  local path="$1"
  local actual_architectures
  local -a actual_architecture_list
  actual_architectures="$("$lipo_bin" -archs "$path")" || {
    echo "Cannot inspect architecture slices in $path" >&2
    exit 65
  }
  actual_architecture_list=("${(z)actual_architectures}")
  if (( ${#actual_architecture_list[@]} != 2 )) ||
     [[ " ${actual_architecture_list[*]} " != *" arm64 "* ||
        " ${actual_architecture_list[*]} " != *" x86_64 "* ]]; then
    echo "The local-helper lane requires exactly arm64+x86_64 (found: $actual_architectures): $path" >&2
    /usr/bin/file "$path" >&2 || true
    exit 65
  fi
}
verify_required_architecture() {
  local path="$1"
  require_file "$path"
  verify_architectures "$path"
}
signature_details_for_architecture() {
  /usr/bin/codesign -dv --verbose=4 --arch "$2" "$1" 2>&1
}
extract_cdhash_for_architecture() {
  signature_details_for_architecture "$1" "$2" |
    /usr/bin/awk -F= '/^CDHash=/{ print $2; exit }'
}
verify_local_signature() {
  local path="$1" identifier="$2" architecture details
  for architecture in arm64 x86_64; do
    details="$(signature_details_for_architecture "$path" "$architecture")"
    if ! /usr/bin/printf '%s\n' "$details" | /usr/bin/grep -Fq "Identifier=$identifier" ||
       ! /usr/bin/printf '%s\n' "$details" | /usr/bin/grep -Fq "Signature=adhoc" ||
       ! /usr/bin/printf '%s\n' "$details" | /usr/bin/grep -Fq "runtime" ||
       /usr/bin/printf '%s\n' "$details" | /usr/bin/grep -Fq "linker-signed" ||
       ! /usr/bin/printf '%s\n' "$details" | /usr/bin/grep -Fq "TeamIdentifier=not set"; then
      echo "Unexpected local $architecture identity for $path" >&2
      echo "$details" >&2
      exit 65
    fi
  done
  /usr/bin/codesign --verify --strict --all-architectures "$path"
}

require_command xcodegen
require_command "$xcodebuild_bin"
require_command codesign
require_command pkgbuild
require_file "$project_root/project.yml"
require_file "$project_root/Resources/App/PXEStudioLocalAdHoc.entitlements"
require_file "$project_root/Resources/Helper/PXEStudioDaemonLocalAdHoc.entitlements"
require_file "$project_root/Resources/Helper/PXELocalModelRunnerLocalAdHoc.entitlements"
require_file "$project_root/Resources/Helper/dev.pxestudio.daemon.plist"
require_file "$project_root/Resources/Helper/dev.pxestudio.daemon.local.plist"
require_file "$project_root/Scripts/verify-production-app-content.sh"
require_file "$project_root/Scripts/verify-third-party-licenses.sh"
require_file "$project_root/Scripts/verify-local-model.py"
/usr/bin/python3 "$project_root/Scripts/verify-local-model.py" --source-root "$project_root"
require_file "$project_root/Scripts/Installer/preinstall"
require_file "$project_root/Scripts/installer-rendering.zsh"
source "$project_root/Scripts/installer-rendering.zsh"
require_file "$project_root/Scripts/LocalInstaller/postinstall"
require_file "$project_root/Scripts/product-migration.zsh"
require_file "$project_root/Scripts/rollback-product-rename.sh"
require_file "$project_root/Scripts/installed-product.zsh"
require_file "$project_root/Scripts/build-product-migration-native.sh"
require_file "$project_root/Scripts/InstallerNative/product-migration-native.c"
require_file "$project_root/Scripts/LocalInstaller/components.plist"
"$project_root/Scripts/verify-third-party-licenses.sh" \
  "$project_root/Resources/App/ThirdParty"

for forbidden in SIGN_IDENTITY TEAM_ID INSTALLER_SIGN_IDENTITY; do
  [[ -z "${(P)forbidden:-}" ]] || { echo "$forbidden is not accepted by the local-helper lane." >&2; exit 64; }
done

/usr/bin/python3 "$project_root/Scripts/verify-runtime-inputs.py"
/bin/mkdir -p "$output_root/archives" "$output_root/backups"
# macOS 27's pkgbuild can reject an otherwise valid bundle component when its
# disposable payload is below a TCC-protected Documents directory. Keep every
# unsealed intermediate in one private, non-configurable system temporary root;
# OUTPUT_ROOT receives only completed artifacts and retained tool diagnostics.
staging_root="$(/usr/bin/mktemp -d /private/tmp/pxease-local-helper.XXXXXX)"
/bin/chmod 0700 "$staging_root"
staging_identity="$(/usr/bin/stat -f '%d:%i:%u:%Lp' "$staging_root")"
staging_owner_uid="$(/usr/bin/stat -f '%u' "$staging_root")"
staging_mode="$(/usr/bin/stat -f '%Lp' "$staging_root")"
[[ "$staging_owner_uid" == "$(/usr/bin/id -u)" && "$staging_mode" == 700 ]] || {
  echo "The private local-helper staging root has an unexpected identity." >&2
  exit 65
}
package_publish_root=""
package_publish_identity=""

# Build on internal storage; publish only a complete byte-identical package.
# An exclusive same-volume rename creates the final name atomically and
# refuses every existing destination; no overwriting fallback is allowed.
publish_completed_package() {
  local completed_source="$1" completed_destination="$2"
  if [[ ! -f "$completed_source" || -L "$completed_source" ]]; then
    echo "The completed local-helper package is not a regular file." >&2
    return 65
  fi
  package_publish_root="$(/usr/bin/mktemp -d "${completed_destination:h}/.ipxease-package-publish.XXXXXX")" || return
  /bin/chmod 0700 "$package_publish_root" || return
  # Do not commit partial output from a failed identity probe to the EXIT trap.
  local publish_identity
  publish_identity="$(/usr/bin/stat -f '%d:%i:%u:%Lp' "$package_publish_root")" || return
  [[ -n "$publish_identity" ]] || return 65
  package_publish_identity="$publish_identity"
  local staged_copy="$package_publish_root/completed.pkg"
  /bin/cp -p "$completed_source" "$staged_copy" || return
  if [[ ! -f "$staged_copy" || -L "$staged_copy" ]] ||
     ! /usr/bin/cmp -s "$completed_source" "$staged_copy"; then
    echo "The local-helper package copy is incomplete or differs from its completed source." >&2
    return 65
  fi
  /usr/bin/python3 - "$staged_copy" "$completed_destination" <<'PYTHON_PACKAGE_PUBLISH'
import ctypes
import os
import sys

# Match the established Darwin publication primitive in verify-local-model.py.
# RENAME_EXCL is 0x00000004 in Darwin sys/stdio.h; existing work is never replaced.
libc = ctypes.CDLL("/usr/lib/libSystem.B.dylib", use_errno=True)
rename = libc.renamex_np
rename.argtypes = (ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint)
rename.restype = ctypes.c_int
if rename(os.fsencode(sys.argv[1]), os.fsencode(sys.argv[2]), 0x00000004):
    code = ctypes.get_errno()
    raise OSError(code, os.strerror(code), sys.argv[2])
PYTHON_PACKAGE_PUBLISH
}

cleanup() {
  local original_status=$? cleanup_status=0
  # zsh can discard a command substitution's failure status inside an EXIT
  # trap. A failed stat must never yield a matching numeric identity.
  if [[ -n "$package_publish_root" ]]; then
    if [[ -n "$package_publish_identity" && -d "$package_publish_root" && ! -L "$package_publish_root" &&
          "$(/usr/bin/stat -f '%d:%i:%u:%Lp' "$package_publish_root" 2>/dev/null || print -r -- failed)" == "$package_publish_identity" ]]; then
      /bin/rm -rf -- "$package_publish_root" || cleanup_status=$?
    else
      echo "Refusing to remove unverified package publication staging: $package_publish_root" >&2
      cleanup_status=65
    fi
  fi
  case "$staging_root" in
    /private/tmp/pxease-local-helper.*)
      if [[ -n "$staging_identity" && -d "$staging_root" && ! -L "$staging_root" &&
            "$(/usr/bin/stat -f '%d:%i:%u:%Lp' "$staging_root" 2>/dev/null || print -r -- failed)" == "$staging_identity" ]]; then
        /bin/rm -rf -- "$staging_root" || cleanup_status=$?
      else
        echo "Refusing to remove unverified local-helper staging path: $staging_root" >&2
        cleanup_status=65
      fi
      ;;
    *)
      echo "Refusing to remove unexpected staging path: $staging_root" >&2
      cleanup_status=65
      ;;
  esac
  # Attempt both independent cleanups. Never mask the original builder failure.
  if (( original_status == 0 && cleanup_status != 0 )); then
    exit "$cleanup_status"
  fi
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

temporary_archive="$staging_root/IPXease.xcarchive"
derived_data="${XCODE_DERIVED_DATA_PATH:-$staging_root/DerivedData}"
[[ "$derived_data" == /* ]] || { echo "XCODE_DERIVED_DATA_PATH must be absolute." >&2; exit 64; }
archived_app="$temporary_archive/Products/Applications/IPXease.app"
cd "$project_root"
env DEVELOPER_DIR="$toolchain_root" SYSTEM_DEVELOPER_DIR="$toolchain_root" \
  xcodegen generate --spec "$project_root/project.yml"
if ! /usr/bin/git -C "$project_root" diff --quiet HEAD -- \
  PXEStudio.xcodeproj/project.pbxproj; then
  echo "xcodegen changed the tracked project; review and commit the generated project before packaging." >&2
  exit 65
fi
env DEVELOPER_DIR="$toolchain_root" SYSTEM_DEVELOPER_DIR="$toolchain_root" \
  "$xcodebuild_bin" archive \
  -project "$project_root/PXEStudio.xcodeproj" -scheme "IPXease" \
  -configuration "$configuration" -archivePath "$temporary_archive" \
  -derivedDataPath "$derived_data" ARCHS="$architectures" \
  -packageAuthorizationProvider netrc \
  ONLY_ACTIVE_ARCH=NO MACOSX_DEPLOYMENT_TARGET=26.0 \
  MARKETING_VERSION="$marketing_version" CURRENT_PROJECT_VERSION="$build_number" \
  PXE_STUDIO_SPARKLE_FEED_URL= \
  CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY=- AD_HOC_CODE_SIGNING_ALLOWED=YES DEVELOPMENT_TEAM=

# A private install pins both CDHashes. An app-only update would break the pair.
# Check the actual archive too, including overrides from an external xcconfig.
if ! /usr/bin/env -i DEVELOPER_DIR="$toolchain_root" /usr/bin/python3 -I - \
    "$archived_app/Contents/Info.plist" 2>/dev/null <<'PYTHON_PRIVATE_FEED'
import plistlib
import sys

class UniqueKeys(dict):
    def __setitem__(self, key, value):
        if key in self:
            raise ValueError("Duplicate property-list key")
        super().__setitem__(key, value)

with open(sys.argv[1], "rb") as source:
    feed = plistlib.load(source, dict_type=UniqueKeys)["SUFeedURL"]
sys.exit(0 if feed == "" else 1)
PYTHON_PRIVATE_FEED
then
  echo "The private archive requires an empty SUFeedURL. Check build settings and rebuild the paired installer." >&2
  exit 65
fi

for artifact in \
  "$archived_app/Contents/MacOS/IPXease" \
  "$archived_app/Contents/MacOS/IPXeaseLocalTestSupervisor" \
  "$archived_app/Contents/Library/LaunchServices/PXEStudioDaemon" \
  "$archived_app/Contents/Library/LaunchServices/PXEHTTPServer" \
  "$archived_app/Contents/Library/LaunchServices/PXELocalModelRunner"; do
  require_file "$artifact"
  verify_architectures "$artifact"
done
verify_required_architecture \
  "$archived_app/Contents/Resources/ThirdParty/dnsmasq"
verify_required_architecture \
  "$archived_app/Contents/Frameworks/PXECore.framework/Versions/A/PXECore"
verify_required_architecture \
  "$archived_app/Contents/Frameworks/PXEServiceKit.framework/Versions/A/PXEServiceKit"
verify_required_architecture \
  "$archived_app/Contents/Frameworks/Sparkle.framework/Versions/B/Sparkle"
verify_required_architecture \
  "$archived_app/Contents/Frameworks/llama.framework/Versions/A/llama"
require_file "$archived_app/Contents/Library/LaunchDaemons/dev.pxestudio.daemon.plist"
require_file "$archived_app/Contents/Resources/ThirdParty/manifest.json"
qualification_root="$archived_app/Contents/Resources/QualificationBundle"
qualification_files=(
  README.md
  SOURCE_IDENTITY
  Scripts/cleanup-stale-q0-transactions.sh
  Scripts/q0-capture-process-pids.sh
  Scripts/run-phase0-evidence.sh
  Scripts/run-q0-product-transaction.sh
  Scripts/run-pass07-windows-diagnostic-smb-build95.sh
  Scripts/run-pass07-windows-attended-smb-build95.sh
  Scripts/run-pass07-windows-unattended-smb-build95.sh
  Scripts/run-pass10-windows-attended-smb-build115.sh
  Scripts/run-pass10-windows-unattended-smb-build115.sh
  Scripts/run-pass10-windows-attended-smb-build116.sh
  Scripts/run-pass10-windows-unattended-smb-build116.sh
  Scripts/validate-runtime-manifest.swift
  Sources/PXECore/MiniTFTPPayloadManifest.swift
  Sources/PXEServiceKit/MiniTFTP.swift
  Sources/PXEStudioApp/InProcessStudioService.swift
)
(
  # Inspect the closed set of paths before reading, normalizing or signing.
  # Xcode can change owner writability when staging its archive.
  /usr/bin/python3 -I - "$qualification_root" "${qualification_files[@]}" <<'PYTHON_QUALIFICATION'
from pathlib import Path
import stat
import sys

root = Path(sys.argv[1])
files = {Path(name) for name in sys.argv[2:]} | {Path("SHA256SUMS")}
directories = {parent for name in files for parent in name.parents}
try:
    for parent in (root.parents[2], root.parents[1], root.parents[0]):
        if not stat.S_ISDIR(parent.lstat().st_mode):
            raise ValueError("linked or missing archive directory")
    for directory in sorted(directories, key=lambda path: len(path.parts)):
        folder = root / directory
        expected = {p.name for p in files | directories if p != directory and p.parent == directory}
        if not stat.S_ISDIR(folder.lstat().st_mode) or {p.name for p in folder.iterdir()} != expected:
            raise ValueError(f"unexpected qualification layout in {directory}")
    for name in sorted(files):
        info = (root / name).lstat()
        expected_mode = 0o555 if name.suffix == ".sh" else 0o444
        if (not stat.S_ISREG(info.st_mode) or info.st_nlink != 1
                or stat.S_IMODE(info.st_mode) & ~0o200 != expected_mode):
            raise ValueError(f"invalid qualification file or permissions for {name}")
except (OSError, ValueError) as error:
    print(f"Cannot verify the private qualification bundle. {error}", file=sys.stderr)
    sys.exit(65)
PYTHON_QUALIFICATION
  cd "$qualification_root"
  export LC_ALL=C
  # Recreate project.yml's complete manifest from the claimed commit. Checking
  # only the supplied rows misses omitted inputs and rehashed stale sources.
  commit="$(/usr/bin/git -C "$project_root" rev-parse HEAD)"
  tree="$(/usr/bin/git -C "$project_root" rev-parse "$commit^{tree}")"
  qualification_input() {
    local input="$1"
    case "$input" in
      SOURCE_IDENTITY) printf 'schema=1\ncommit=%s\ntree=%s\n' "$commit" "$tree"; return ;;
      README.md) input="Resources/App/QualificationBundle/README.md" ;;
    esac
    /usr/bin/git -C "$project_root" cat-file blob "$commit:$input"
  }
  for qualification_file in "${(@o)qualification_files}"; do
    digest="$(qualification_input "$qualification_file" | /usr/bin/shasum -a 256)" || exit 65
    printf '%s  ./%s\n' "${digest%% *}" "$qualification_file"
  done | /usr/bin/cmp -s - SHA256SUMS || {
    echo "The bundled qualification source commit, tree or manifest differs from the package source." >&2
    exit 65
  }
  /usr/bin/shasum -a 256 --check SHA256SUMS
)
archived_marketing_version="$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$archived_app/Contents/Info.plist")"
archived_build_number="$(/usr/bin/plutil -extract CFBundleVersion raw -o - "$archived_app/Contents/Info.plist")"
if [[ "$archived_marketing_version" != "$marketing_version" ||
      "$archived_build_number" != "$build_number" ]]; then
  echo "The local app identity does not match the requested package version." >&2
  echo "  requested: $marketing_version ($build_number)" >&2
  echo "  archived:  $archived_marketing_version ($archived_build_number)" >&2
  exit 65
fi
"$project_root/Scripts/verify-production-app-content.sh" "$archived_app"
/usr/bin/ditto --noextattr "$project_root/THIRD_PARTY_NOTICES.md" \
  "$archived_app/Contents/Resources/ThirdParty/THIRD_PARTY_NOTICES.md"
"$project_root/Scripts/verify-third-party-licenses.sh" \
  "$archived_app/Contents/Resources/ThirdParty"
/usr/bin/python3 "$project_root/Scripts/verify-runtime-inputs.py" \
  --staged-root "$archived_app/Contents/Resources/ThirdParty"

# This exception is local-only. Fixed rpaths, root ownership, and the exact
# per-build pair manifest keep the framework graph inside the sealed app;
# Developer ID entitlements and release scripts never receive this exception.
# Xcode archives can retain read-only code/resource files. Every local
# ad-hoc re-sign below writes a fresh CodeResources seal; make the staging
# copy owner-writable first so the signing commands cannot emit a misleading
# permission diagnostic while still returning success.
/usr/bin/find -P "$archived_app" ! -type l -exec /bin/chmod u+rwX {} +

/usr/bin/codesign --force --sign - --timestamp=none --options runtime \
  --identifier dev.pxestudio.daemon \
  --entitlements "$project_root/Resources/Helper/PXEStudioDaemonLocalAdHoc.entitlements" \
  "$archived_app/Contents/Library/LaunchServices/PXEStudioDaemon"
/usr/bin/codesign --force --sign - --timestamp=none --options runtime \
  --identifier dev.pxestudio.http \
  --entitlements "$project_root/Resources/Helper/PXEStudioDaemonLocalAdHoc.entitlements" \
  "$archived_app/Contents/Library/LaunchServices/PXEHTTPServer"
/usr/bin/codesign --force --sign - --timestamp=none --options runtime \
  --identifier dev.pxestudio.local-test-supervisor \
  "$archived_app/Contents/MacOS/IPXeaseLocalTestSupervisor"
/usr/bin/codesign --force --sign - --timestamp=none --options runtime \
  --identifier org.ggml.llama \
  "$archived_app/Contents/Frameworks/llama.framework"
/usr/bin/codesign --force --sign - --timestamp=none --options runtime \
  --identifier dev.pxestudio.localmodelrunner \
  --entitlements "$project_root/Resources/Helper/PXELocalModelRunnerLocalAdHoc.entitlements" \
  "$archived_app/Contents/Library/LaunchServices/PXELocalModelRunner"
/usr/bin/codesign --force --sign - --timestamp=none --options runtime \
  --identifier dev.pxestudio.dnsmasq \
  "$archived_app/Contents/Resources/ThirdParty/dnsmasq"

signed_dnsmasq_sha="$(/usr/bin/shasum -a 256 "$archived_app/Contents/Resources/ThirdParty/dnsmasq" | /usr/bin/awk '{print $1}')"
/usr/bin/plutil -replace components.dnsmasq.binarySHA256 -string "$signed_dnsmasq_sha" \
  "$archived_app/Contents/Resources/ThirdParty/manifest.json"
/usr/bin/swift "$project_root/Scripts/validate-runtime-manifest.swift" \
  --check --root "$archived_app/Contents/Resources/ThirdParty"
/usr/bin/python3 "$project_root/Scripts/verify-runtime-inputs.py" \
  --staged-root "$archived_app/Contents/Resources/ThirdParty" \
  --signed-dnsmasq-sha256 "$signed_dnsmasq_sha"
/usr/bin/codesign --force --sign - --timestamp=none --options runtime \
  --identifier dev.pxestudio.app \
  --entitlements "$project_root/Resources/App/PXEStudioLocalAdHoc.entitlements" \
  "$archived_app"

/usr/bin/codesign --verify --deep --strict --all-architectures "$archived_app"
verify_local_signature "$archived_app" dev.pxestudio.app
verify_local_signature "$archived_app/Contents/Library/LaunchServices/PXEStudioDaemon" dev.pxestudio.daemon
verify_local_signature "$archived_app/Contents/Library/LaunchServices/PXEHTTPServer" dev.pxestudio.http
verify_local_signature "$archived_app/Contents/Library/LaunchServices/PXELocalModelRunner" dev.pxestudio.localmodelrunner
verify_local_signature "$archived_app/Contents/MacOS/IPXeaseLocalTestSupervisor" dev.pxestudio.local-test-supervisor
verify_local_signature "$archived_app/Contents/Frameworks/llama.framework" org.ggml.llama
/usr/bin/python3 "$project_root/Scripts/verify-local-model.py" \
  --app "$archived_app" --signed --smoke
"$archived_app/Contents/Library/LaunchServices/PXEStudioDaemon" --help >/dev/null

application_arm64_cdhash="$(extract_cdhash_for_architecture "$archived_app" arm64)"
application_x86_64_cdhash="$(extract_cdhash_for_architecture "$archived_app" x86_64)"
helper_arm64_cdhash="$(extract_cdhash_for_architecture "$archived_app/Contents/Library/LaunchServices/PXEStudioDaemon" arm64)"
helper_x86_64_cdhash="$(extract_cdhash_for_architecture "$archived_app/Contents/Library/LaunchServices/PXEStudioDaemon" x86_64)"
for cdhash in \
  "$application_arm64_cdhash" \
  "$application_x86_64_cdhash" \
  "$helper_arm64_cdhash" \
  "$helper_x86_64_cdhash"; do
  [[ "$cdhash" =~ '^[0-9a-f]{40}$' ]] || {
    echo "The local pair did not produce exact universal CDHashes." >&2
    exit 65
  }
done
[[ "$application_arm64_cdhash" != "$application_x86_64_cdhash" &&
   "$helper_arm64_cdhash" != "$helper_x86_64_cdhash" ]] || {
  echo "The local pair did not produce exact universal CDHashes." >&2
  exit 65
}

pair_manifest="$staging_root/peer-pair.plist"
/usr/bin/plutil -create xml1 "$pair_manifest"
/usr/bin/plutil -insert schemaVersion -integer 2 "$pair_manifest"
/usr/bin/plutil -insert applicationIdentifier -string dev.pxestudio.app "$pair_manifest"
/usr/bin/plutil -insert applicationCDHashesByArchitecture -dictionary "$pair_manifest"
/usr/bin/plutil -insert applicationCDHashesByArchitecture.arm64 -string "$application_arm64_cdhash" "$pair_manifest"
/usr/bin/plutil -insert applicationCDHashesByArchitecture.x86_64 -string "$application_x86_64_cdhash" "$pair_manifest"
/usr/bin/plutil -insert helperIdentifier -string dev.pxestudio.daemon "$pair_manifest"
/usr/bin/plutil -insert helperCDHashesByArchitecture -dictionary "$pair_manifest"
/usr/bin/plutil -insert helperCDHashesByArchitecture.arm64 -string "$helper_arm64_cdhash" "$pair_manifest"
/usr/bin/plutil -insert helperCDHashesByArchitecture.x86_64 -string "$helper_x86_64_cdhash" "$pair_manifest"
/bin/chmod 0444 "$pair_manifest"

payload_root="$staging_root/payload"
/bin/mkdir -p "$payload_root/Applications" "$payload_root/Library/Application Support/PXEase" \
  "$payload_root/Library/LaunchDaemons"
/usr/bin/ditto --norsrc --noextattr "$archived_app" "$payload_root/Applications/IPXease.app"
/usr/bin/ditto --norsrc --noextattr "$pair_manifest" "$payload_root/Library/Application Support/PXEase/peer-pair.plist"
/usr/bin/ditto --norsrc --noextattr \
  "$project_root/Resources/Helper/dev.pxestudio.daemon.local.plist" \
  "$payload_root/Library/LaunchDaemons/dev.pxestudio.daemon.plist"
# pkgbuild writes package metadata while walking the private payload. Xcode's
# sealed archive can carry read-only nested CodeResources and resource files;
# normalize only this disposable payload staging tree before that walk so
# pkgbuild cannot emit misleading write diagnostics. The exact protected
# manifest and launch plist modes are restored immediately below.
/usr/bin/find -P "$payload_root" ! -type l -exec /bin/chmod u+rwX {} +
/bin/chmod 0755 "$payload_root/Library" "$payload_root/Library/Application Support" "$payload_root/Library/Application Support/PXEase"
/bin/chmod 0755 "$payload_root/Library/LaunchDaemons"
# `ditto --norsrc` keeps literal Finder/resource-fork sidecars out of the
# staging tree. pkgbuild may still serialize macOS provenance metadata as
# AppleDouble entries in the package BOM; those entries are package metadata,
# not executable or resource payloads.
/bin/chmod 0444 "$payload_root/Library/Application Support/PXEase/peer-pair.plist"
/bin/chmod 0644 "$payload_root/Library/LaunchDaemons/dev.pxestudio.daemon.plist"

package_scripts="$staging_root/package-scripts"
/bin/mkdir -p "$package_scripts"
/usr/bin/ditto "$project_root/Scripts/LocalInstaller/postinstall" "$package_scripts/postinstall"
/usr/bin/ditto "$project_root/Scripts/product-migration.zsh" "$package_scripts/product-migration.zsh"
/usr/bin/ditto "$project_root/Scripts/rollback-product-rename.sh" "$package_scripts/rollback-product-rename.sh"
/usr/bin/ditto "$project_root/Scripts/installed-product.zsh" "$package_scripts/installed-product.zsh"
/bin/chmod 0555 "$package_scripts/postinstall" \
  "$package_scripts/product-migration.zsh" "$package_scripts/rollback-product-rename.sh" "$package_scripts/installed-product.zsh"
"$project_root/Scripts/build-product-migration-native.sh" --output "$package_scripts"
pxe_installer_catalog_reader "$archived_app"
incoming_catalog_reader="$REPLY"
pxe_installer_native_digest "$package_scripts/product-migration-native"
packaged_native_sha256="$REPLY"
pxe_render_installer_script "$project_root/Scripts/Installer/preinstall" "" \
  "$incoming_catalog_reader" "$packaged_native_sha256" > "$package_scripts/preinstall"
/bin/chmod 0555 "$package_scripts/preinstall"
package_filename="IPXease-local-helper-${marketing_version}-${build_number}-${timestamp}.pkg"
package_path="$output_root/$package_filename"
staged_package_path="$staging_root/$package_filename"
pkgbuild_raw_log="$output_root/pkgbuild-${timestamp}.raw.log"
if [[ -e "$package_path" || -L "$package_path" ||
      -e "$pkgbuild_raw_log" || -L "$pkgbuild_raw_log" ]]; then
  echo "Refusing to overwrite an existing local-helper package or raw diagnostic log." >&2
  exit 65
fi
set +e
(
set -o noclobber
/usr/bin/pkgbuild --root "$payload_root" --install-location / --ownership recommended \
  --identifier dev.pxestudio.local-helper.component --version "$build_number" \
  --component-plist "$project_root/Scripts/LocalInstaller/components.plist" \
  --filter '(^|/)[.]_.*$' --filter '(^|/)[.]DS_Store$' \
  --filter '(^|/)(CVS|[.]svn)(/|$)' \
  --scripts "$package_scripts" "$staged_package_path" >"$pkgbuild_raw_log" 2>&1
)
pkgbuild_status=$?
set -e

if (( pkgbuild_status != 0 )); then
  /bin/cat "$pkgbuild_raw_log"
  echo "pkgbuild failed; raw output retained at $pkgbuild_raw_log" >&2
  exit "$pkgbuild_status"
fi

# macOS 26/27's BOM copier emits bare `write: Permission denied` lines when
# --ownership recommended serializes the protected com.apple.provenance
# AppleDouble metadata that macOS attaches to bundle files; the count grows
# with the number of protected bundle files (4 before the Gemma mlmodelc
# payload, 5 with it). `xattr -c` cannot remove that attribute on this host
# without weakening SIP. Do not switch to --ownership preserve: that would
# place the private /Library payload under the invoking user's ownership.
# Retain the raw tool output, classify the benign exact line, and fail closed
# on every other permission diagnostic.
pkgbuild_permission_lines="$(/usr/bin/grep -E -i 'permission denied' "$pkgbuild_raw_log" || true)"
known_pkgbuild_permission_lines="$(/usr/bin/grep -Fxc 'write: Permission denied' "$pkgbuild_raw_log" || true)"
unexpected_pkgbuild_permission_lines="$(/usr/bin/grep -E -i 'permission denied' "$pkgbuild_raw_log" | /usr/bin/grep -Fvxc 'write: Permission denied' || true)"
if (( unexpected_pkgbuild_permission_lines != 0 )) ||
   [[ -n "$pkgbuild_permission_lines" && "$known_pkgbuild_permission_lines" == 0 ]]; then
  /bin/cat "$pkgbuild_raw_log"
  echo "pkgbuild emitted an unexpected permission diagnostic; raw output retained at $pkgbuild_raw_log" >&2
  exit 65
fi
/bin/cat "$pkgbuild_raw_log"
if [[ -n "$pkgbuild_permission_lines" ]]; then
  echo "pkgbuild: classified $known_pkgbuild_permission_lines non-fatal BOM AppleDouble com.apple.provenance write diagnostics; all lines are retained above and in $pkgbuild_raw_log"
fi

publish_completed_package "$staged_package_path" "$package_path" || exit $?

published_app="$output_root/IPXease.app"
if [[ -e "$published_app" || -L "$published_app" ]]; then
  /bin/mv "$published_app" "$output_root/backups/IPXease-${timestamp}.app"
fi
/usr/bin/ditto --norsrc --noextattr "$archived_app" "$published_app"
/usr/bin/ditto --norsrc --noextattr "$pair_manifest" "$output_root/peer-pair.plist"

echo "Local app preflight: $published_app"
echo "Local package (unsigned; admin approval required): $package_path"
echo "Application arm64 CDHash: $application_arm64_cdhash"
echo "Application x86_64 CDHash: $application_x86_64_cdhash"
echo "Helper arm64 CDHash: $helper_arm64_cdhash"
echo "Helper x86_64 CDHash: $helper_x86_64_cdhash"
echo "No Developer ID, notarization, Gatekeeper, or physical PXE qualification is claimed."
