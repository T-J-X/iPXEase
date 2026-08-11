# PXEase current source test inventory — 2026-08-11

This is the current source-declaration inventory for the peer-fix worktree. It
is not a final acceptance record; the canonical beta-5 run and its retained
result remain authoritative for executed-test counts.

## Current declaration floor

| Area | Source declarations |
| --- | ---: |
| `Tests/PXEStudioIntegrationTests` | 21 |
| `Tests/PXEStudioAppTests` | 181 |
| `Tests/PXEServiceKitTests` | 394 |
| `Tests/PXECoreTests` | 85 |
| **Non-UI total** | **681** |
| `Tests/PXEStudioUITests` `test*` methods | 14 |

The 181 app declarations include the configured-to-unconfigured transition
regression for `ProductionStudioService.adapt`. The peer-review snapshot was
680 non-UI declarations (21 + 180 + 394 + 85); this one-test increase is
intentional and must be reflected by later canonical evidence. Earlier 678,
667, and other floors in historical validation records are retained as
historical observations and are not the current floor.

## Reproducible inventory command

From the repository root:

```zsh
for d in Tests/PXEStudioIntegrationTests Tests/PXEStudioAppTests Tests/PXEServiceKitTests Tests/PXECoreTests; do
  printf '%s ' "$d"
  rg -n '^[[:space:]]*@Test\b' "$d" | wc -l
done
printf '%s ' 'Tests/PXEStudioUITests methods '
rg -n '^[[:space:]]*func test[A-Z]' Tests/PXEStudioUITests | wc -l
```

This inventory intentionally counts source declarations. A final acceptance
record must additionally retain the complete beta-5 test result and reconcile
its executed counts against this floor.
