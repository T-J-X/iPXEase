#!/bin/zsh
set -euo pipefail

project_root="${0:A:h:h}"
runtime_root="$project_root/Resources/App/ThirdParty"
manifest="$runtime_root/manifest.json"
xcode_derived_data="$project_root/.build/xcode-check"
architectures="${ARCHS:-arm64 x86_64}"

require_command() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Required command not found: $1" >&2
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
    if ! /usr/bin/lipo -verify_arch "$architecture" "$binary" >/dev/null 2>&1; then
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

  load_commands="$(/usr/bin/otool -l "$helper")"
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

require_command swift
require_command xcodegen
require_command xcodebuild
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

echo "Building and testing with Swift Package Manager"
cd "$project_root"
swift package resolve
swift build
swift test

echo "Generating and building the universal Xcode application"
xcodegen generate --spec "$project_root/project.yml"
xcodebuild \
  -project "$project_root/PXEStudio.xcodeproj" \
  -scheme "PXE Studio" \
  -resolvePackageDependencies
xcodebuild \
  -project "$project_root/PXEStudio.xcodeproj" \
  -scheme "PXE Studio" \
  -configuration Debug \
  -derivedDataPath "$xcode_derived_data" \
  build \
  "ARCHS=$architectures" \
  ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO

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
verify_architectures "$app/Contents/MacOS/PXE Studio"
verify_architectures "$app/Contents/Library/LaunchServices/PXEStudioDaemon"
verify_architectures "$app/Contents/Library/LaunchServices/PXEHTTPServer"
verify_helper_linkage "$app/Contents/Library/LaunchServices/PXEStudioDaemon"
verify_helper_linkage "$app/Contents/Library/LaunchServices/PXEHTTPServer"
"$project_root/Scripts/verify-production-app-content.sh" "$app"

echo "All manifest, SwiftPM, and universal Xcode checks passed."
