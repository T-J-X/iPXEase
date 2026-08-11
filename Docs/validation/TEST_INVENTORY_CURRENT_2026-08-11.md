# Current TestInventoryRecord — 2026-08-11

Source tip measured: `ed8fccb` (`Record bounded Sparkle preidentity fixtures`).

| Inventory | Count | Basis |
|---|---:|---|
| Integration declarations | 21 | `Tests/PXEStudioIntegrationTests` |
| App declarations | 181 | `Tests/PXEStudioAppTests` |
| Service declarations | 394 | `Tests/PXEServiceKitTests` |
| Core declarations | 85 | `Tests/PXECoreTests` |
| Non-UI declarations | **681** | Sum of the four rows above; retained beta-5 canonical result is green |
| ProductionLaunch UI methods | **14** | `Tests/PXEStudioUITests/ProductionLaunchUITests.swift` |
| ReleaseTooling tests | **19** | `Tests/PXEStudioIntegrationTests/ReleaseToolingTests.swift`, `@Suite("Release lifecycle tooling", .serialized)` |

The 681 non-UI floor was not rerun for reassurance. The retained current-source
beta-5 canonical result proves 21/181/394/85. The complete 19-test
ReleaseTooling suite was separately executed through the Xcode beta-5 harness:
19 passed, 0 failed, 0 skipped, retained at
`/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/ReleaseTooling-beta5-current-ed8fccb-20260811.xcresult`.

That run used scheme `PXE Studio`, destination `platform=macOS`, and
`-parallel-testing-enabled NO`. The public `xcresulttool get test-results
summary` reported `result: Passed`, `totalTestCount: 19`, and
`passedTests: 19`.

The 181 app declarations include the configured-to-unconfigured
`ProductionStudioService.adapt` transition regression. The earlier peer-review
snapshot was 680 non-UI declarations (21 + 180 + 394 + 85); older 678/667
floors are historical observations and are not the current floor.

The source declaration check is reproducible from the repository root:

```zsh
for d in Tests/PXEStudioIntegrationTests Tests/PXEStudioAppTests Tests/PXEServiceKitTests Tests/PXECoreTests; do
  printf '%s ' "$d"
  rg -n '^[[:space:]]*@Test\b' "$d" | wc -l
done
printf '%s ' 'Tests/PXEStudioUITests methods '
rg -n '^[[:space:]]*func test[A-Z]' Tests/PXEStudioUITests | wc -l
```

This record counts declarations. Executed-test acceptance additionally needs
the retained beta-5 result and public XCResult summary; the 681 non-UI floor
was not rerun merely for reassurance.
