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
B-T3 has a PASS SwiftPM test floor, PASS Xcode test build, and PASS native
beta-5 non-UI test execution. The isolated UI runner still fails before
establishing its connection; B-T4a has a direct Computer Use UI smoke record
but remains open for the formal acceptance floor.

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
| PXECoreTests | 84 |
| Total | 672 |

The aggregate SwiftPM log is
`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/S19-qualification-evidence-full-swiftpm-20260811.log`.
The native beta-5 build-for-testing log is
`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/B-T3-beta5-build-for-testing-r1-20260811.log`.
The native beta-5 non-UI test result is
`.build/xcode-beta5-r0-tests/R0-beta5-nonui-tests-r2.xcresult`, with log
`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/B-T3-beta5-nonui-test-without-building-r2-20260811.log`;
it reports 84, 389, 178, and 21 tests passed. The isolated UI result is
`.build/xcode-beta5-r0-tests/R0-beta5-ui-tests-r1.xcresult`, with log
`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/B-T4A-beta5-ui-test-without-building-r1-20260811.log`;
the runner hung before establishing its connection, so no UI assertion ran.

B-T2: `PASS`. B-T3: `PASS` for the 672-test SwiftPM/native non-UI floor and
build-for-testing; the UI runner bootstrap is separately `INCONCLUSIVE`.
B-T4a: `IN_PROGRESS` (direct beta-5 UI surface/inertness smoke recorded; the
formal UI matrix, helper approval, and live capture remain open).

## Intermediate qualification-authority checkpoint

After the earlier 672-test B-T3 checkpoint, the helper-side persisted
`QualificationEvidenceAuthority` and its three service tests were added. The
intermediate checkpoint passed the canonical check with 675 tests: 84 core,
392 service, 178 app, and 21 integration. The retained log is
`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/current-tip-xpc-authority-check-r2-20260811/check.log`.

The focused native beta-5 Xcode result is
`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/S19-qualification-authority-beta5-r2.xcresult`.
It passed the three authority tests. This remains authority/contract evidence;
it is not retained Q0/Q1/Q2 client evidence. The daemon snapshot boundary now
loads this helper-owned store and fails closed on corrupt persisted state. The
follow-up also adds owner-gated typed XPC acceptance and revocation. The
focused beta-5 workflow logs are retained under
`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/S19-qualification-xpc-beta5-20260811/`.
The corrected native beta-5 Xcode test-manager run selected the containing
`ManagementAuthorizationTests` suite and passed all 23 tests, including the
new accept/revoke workflow. Its result bundle and log are retained under
`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/S19-qualification-xpc-native-beta5-r2-20260811/`.

## Final-tip qualification-context and test-floor update

The later qualification-boundary commits `9b0a933`, `8e884ce`, and `dce7978`
added exact all-required-gates publication, live authority refresh, and an
explicit typed runtime context. The generated Xcode project was then refreshed
at `f76f898`. The final documentation-tip clone at `0a52427` passed the
canonical beta-5 arm64 check with 678 tests: 21 integration, 178 app, 394
service, and 85 core. It also passed the arm64 Debug Xcode build,
production-content fixture guard, and Q2 workflow smoke. The retained exact
clone evidence is external:

`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/fresh-clone-final-exact-0a52427-20260811.md`

The default runtime remains fail-closed without helper-authorized qualification
records and explicit qualification context. No real Q0/Q1/Q2 outcome is
claimed by this test-floor update.

## B-T4a current-host inert UI

The beta-5 arm64 Debug candidate from `.build/xcode-check` launched on My Mac
without starting its privileged lifecycle. The onboarding sheet truthfully
reported “Verify the privileged helper,” exposed “Claim Management Owner,” and
stated that registration never starts PXE services. The application menu
exposed About PXEase, Settings, and Quit PXEase; the candidate had no TCP/UDP
socket. The candidate was terminated after the read-only inspection.

This is launch/menu/inert-process evidence only. The expanded direct UI record
is in `B_T4A_CURRENT_HOST_UI_2026-08-11.md`. It does not prove the helper
approval path, installed lifecycle, complete Settings interaction matrix,
viewport/keyboard/localization/performance matrix, or any other-OS/client
claim. B-T4a remains `IN_PROGRESS` pending those acceptance items and the
remaining live data-plane evidence.
