# S4 import, validation, and atomic publication — 2026-07-29

## Result

S4 is `GATE_PASSED_LOCAL`.

Imports and removals now expose cancellable pre-commit work, restore or remove
every journalled filesystem effect before recording a durable terminal outcome,
and retain the established fail-stop behavior once a catalog commit may be
visible. Capacity admission is deterministic and occurs before an import journal
or managed byte is created. Boot publication continues to activate one complete,
immutable generation through an atomic pointer replacement.

## Cancellation, recovery, and rollback evidence

S4 covers:

- explicit task-cancellation checks at the import and removal pre-commit phase
  boundaries;
- import cancellation that removes copied ISO and extraction paths before the
  durable terminal record is written;
- removal cancellation that restores exact staged targets before terminal state;
- a visible **Cancel Import** action in the library and primary toolbar, with
  user cancellation treated as an expected outcome rather than an alert;
- restart-stable operation summaries that distinguish cancellation from failure;
- an additive cancellation marker on the existing durable `failed` stage, so a
  previous binary can still decode and safely treat the record as terminal;
- preserved post-commit reconciliation, retry, exact-target identity checks, and
  fail-stop handling when the durable catalog outcome cannot be established.

### Removal scope clarification — 2026-08-01

In the original S4 evidence, “removal” meant the then-supported managed ISO and
extracted-asset targets. The location-semantic slice strengthens that path by
resolving every selected managed copy to an exact persisted location ID,
sealing device/inode/type/size/digest identity during preflight, rechecking the
complete location listing and every sealed identity during execution, staging
unique exact paths, restoring all staged copies before commit on failure, and
recording a successfully deleted managed location as Missing. Disclosed exact
location IDs are now also valid inputs to a single-purpose selective preflight.
Only an available normalized non-primary managed copy is eligible. The helper
verifies and identity-seals the retained canonical primary, returns a bounded
redacted consequence naming every remaining location, preserves canonical
readiness, and proves post-commit recovery from the selected row's Missing
state.

This closes the local IL-30 contract, including the production confirmation's
canonical image, exact file, reclaimed bytes, retained boot copy, and complete
remaining-location model. Generalized source-linked detachment, a complete
cache taxonomy, and user-owned referenced-file deletion remain incomplete or
deliberately fail closed. IL-29, IL-31, and IL-32 are not closed by this
evidence.

## Capacity and generation-atomic publication evidence

- A deterministic low-space regression proves rejection happens before an
  operation journal record or managed file is created.
- Existing injected-fault coverage verifies every publication failure preserves
  the active bootable generation.
- A concurrent-reader regression repeatedly opens `/boot/menu.ipxe` while a new
  generation activates and proves every opened descriptor contains one complete
  old or new menu, never a mixed publication.
- Existing tests retain immutable payloads for Active and Previous, validate
  scripts and permissions before activation, reject unsafe or changed assets,
  recover a known-good generation, and keep destructive cleanup behind durable
  self-contained-generation proof.

## Commands and exact results

### Swift package

The complete package suite passed with the Xcode 27 beta 3 Swift toolchain and
its matching SDK and test-library paths:

| Test target | Passed |
|---|---:|
| `PXEStudioIntegrationTests` | 2 |
| `PXEStudioAppTests` | 18 |
| `PXEServiceKitTests` | 159 |
| `PXECoreTests` | 33 |
| **Total** | **212** |

An initial focused journal/removal run executed 20 relevant tests successfully. Its
aggregate command returned nonzero only because SwiftPM also launched unrelated
app and integration bundles without the package-framework search path. The full
suite used the complete documented environment and exited 0; no test was
weakened or skipped. After closing the final pre-admission cancellation race, a
12-test journal run and the complete 212-test suite both exited 0. The final full
suite used `--no-parallel`; an immediately preceding parallel run was stopped
after an unrelated existing child-process timeout test stalled in
`waitUntilExit` under concurrent execution.

### Generated Xcode project and application build

`xcodegen generate --spec project.yml` added the import-cancellation regression
to the generated project. The unsigned arm64 Debug build completed with
`** BUILD SUCCEEDED **`:

```text
/Applications/Xcode-27-beta-3.app/Contents/Developer/usr/bin/xcodebuild
  -project PXEStudio.xcodeproj
  -scheme "PXE Studio"
  -configuration Debug
  -derivedDataPath .build/xcode-s4-arm64
  build ARCHS=arm64 ONLY_ACTIVE_ARCH=YES
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
```

`Scripts/verify-production-app-content.sh` passed on the resulting app.

## Practical security closure

The S4 review stayed bounded to the changed import, journal, removal,
publication-reader, and cancel-action paths under the intended home-LAN appliance
model. The additive terminal marker was selected specifically to preserve binary
rollback decode behavior. No remote boundary, new filesystem authority, or new
untrusted sink was introduced. The bounded review is preserved in sealed scan
bundle `b6f3cfc57b6782a744fad3c03a31d2f63a62b17b_20260729T140222Z`; it reports no
security findings.

## Gate decision

The S4 software gate is closed locally: cancellation, pre-commit rollback,
restart recovery, capacity admission, backward-decodable durable state,
generation-atomic publication, complete package tests, and a
production-composition arm64 app build all pass. S5 may build on this evidence.
