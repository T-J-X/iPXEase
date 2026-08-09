# Arm64 Release build validation — 2026-08-09

This is a local build and production-content preflight, not signed,
notarized, or physically qualified distribution evidence.

## Exact run

- Source checkpoint: `d66bda4b5c23cc0b6bd0c4da8b294208e0deb352`
- Toolchain: `/Applications/Xcode-27-beta-3.app/Contents/Developer`
- Command:

  ```sh
  export DEVELOPER_DIR=/Applications/Xcode-27-beta-3.app/Contents/Developer
  XCODEBUILD="$DEVELOPER_DIR/usr/bin/xcodebuild"
  "$XCODEBUILD" -project PXEStudio.xcodeproj -scheme 'PXE Studio' \
    -configuration Release -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath .build/xcode-release-arm64-d66bda4 build \
    ARCHS=arm64 ONLY_ACTIVE_ARCH=YES
  ```

- Log: `.build/validation/release-arm64-d66bda4-explicit.log`
- Result: `** BUILD SUCCEEDED **`

## Artifact checks

The production-content verifier passed for:

`.build/xcode-release-arm64-d66bda4/Build/Products/Release/PXE Studio.app`

The app executable, embedded `PXEStudioDaemon`, and embedded `PXEHTTPServer`
were each reported by `file` as Mach-O 64-bit `arm64`. This build uses local
ad-hoc signing from Xcode and does not establish Developer ID, notarization,
Gatekeeper, SMAppService, helper replacement, or PXE client qualification.
