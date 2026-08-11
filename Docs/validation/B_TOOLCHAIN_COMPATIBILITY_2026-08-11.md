# Slice B toolchain compatibility record

Date (UTC): 2026-08-11

## Host and selected task-local toolchain

| Item | Observation |
|---|---|
| Host | Mac16,8, arm64, 24 GiB, macOS 27.0 build 26A5406e |
| Xcode beta 5 | `/Applications/Xcode-beta.app`; Xcode 27.0 build `27A5237l`; Apple-signed bundle; CDHash `3a5d0996c5f8f9e68353eb39f4accc78f4c0a9c7` |
| Xcode beta 3 rollback | `/Applications/Xcode-27-beta-3.app`; retained; default `xcrun` path remains unchanged |
| Xcode 26 fallback | `/Applications/Xcode.app`; Xcode 26.6 build `17F113`; retained |
| XcodeGen | 2.46.0 |
| QEMU | 11.0.3 |
| Swift packages | Sparkle 2.9.4 pending the dedicated B3 security upgrade; NIO/Atomics/Collections/System pins retained pending B1/B3 resolution |

The installed beta 5 is named `Xcode-beta.app`, not the versioned
`Xcode-27-beta-5.app` path in the planning example. No rename or global
`xcode-select` change was performed; all qualification commands use its
task-local `DEVELOPER_DIR`.

## Capability probes

With:

```sh
PXEASE_DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer
DEVELOPER_DIR="$PXEASE_DEVELOPER_DIR" /usr/bin/xcodebuild -version
DEVELOPER_DIR="$PXEASE_DEVELOPER_DIR" /usr/bin/xcrun --find clang
DEVELOPER_DIR="$PXEASE_DEVELOPER_DIR" /usr/bin/xcrun swift --version
DEVELOPER_DIR="$PXEASE_DEVELOPER_DIR" /usr/bin/xcrun --show-sdk-version --sdk macosx
DEVELOPER_DIR="$PXEASE_DEVELOPER_DIR" /usr/bin/xcrun --show-sdk-path --sdk macosx
```

Observed results:

- `xcodebuild`: Xcode 27.0, build `27A5237l` — PASS.
- `xcrun --find clang`: resolves to the beta-5 toolchain — PASS.
- Swift: Apple Swift 6.4, target `arm64-apple-macosx27.0.0` — PASS.
- macOS SDK: version 27.0 at the beta-5 SDK path — PASS.
- Beta 3 remains a retained rollback; its prior arm64/arm64e `libxcrun`
  incompatibility remains recorded as environment evidence, not a product fault.

Legal/license acceptance and first-launch component changes were not automated.
The task-local identity/tool probes are complete; B-T1 through B-T4a remain
open until generation, resolution, build, test, and inert-UI evidence passes.

## B-T1 deterministic generation and resolution

Using the beta-5 `DEVELOPER_DIR`, the following sequence was run twice where
applicable:

```sh
xcodegen generate
xcodebuild -resolvePackageDependencies -project PXEStudio.xcodeproj -scheme "PXE Studio" \
  -clonedSourcePackagesDirPath .build/xcode-beta5-source-packages
swift package resolve
```

Both XcodeGen passes and both Xcode package-resolution passes produced no
tracked diff; the SwiftPM resolution also produced no tracked diff. The
resolved graph was:

- Sparkle 2.9.4
- SwiftNIO 2.101.3
- Swift Atomics 1.3.1
- Swift Collections 1.6.0
- Swift System 1.7.5

Current lock/project hashes after the clean double pass:

```text
Package.resolved                                      0d12350cc4f590676c19d7f7b6a63558877d061dd2085bcc0df9af9cc5187027
PXEStudio.xcodeproj/project.pbxproj                   cf0df1f8c3a7c4046ebe45c9608d9ac1f4a6fc8ee5e8807d413ab513c9c158f8
PXEStudio.xcodeproj/.../swiftpm/Package.resolved      6a0578098eadb658abe560094d0a01dfa593baead4e4311f9a89e27b72a04f08
```

B-T1: `PASS`. B-T2 through B-T4a remain open.
