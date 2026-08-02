# Selective managed-copy deletion evidence — 2026-08-02

## Outcome

PXE Studio can delete one disclosed, available, non-primary managed ISO copy
without removing the canonical image, its retained primary, extracted boot
assets, or any user-owned referenced ISO. This is the local implementation and
verification artifact for IL-12, IL-30, and the destructive-control properties
of IL-34.

## Control contract

- XPC protocol v13 adds `managedImageLocation(UUID)` as a single-purpose exact
  removal target. It cannot be mixed with aggregate managed removal, catalogue,
  extracted-asset, source-location, or user-file scopes.
- Executable preflight responses contain exactly one resolved managed location,
  a short-lived confirmation token, and a bounded redacted consequence. The
  consequence names the canonical image and affected managed filename, reports
  reclaimed bytes, and lists every remaining location with ownership,
  availability, and primary state. Bookmark bytes never cross this boundary.
- Blocked preflights carry explicit blockers and no invented consequence or
  token. Primary, foreign, referenced, legacy-hybrid, missing, unavailable, and
  unsafe targets fail before filesystem staging.
- The native Image Locations workspace exposes the destructive action only for
  an available normalized non-primary managed row. A dedicated confirmation
  sheet keeps the consequence and actions ahead of the bounded location
  inventory, updates live when its token expires, and cannot be confused with
  whole-image removal.

## Filesystem and transaction proof

Before issuing a token, the helper:

1. resolves the selected location ID inside the requested canonical image;
2. proves the selected path is a PXE Studio-owned regular file beneath
   `Library/Images` and captures its device, inode, size, timestamps, and SHA-256;
3. hashes the retained managed primary and proves its exact canonical byte count
   and SHA-256;
4. captures the retained primary's descriptor/path identity;
5. re-reads the complete revision-bound location listing after awaited work;
6. validates retained-generation self-containment before authorizing byte
   deletion.

Execution rechecks the catalog revision, complete managed-location snapshot,
retained-primary identity, and selected target identity before staging. The
existing durable removal journal then provides requested/staged/validated/
catalog-committed/publication/cleanup transitions and exact rollback. Only the
selected location becomes `Missing`; the canonical image and its existing
integrity/readiness state are preserved. The verified fixture remains `Ready`
with verified source and extracted-asset integrity.

Post-commit recovery no longer infers all managed deletion from canonical
source-integrity failure. For journal targets carrying a location ID, it reads
the authoritative redacted location state and recognizes the commit only when
every exact target is durably `Missing` at or beyond the expected catalog
revision. This makes selective crash recovery and command-ID replay idempotent
without demoting a healthy retained primary.

Recovery evidence accepts the full 256-row catalog location bound rather than
the smaller client request-target bound. Reconciliation owns the same mutation
lane as imports/removals and refreshes catalog truth per operation before any
rollback. A durable pre-commit failure also remains authoritative when a later
command legitimately deletes the same location.

## Native presentation

The Image Locations sheet now distinguishes the boot primary from referenced
availability, uses a compact row fallback, presents visible mutation progress,
and shows truthful detach consequences. Selective deletion presents:

- canonical image name;
- exact managed ISO filename;
- reclaimed byte count;
- retained available primary managed copy;
- every remaining managed or referenced location and its state;
- an explicit statement that referenced originals are untouched and the
  deleted managed row remains recorded as `Missing`.

## Focused verification

Executed against the authoritative working tree with Xcode 27 beta 3 and the
macOS 27 SDK:

- removal-focused cross-product run: 3 app adapter tests, 23 service/integration
  tests, and 5 core contract tests passed;
- protocol/model checks: 5/5 removal-model, 33/33 daemon-XPC, and 8/8
  image-location-XPC tests passed;
- app presentation-state/model checks: 12/12 Image Location Presentation and 3/3
  Image Removal Adapter tests passed;
- targeted regressions prove exact happy-path deletion, primary/foreign/
  referenced/missing blockers, retained-primary replacement rejection,
  pre-commit rollback, post-commit restart/replay, 33-target aggregate replay,
  reconciliation/import interleaving, failed-command attribution, expiry
  boundaries, preserved readiness/assets, preserved referenced bookmark/file
  authority, and exact `Missing` state;
- `git diff --check` passed.

The complete repository gate passed 474 Swift package tests (18 integration,
112 app, 282 service, and 62 core), production fixture rejection, the Q2
compatibility workflow smoke, and the generated Xcode application build. Xcode
27 beta 3 cannot link the requested x86_64 test runtime on this arm64 host, so
the documented arm64 application fallback was used and succeeded. A separate
unsigned arm64 `build-for-testing` compiled the complete app, unit-test, and UI
test targets with `** TEST BUILD SUCCEEDED **`.

## Explicit non-evidence

This slice does not prove source-observation hashing/canonical reconciliation,
automatic source-to-location availability propagation, referenced-only import
or boot, complete cache taxonomy, high-friction deletion of user-owned files,
physical PXE qualification, signing/notarization, or release soak.
The model checks above do not constitute rendered SwiftUI or runtime
accessibility evidence; runtime UI automation remains an explicit later gate.
