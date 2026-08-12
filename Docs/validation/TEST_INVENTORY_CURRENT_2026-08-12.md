# Current TestInventoryRecord — 2026-08-12

Source/test tree measured for the Stage 6 driver-contract checkpoint at commit
`7a3c7e5`; the beta-5 component results below are historical Stage 5 component
results plus the current focused Stage 6 result. This is a declaration
inventory and component-result reconciliation, not a package/install/release
qualification.

| Inventory | Count | Basis |
|---|---:|---|
| Integration declarations | 20 | `Tests/PXEStudioIntegrationTests` |
| App declarations | 185 | `Tests/PXEStudioAppTests` |
| Service declarations | 418 | `Tests/PXEServiceKitTests` |
| Core declarations | 91 | `Tests/PXECoreTests` |
| Non-UI declarations | **714** | Sum of the four rows above |
| ProductionLaunch UI methods | **14** | `Tests/PXEStudioUITests/ProductionLaunchUITests.swift` |
| ReleaseTooling tests | **19** | `Tests/PXEStudioIntegrationTests/ReleaseToolingTests.swift` |

The owner-supplied 695 floor is historical. The dynamic current tree is 714
(20 integration + 185 app + 418 service + 91 core); this is authoritative for
the active tree and is not silently rounded down. The retained Stage 5 beta-5
component campaign has public non-zero results for Service 414/414, Core
91/91, App 185/185, and Integration 20/20. The current Stage 6 focused
selection adds the driver-contract declarations and proves 13/13 in the
current worktree; it is not a claim that all 418 Service declarations have
been rerun after the Stage 6 edits. The Integration result includes all 19
ReleaseTooling declarations plus one other integration declaration.

The exact public results are retained at:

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

The prior 681/706/708/710 records remain historical. Every future acceptance inventory
must be regenerated at the final candidate and must reconcile selected test
plans, zero-test filters, skips, and retained public XCResult summaries.

The complete current non-UI tree is reconciled from four historical public
non-zero component bundles plus the current focused Stage 6 result rather than
claimed as one single-process run. The Stage 5 profile/editor evidence is
retained separately: Core 91/91, PXEServiceKit 414/414, and PXEStudioApp
185/185. The current Stage 6 focused result is 13/13. The 714-declaration
inventory does not close installed,
runtime lifecycle, package, or final-soak gates.
