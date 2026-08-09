# Catalog publication recovery — 2026-08-10

This slice closes one local correctness gap in profile/order mutations. Before
this change, SQLite metadata could commit and a subsequent immutable boot-menu
publication could fail without a durable retry receipt. The old Active
generation remained authoritative, but the failed mutation was not represented
in the catalog operation ledger.

The runtime now records a `publishCatalog` operation before a profile removal,
upsert, or reorder commit. It advances the same receipt to `complete` after the
new generation is active, or to retryable `awaitingAction` after a publication
failure. Startup and snapshot reconciliation retry pending records against the
current catalog; the Active generation is never reconstructed from mutable
desired profiles. Existing image-operation journaling and fail-closed publisher
validation remain unchanged.

Evidence retained for this slice:

- Direct Xcode 27 arm64 Debug `build-for-testing` passed:
  `.build/validation/publication-recovery-build-20260810.log`.
- Focused `PXECoreTests/ReferencedImagePreparationModelTests` passed 6/6,
  including the retryable `publishCatalog` receipt contract:
  `.build/validation/publication-recovery-focused-20260810.log`.
- The attempted `PXEServiceKitTests/CatalogStoreTests` invocation built and
  launched successfully but Xcode 27 selected zero XCTest cases; it is not
  counted as test evidence. The package-level Swift runner could not start on
  this host because its `xcrun` arm64/arm64e loader is incompatible.

This is local implementation evidence only. It does not qualify Ubuntu or
Windows client publication, Q0/Q1/Q2, physical PXE, helper replacement, or
signed distribution.
