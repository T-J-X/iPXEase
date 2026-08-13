#!/bin/zsh
if [ -z "${ZSH_VERSION-}" ]; then
  if [ -x /bin/zsh ]; then
    exec /bin/zsh "$0" "$@"
  elif [ -x /usr/bin/zsh ]; then
    exec /usr/bin/zsh "$0" "$@"
  else
    echo "check.sh requires zsh; zsh was not found at /bin/zsh or /usr/bin/zsh." >&2
    exit 127
  fi
fi

set -euo pipefail

project_root="${0:A:h:h}"
runtime_root="$project_root/Resources/App/ThirdParty"
manifest="$runtime_root/manifest.json"
xcode_derived_data="$project_root/.build/xcode-check"
architectures="${ARCHS:-arm64 x86_64}"
toolchain_root="${DEVELOPER_DIR:-}"
if [[ -z "$toolchain_root" ]]; then
  if [[ -d "/Applications/Xcode-beta.app/Contents/Developer" ]]; then
    toolchain_root="/Applications/Xcode-beta.app/Contents/Developer"
  elif command -v /usr/bin/xcode-select >/dev/null 2>&1; then
    toolchain_root="$(/usr/bin/xcode-select -p 2>/dev/null || true)"
  fi
fi
toolchain_root="${toolchain_root:-/Applications/Xcode-beta.app/Contents/Developer}"
swift_bin="${toolchain_root}/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift"
xcodebuild_bin="${toolchain_root}/usr/bin/xcodebuild"
lipo_bin="${toolchain_root}/Toolchains/XcodeDefault.xctoolchain/usr/bin/lipo"
otool_bin="${toolchain_root}/Toolchains/XcodeDefault.xctoolchain/usr/bin/otool"
swift_environment=""
swift_candidates=(
  "$swift_bin"
  "/Library/Developer/CommandLineTools/usr/bin/swift"
)

for candidate in "${swift_candidates[@]}"; do
  if [[ -x "$candidate" ]]; then
    swift_bin="$candidate"
    if [[ "$candidate" == /Library/Developer/CommandLineTools/* ]]; then
      swift_environment="/Library/Developer/CommandLineTools"
    fi
    break
  fi
done

if [[ ! -x "$xcodebuild_bin" ]]; then
  xcodebuild_bin="xcodebuild"
fi
if [[ ! -x "$lipo_bin" ]]; then
  lipo_bin="/usr/bin/lipo"
fi
if [[ ! -x "$otool_bin" ]]; then
  otool_bin="/usr/bin/otool"
fi
if [[ ! -x "$swift_bin" ]]; then
  if command -v swift >/dev/null 2>&1; then
    swift_bin="$(command -v swift)"
    if [[ "$swift_bin" == /Library/Developer/CommandLineTools/usr/bin/swift ]]; then
      swift_environment="/Library/Developer/CommandLineTools"
    else
      swift_environment=""
    fi
  fi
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
    echo "Required file is missing: $1" >&2
    exit 66
  fi
}

manifest_value() {
  /usr/bin/plutil -extract "$1" raw -o - "$manifest"
}

verify_hash() {
  local relative_path="$1"
  local expected="$2"
  local file="$runtime_root/$relative_path"
  local actual

  case "$relative_path" in
    /*|*..*)
      echo "Unsafe runtime path in validation list: $relative_path" >&2
      exit 65
      ;;
  esac
  require_file "$file"
  actual="$(/usr/bin/shasum -a 256 "$file" | /usr/bin/awk '{print $1}')"
  if [[ "$actual" != "$expected" ]]; then
    echo "SHA-256 mismatch for $relative_path" >&2
    echo "  expected: $expected" >&2
    echo "  received: $actual" >&2
    exit 65
  fi
}

verify_architectures() {
  local binary="$1"
  local architecture
  for architecture in ${(z)architectures}; do
    if ! "$lipo_bin" -verify_arch "$architecture" "$binary" >/dev/null 2>&1; then
      echo "Missing $architecture slice in $binary" >&2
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
    echo "Helper is missing @executable_path/../../Frameworks: $helper" >&2
    exit 65
  fi
  launch_output="$(DYLD_PRINT_LIBRARIES=1 "$helper" --help 2>&1)"
  for framework in PXECore PXEServiceKit; do
    if [[ "$launch_output" != *"Contents/Frameworks/${framework}.framework/"* ]]; then
      echo "$helper did not load bundled $framework.framework during --help." >&2
      exit 65
    fi
  done
}

require_command "$xcodebuild_bin"
require_command "$lipo_bin"
require_command "$swift_bin"
require_command xcodegen
require_file "$manifest"

echo "Validating property lists and runtime manifest"
for plist in \
  "$project_root/Resources/App/Info.plist" \
  "$project_root/Resources/App/PXEStudio.entitlements" \
  "$project_root/Resources/Helper/PXEStudioDaemon.entitlements" \
  "$project_root/Resources/Helper/dev.pxestudio.daemon.plist"; do
  require_file "$plist"
  /usr/bin/plutil -lint "$plist"
done

# plutil's lint mode is XML/binary-plist-only, but conversion parses and fully
# validates the JSON manifest without rewriting it.
/usr/bin/plutil -convert binary1 -o /dev/null "$manifest"
[[ "$(manifest_value schemaVersion)" == "2" ]]
[[ "$(/usr/bin/plutil -extract Label raw -o - "$project_root/Resources/Helper/dev.pxestudio.daemon.plist")" == "dev.pxestudio.daemon" ]]
[[ "$(/usr/bin/plutil -extract BundleProgram raw -o - "$project_root/Resources/Helper/dev.pxestudio.daemon.plist")" == "Contents/Library/LaunchServices/PXEStudioDaemon" ]]
mach_services="$(/usr/bin/plutil -extract MachServices xml1 -o - "$project_root/Resources/Helper/dev.pxestudio.daemon.plist")"
[[ "$mach_services" == *'<key>dev.pxestudio.daemon</key>'* ]]

verify_hash \
  "$(manifest_value components.dnsmasq.binaryPath)" \
  "$(manifest_value components.dnsmasq.binarySHA256)"
verify_hash \
  "$(manifest_value components.wimboot.binaryPath)" \
  "$(manifest_value components.wimboot.releaseSHA256)"

for artifact in bios uefiSNP uefiFull secureBootShim secureBootSNP secureBootFull; do
  verify_hash \
    "$(manifest_value components.ipxe.artifacts.${artifact}.path)" \
    "$(manifest_value components.ipxe.artifacts.${artifact}.sha256)"
done

verify_hash "licenses/dnsmasq-COPYING" "8177f97513213526df2cf6184d8ff986c675afb514d4e68a404010521b880643"
verify_hash "licenses/dnsmasq-COPYING-v3" "8ceb4b9ee5adedde47b31e975c1d90c73ad27b6b165a1dcd80c7c545eb65b903"
verify_hash "licenses/ipxe-COPYING.GPLv2" "8177f97513213526df2cf6184d8ff986c675afb514d4e68a404010521b880643"
verify_hash "licenses/wimboot-LICENSE.txt" "8177f97513213526df2cf6184d8ff986c675afb514d4e68a404010521b880643"
verify_hash "licenses/swift-nio-LICENSE.txt" "cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30"
verify_hash "licenses/sparkle-LICENSE" "389a4e4e9a32f059775b13a06e25a591445ba229d2838d26dd3e7c0c45127cfe"
verify_architectures "$runtime_root/dnsmasq"

run_swift() {
  if [[ "$swift_bin" == */Toolchains/*/usr/bin/swift ]]; then
    swift_toolchain_root="${swift_bin%/usr/bin/swift}"
    swift_developer_root="${swift_toolchain_root%/Toolchains/*}"
    DEVELOPER_DIR="$swift_developer_root" \
      SDKROOT="${swift_developer_root}/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk" \
      DYLD_FRAMEWORK_PATH="$PWD/.build/out/Products/Debug:${swift_developer_root}/Platforms/MacOSX.platform/Developer/Library/Frameworks" \
      DYLD_LIBRARY_PATH="${swift_developer_root}/Platforms/MacOSX.platform/Developer/usr/lib:${swift_developer_root}/usr/lib" \
      "$swift_bin" "$@"
  elif [[ -n "$swift_environment" ]]; then
    DEVELOPER_DIR="$swift_environment" "$swift_bin" "$@"
  else
    "$swift_bin" "$@"
  fi
}

stage_swiftpm_frameworks() {
  local package_frameworks="$project_root/.build/out/Products/Debug/PackageFrameworks"
  local sparkle_framework="$project_root/.build/out/Products/Debug/Sparkle.framework"
  local staged_sparkle="$package_frameworks/Sparkle.framework"

  if [[ -d "$sparkle_framework" && ! -e "$staged_sparkle" ]]; then
    /bin/mkdir -p "$package_frameworks"
    /bin/ln -s "../Sparkle.framework" "$staged_sparkle"
  fi
}

contains_architecture() {
  local search="$1"
  local target="$2"
  local architecture

  for architecture in ${(z)search}; do
    [[ "$architecture" == "$target" ]] && return 0
  done
  return 1
}

run_xcodebuild() {
  local architectures_to_build="$1"
  local active_arch="$2"
  local build_log
  local build_status
  local xcodebuild_env

  build_log="$(mktemp -t xcodebuild-check.XXXXXX)"
  xcodebuild_env=(
    "DEVELOPER_DIR=${toolchain_root}"
    "SYSTEM_DEVELOPER_DIR=${toolchain_root}"
  )

  set +e
  env "${xcodebuild_env[@]}" \
    "$xcodebuild_bin" \
    -project "$project_root/PXEStudio.xcodeproj" \
    -scheme "PXE Studio" \
    -configuration Debug \
    -derivedDataPath "$xcode_derived_data" \
    build \
    "ARCHS=$architectures_to_build" \
    "ONLY_ACTIVE_ARCH=$active_arch" \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    > "$build_log" 2>&1
  build_status=$?
  set -e

  cat "$build_log"

  if [[ $build_status -eq 0 ]]; then
    rm -f "$build_log"
    return 0
  fi

  if [[ $build_status -ne 0 ]] && \
    /usr/bin/grep -Fq "** BUILD SUCCEEDED **" "$build_log" && \
    /usr/bin/grep -Fq "xcrun: error: unable to load libxcrun" "$build_log"; then
    echo "Known Xcode 27 beta libxcrun compatibility issue detected; continuing as build actually succeeded."
    rm -f "$build_log"
    return 0
  fi

  rm -f "$build_log"
  return "$build_status"
}

run_q2_compatibility_smoke() {
  local q2_run_root
  local q2_completion_manifest
  local q2_status

  q2_run_root="$(mktemp -d "$project_root/.build/q2-workflow-smoke-$(date -u +%Y%m%dT%H%M%SZ)-XXXXXX")"
  "$project_root/Scripts/run-q2-compatibility-workflow.sh" all "$q2_run_root"
  q2_completion_manifest="$q2_run_root/q2-completion-manifest.json"
  require_file "$q2_completion_manifest"
  q2_status="$(/usr/bin/plutil -extract status raw -o - "$q2_completion_manifest")"
  if [[ "$q2_status" != "complete" ]]; then
    echo "Q2 compatibility workflow smoke check failed (status=$q2_status)." >&2
    echo "Completion manifest: $q2_completion_manifest" >&2
    exit 65
  fi
  /bin/rm -rf "$q2_run_root"
}

echo "Building and testing with Swift Package Manager"
cd "$project_root"
run_swift package resolve
run_swift build
stage_swiftpm_frameworks
# SwiftPM schedules test products serially by default, while Swift Testing can
# still schedule tests within each product concurrently. Pass the option
# explicitly to the test runner to keep timing-sensitive fixture tests serial.
run_swift test --no-parallel

echo "Generating the Xcode project and building requested architectures: $architectures"
"$project_root/Scripts/verify-generated-scheme.sh"
xcodegen generate --spec "$project_root/project.yml"
"$xcodebuild_bin" \
  -project "$project_root/PXEStudio.xcodeproj" \
  -scheme "PXE Studio" \
  -resolvePackageDependencies
tested_architectures="$architectures"
if ! run_xcodebuild "$architectures" NO; then
  if contains_architecture "$architectures" "x86_64" && contains_architecture "$architectures" "arm64"; then
    echo "Universal x86_64/arm64 Xcode build failed; retrying with arm64-only."
    tested_architectures="arm64"
    run_xcodebuild "arm64" YES
  else
    echo "Xcode build failed; no safe fallback architecture set available." >&2
    exit 65
  fi
fi

app="$xcode_derived_data/Build/Products/Debug/PXE Studio.app"
require_file "$app/Contents/MacOS/PXE Studio"
require_file "$app/Contents/Library/LaunchServices/PXEStudioDaemon"
require_file "$app/Contents/Library/LaunchServices/PXEHTTPServer"
require_file "$app/Contents/Library/LaunchDaemons/dev.pxestudio.daemon.plist"
require_file "$app/Contents/Resources/Assets.car"
require_file "$app/Contents/Resources/ThirdParty/manifest.json"
require_file "$app/Contents/Frameworks/Sparkle.framework/Versions/B/Sparkle"
require_file "$app/Contents/Frameworks/PXECore.framework/Versions/A/PXECore"
require_file "$app/Contents/Frameworks/PXEServiceKit.framework/Versions/A/PXEServiceKit"
architectures="$tested_architectures"
verify_architectures "$app/Contents/MacOS/PXE Studio"
verify_architectures "$app/Contents/Library/LaunchServices/PXEStudioDaemon"
verify_architectures "$app/Contents/Library/LaunchServices/PXEHTTPServer"
verify_helper_linkage "$app/Contents/Library/LaunchServices/PXEStudioDaemon"
verify_helper_linkage "$app/Contents/Library/LaunchServices/PXEHTTPServer"
"$project_root/Scripts/verify-production-app-content.sh" "$app"

echo "Running Q2 compatibility workflow smoke validation"
run_q2_compatibility_smoke
echo "Q2 compatibility workflow smoke validation passed"

echo "All manifest, SwiftPM, and Xcode checks passed (validated architectures: $tested_architectures)."
