# Current TestInventoryRecord — 2026-08-13 checkpoint

Source/test tree measured for the current Stage 6 checkpoint at clean commit
`5837420`. The public beta-5 result below is a single current-tip non-UI
campaign under the exact Apple Swift 6.4/Xcode 27 beta-5 toolchain; the
separate driver-focused result is supporting evidence only. This is a
declaration inventory and test-result record, not a package/install/release
qualification.

| Inventory | Count | Basis |
|---|---:|---|
| Integration declarations | 21 | `Tests/PXEStudioIntegrationTests` |
| App declarations | 186 | `Tests/PXEStudioAppTests` |
| Service declarations | 419 | `Tests/PXEServiceKitTests` |
| Core declarations | 91 | `Tests/PXECoreTests` |
| Non-UI declarations | **717** | Sum of the four rows above |
| ProductionLaunch UI methods | **14** | `Tests/PXEStudioUITests/ProductionLaunchUITests.swift` |
| ReleaseTooling tests | **20** | `Tests/PXEStudioIntegrationTests/ReleaseToolingTests.swift` |

The owner-supplied 695 floor is historical. The dynamic current tree is 717
(21 integration + 186 app + 419 service + 91 core); this is authoritative for
the active tree and is not silently rounded down. The current-tip beta-5
campaign proves 717/717 passed, 0 failed, 0 skipped on My Mac arm64. Its 21
Integration declarations include all 20 ReleaseTooling tests plus one other
integration declaration. A separate current-tip selection proves 17/17
Windows driver/install tests passed, 0 failed/skipped.

The exact public results are retained at:

- `/Users/terry/Documents/PXE-Evidence/2026-08-13/swift64-5837420-20260813T1230Z/nonui.xcresult` — 717/717, 0 failed/skipped; public summary `public-summary.json`. The retained qualification record binds the result to commit `5837420`, Xcode build `27A5237l`, Apple Swift `6.4 (swiftlang-6.4.0.30.4)`, SDK 27.0, Package tools 6.4, language mode `.v6`/`SWIFT_VERSION=6.0`, and `SWIFT_STRICT_CONCURRENCY=complete`.
- `/Users/terry/Documents/PXE-Evidence/2026-08-13/phase0-capture-ownership-c444aba/ReleaseTooling-c444aba.xcresult` — 21/21, 0 failed/skipped; public summary `ReleaseTooling-c444aba-summary.json`.
- `/Users/terry/Documents/PXE-Evidence/2026-08-13/stage6-current-tip-driver-contracts/WindowsDriverCurrentTip-20260813-productname.xcresult` — 17/17, 0 failed/skipped; public summary `WindowsDriverCurrentTip-20260813-productname-summary.json`.

- `/Users/terry/Documents/PXE-Evidence/2026-08-12/stage4-sourcelease-leasecache-20260812/Stage4-current-tip-xctestrun-service-all-20260812.xcresult` — 414/414.
- `/Users/terry/Documents/PXE-Evidence/2026-08-12/stage5-profile-action-required-20260812/Stage5CoreFull-v5.xcresult` — 91/91.
- `/Users/terry/Documents/PXE-Evidence/2026-08-12/stage4-sourcelease-leasecache-20260812/Stage4-current-tip-app-all-wake-v3-20260812.xcresult` — 185/185 after the wake/reconcile fix.
- `/Users/terry/Documents/PXE-Evidence/2026-08-12/stage4-sourcelease-leasecache-20260812/Stage4-current-tip-xctestrun-integration-all-v5-20260812.xcresult` — 20/20 after the harness repair.
- `/Users/terry/Documents/PXE-Evidence/2026-08-12/stage6-driver-contract-20260812/Stage6DriverContract-v5.xcresult` — 13/13, 0 failed/skipped, covering the current Windows driver inventory, payload-closure, exact selection, trust/phase, malformed-INF, and no-driver contract selections.

The focused filter attempt is retained as diagnostic only because Swift
Testing ran zero methods when given XCTest-style method names. The complete
Integration selection is the authoritative ReleaseTooling result.

The declaration check is reproducible from the repository root:

```zsh
for d in Tests/PXEStudioIntegrationTests Tests/PXEStudioAppTests Tests/PXEServiceKitTests Tests/PXECoreTests; do
  rg -n '^[[:space:]]*@Test\b' "$d" | wc -l
done
rg -n '^[[:space:]]*func test[A-Z]' \
  Tests/PXEStudioUITests/ProductionLaunchUITests.swift | wc -l
rg -n '^[[:space:]]*@Test\b' \
  Tests/PXEStudioIntegrationTests/ReleaseToolingTests.swift | wc -l
```

The prior 681/706/708/710/716 records remain historical. Every future acceptance inventory
must be regenerated at the final candidate and must reconcile selected test
plans, zero-test filters, skips, and retained public XCResult summaries.

The earlier component bundles and Stage 6 focused result remain historical
records for their source checkpoints. The current 717-declaration inventory is
backed by the single current-tip public result above, bound to `5837420` after
the typed Windows SMB-admission and manual-profile slice. The 717-declaration inventory does not
close installed,
runtime lifecycle, package, or final-soak gates.
