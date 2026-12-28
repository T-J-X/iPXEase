#!/bin/zsh
set -euo pipefail

# IPXease is an Xcode application, not a hand-assembled SwiftPM bundle.
# Xcode is responsible for compiling the asset catalog, embedding Sparkle,
# copying resources, and producing an archive with the expected macOS layout.

project_root="${0:A:h:h}"
release_security="$project_root/Scripts/release-security.sh"
if [[ ! -f "$release_security" ]]; then
  echo "Release identity helper is missing: $release_security" >&2
  exit 66
fi
source "$release_security"
output_root="${OUTPUT_ROOT:-$project_root/dist}"
configuration="${CONFIGURATION:-Release}"
architectures="${ARCHS:-arm64 x86_64}"
marketing_version="${MARKETING_VERSION:-0.1.0}"
build_number="${BUILD_NUMBER:-1}"
source "$project_root/Scripts/distribution-config.zsh"
ipxease_require_build_number "$build_number"
release_channel="${RELEASE_CHANNEL:-Stable}"
sign_identity="${SIGN_IDENTITY:-}"
team_id="${TEAM_ID:-}"
sparkle_feed_url="${SPARKLE_FEED_URL:-}"
sparkle_public_key="${SPARKLE_PUBLIC_ED_KEY:-}"
# Reject incomplete signing inputs before discovering tools or loading model assets.
if [[ -n "$sign_identity" && (-z "$sparkle_feed_url" || -z "$sparkle_public_key") ]]; then
  echo "Signed release builds require SPARKLE_FEED_URL and SPARKLE_PUBLIC_ED_KEY." >&2
  exit 64
fi
timestamp="$(/bin/date -u +%Y%m%dT%H%M%SZ)"

toolchain_root="${DEVELOPER_DIR:-}"
if [[ -z "$toolchain_root" ]]; then
  if command -v /usr/bin/xcode-select >/dev/null 2>&1; then
    toolchain_root="$(/usr/bin/xcode-select -p 2>/dev/null || true)"
  fi
fi
[[ -n "$toolchain_root" ]] || {
  echo "No selected Xcode developer directory. Set DEVELOPER_DIR or run xcode-select first." >&2
  exit 69
}
xcodebuild_bin="${toolchain_root}/usr/bin/xcodebuild"
lipo_bin="${toolchain_root}/Toolchains/XcodeDefault.xctoolchain/usr/bin/lipo"
otool_bin="${toolchain_root}/Toolchains/XcodeDefault.xctoolchain/usr/bin/otool"

if [[ ! -x "$lipo_bin" ]]; then
  lipo_bin="/usr/bin/lipo"
fi
if [[ ! -x "$otool_bin" ]]; then
  otool_bin="/usr/bin/otool"
fi

require_command() {
  local command_name="$1"
  if [[ "$command_name" == /* ]]; then
    if [[ ! -x "$command_name" ]]; then
      echo "Required command not found: $command_name" >&2
      exit 69
    fi
  elif ! command -v "$command_name" >/dev/null 2>&1; then
    echo "Required command not found: $command_name" >&2
    exit 69
  fi
}

require_file() {
  if [[ ! -f "$1" ]]; then
    echo "Required build input is missing: $1" >&2
    exit 66
  fi
}

verify_architectures() {
  local binary="$1"
  local architecture actual_architectures
  actual_architectures="$("$lipo_bin" -archs "$binary")" || {
    echo "Cannot inspect architecture slices in $binary" >&2
    exit 65
  }
  for architecture in ${(z)architectures}; do
    if [[ " ${(z)actual_architectures} " != *" $architecture "* ]]; then
      echo "Missing $architecture slice in $binary (found: $actual_architectures)" >&2
      /usr/bin/file "$binary" >&2 || true
      exit 65
    fi
  done
}

verify_helper_linkage() {
  local helper="$1"
  local load_commands
  local launch_output

  load_commands="$($otool_bin -l "$helper")"
  if [[ "$load_commands" != *'path @executable_path/../../Frameworks'* ]]; then
    echo "Helper is missing the app-relative framework rpath: $helper" >&2
    exit 65
  fi
  if ! launch_output="$("$helper" --help 2>&1)"; then
    echo "$helper could not launch safely from its assembled app location." >&2
    echo "$launch_output" >&2
    exit 65
  fi
}

# Never accept a digest from the caller's environment. The signed value is
# populated only after the source and the unsigned archive have been checked.
signed_dnsmasq_sha=""
verify_embedded_runtime_hashes() {
  local -a arguments
  arguments=(--staged-root "$1/Contents/Resources/ThirdParty")
  if [[ -n "$signed_dnsmasq_sha" ]]; then
    arguments+=(--signed-dnsmasq-sha256 "$signed_dnsmasq_sha")
  fi
  /usr/bin/python3 "$project_root/Scripts/verify-runtime-inputs.py" "${arguments[@]}"
}

validate_update_configuration() {
  local decoded_size
  if [[ ! "$release_channel" =~ '^[A-Za-z0-9._-]+$' ]]; then
    echo "RELEASE_CHANNEL must match a supported update channel. Use letters, digits, dots, hyphens or underscores." >&2
    exit 64
  fi
  if [[ "$sparkle_feed_url" != https://?* ||
        "$sparkle_feed_url" == https://[:/]* ||
        "$sparkle_feed_url" == https://\[\]* ||
        "$sparkle_feed_url" == *[\@\?\#]* ||
        "$sparkle_feed_url" == *[[:space:]]* ]]; then
    echo "SPARKLE_FEED_URL must be an HTTPS URL with a host and no credentials, query parameters, fragment or whitespace." >&2
    exit 64
  fi
  if ! decoded_size="$(printf '%s' "$sparkle_public_key" | /usr/bin/base64 -D 2>/dev/null | /usr/bin/wc -c | /usr/bin/tr -d ' ')"; then
    echo "SPARKLE_PUBLIC_ED_KEY is not valid base64." >&2
    exit 64
  fi
  if [[ "$decoded_size" != 32 ]]; then
    echo "SPARKLE_PUBLIC_ED_KEY must decode to exactly 32 bytes." >&2
    exit 64
  fi
}

require_command xcodegen
require_command "$xcodebuild_bin"
require_command codesign
require_file "$project_root/project.yml"
require_file "$project_root/Resources/App/Info.plist"
require_file "$project_root/Resources/App/PXEStudio.entitlements"
require_file "$project_root/Resources/Helper/PXEStudioDaemon.entitlements"
require_file "$project_root/Resources/Helper/dev.pxestudio.daemon.plist"
require_file "$project_root/Resources/App/ThirdParty/manifest.json"
require_file "$project_root/THIRD_PARTY_NOTICES.md"
require_file "$project_root/Scripts/verify-third-party-licenses.sh"
require_file "$project_root/Scripts/verify-local-model.py"
/usr/bin/python3 "$project_root/Scripts/verify-local-model.py" --source-root "$project_root"
"$project_root/Scripts/verify-third-party-licenses.sh" \
  "$project_root/Resources/App/ThirdParty"

if [[ -n "$sign_identity" ]]; then
  pxe_require_team_id "$team_id"
fi
if [[ -n "$sparkle_feed_url" || -n "$sparkle_public_key" ]]; then
  if [[ -z "$sparkle_feed_url" || -z "$sparkle_public_key" ]]; then
    echo "SPARKLE_FEED_URL and SPARKLE_PUBLIC_ED_KEY must be supplied together." >&2
    exit 64
  fi
  validate_update_configuration
fi

/usr/bin/python3 "$project_root/Scripts/verify-runtime-inputs.py"
/bin/mkdir -p "$output_root" "$output_root/archives" "$output_root/backups"
staging_root="$(/usr/bin/mktemp -d "$output_root/.pxestudio-build.XXXXXX")"

cleanup() {
  # Only the mktemp directory created immediately above is ever removed.
  case "$staging_root" in
    "$output_root"/.pxestudio-build.*)
      /bin/rm -rf -- "$staging_root"
      ;;
    *)
      echo "Refusing to remove unexpected staging path: $staging_root" >&2
      ;;
  esac
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

temporary_archive="$staging_root/IPXease.xcarchive"
derived_data="${XCODE_DERIVED_DATA_PATH:-$staging_root/DerivedData}"
[[ "$derived_data" == /* ]] || { echo "XCODE_DERIVED_DATA_PATH must be absolute." >&2; exit 64; }
published_archive="$output_root/archives/IPXease-${marketing_version}-${build_number}-${timestamp}-$$.xcarchive"
published_app="$output_root/IPXease.app"
staged_app="$staging_root/IPXease.app"

cd "$project_root"
env "DEVELOPER_DIR=$toolchain_root" "SYSTEM_DEVELOPER_DIR=$toolchain_root" \
  xcodegen generate --spec "$project_root/project.yml"
env "DEVELOPER_DIR=$toolchain_root" "SYSTEM_DEVELOPER_DIR=$toolchain_root" \
  "$xcodebuild_bin" \
  -project "$project_root/PXEStudio.xcodeproj" \
  -scheme "IPXease" \
  -resolvePackageDependencies

build_settings=(
  "ARCHS=$architectures"
  "ONLY_ACTIVE_ARCH=NO"
  "MACOSX_DEPLOYMENT_TARGET=26.0"
  "MARKETING_VERSION=$marketing_version"
  "CURRENT_PROJECT_VERSION=$build_number"
  "PXE_STUDIO_RELEASE_CHANNEL=$release_channel"
  "PXE_STUDIO_SPARKLE_FEED_URL=$sparkle_feed_url"
  "PXE_STUDIO_SPARKLE_PUBLIC_ED_KEY=$sparkle_public_key"
)

if [[ -n "$sign_identity" ]]; then
  build_settings+=(
    "CODE_SIGNING_ALLOWED=YES"
    "CODE_SIGNING_REQUIRED=YES"
    "CODE_SIGN_STYLE=Manual"
    "CODE_SIGN_IDENTITY=$sign_identity"
    "PROVISIONING_PROFILE_SPECIFIER="
  )
  if [[ -n "$team_id" ]]; then
    build_settings+=("DEVELOPMENT_TEAM=$team_id")
  fi
else
  build_settings+=(
    "CODE_SIGNING_ALLOWED=NO"
    "CODE_SIGNING_REQUIRED=NO"
    "AD_HOC_CODE_SIGNING_ALLOWED=NO"
  )
fi

archive_app() {
  env "DEVELOPER_DIR=$toolchain_root" "SYSTEM_DEVELOPER_DIR=$toolchain_root" \
    "$xcodebuild_bin" archive \
    -project "$project_root/PXEStudio.xcodeproj" \
    -scheme "IPXease" \
    -configuration "$configuration" \
    -archivePath "$temporary_archive" \
    -derivedDataPath "$derived_data" \
    "${build_settings[@]}"
}

if ! archive_app; then
  if [[ "${IPXEASE_REQUIRE_UNIVERSAL:-0}" == 1 ]]; then
    echo "This release requires a universal archive. No arm64-only fallback is permitted." >&2
    exit 65
  fi
  # Xcode 27 beta can select arm64-only Swift compatibility libraries while
  # resolving a universal archive. Preserve the universal lane when it works,
  # but make the supported Apple-silicon fallback explicit and reproducible.
  if [[ "$architectures" == *arm64* && "$architectures" == *x86_64* ]]; then
    echo "Universal archive failed; retrying the supported arm64 archive lane." >&2
    case "$temporary_archive" in
      "$staging_root"/*) /bin/rm -rf -- "$temporary_archive" ;;
      *) echo "Refusing to remove an unexpected archive path: $temporary_archive" >&2; exit 65 ;;
    esac
    architectures="arm64"
    build_settings[1]="ARCHS=$architectures"
    build_settings[2]="ONLY_ACTIVE_ARCH=YES"
    archive_app
  else
    exit 65
  fi
fi

archived_app="$temporary_archive/Products/Applications/IPXease.app"
require_file "$archived_app/Contents/MacOS/IPXease"
require_file "$archived_app/Contents/MacOS/IPXeaseLocalTestSupervisor"
require_file "$archived_app/Contents/Library/LaunchServices/PXEStudioDaemon"
require_file "$archived_app/Contents/Library/LaunchServices/PXEHTTPServer"
require_file "$archived_app/Contents/Library/LaunchServices/PXELocalModelRunner"
require_file "$archived_app/Contents/Frameworks/llama.framework/Versions/A/llama"
require_file "$archived_app/Contents/Library/LaunchDaemons/dev.pxestudio.daemon.plist"
require_file "$archived_app/Contents/Resources/Assets.car"
require_file "$archived_app/Contents/Resources/ThirdParty/manifest.json"
verify_embedded_runtime_hashes "$archived_app"
require_file "$archived_app/Contents/Resources/ThirdParty/dnsmasq"
require_file "$archived_app/Contents/Frameworks/Sparkle.framework/Versions/B/Sparkle"
require_file "$archived_app/Contents/Frameworks/PXECore.framework/Versions/A/PXECore"
require_file "$archived_app/Contents/Frameworks/PXEServiceKit.framework/Versions/A/PXEServiceKit"
"$project_root/Scripts/verify-production-app-content.sh" "$archived_app"

# Keep notices beside the payload they describe. This happens before the final
# app signature so the notice is covered by the outer bundle seal.
/usr/bin/ditto "$project_root/THIRD_PARTY_NOTICES.md" \
  "$archived_app/Contents/Resources/ThirdParty/THIRD_PARTY_NOTICES.md"
"$project_root/Scripts/verify-third-party-licenses.sh" \
  "$archived_app/Contents/Resources/ThirdParty"

verify_architectures "$archived_app/Contents/MacOS/IPXease"
verify_architectures "$archived_app/Contents/MacOS/IPXeaseLocalTestSupervisor"
verify_architectures "$archived_app/Contents/Library/LaunchServices/PXEStudioDaemon"
verify_architectures "$archived_app/Contents/Library/LaunchServices/PXEHTTPServer"
verify_architectures "$archived_app/Contents/Library/LaunchServices/PXELocalModelRunner"
verify_architectures "$archived_app/Contents/Frameworks/llama.framework/Versions/A/llama"
verify_architectures "$archived_app/Contents/Resources/ThirdParty/dnsmasq"
verify_architectures "$archived_app/Contents/Frameworks/Sparkle.framework/Versions/B/Sparkle"
verify_architectures "$archived_app/Contents/Frameworks/PXECore.framework/Versions/A/PXECore"
verify_architectures "$archived_app/Contents/Frameworks/PXEServiceKit.framework/Versions/A/PXEServiceKit"
verify_helper_linkage "$archived_app/Contents/Library/LaunchServices/PXEStudioDaemon"
verify_helper_linkage "$archived_app/Contents/Library/LaunchServices/PXEHTTPServer"

# Bind the archived strings to the names used for the app, source offer and updates.
# The final marker keeps command substitution from stripping a trailing newline.
require_archived_string() {
  local key="$1" expected="$2" actual
  if ! actual="$(/usr/bin/plutil -extract "$key" raw -expect string -n -o - \
      "$archived_app/Contents/Info.plist" && print -rn -- .)" ||
      [[ "$actual" != "${expected}." ]]; then
    echo "The archived $key does not match the requested IPXease build settings." >&2
    exit 65
  fi
}
require_archived_string CFBundleShortVersionString "$marketing_version"
require_archived_string CFBundleVersion "$build_number"
require_archived_string PXEaseReleaseChannel "$release_channel"
require_archived_string PXEStudioReleaseChannel "$release_channel"
require_archived_string SUFeedURL "$sparkle_feed_url"
require_archived_string SUPublicEDKey "$sparkle_public_key"

if [[ -n "$sign_identity" ]]; then
  required_licenses=(
    "$archived_app/Contents/Resources/ThirdParty/licenses/dnsmasq-COPYING"
    "$archived_app/Contents/Resources/ThirdParty/licenses/dnsmasq-COPYING-v3"
    "$archived_app/Contents/Resources/ThirdParty/licenses/ipxe-COPYING.GPLv2"
    "$archived_app/Contents/Resources/ThirdParty/licenses/wimboot-LICENSE.txt"
    "$archived_app/Contents/Resources/ThirdParty/licenses/swift-nio-LICENSE.txt"
    "$archived_app/Contents/Resources/ThirdParty/licenses/sparkle-LICENSE"
  )
  for license_file in "${required_licenses[@]}"; do
    require_file "$license_file"
  done

  # The post-build phase embeds the helper after its target has been built.
  # Re-sign the copied helper with its final identifier and entitlements, then
  # sign the other nested Mach-O payloads before sealing the outer app.
  /usr/bin/codesign --force --timestamp --options runtime \
    --identifier dev.pxestudio.daemon \
    --entitlements "$project_root/Resources/Helper/PXEStudioDaemon.entitlements" \
    --sign "$sign_identity" \
    "$archived_app/Contents/Library/LaunchServices/PXEStudioDaemon"
  /usr/bin/codesign --force --timestamp --options runtime \
    --identifier dev.pxestudio.http \
    --sign "$sign_identity" \
    "$archived_app/Contents/Library/LaunchServices/PXEHTTPServer"
  /usr/bin/codesign --force --timestamp --options runtime \
    --identifier dev.pxestudio.local-test-supervisor --sign "$sign_identity" \
    "$archived_app/Contents/MacOS/IPXeaseLocalTestSupervisor"
  # The upstream XCFramework carries only a linker-generated ad-hoc signature.
  # Sign its one embedded macOS framework before the unprivileged runner and
  # outer app; the public lane grants no library-validation exception.
  /usr/bin/codesign --force --timestamp --options runtime \
    --identifier org.ggml.llama --sign "$sign_identity" \
    "$archived_app/Contents/Frameworks/llama.framework"
  /usr/bin/codesign --force --timestamp --options runtime \
    --identifier dev.pxestudio.localmodelrunner --sign "$sign_identity" \
    "$archived_app/Contents/Library/LaunchServices/PXELocalModelRunner"
  /usr/bin/codesign --force --timestamp --options runtime \
    --identifier dev.pxestudio.dnsmasq \
    --sign "$sign_identity" \
    "$archived_app/Contents/Resources/ThirdParty/dnsmasq"

  # The repository manifest pins the reproducible, unsigned build input. A
  # Developer ID signature (especially its secure timestamp) changes Mach-O
  # bytes, so the sealed app must record the digest of the exact signed payload
  # that BundledComponentLocator will verify at runtime.
  signed_dnsmasq_sha="$(/usr/bin/shasum -a 256 \
    "$archived_app/Contents/Resources/ThirdParty/dnsmasq" | /usr/bin/awk '{print $1}')"
  /usr/bin/plutil -replace components.dnsmasq.binarySHA256 \
    -string "$signed_dnsmasq_sha" \
    "$archived_app/Contents/Resources/ThirdParty/manifest.json"
  /usr/bin/swift "$project_root/Scripts/validate-runtime-manifest.swift" \
    --check --root "$archived_app/Contents/Resources/ThirdParty"
  verify_embedded_runtime_hashes "$archived_app"
  /usr/bin/codesign --verify --strict --verbose=2 \
    "$archived_app/Contents/Resources/ThirdParty/dnsmasq"
  "$archived_app/Contents/Resources/ThirdParty/dnsmasq" --version >/dev/null

  /usr/bin/codesign --force --timestamp --options runtime \
    --entitlements "$project_root/Resources/App/PXEStudio.entitlements" \
    --sign "$sign_identity" \
    "$archived_app"
  pxe_verify_app_identity "$archived_app" "$team_id" false "" false
  /usr/bin/python3 "$project_root/Scripts/verify-local-model.py" \
    --app "$archived_app" --signed --smoke
  verify_embedded_runtime_hashes "$archived_app"

  require_file "$project_root/Scripts/fetch-source-offer.sh"
  echo "Preparing the GPL corresponding-source artifact for the sealed runtime"
  MARKETING_VERSION="$marketing_version" \
    OUTPUT_ROOT="$output_root/source-offer" \
    RUNTIME_MANIFEST_PATH="$archived_app/Contents/Resources/ThirdParty/manifest.json" \
    "$project_root/Scripts/fetch-source-offer.sh"
else
  /usr/bin/swift "$project_root/Scripts/validate-runtime-manifest.swift" \
    --check --root "$archived_app/Contents/Resources/ThirdParty"
  verify_embedded_runtime_hashes "$archived_app"
  /usr/bin/python3 "$project_root/Scripts/verify-local-model.py" \
    --app "$archived_app" --smoke
  echo "Built an unsigned local archive. Helper registration and notarization require SIGN_IDENTITY." >&2
fi

/usr/bin/ditto "$archived_app" "$staged_app"
/bin/mv "$temporary_archive" "$published_archive"

if [[ -e "$published_app" ]]; then
  backup_app="$output_root/backups/IPXease-${timestamp}-$$.app"
  /bin/mv "$published_app" "$backup_app"
  echo "Previous app preserved at: $backup_app"
fi
/bin/mv "$staged_app" "$published_app"

echo "App: $published_app"
echo "Archive: $published_archive"
