# Current TestInventoryRecord — 2026-08-12

Source/test tree measured at clean source tip `c29040c`; the current repository
audit tip is `2936758` and contains documentation-only corrections afterward.
This is a declaration inventory, not a claim that the complete current tree has passed or that it is
package/install/release-qualified.

| Inventory | Count | Basis |
|---|---:|---|
| Integration declarations | 20 | `Tests/PXEStudioIntegrationTests` |
| App declarations | 184 | `Tests/PXEStudioAppTests` |
| Service declarations | 413 | `Tests/PXEServiceKitTests` |
| Core declarations | 89 | `Tests/PXECoreTests` |
| Non-UI declarations | **706** | Sum of the four rows above |
| ProductionLaunch UI methods | **14** | `Tests/PXEStudioUITests/ProductionLaunchUITests.swift` |
| ReleaseTooling tests | **19** | `Tests/PXEStudioIntegrationTests/ReleaseToolingTests.swift` |

The owner-supplied current floor was 695 (21 integration + 184 app + 402
service + 88 core). The dynamic current tree is 706 (20 integration + 184
app + 413 service + 89 core); this is authoritative for the active worktree
and is not silently rounded down. The current Stage 4 source-exit selection
retained 138/138 passed across its selected suites (15 Core + 57 ServiceKit +
66 StudioApp), not the complete 706-test tree. The commit-bound result is
`Stage4SourceLeaseCommit-c5a1a1d.xcresult`.

The retained independent ReleaseTooling evidence remains 19 passed, 0 failed,
0 skipped under the Xcode beta-5 harness. The current Stage 4 source subset
retained here is not a full-tree regression: the current public Stage 4
source-exit summary is 138/138 passed for its selected Core, Service, and App
suites.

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

The current test-only `c29040c` change moved the production-artifact guard
from the integration bundle to the service bundle, so the total remains 706
while the split changes from 21/412 to 20/413. The full current non-UI attempt
is not a green inventory result: it is retained as INCONCLUSIVE at a hosted
Secure Boot fixture path boundary. The accepted current SourceLease evidence
is the bounded 138/138 commit-bound selection plus 130/130 controls result,
not a complete-tree claim.
