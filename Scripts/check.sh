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
qualification_third_party_root="$project_root/Resources/Qualification/ThirdParty"
manifest="$runtime_root/manifest.json"
xcode_derived_data="${XCODE_DERIVED_DATA_PATH:-$project_root/.build/xcode-check}"
swiftpm_scratch_path="${SWIFTPM_SCRATCH_PATH:-}"
swiftpm_bin_path="$project_root/.build/out/Products/Debug"
if [[ "$xcode_derived_data" != /* || ( -n "$swiftpm_scratch_path" && "$swiftpm_scratch_path" != /* ) ]]; then
  echo "SWIFTPM_SCRATCH_PATH and XCODE_DERIVED_DATA_PATH must be absolute when set." >&2
  exit 64
fi
if [[ -n "$swiftpm_scratch_path" ]]; then
  swiftpm_bin_path="$swiftpm_scratch_path/out/Products/Debug"
fi
architectures="${ARCHS:-arm64 x86_64}"
build_number="${BUILD_NUMBER:-1}"
if [[ ! "$build_number" =~ '^[0-9]+$' ]]; then
  echo "BUILD_NUMBER must be a non-negative integer." >&2
  exit 64
fi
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

verify_runtime_inputs() {
  /usr/bin/python3 "$project_root/Scripts/verify-runtime-inputs.py" "$@"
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
  local launch_status

  load_commands="$($otool_bin -l "$helper")"
  if [[ "$load_commands" != *'path @executable_path/../../Frameworks'* ]]; then
    echo "Helper is missing @executable_path/../../Frameworks: $helper" >&2
    exit 65
  fi
  if launch_output="$(/usr/bin/python3 - "$helper" 2>&1 <<'PY'
import os
import subprocess
import sys

process = subprocess.Popen(
    [sys.argv[1], "--help"],
    stdin=subprocess.DEVNULL,
    stdout=subprocess.PIPE,
    stderr=subprocess.STDOUT,
    env={**os.environ, "DYLD_PRINT_LIBRARIES": "1"},
)

def stop_child():
    process.terminate()
    try:
        return process.communicate(timeout=2)[0]
    except subprocess.TimeoutExpired:
        process.kill()
        try:
            return process.communicate(timeout=2)[0]
        except subprocess.TimeoutExpired as error:
            print(f"Helper cleanup is still pending for owned PID {process.pid}.", file=sys.stderr)
            return error.output or b""

try:
    output, _ = process.communicate(timeout=30)
except subprocess.TimeoutExpired:
    output = stop_child()
    sys.stdout.buffer.write(output)
    print(f"Helper --help timed out after 30 seconds: {sys.argv[1]} (PID {process.pid})", file=sys.stderr)
    sys.exit(124)
except KeyboardInterrupt:
    sys.stdout.buffer.write(stop_child())
    sys.exit(130)

sys.stdout.buffer.write(output)
sys.exit(process.returncode if process.returncode >= 0 else 128 - process.returncode)
PY
)"; then
    :
  else
    launch_status=$?
    echo "$helper could not complete its bounded --help linkage check." >&2
    print -r -- "$launch_output" >&2
    exit "$launch_status"
  fi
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
require_command /usr/bin/python3
require_command /usr/bin/codesign
require_command cargo
require_command xcodegen
require_file "$manifest"
require_file "$project_root/Scripts/generate-winpe-third-party-notices.py"
require_file "$project_root/Scripts/verify-third-party-licenses.sh"
require_file "$project_root/Scripts/verify-local-model.py"
/usr/bin/python3 "$project_root/Scripts/test-local-model-verifier.py"
require_file "$project_root/Scripts/test-product-migration-native.py"
/usr/bin/python3 "$project_root/Scripts/test-product-migration-native.py"
require_file "$project_root/Scripts/test-product-migration-trap-scope.py"
/usr/bin/python3 "$project_root/Scripts/test-product-migration-trap-scope.py"
require_file "$project_root/Scripts/test-package-publication-exit-cleanup.py"
/usr/bin/python3 "$project_root/Scripts/test-package-publication-exit-cleanup.py" --require-complete
/usr/bin/python3 "$project_root/Scripts/verify-local-model.py" --source-root "$project_root"
require_file "$project_root/Scripts/verify-qualification-third-party-licenses.sh"

echo "Validating property lists and runtime manifest"
for plist in \
  "$project_root/Resources/App/Info.plist" \
  "$project_root/Resources/App/PXEStudio.entitlements" \
  "$project_root/Resources/Helper/PXEStudioDaemon.entitlements" \
  "$project_root/Resources/Helper/PXELocalModelRunnerLocalAdHoc.entitlements" \
  "$project_root/Resources/Helper/dev.pxestudio.daemon.plist"; do
  require_file "$plist"
  /usr/bin/plutil -lint "$plist"
done

# plutil's lint mode is XML/binary-plist-only, but conversion parses and fully
# validates the JSON manifest without rewriting it.
/usr/bin/plutil -convert binary1 -o /dev/null "$manifest"
[[ "$(/usr/bin/plutil -extract Label raw -o - "$project_root/Resources/Helper/dev.pxestudio.daemon.plist")" == "dev.pxestudio.daemon" ]]
[[ "$(/usr/bin/plutil -extract BundleProgram raw -o - "$project_root/Resources/Helper/dev.pxestudio.daemon.plist")" == "Contents/Library/LaunchServices/PXEStudioDaemon" ]]
mach_services="$(/usr/bin/plutil -extract MachServices xml1 -o - "$project_root/Resources/Helper/dev.pxestudio.daemon.plist")"
[[ "$mach_services" == *'<key>dev.pxestudio.daemon</key>'* ]]

verify_runtime_inputs
/usr/bin/python3 "$project_root/Scripts/test-runtime-inputs.py"
RUNTIME_MANIFEST_CHECKER="" DEVELOPER_DIR="$toolchain_root" \
  /usr/bin/python3 "$project_root/Scripts/test-runtime-manifest.py"
UPDATE_ARCHIVE_CHECKER="" DEVELOPER_DIR="$toolchain_root" \
  /usr/bin/python3 "$project_root/Scripts/test-update-publication.py"
/usr/bin/python3 "$project_root/Scripts/test-operator-entrypoints.py"
/usr/bin/python3 "$project_root/Scripts/test-uninstall-preflight.py"
/usr/bin/python3 "$project_root/Scripts/test-installer-upgrade.py"
/usr/bin/python3 "$project_root/Scripts/generate-winpe-third-party-notices.py" --check
"$project_root/Scripts/verify-third-party-licenses.sh" "$runtime_root"
"$project_root/Scripts/verify-qualification-third-party-licenses.sh" \
  "$qualification_third_party_root"
verify_architectures "$runtime_root/dnsmasq"

run_swift() {
  local subcommand="$1"
  shift
  local -a scratch_options
  scratch_options=()
  if [[ -n "$swiftpm_scratch_path" ]]; then scratch_options=(--scratch-path "$swiftpm_scratch_path"); fi
  if [[ "$swift_bin" == */Toolchains/*/usr/bin/swift ]]; then
    swift_toolchain_root="${swift_bin%/usr/bin/swift}"
    swift_developer_root="${swift_toolchain_root%/Toolchains/*}"
    DEVELOPER_DIR="$swift_developer_root" \
      SDKROOT="${swift_developer_root}/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk" \
      DYLD_FRAMEWORK_PATH="$swiftpm_bin_path:${swift_developer_root}/Platforms/MacOSX.platform/Developer/Library/Frameworks" \
      DYLD_LIBRARY_PATH="${swift_developer_root}/Platforms/MacOSX.platform/Developer/usr/lib:${swift_developer_root}/usr/lib" \
      "$swift_bin" "$subcommand" "${scratch_options[@]}" "$@"
  elif [[ -n "$swift_environment" ]]; then
    DEVELOPER_DIR="$swift_environment" "$swift_bin" "$subcommand" "${scratch_options[@]}" "$@"
  else
    "$swift_bin" "$subcommand" "${scratch_options[@]}" "$@"
  fi
}

stage_swiftpm_frameworks() {
  local package_frameworks="$swiftpm_bin_path/PackageFrameworks"
  local sparkle_framework="$swiftpm_bin_path/Sparkle.framework"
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
    -scheme "IPXease" \
    -configuration Debug \
    -derivedDataPath "$xcode_derived_data" \
    -packageAuthorizationProvider netrc \
    build \
    "ARCHS=$architectures_to_build" \
    "ONLY_ACTIVE_ARCH=$active_arch" \
    "CURRENT_PROJECT_VERSION=$build_number" \
    CODE_SIGNING_ALLOWED=YES \
    CODE_SIGNING_REQUIRED=YES \
    CODE_SIGN_STYLE=Manual \
    CODE_SIGN_IDENTITY=- \
    AD_HOC_CODE_SIGNING_ALLOWED=YES \
    DEVELOPMENT_TEAM= \
    ENABLE_DEBUG_DYLIB=NO \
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
echo "SwiftPM scratch path: ${swiftpm_scratch_path:-default .build}"
run_swift package resolve
swiftpm_bin_path="$(run_swift build --show-bin-path)"
[[ "$swiftpm_bin_path" == /* ]] || { echo "SwiftPM returned no absolute product path." >&2; exit 65; }
echo "SwiftPM product path: $swiftpm_bin_path"
run_swift build
stage_swiftpm_frameworks
# SwiftPM schedules test products serially by default, while Swift Testing can
# still schedule tests within each product concurrently. Pass the option
# explicitly to the test runner to keep timing-sensitive fixture tests serial.
run_swift test --no-parallel

# Xcode's module-cache/VFS paths must agree when .build is a cache symlink.
# Resolve the existing logical location once and use its physical path for
# both xcodebuild and the product checks.
mkdir -p "$xcode_derived_data"
xcode_derived_data="$(cd "$xcode_derived_data" && /bin/pwd -P)"
echo "Xcode DerivedData: $xcode_derived_data"
echo "Generating the Xcode project and building requested architectures: $architectures"
echo "Application build number: $build_number"
"$project_root/Scripts/verify-generated-scheme.sh"
xcodegen generate --spec "$project_root/project.yml"
"$xcodebuild_bin" \
  -project "$project_root/PXEStudio.xcodeproj" \
  -scheme "IPXease" \
  -packageAuthorizationProvider netrc \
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

app="$xcode_derived_data/Build/Products/Debug/IPXease.app"
require_file "$app/Contents/MacOS/IPXease"
if [[ "$(/usr/bin/plutil -extract CFBundleVersion raw -o - "$app/Contents/Info.plist")" != "$build_number" ]]; then
  echo "The built application does not have requested Build $build_number." >&2
  exit 65
fi
require_file "$app/Contents/Library/LaunchServices/PXEStudioDaemon"
require_file "$app/Contents/Library/LaunchServices/PXEHTTPServer"
require_file "$app/Contents/Library/LaunchServices/PXELocalModelRunner"
require_file "$app/Contents/Frameworks/llama.framework/Versions/A/llama"
require_file "$app/Contents/Library/LaunchDaemons/dev.pxestudio.daemon.plist"
require_file "$app/Contents/Resources/Assets.car"
require_file "$app/Contents/Resources/ThirdParty/manifest.json"
verify_runtime_inputs --staged-root "$app/Contents/Resources/ThirdParty"
require_file "$app/Contents/Frameworks/Sparkle.framework/Versions/B/Sparkle"
require_file "$app/Contents/Frameworks/PXECore.framework/Versions/A/PXECore"
require_file "$app/Contents/Frameworks/PXEServiceKit.framework/Versions/A/PXEServiceKit"
architectures="$tested_architectures"
verify_architectures "$app/Contents/MacOS/IPXease"
verify_architectures "$app/Contents/Library/LaunchServices/PXEStudioDaemon"
verify_architectures "$app/Contents/Library/LaunchServices/PXEHTTPServer"
verify_architectures "$app/Contents/Library/LaunchServices/PXELocalModelRunner"
verify_architectures "$app/Contents/Frameworks/llama.framework/Versions/A/llama"
/usr/bin/codesign --verify --deep --strict --all-architectures "$app"
verify_helper_linkage "$app/Contents/Library/LaunchServices/PXEStudioDaemon"
verify_helper_linkage "$app/Contents/Library/LaunchServices/PXEHTTPServer"
"$project_root/Scripts/verify-production-app-content.sh" "$app"
/usr/bin/python3 "$project_root/Scripts/verify-local-model.py" --app "$app" --signed --smoke

echo "Running Q2 compatibility workflow smoke validation"
run_q2_compatibility_smoke
echo "Q2 compatibility workflow smoke validation passed"

echo "All manifest, SwiftPM, and Xcode checks passed (validated architectures: $tested_architectures)."
