# Current TestInventoryRecord — 2026-08-13 Swift 6.4 checkpoint

This record supersedes the 2026-08-12 inventory for source checkpoint `c5a55f6`
(`Harden sandboxed test fixture boundaries`). Counts are derived from
the current source tree and the single full non-UI beta-5 campaign below.
This is source/test evidence only; it is not package, install, client, or
release evidence.

| Inventory | Count | Basis |
|---|---:|---|
| Integration declarations | 22 | `Tests/PXEStudioIntegrationTests` |
| App declarations | 192 | `Tests/PXEStudioAppTests` |
| Service declarations | 430 | `Tests/PXEServiceKitTests` |
| Core declarations | 91 | `Tests/PXECoreTests` |
| Non-UI declarations | **735** | Sum of the four rows above |
| ProductionLaunch UI methods | **14** | `Tests/PXEStudioUITests/ProductionLaunchUITests.swift` |
| ReleaseTooling tests | **21** | `Tests/PXEStudioIntegrationTests/ReleaseToolingTests.swift` |

The full campaign used Xcode 27 beta 5 build `27A5237l`, Apple Swift 6.4
(`swiftlang-6.4.0.30.4`), SDK 27.0, Package tools 6.4, language mode `.v6` /
`SWIFT_VERSION=6.0`, and `SWIFT_STRICT_CONCURRENCY=complete`. It performed one
build-for-testing followed by test-without-building for the four non-UI test
targets, with no zero-test filter and parallel testing disabled.

Authoritative full result:

- `/Users/terry/PXE-Evidence/2026-08-13/ui-transition-159960b-full-nonui-v5-20260813T1443Z/public-summary.json`
  — top-level `totalTestCount=735`, `passedTests=735`, `failedTests=0`,
  `skippedTests=0`, `result=Passed`.
  The device aggregate reports 740 because three tests use dynamic parameters;
  the top-level total and live declaration inventory are authoritative.
- The retained qualification directory is
  `/Users/terry/PXE-Evidence/2026-08-13/ui-transition-159960b-full-nonui-v5-20260813T1443Z/`.
  Its qualification record captures the exact Xcode beta 5 / Swift 6.4
  toolchain and effective strict-concurrency settings. The run was captured
  from the worktree immediately before `c5a55f6`; it is source/test evidence,
  not a fresh clean-tip, package, install, or release qualification.

The focused ReleaseTooling result is supporting evidence:

- `/Users/terry/PXE-Evidence/2026-08-13/releasetooling-harness-fix-159960b-v8/ReleaseTooling.xcresult`
  and `xcodebuild.log` — 21 executed, 21 passed, 0 failed, 0 skipped.

The prior 734/733/717-declaration records and all earlier counts remain
historical. The 14 UI methods remain a separate baseline/refinement inventory;
this record does not claim UI 14/14.
Future acceptance inventories must be regenerated at the final candidate and
must reconcile selected tests, skips, zero-test filters, and public XCResult
summaries.

## Current TestInventoryRecord — 2026-08-13 clean-tip qualification

This append-only record supersedes the preceding source/test counts for clean
source tip `9e1d2ff1ee11756f24689c1acbb89149d9047dd9`.

| Inventory | Count | Basis |
|---|---:|---|
| Integration declarations | 22 | `Tests/PXEStudioIntegrationTests` |
| App declarations | 194 | `Tests/PXEStudioAppTests` |
| Service declarations | 434 | `Tests/PXEServiceKitTests` |
| Core declarations | 91 | `Tests/PXECoreTests` |
| Non-UI declarations | **741** | Sum of the four rows above |
| ProductionLaunch UI methods | **14** | `Tests/PXEStudioUITests/ProductionLaunchUITests.swift` |
| ReleaseTooling tests | **21** | Included within the 22 integration declarations |

Authoritative retained qualification:

- `/Users/terry/Documents/PXE-Evidence/2026-08-13/canonical-completion-20260813T185532Z/swift64-9e1d2ff-20260813T2005Z/public-summary.json`
  reports `Passed`, 741 total, 741 passed, 0 failed, and 0 skipped.
- The same directory retains `nonui.xcresult`, build/test logs,
  `declaration-inventory.txt`, `qualification-record.txt`, and
  `file-sha256.txt`.
- The qualification record binds Xcode 27 beta 5 `27A5237l`, Apple Swift 6.4
  `swiftlang-6.4.0.30.4`, SDK 27.0, Package tools 6.4, `.v6`,
  `SWIFT_VERSION=6.0`, and complete strict concurrency at the clean source
  tip above.

This is authoritative clean-tip source/test/toolchain evidence only. It does
not claim UI 14/14, accessibility, live PXE, Windows provider/guest,
package/install, fresh-clone release, soak, or Section 19.1 completion.

## Current TestInventoryRecord — exact HEAD `0984846` qualification — 2026-08-13T19:10:04Z

The clean current HEAD is documentation-only beyond the previously qualified
source tip, but this exact-tip rerun binds the retained proof to
`09848462f2c53aad8cf8fd359bdd732401c844dc`.

| Inventory | Count | Result |
|---|---:|---|
| Integration declarations | 22 | Passed |
| App declarations | 194 | Passed |
| Service declarations | 434 | Passed |
| Core declarations | 91 | Passed |
| Non-UI declarations | **741** | **741 passed, 0 failed, 0 skipped** |
| ProductionLaunch UI methods | **14** | Inventory only; not run by this non-UI selection |
| ReleaseTooling tests | **21** | Included in the 22 integration declarations |

Authoritative exact-tip result:

- `/Users/terry/Documents/PXE-Evidence/2026-08-13/canonical-completion-20260813T185532Z/swift64-0984846-20260813T190959Z/public-summary.json`
  reports `Passed`, 741 total, 741 passed, 0 failed, and 0 skipped.
- The same root retains `nonui.xcresult`, build/test logs,
  `qualification-record.txt`, `declaration-inventory.txt`, and
  `file-sha256.txt`; the qualification record reports an empty worktree at
  capture and the exact Xcode 27 beta 5 / Apple Swift 6.4 settings.

This remains source/test/toolchain evidence only. It does not close the
inconclusive live Q0 attempt or any later MUST gate.

## Current TestInventoryRecord — exact HEAD `ca8a828` qualification — 2026-08-14T09:15:00Z

This record captures the dynamic declaration inventory and clean-tip qualification
at `ca8a8288597379ee0790ce792376e1a49f85c345` with Xcode 27 beta 5 `27A5237l`, Apple
Swift 6.4 (`swiftlang-6.4.0.30.4`), SDK 27.0, Package tools 6.4, `.v6` language mode,
and complete strict concurrency.

| Inventory | Count | Result |
|---|---:|---|
| Integration declarations | 23 | Passed (1 composition + 22 ReleaseTooling) |
| App declarations | 195 | Passed |
| Service declarations | 436 | Passed |
| Core declarations | 91 | Passed |
| Non-UI declarations | **745** | **745 passed, 0 failed, 0 skipped** (748 device aggregate with dynamic parameters; 743 top-level runner entries) |
| ProductionLaunch UI methods | **14** | Inventory only; separate UI lane |
| ReleaseTooling tests | **22** | **22 passed, 0 failed, 0 skipped** (tested both unsandboxed and sandboxed) |

Authoritative exact-tip result:

- `/Users/terry/Documents/PXE-Evidence/2026-08-14/swift64-42d64ae-20260814T0840Z/public-summary.json`
  reports `Passed`, 743 total, 743 passed, 0 failed, and 0 skipped.
- `/Users/terry/Documents/PXE-Evidence/2026-08-14/swift64-42d64ae-20260814T0840Z/ReleaseTooling-summary.json`
  reports `Passed`, 22 total, 22 passed, 0 failed, and 0 skipped.
- The same root retains `nonui.xcresult`, `ReleaseTooling.xcresult`,
  `qualification-record.txt`, `declaration-inventory.txt`, and `file-sha256.txt`.

