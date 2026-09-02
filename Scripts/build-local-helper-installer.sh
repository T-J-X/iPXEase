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
  for architecture in "${architecture_list[@]}"; do
    "$lipo_bin" -verify_arch "$architecture" "$path" >/dev/null 2>&1 || {
      echo "The local-helper lane requires a universal payload ($architectures): $path" >&2
      /usr/bin/file "$path" >&2 || true
      exit 65
    }
  done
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
require_file "$project_root/Resources/Helper/dev.pxestudio.daemon.plist"
require_file "$project_root/Resources/Helper/dev.pxestudio.daemon.local.plist"
require_file "$project_root/Scripts/verify-production-app-content.sh"
require_file "$project_root/Scripts/verify-third-party-licenses.sh"
require_file "$project_root/Scripts/Installer/preinstall"
require_file "$project_root/Scripts/LocalInstaller/postinstall"
require_file "$project_root/Scripts/LocalInstaller/components.plist"
"$project_root/Scripts/verify-third-party-licenses.sh" \
  "$project_root/Resources/App/ThirdParty"

for forbidden in SIGN_IDENTITY TEAM_ID INSTALLER_SIGN_IDENTITY; do
  [[ -z "${(P)forbidden:-}" ]] || { echo "$forbidden is not accepted by the local-helper lane." >&2; exit 64; }
done
[[ "$build_number" =~ '^[1-9][0-9]*$' ]] || { echo "BUILD_NUMBER must be a positive integer." >&2; exit 64; }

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
cleanup() {
  case "$staging_root" in
    /private/tmp/pxease-local-helper.*)
      if [[ -d "$staging_root" && ! -L "$staging_root" &&
            "$(/usr/bin/stat -f '%d:%i:%u:%Lp' "$staging_root" 2>/dev/null || true)" == "$staging_identity" ]]; then
        /bin/rm -rf -- "$staging_root"
      else
        echo "Refusing to remove replaced local-helper staging path: $staging_root" >&2
      fi
      ;;
    *) echo "Refusing to remove unexpected staging path: $staging_root" >&2;;
  esac
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

temporary_archive="$staging_root/PXEStudio.xcarchive"
derived_data="$staging_root/DerivedData"
archived_app="$temporary_archive/Products/Applications/PXE Studio.app"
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
  -project "$project_root/PXEStudio.xcodeproj" -scheme "PXE Studio" \
  -configuration "$configuration" -archivePath "$temporary_archive" \
  -derivedDataPath "$derived_data" SKIP_INSTALL=NO ARCHS="$architectures" \
  ONLY_ACTIVE_ARCH=NO MACOSX_DEPLOYMENT_TARGET=26.0 \
  MARKETING_VERSION="$marketing_version" CURRENT_PROJECT_VERSION="$build_number" \
  CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY=- AD_HOC_CODE_SIGNING_ALLOWED=YES DEVELOPMENT_TEAM=

for artifact in \
  "$archived_app/Contents/MacOS/PXE Studio" \
  "$archived_app/Contents/Library/LaunchServices/PXEStudioDaemon" \
  "$archived_app/Contents/Library/LaunchServices/PXEHTTPServer"; do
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
require_file "$archived_app/Contents/Library/LaunchDaemons/dev.pxestudio.daemon.plist"
require_file "$archived_app/Contents/Resources/ThirdParty/manifest.json"
qualification_root="$archived_app/Contents/Resources/QualificationBundle"
for qualification_file in \
  README.md \
  SOURCE_IDENTITY \
  SHA256SUMS \
  Scripts/cleanup-stale-q0-transactions.sh \
  Scripts/q0-capture-process-pids.sh \
  Scripts/run-phase0-evidence.sh \
  Scripts/run-q0-product-transaction.sh \
  Scripts/run-pass07-windows-diagnostic-smb-build95.sh \
  Scripts/run-pass07-windows-attended-smb-build95.sh \
  Scripts/run-pass07-windows-unattended-smb-build95.sh \
  Scripts/run-pass10-windows-attended-smb-build115.sh \
  Scripts/run-pass10-windows-unattended-smb-build115.sh \
  Scripts/run-pass10-windows-attended-smb-build116.sh \
  Scripts/run-pass10-windows-unattended-smb-build116.sh \
  Scripts/validate-runtime-manifest.swift \
  Sources/PXECore/MiniTFTPPayloadManifest.swift \
  Sources/PXEServiceKit/MiniTFTP.swift \
  Sources/PXEStudioApp/InProcessStudioService.swift; do
  require_file "$qualification_root/$qualification_file"
done
(
  cd "$qualification_root"
  /usr/bin/shasum -a 256 --check SHA256SUMS
)
qualification_source_commit="$(/usr/bin/awk -F= '$1 == "commit" { print $2; exit }' "$qualification_root/SOURCE_IDENTITY")"
qualification_source_tree="$(/usr/bin/awk -F= '$1 == "tree" { print $2; exit }' "$qualification_root/SOURCE_IDENTITY")"
[[ "$qualification_source_commit" == "$(/usr/bin/git -C "$project_root" rev-parse HEAD)" ]] || {
  echo "The bundled qualification source commit does not match the package source." >&2
  exit 65
}
[[ "$qualification_source_tree" == "$(/usr/bin/git -C "$project_root" rev-parse HEAD^{tree})" ]] || {
  echo "The bundled qualification source tree does not match the package source." >&2
  exit 65
}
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

# This exception is local-only. Fixed rpaths, root ownership, and the exact
# per-build pair manifest keep the framework graph inside the sealed app;
# Developer ID entitlements and release scripts never receive this exception.
# Xcode archives can retain read-only code/resource files. Every local
# ad-hoc re-sign below writes a fresh CodeResources seal; make the staging
# copy owner-writable first so the signing commands cannot emit a misleading
# permission diagnostic while still returning success.
/usr/bin/find -P "$archived_app" -exec /bin/chmod u+rwX {} +

/usr/bin/codesign --force --sign - --timestamp=none --options runtime \
  --identifier dev.pxestudio.daemon \
  --entitlements "$project_root/Resources/Helper/PXEStudioDaemonLocalAdHoc.entitlements" \
  "$archived_app/Contents/Library/LaunchServices/PXEStudioDaemon"
/usr/bin/codesign --force --sign - --timestamp=none --options runtime \
  --identifier dev.pxestudio.http \
  --entitlements "$project_root/Resources/Helper/PXEStudioDaemonLocalAdHoc.entitlements" \
  "$archived_app/Contents/Library/LaunchServices/PXEHTTPServer"
/usr/bin/codesign --force --sign - --timestamp=none --options runtime \
  --identifier dev.pxestudio.dnsmasq \
  "$archived_app/Contents/Resources/ThirdParty/dnsmasq"

signed_dnsmasq_sha="$(/usr/bin/shasum -a 256 "$archived_app/Contents/Resources/ThirdParty/dnsmasq" | /usr/bin/awk '{print $1}')"
/usr/bin/plutil -replace components.dnsmasq.binarySHA256 -string "$signed_dnsmasq_sha" \
  "$archived_app/Contents/Resources/ThirdParty/manifest.json"
/usr/bin/swift "$project_root/Scripts/validate-runtime-manifest.swift" \
  --check --root "$archived_app/Contents/Resources/ThirdParty"
/usr/bin/codesign --force --sign - --timestamp=none --options runtime \
  --identifier dev.pxestudio.app \
  --entitlements "$project_root/Resources/App/PXEStudioLocalAdHoc.entitlements" \
  "$archived_app"

/usr/bin/codesign --verify --deep --strict --all-architectures "$archived_app"
verify_local_signature "$archived_app" dev.pxestudio.app
verify_local_signature "$archived_app/Contents/Library/LaunchServices/PXEStudioDaemon" dev.pxestudio.daemon
verify_local_signature "$archived_app/Contents/Library/LaunchServices/PXEHTTPServer" dev.pxestudio.http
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
/usr/bin/ditto --norsrc --noextattr "$archived_app" "$payload_root/Applications/PXE Studio.app"
/usr/bin/ditto --norsrc --noextattr "$pair_manifest" "$payload_root/Library/Application Support/PXEase/peer-pair.plist"
/usr/bin/ditto --norsrc --noextattr \
  "$project_root/Resources/Helper/dev.pxestudio.daemon.local.plist" \
  "$payload_root/Library/LaunchDaemons/dev.pxestudio.daemon.plist"
# pkgbuild writes package metadata while walking the private payload. Xcode's
# sealed archive can carry read-only nested CodeResources and resource files;
# normalize only this disposable payload staging tree before that walk so
# pkgbuild cannot emit misleading write diagnostics. The exact protected
# manifest and launch plist modes are restored immediately below.
/usr/bin/find -P "$payload_root" -exec /bin/chmod u+rwX {} +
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
/usr/bin/ditto "$project_root/Scripts/Installer/preinstall" "$package_scripts/preinstall"
/usr/bin/ditto "$project_root/Scripts/LocalInstaller/postinstall" "$package_scripts/postinstall"
/bin/chmod 0755 "$package_scripts/preinstall" "$package_scripts/postinstall"
package_path="$output_root/PXEStudio-local-helper-${marketing_version}-${build_number}-${timestamp}.pkg"
pkgbuild_raw_log="$output_root/pkgbuild-${timestamp}.raw.log"
set +e
/usr/bin/pkgbuild --root "$payload_root" --install-location / --ownership recommended \
  --identifier dev.pxestudio.local-helper.component --version "$build_number" \
  --component-plist "$project_root/Scripts/LocalInstaller/components.plist" \
  --filter '(^|/)[.]_.*$' --filter '(^|/)[.]DS_Store$' \
  --filter '(^|/)(CVS|[.]svn)(/|$)' \
  --scripts "$package_scripts" "$package_path" >"$pkgbuild_raw_log" 2>&1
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

published_app="$output_root/PXE Studio.app"
if [[ -e "$published_app" || -L "$published_app" ]]; then
  /bin/mv "$published_app" "$output_root/backups/PXE Studio-${timestamp}.app"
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
