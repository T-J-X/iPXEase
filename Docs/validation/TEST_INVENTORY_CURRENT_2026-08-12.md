# Current TestInventoryRecord — 2026-08-12

Source tree measured at the clean current `HEAD` (verify with
`git rev-parse HEAD`). This is a declaration inventory, not a claim that the
complete current tree has passed.

| Inventory | Count | Basis |
|---|---:|---|
| Integration declarations | 21 | `Tests/PXEStudioIntegrationTests` |
| App declarations | 184 | `Tests/PXEStudioAppTests` |
| Service declarations | 404 | `Tests/PXEServiceKitTests` |
| Core declarations | 88 | `Tests/PXECoreTests` |
| Non-UI declarations | **697** | Sum of the four rows above |
| ProductionLaunch UI methods | **14** | `Tests/PXEStudioUITests/ProductionLaunchUITests.swift` |
| ReleaseTooling tests | **19** | `Tests/PXEStudioIntegrationTests/ReleaseToolingTests.swift` |

The owner-supplied current floor was 695 (21 integration + 184 app + 402
service + 88 core). The dynamic current tree is two declarations higher:
the six-test `OnDemandMediaCacheTests` file adds two declarations beyond that
floor after accounting for the already present service work. The actual 697
declaration count is therefore authoritative for this worktree; it is not
silently rounded down to 695.

The retained independent ReleaseTooling evidence remains 19 passed, 0 failed,
0 skipped under the Xcode beta-5 harness. The current Stage 4 source subset
retained here is not a full-tree regression: the public summaries are
64/64 for the selected Core+Service SourceLease contracts and 34/34 for the
current app-facing SourceLease checks.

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

The prior 681 record remains historical. Every future acceptance inventory
must be regenerated at the final candidate and must reconcile selected test
plans, zero-test filters, skips, and retained public XCResult summaries.
