# Current TestInventoryRecord — 2026-08-13 Q2 checkpoint

This record supersedes the 2026-08-12 inventory for checkpoint `f51dc61`
(`Harden Windows SMB session transaction boundary`). Counts are derived from
the current source tree and the single full non-UI beta-5 campaign below.
This is source/test evidence only; it is not package, install, client, or
release evidence.

| Inventory | Count | Basis |
|---|---:|---|
| Integration declarations | 21 | `Tests/PXEStudioIntegrationTests` |
| App declarations | 191 | `Tests/PXEStudioAppTests` |
| Service declarations | 430 | `Tests/PXEServiceKitTests` |
| Core declarations | 91 | `Tests/PXECoreTests` |
| Non-UI declarations | **733** | Sum of the four rows above |
| ProductionLaunch UI methods | **14** | `Tests/PXEStudioUITests/ProductionLaunchUITests.swift` |
| ReleaseTooling tests | **20** | `Tests/PXEStudioIntegrationTests/ReleaseToolingTests.swift` |

The full campaign used Xcode 27 beta 5 build `27A5237l`, Apple Swift 6.4
(`swiftlang-6.4.0.30.4`), SDK 27.0, Package tools 6.4, language mode `.v6` /
`SWIFT_VERSION=6.0`, and `SWIFT_STRICT_CONCURRENCY=complete`. It performed one
build-for-testing followed by test-without-building for the four non-UI test
targets, with no zero-test filter and parallel testing disabled.

Authoritative full result:

- `/Users/terry/PXE-Evidence/2026-08-13/q2-full-nonui-20260813T-current/public-summary.json`
  — top-level `totalTestCount=733`, `passedTests=733`, `failedTests=0`,
  `skippedTests=0`, `result=Passed`.
- The retained qualification directory is
  `/Users/terry/PXE-Evidence/2026-08-13/q2-full-nonui-20260813T-current/`.

The focused Q2 transaction result is supporting evidence:

- `/Users/terry/PXE-Evidence/2026-08-13/q2-transaction-tests-20260813T-current-rerun/WindowsInstallTests.xcresult`
  — 21 executed, 21 passed, 0 failed, 0 skipped.

The prior 717-declaration record and all earlier counts remain historical.
Future acceptance inventories must be regenerated at the final candidate and
must reconcile selected tests, skips, zero-test filters, and public XCResult
summaries.
