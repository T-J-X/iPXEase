#!/bin/zsh

if [[ -z "${ZSH_VERSION-}" ]]; then
  exec /bin/zsh "$0" "$@"
fi

set -uo pipefail

project_root="${0:A:h:h}"
developer_dir="${DEVELOPER_DIR:-$(/usr/bin/xcode-select -p 2>/dev/null || true)}"
evidence_dir=""

usage() {
  cat <<'EOF'
Usage: Scripts/qualify-swift64.sh --evidence-dir PATH

Captures and executes the PXEase Swift 6.4 qualification gate with the
selected Xcode 27 toolchain. The evidence directory must not already exist.
EOF
}

while (( $# )); do
  case "$1" in
    --evidence-dir)
      if (( $# < 2 )); then
        print -u2 -- "--evidence-dir requires a path"
        exit 64
      fi
      evidence_dir="$2"
      shift 2
      ;;
    --help|-h)
      usage
      exit 0
      ;;
    *)
      print -u2 -- "unknown argument: $1"
      usage >&2
      exit 64
      ;;
  esac
done

if [[ -z "$evidence_dir" ]]; then
  usage >&2
  exit 64
fi

if [[ -e "$evidence_dir" || -L "$evidence_dir" ]]; then
  print -u2 -- "Refusing to overwrite existing evidence directory: $evidence_dir"
  exit 73
fi
if [[ ! -x "$developer_dir/usr/bin/xcodebuild" ]]; then
  print -u2 -- "Xcode toolchain not found: $developer_dir"
  exit 69
fi

mkdir -p "$evidence_dir"
if [[ ! -d "$evidence_dir" ]]; then
  print -u2 -- "Unable to retain evidence directory: $evidence_dir"
  exit 74
fi

fail() {
  print -u2 -- "$*"
  exit 1
}

capture() {
  local output_path="$1"
  shift
  if [[ -e "$output_path" || -L "$output_path" ]]; then
    fail "Refusing to overwrite evidence: $output_path"
  fi
  "$@" > "$output_path" 2>&1
  local command_exit=$?
  if [[ $command_exit -ne 0 ]]; then
    print -u2 -- "Command failed with exit $command_exit: $*"
    return "$command_exit"
  fi
  if [[ ! -s "$output_path" ]]; then
    print -u2 -- "Evidence retention failed or produced an empty file: $output_path"
    return 74
  fi
  if ! /bin/cat "$output_path" >/dev/null; then
    print -u2 -- "Evidence log readback failed: $output_path"
    return 74
  fi
}

xcode_version_output="$(DEVELOPER_DIR="$developer_dir" /usr/bin/xcodebuild -version 2>&1)" || fail "Unable to query Xcode version"
print -r -- "$xcode_version_output" > "$evidence_dir/xcode-version.txt"
if ! print -r -- "$xcode_version_output" | /usr/bin/grep -Fqx "Xcode 27.0" ||
   ! print -r -- "$xcode_version_output" | /usr/bin/grep -Fqx "Build version 27A5252f"; then
  print -u2 -- "Expected Xcode beta 6 build 27A5252f. Received:"
  print -u2 -- "$xcode_version_output"
  exit 69
fi

swift_version_output="$(DEVELOPER_DIR="$developer_dir" /usr/bin/xcrun swift --version 2>&1)" || fail "Unable to query Swift compiler identity"
print -r -- "$swift_version_output" > "$evidence_dir/swift-version.txt"
if ! print -r -- "$swift_version_output" | /usr/bin/grep -Fq "Apple Swift version 6.4 (swiftlang-6.4.0.33.1 clang-2100.3.33.1)"; then
  print -u2 -- "Expected Apple Swift 6.4 swiftlang-6.4.0.33.1 / clang-2100.3.33.1. Received:"
  print -u2 -- "$swift_version_output"
  exit 69
fi

capture "$evidence_dir/sdk-version.txt" env DEVELOPER_DIR="$developer_dir" /usr/bin/xcrun --show-sdk-version --sdk macosx || exit $?
capture "$evidence_dir/sdk-path.txt" env DEVELOPER_DIR="$developer_dir" /usr/bin/xcrun --show-sdk-path --sdk macosx || exit $?

if ! /usr/bin/grep -Fqx '// swift-tools-version: 6.4' "$project_root/Package.swift"; then
  fail "Package.swift must use swift-tools-version 6.4"
fi
if ! /usr/bin/grep -Fq 'swiftLanguageModes: [.v6]' "$project_root/Package.swift"; then
  fail "Package.swift must declare swiftLanguageModes: [.v6]"
fi
if ! /usr/bin/grep -Fq 'SWIFT_VERSION: "6.0"' "$project_root/project.yml"; then
  fail "project.yml must retain SWIFT_VERSION 6.0 (Swift language mode 6)"
fi
if ! /usr/bin/grep -Fq 'SWIFT_STRICT_CONCURRENCY: complete' "$project_root/project.yml"; then
  fail "project.yml must retain complete strict concurrency"
fi

{
  print -- "DEVELOPER_DIR=$developer_dir"
  print -- "$xcode_version_output"
  print -- "$swift_version_output"
  print -- "SDK_VERSION=$(<"$evidence_dir/sdk-version.txt")"
  print -- "SDK_PATH=$(<"$evidence_dir/sdk-path.txt")"
  print -- "Package.swift tools: // swift-tools-version: 6.4"
  print -- "Package.swift language mode: swiftLanguageModes: [.v6]"
  print -- "Xcode language mode: SWIFT_VERSION: 6.0"
  print -- "Strict concurrency: SWIFT_STRICT_CONCURRENCY: complete"
  print -- "Captured at: $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  print -- "Source HEAD at capture: $(git -C "$project_root" rev-parse HEAD)"
  print -- "Worktree status at capture:"
  git -C "$project_root" status --short
} > "$evidence_dir/qualification-record.txt"

capture "$evidence_dir/package-manifest.txt" sed -n '1,260p' "$project_root/Package.swift" || exit $?
capture "$evidence_dir/project-swift-settings.txt" rg -n 'SWIFT_VERSION|SWIFT_STRICT_CONCURRENCY|swiftLanguageModes' "$project_root/project.yml" "$project_root/Package.swift" || exit $?
capture "$evidence_dir/xcode-target-list.txt" env DEVELOPER_DIR="$developer_dir" /usr/bin/xcodebuild -project "$project_root/PXEStudio.xcodeproj" -list || exit $?

targets=(
  PXECore
  PXEServiceKit
  PXEStudioDaemon
  PXEHTTPServer
  PXEStudioApp
  PXECoreTests
  PXEServiceKitTests
  PXEStudioAppTests
  PXEStudioIntegrationTests
  PXEStudioUITests
)
for target in $targets; do
  capture "$evidence_dir/build-settings-$target.txt" env DEVELOPER_DIR="$developer_dir" /usr/bin/xcodebuild \
    -project "$project_root/PXEStudio.xcodeproj" \
    -target "$target" \
    -configuration Debug \
    -showBuildSettings || exit $?
done

capture "$evidence_dir/declaration-inventory.txt" /bin/zsh -c '
  set -u
  count_dir() { rg -n "^[[:space:]]*@Test\\b" "$1" --glob "*.swift" 2>/dev/null | wc -l | tr -d " "; }
  printf "integration=%s\\n" "$(count_dir Tests/PXEStudioIntegrationTests)"
  printf "app=%s\\n" "$(count_dir Tests/PXEStudioAppTests)"
  printf "service=%s\\n" "$(count_dir Tests/PXEServiceKitTests)"
  printf "core=%s\\n" "$(count_dir Tests/PXECoreTests)"
  printf "ui=%s\\n" "$(rg -n "^[[:space:]]*func test[A-Z]" Tests/PXEStudioUITests/ProductionLaunchUITests.swift | wc -l | tr -d " ")"
  printf "release_tooling=%s\\n" "$(rg -n "^[[:space:]]*@Test\\b" Tests/PXEStudioIntegrationTests/ReleaseToolingTests.swift | wc -l | tr -d " ")"
' || exit $?

derived_data="$evidence_dir/DerivedData"
build_result="$evidence_dir/build-for-testing.xcresult"
test_result="$evidence_dir/nonui.xcresult"
targets_to_test=(
  -only-testing:PXEStudioIntegrationTests
  -only-testing:PXEStudioAppTests
  -only-testing:PXEServiceKitTests
  -only-testing:PXECoreTests
)

capture "$evidence_dir/build-for-testing.log" env DEVELOPER_DIR="$developer_dir" /usr/bin/xcodebuild \
  -project "$project_root/PXEStudio.xcodeproj" \
  -scheme "PXE Studio" \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath "$derived_data" \
  -resultBundlePath "$build_result" \
  -parallel-testing-enabled NO \
  "${targets_to_test[@]}" \
  build-for-testing || exit $?

capture "$evidence_dir/test-without-building.log" env DEVELOPER_DIR="$developer_dir" /usr/bin/xcodebuild \
  -project "$project_root/PXEStudio.xcodeproj" \
  -scheme "PXE Studio" \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath "$derived_data" \
  -resultBundlePath "$test_result" \
  -collect-test-diagnostics never \
  -parallel-testing-enabled NO \
  "${targets_to_test[@]}" \
  test-without-building || exit $?

capture "$evidence_dir/public-summary.json" env DEVELOPER_DIR="$developer_dir" /usr/bin/xcrun xcresulttool get test-results summary --path "$test_result" --format json || exit $?
if ! /usr/bin/grep -Fq '"result" : "Passed"' "$evidence_dir/public-summary.json" &&
   ! /usr/bin/grep -Fq '"result": "Passed"' "$evidence_dir/public-summary.json"; then
  fail "Public XCResult summary is not Passed"
fi
if ! /usr/bin/grep -Eq '"totalTestCount"[[:space:]]*:[[:space:]]*[1-9][0-9]*' "$evidence_dir/public-summary.json"; then
  fail "Public XCResult summary does not prove a non-zero test count"
fi

capture "$evidence_dir/file-sha256.txt" /usr/bin/shasum -a 256 \
  "$evidence_dir"/*.txt "$evidence_dir"/*.json || exit $?
print -- "Swift 6.4 qualification passed: $evidence_dir"
