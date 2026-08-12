# Current TestInventoryRecord — 2026-08-12

Source/test tree measured at checkpoint base `5a5fb77` plus the pending
helper-agnostic wake/reconcile source fix. The beta-5 component results below
were built and executed after the fix. This is a declaration inventory and
component-result reconciliation, not a package/install/release qualification.

| Inventory | Count | Basis |
|---|---:|---|
| Integration declarations | 20 | `Tests/PXEStudioIntegrationTests` |
| App declarations | 185 | `Tests/PXEStudioAppTests` |
| Service declarations | 414 | `Tests/PXEServiceKitTests` |
| Core declarations | 89 | `Tests/PXECoreTests` |
| Non-UI declarations | **708** | Sum of the four rows above |
| ProductionLaunch UI methods | **14** | `Tests/PXEStudioUITests/ProductionLaunchUITests.swift` |
| ReleaseTooling tests | **19** | `Tests/PXEStudioIntegrationTests/ReleaseToolingTests.swift` |

The owner-supplied 695 floor is historical. The dynamic current tree is 708
(20 integration + 185 app + 414 service + 89 core); this is authoritative for
the active tree and is not silently rounded down. The current beta-5 component
campaign has public non-zero results for Service 414/414, Core 89/89, App
185/185, and Integration 20/20. The Integration result includes all 19
ReleaseTooling declarations plus one other integration declaration.

The exact public results are retained at:

- `/Users/terry/Documents/PXE-Evidence/2026-08-12/stage4-sourcelease-leasecache-20260812/Stage4-current-tip-xctestrun-service-all-20260812.xcresult` — 414/414.
- `/Users/terry/Documents/PXE-Evidence/2026-08-12/stage4-sourcelease-leasecache-20260812/Stage4-current-tip-xctestrun-core-all-20260812.xcresult` — 89/89.
- `/Users/terry/Documents/PXE-Evidence/2026-08-12/stage4-sourcelease-leasecache-20260812/Stage4-current-tip-app-all-wake-v3-20260812.xcresult` — 185/185 after the wake/reconcile fix.
- `/Users/terry/Documents/PXE-Evidence/2026-08-12/stage4-sourcelease-leasecache-20260812/Stage4-current-tip-xctestrun-integration-all-v5-20260812.xcresult` — 20/20 after the harness repair.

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

The prior 681/706 records remain historical. Every future acceptance inventory
must be regenerated at the final candidate and must reconcile selected test
plans, zero-test filters, skips, and retained public XCResult summaries.

The complete current non-UI tree is reconciled from four public non-zero
component bundles rather than claimed as one single-process run. The current
SourceLease acceptance remains the bounded 138/138 commit-bound selection plus
130/130 controls result; the 708 component campaign does not close installed,
runtime lifecycle, package, or final-soak gates.
