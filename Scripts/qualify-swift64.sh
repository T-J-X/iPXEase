#!/bin/zsh

if [[ -z "${ZSH_VERSION-}" ]]; then
  exec /bin/zsh "$0" "$@"
fi

set -uo pipefail

project_root="${0:A:h:h}"
developer_dir="${DEVELOPER_DIR:-$(/usr/bin/xcode-select -p 2>/dev/null || true)}"
evidence_dir=""
qualification_stage_root=""
qualification_project_root=""

cleanup_qualification_stage() {
  if [[ -n "$qualification_stage_root" &&
        "$qualification_stage_root" == /private/tmp/pxe-swift64-qualification.* &&
        -d "$qualification_stage_root" &&
        ! -L "$qualification_stage_root" ]]; then
    /bin/rm -rf -- "$qualification_stage_root"
  fi
}

trap cleanup_qualification_stage EXIT

usage() {
  cat <<'EOF'
Usage: Scripts/qualify-swift64.sh --evidence-dir PATH

Captures and executes the IPXease Swift 6.4 qualification gate with the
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

retain_result_bundle_if_present() {
  local staged_result="$1"
  local retained_result="$2"
  if [[ ! -e "$staged_result" && ! -L "$staged_result" ]]; then
    return 0
  fi
  if [[ -e "$retained_result" || -L "$retained_result" ]]; then
    fail "Refusing to overwrite retained result bundle: $retained_result"
  fi
  /bin/mv "$staged_result" "$retained_result" || fail "Unable to retain result bundle: $retained_result"
}

require_retained_result_bundle() {
  local retained_result="$1"
  if [[ ! -d "$retained_result" || ! -f "$retained_result/Info.plist" ]]; then
    fail "Result bundle is missing or incomplete: $retained_result"
  fi
}

write_regular_file_manifest() {
  local manifest_root="$1"
  (
    cd "$manifest_root" || exit 74
    /usr/bin/find . -type f -print | LC_ALL=C /usr/bin/sort | while IFS= read -r relative_path; do
      file_size="$(/usr/bin/stat -f '%z' "$relative_path")" || exit $?
      file_digest="$(/usr/bin/shasum -a 256 "$relative_path" | /usr/bin/awk '{print $1}')" || exit $?
      print -- "$file_digest\t$file_size\t$relative_path"
    done
  )
}

developer_security_output="$(/usr/sbin/DevToolsSecurity -status 2>&1)" || fail "Unable to query Developer Tools security policy"
print -r -- "$developer_security_output" > "$evidence_dir/developer-tools-security.txt"
if ! print -r -- "$developer_security_output" | /usr/bin/grep -Fqx "Developer mode is currently enabled."; then
  print -u2 -- "Developer mode must be enabled before Xcode can launch the ad-hoc test host. Received:"
  print -u2 -- "$developer_security_output"
  exit 69
fi

source_head="$(/usr/bin/git -C "$project_root" rev-parse --verify HEAD 2>/dev/null)" || fail "Unable to resolve source HEAD"
source_status="$(/usr/bin/git -C "$project_root" status --porcelain=v1 --untracked-files=normal)" || fail "Unable to inspect source worktree"
if [[ -n "$source_status" ]]; then
  print -r -- "$source_status" > "$evidence_dir/source-worktree-status.txt"
  fail "Swift 6.4 qualification requires a clean committed worktree"
fi
print -- "clean" > "$evidence_dir/source-worktree-status.txt"

qualification_stage_root="$(/usr/bin/mktemp -d /private/tmp/pxe-swift64-qualification.XXXXXX)" || fail "Unable to create isolated qualification root"
qualification_project_root="$qualification_stage_root/repository"
/usr/bin/git clone --no-hardlinks --quiet "$project_root" "$qualification_project_root" || fail "Unable to clone qualification source"
/usr/bin/git -C "$qualification_project_root" checkout --detach --quiet "$source_head" || fail "Unable to check out qualification source HEAD"
staged_head="$(/usr/bin/git -C "$qualification_project_root" rev-parse --verify HEAD 2>/dev/null)" || fail "Unable to resolve staged source HEAD"
if [[ "$staged_head" != "$source_head" ]]; then
  fail "Staged source HEAD does not match the captured source HEAD"
fi
staged_status="$(/usr/bin/git -C "$qualification_project_root" status --porcelain=v1 --untracked-files=normal)" || fail "Unable to inspect staged worktree"
if [[ -n "$staged_status" ]]; then
  fail "Isolated qualification source is not clean"
fi

capture "$evidence_dir/local-model-source-verification.txt" \
  /usr/bin/python3 "$project_root/Scripts/verify-local-model.py" \
  --source-root "$project_root" || exit $?
local_model_filename="$(/usr/bin/plutil -extract model.path raw -o - \
  "$project_root/Resources/App/ThirdParty/local-model/model-manifest.json")" || fail "Unable to read pinned model filename"
local_model_relative="Resources/App/ThirdParty/local-model/$local_model_filename"
local_runtime_relative="Packages/PXELlama/Artifacts/llama.xcframework"
for ignored_input in "$local_model_relative" "$local_runtime_relative/Info.plist"; do
  if ! /usr/bin/git -C "$qualification_project_root" check-ignore -q --no-index "$ignored_input"; then
    fail "Local inference bytes must remain ignored; their manifest is tracked: $ignored_input"
  fi
done
/bin/mkdir -p "$qualification_project_root/Packages/PXELlama/Artifacts"
/usr/bin/ditto --norsrc --noextattr --noqtn --noacl --clone \
  "$project_root/$local_model_relative" "$qualification_project_root/$local_model_relative" || fail "Unable to stage the pinned Qwen model"
/usr/bin/ditto --norsrc --noextattr --noqtn --noacl --clone \
  "$project_root/$local_runtime_relative" "$qualification_project_root/$local_runtime_relative" || fail "Unable to stage the pinned universal llama framework"
capture "$evidence_dir/local-model-staged-verification.txt" \
  /usr/bin/python3 "$qualification_project_root/Scripts/verify-local-model.py" \
  --source-root "$qualification_project_root" || exit $?

# Retained Core ML tests may still use an existing historical payload. It is
# optional for current qualification and is never copied into production apps.
gemma_payload_relative="Resources/App/ThirdParty/gemma-classifier"
gemma_payload_source="$project_root/$gemma_payload_relative"
gemma_payload_staged="$qualification_project_root/$gemma_payload_relative"
if [[ -e "$gemma_payload_source" || -L "$gemma_payload_source" ]]; then
for required_payload_path in \
  "$gemma_payload_source/GemmaClassifier.mlmodelc" \
  "$gemma_payload_source/gemma-vocab.json" \
  "$gemma_payload_source/model-manifest.json" \
  "$gemma_payload_source/tokenizer-test-vectors.json"; do
  if [[ ! -e "$required_payload_path" || -L "$required_payload_path" ]]; then
    fail "Required local Gemma qualification payload is missing or unsafe: $required_payload_path"
  fi
done
if /usr/bin/find "$gemma_payload_source" -type l -print | /usr/bin/grep -q .; then
  fail "Required local Gemma qualification payload contains a symbolic link"
fi
if [[ -e "$gemma_payload_staged" || -L "$gemma_payload_staged" ]]; then
  fail "Isolated clone unexpectedly contains the ignored Gemma payload"
fi
if ! /usr/bin/git -C "$qualification_project_root" check-ignore -q --no-index \
  "$gemma_payload_relative/model-manifest.json"; then
  fail "Gemma qualification payload must remain explicitly ignored from Git"
fi
/usr/bin/ditto --norsrc --noextattr --noqtn --noacl --clone \
  "$gemma_payload_source" "$gemma_payload_staged" || fail "Unable to stage the local Gemma qualification payload"

gemma_mil_hardener="$qualification_project_root/Scripts/gemma-mil-broadcast-hardening.py"
if [[ ! -f "$gemma_mil_hardener" || -L "$gemma_mil_hardener" ]]; then
  fail "Gemma MIL broadcast hardening script is missing or unsafe"
fi
capture "$evidence_dir/gemma-mil-broadcast-check.txt" \
  /usr/bin/python3 "$gemma_mil_hardener" --check \
  --manifest "$gemma_payload_staged/model-manifest.json" \
  "$gemma_payload_staged/GemmaClassifier.mlmodelc/model.mil" || exit $?

gemma_source_manifest="$evidence_dir/gemma-payload-files.txt"
gemma_staged_manifest="$qualification_stage_root/gemma-payload-files.txt"
write_regular_file_manifest "$gemma_payload_source" > "$gemma_source_manifest" || fail "Unable to inventory the source Gemma payload"
write_regular_file_manifest "$gemma_payload_staged" > "$gemma_staged_manifest" || fail "Unable to inventory the staged Gemma payload"
if [[ ! -s "$gemma_source_manifest" || ! -s "$gemma_staged_manifest" ]] ||
   ! /usr/bin/cmp -s "$gemma_source_manifest" "$gemma_staged_manifest" ||
   ! /usr/bin/diff -qr "$gemma_payload_source" "$gemma_payload_staged" >/dev/null; then
  fail "Staged Gemma qualification payload does not match the retained source manifest"
fi
{
  print -- "copy-verification=PASS"
  print -- "relative-path=$gemma_payload_relative"
  print -- "regular-files=$(/usr/bin/wc -l < "$gemma_source_manifest" | /usr/bin/tr -d ' ')"
  print -- "source-and-staged-manifests=identical"
  print -- "recursive-content-diff=identical"
} > "$evidence_dir/gemma-payload-copy-verification.txt"
else
  print -- "historical-fixture=NOT_APPLICABLE; no retained Gemma payload" \
    > "$evidence_dir/gemma-payload-copy-verification.txt"
fi

{
  print -- "source-head=$source_head"
  print -- "source-worktree=clean"
  print -- "staged-head=$staged_head"
  print -- "staged-worktree=clean"
  print -- "source-policy=detached no-hardlinks clone"
  print -- "stage-root-policy=/private/tmp/pxe-swift64-qualification.XXXXXX"
  print -- "derived-data-policy=inside isolated stage root"
  print -- "result-bundle-policy=created outside protected folders then retained in evidence"
  print -- "ignored-payload-policy=tracked-manifest-bound Qwen and llama inputs verified before and after clone staging"
  print -- "historical-fixture-policy=optional retained Gemma fixture; excluded from production app"
} > "$evidence_dir/source-isolation.txt"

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

if ! /usr/bin/grep -Fqx '// swift-tools-version: 6.4' "$qualification_project_root/Package.swift"; then
  fail "Package.swift must use swift-tools-version 6.4"
fi
if ! /usr/bin/grep -Fq 'swiftLanguageModes: [.v6]' "$qualification_project_root/Package.swift"; then
  fail "Package.swift must declare swiftLanguageModes: [.v6]"
fi
if ! /usr/bin/grep -Fq 'SWIFT_VERSION: "6.0"' "$qualification_project_root/project.yml"; then
  fail "project.yml must retain SWIFT_VERSION 6.0 (Swift language mode 6)"
fi
if ! /usr/bin/grep -Fq 'SWIFT_STRICT_CONCURRENCY: complete' "$qualification_project_root/project.yml"; then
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
  print -- "Source HEAD at capture: $source_head"
  print -- "Staged source HEAD: $staged_head"
  print -- "Worktree status at capture: clean"
  print -- "Qualification source isolation: detached no-hardlinks clone under /private/tmp"
} > "$evidence_dir/qualification-record.txt"

capture "$evidence_dir/package-manifest.txt" sed -n '1,260p' "$qualification_project_root/Package.swift" || exit $?
capture "$evidence_dir/local-runtime-package-manifest.txt" \
  sed -n '1,260p' "$qualification_project_root/Packages/PXELlama/Package.swift" || exit $?
capture "$evidence_dir/project-swift-settings.txt" rg -n 'SWIFT_VERSION|SWIFT_STRICT_CONCURRENCY|swiftLanguageModes' "$qualification_project_root/project.yml" "$qualification_project_root/Package.swift" || exit $?
capture "$evidence_dir/xcode-target-list.txt" env DEVELOPER_DIR="$developer_dir" /usr/bin/xcodebuild -project "$qualification_project_root/PXEStudio.xcodeproj" -list || exit $?

targets=(
  PXECore
  PXEServiceKit
  PXEStudioDaemon
  PXEHTTPServer
  PXELocalModelRunner
  IPXeaseLocalTestSupervisorCore
  IPXeaseLocalTestSupervisor
  PXEStudioApp
  IPXeaseLocalTestSupervisorTests
  PXECoreTests
  PXEServiceKitTests
  PXEStudioAppTests
  PXEStudioIntegrationTests
  PXEStudioUITests
)
for target in $targets; do
  capture "$evidence_dir/build-settings-$target.txt" env DEVELOPER_DIR="$developer_dir" /usr/bin/xcodebuild \
    -project "$qualification_project_root/PXEStudio.xcodeproj" \
    -target "$target" \
    -configuration Debug \
    -showBuildSettings || exit $?
done

capture "$evidence_dir/declaration-inventory.txt" /bin/zsh -c '
  set -u
  cd "$1" || exit 74
  count_dir() { rg -n "^[[:space:]]*@Test\\b" "$1" --glob "*.swift" 2>/dev/null | wc -l | tr -d " "; }
  printf "supervisor=%s\\n" "$(rg -n "^[[:space:]]*func test[A-Z]" Tests/IPXeaseLocalTestSupervisorTests --glob "*.swift" | wc -l | tr -d " ")"
  printf "integration=%s\\n" "$(count_dir Tests/PXEStudioIntegrationTests)"
  printf "app=%s\\n" "$(count_dir Tests/PXEStudioAppTests)"
  printf "service=%s\\n" "$(count_dir Tests/PXEServiceKitTests)"
  printf "core=%s\\n" "$(count_dir Tests/PXECoreTests)"
  printf "ui=%s\\n" "$(rg -n "^[[:space:]]*func test[A-Z]" Tests/PXEStudioUITests/ProductionLaunchUITests.swift | wc -l | tr -d " ")"
  printf "release_tooling=%s\\n" "$(rg -n "^[[:space:]]*@Test\\b" Tests/PXEStudioIntegrationTests/ReleaseToolingTests.swift | wc -l | tr -d " ")"
' _ "$qualification_project_root" || exit $?

derived_data="$qualification_stage_root/DerivedData"
build_result="$evidence_dir/build-for-testing.xcresult"
test_result="$evidence_dir/nonui.xcresult"
build_result_staged="$qualification_stage_root/build-for-testing.xcresult"
test_result_staged="$qualification_stage_root/nonui.xcresult"
targets_to_test=(
  -only-testing:IPXeaseLocalTestSupervisorTests
  -only-testing:PXEStudioIntegrationTests
  -only-testing:PXEStudioAppTests
  -only-testing:PXEServiceKitTests
  -only-testing:PXECoreTests
)

capture "$evidence_dir/build-for-testing.log" env DEVELOPER_DIR="$developer_dir" /usr/bin/xcodebuild \
  -project "$qualification_project_root/PXEStudio.xcodeproj" \
  -scheme "IPXease" \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath "$derived_data" \
  -resultBundlePath "$build_result_staged" \
  -parallel-testing-enabled NO \
  "${targets_to_test[@]}" \
  build-for-testing
build_exit=$?
retain_result_bundle_if_present "$build_result_staged" "$build_result"
if [[ $build_exit -ne 0 ]]; then
  exit "$build_exit"
fi
require_retained_result_bundle "$build_result"

capture "$evidence_dir/test-without-building.log" env DEVELOPER_DIR="$developer_dir" /usr/bin/xcodebuild \
  -project "$qualification_project_root/PXEStudio.xcodeproj" \
  -scheme "IPXease" \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath "$derived_data" \
  -resultBundlePath "$test_result_staged" \
  -collect-test-diagnostics never \
  -parallel-testing-enabled NO \
  "${targets_to_test[@]}" \
  test-without-building
test_exit=$?
retain_result_bundle_if_present "$test_result_staged" "$test_result"
if [[ $test_exit -ne 0 ]]; then
  exit "$test_exit"
fi
require_retained_result_bundle "$test_result"

capture "$evidence_dir/public-summary.json" env DEVELOPER_DIR="$developer_dir" /usr/bin/xcrun xcresulttool get test-results summary --path "$test_result" --format json || exit $?
if ! /usr/bin/grep -Fq '"result" : "Passed"' "$evidence_dir/public-summary.json" &&
   ! /usr/bin/grep -Fq '"result": "Passed"' "$evidence_dir/public-summary.json"; then
  fail "Public XCResult summary is not Passed"
fi
if ! /usr/bin/grep -Eq '"totalTestCount"[[:space:]]*:[[:space:]]*[1-9][0-9]*' "$evidence_dir/public-summary.json"; then
  fail "Public XCResult summary does not prove a non-zero test count"
fi

final_source_head="$(/usr/bin/git -C "$project_root" rev-parse --verify HEAD 2>/dev/null)" || fail "Unable to recheck source HEAD"
final_source_status="$(/usr/bin/git -C "$project_root" status --porcelain=v1 --untracked-files=normal)" || fail "Unable to recheck source worktree"
if [[ "$final_source_head" != "$source_head" || -n "$final_source_status" ]]; then
  fail "Source worktree changed during Swift 6.4 qualification"
fi

capture "$evidence_dir/file-sha256.txt" /usr/bin/shasum -a 256 \
  "$evidence_dir"/*.txt "$evidence_dir"/*.json || exit $?
print -- "Swift 6.4 qualification passed: $evidence_dir"
