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
| Swift packages | Sparkle 2.9.5 exact; NIO 2.101.3, Atomics 1.3.1, Collections 1.6.0, System 1.7.5 exact |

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
The task-local identity/tool probes are complete. B-T1 and B-T2 are PASS;
B-T3 has a PASS SwiftPM test floor and a PASS Xcode test build, while the
Xcode test-manager execution gate remains Human-Gate blocked; B-T4a remains
open pending the selected capture fixture.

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

- Sparkle 2.9.5 (revision `79bc9e872948e47877e76f194cb0c8e0412b0b90`)
- SwiftNIO 2.101.3
- Swift Atomics 1.3.1
- Swift Collections 1.6.0
- Swift System 1.7.5

Current lock/project hashes after the clean double pass:

```text
Package.resolved                                      edcfbf16d659381acee09ab42f19a28954a4b0e78fc4d861d746297a4771a6c3
PXEStudio.xcodeproj/project.pbxproj                   0e1d77f2a89850132b6f4f71ae3a5d351cd459771aa894165f1a81fac6f8bca8
PXEStudio.xcodeproj/.../swiftpm/Package.resolved      87d3f01c0c26568d078e39f5040e4d0a98b8173d112601a2f9f87eb178678814
```

B-T1: `PASS`.

## B-T2 build matrix

Commands used the task-local beta-5 `DEVELOPER_DIR` and the repository's
generated Xcode project.

| Build | Result | Evidence |
|---|---|---|
| `swift build --configuration debug` | PASS | SwiftPM debug build completed without product-owned warnings |
| Xcode Debug, `CODE_SIGNING_ALLOWED=NO` | PASS | `.build/xcode-beta5-b3-debug` |
| Xcode Release, `CODE_SIGNING_ALLOWED=NO` | PASS | `.build/xcode-beta5-b3-release` |
| Xcode `build-for-testing` | PASS | `.build/xcode-beta5-b3-tests`; `** TEST BUILD SUCCEEDED **` |

The beta-5 build emitted the expected upstream informational warning that
AppIntents metadata extraction was skipped because no AppIntents.framework
dependency exists. The existing run-script and destination notes are expected
for this project. No product-owned compiler or linker warning was observed.

## B-T3 test floor

SwiftPM tests passed with the explicit beta-5 SDK/runtime environment:

| Suite | Passed |
|---|---:|
| PXEStudioIntegrationTests | 21 |
| PXEStudioAppTests | 178 |
| PXEServiceKitTests | 389 |
| PXECoreTests | 79 |
| Total | 667 |

The aggregate log is `/tmp/pxease-beta5-b3-swift-tests.log`. Xcode
`build-for-testing` is PASS, but Xcode `test-without-building` execution is
not yet a pass: beta 5's test manager waits for host authorization and does
not produce a valid completed result bundle in the current session. That is a
named Human Gate for the macOS/Xcode test runner, not a substituted pass.

B-T2: `PASS`. B-T3: `IN_PROGRESS` (667 SwiftPM tests plus Xcode test build
passed; Xcode test-manager execution awaits Human Gate). B-T4a: `IN_PROGRESS`
(candidate launch/menu/quit smoke recorded; full UI behavior and live capture
remain open).

## B-T4a current-host inert UI

The beta-5 arm64 Debug candidate from `.build/xcode-check` launched on My Mac
without starting its privileged lifecycle. The onboarding sheet truthfully
reported “Verify the privileged helper,” exposed “Claim Management Owner,” and
stated that registration never starts PXE services. The application menu
exposed About PXEase, Settings, and Quit PXEase; the candidate had no TCP/UDP
socket. The candidate was terminated after the read-only inspection.

This is launch/menu/inert-process evidence only. It does not prove the helper
approval path, installed lifecycle, Settings interaction matrix, Accessibility
matrix, or any other-OS/client claim. B-T4a remains `IN_PROGRESS` pending the
native Xcode test-manager authorization, the bounded live capture, and the
remaining UI acceptance evidence.
