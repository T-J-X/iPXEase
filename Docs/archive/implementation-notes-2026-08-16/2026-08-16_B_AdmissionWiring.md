# Change Phase B — Admission wiring: mounted-evidence classification, pending→attached upgrade, fast Add to Library

- Commit: (this phase — see git log)
- Date: 2026-08-16
- Program: PXEase in-app architecture; handover `Docs/HANDOVER_FOR_NEW_CHAT_2026-08-16.md` section 4.B
- Preceded by: `c36fde0` (Gemma classifier wrapper, phase A-NEXT)

## What shipped

The folder-source admission now classifies with **mounted volume evidence**
(the deterministic classifier needs the mount for a family verdict;
filename-only stays actionRequired), the metadata-fast (pendingVerification)
card is **upgraded in place** by the full content verification (or folded into
an existing canonical image when the exact bytes already match), and the app
exposes the **fast "Add to Library"** action for unverified discovered ISOs.

### Flow after this phase

1. **Fast add** (unverified ISO → `Add to Library` in the ISO Folders sheet):
   metadata-only admission → card appears immediately, `pendingVerification`
   note, filename-only classification (actionRequired). No full-file work.
2. **Verify Identity / Verify Again** (full path): the ISO is hash-verified,
   then **mounted read-only** (source-inspection ledger, descriptor-seal
   cross-check) and classified with mounted evidence. On any inspection
   failure the admission falls back to filename-only classification.
3. **In-place upgrade**: verifying a `pendingVerification` observation binds
   the exact digest and the mounted-evidence classification to the SAME
   canonical image (disposition `.upgradedVerification`, identity →
   `.attached`). If the bytes already match another canonical image, the
   pending card is **deleted** and the observation attaches to the existing
   image (dedup fold, disposition `.attached`).
4. **Admission with a family verdict**: the card records family/edition/
   firmware/required paths/kernel arguments (children tables are now
   populated at admission) but stays **actionRequired** — schema 13 forbids
   referenced-only images from claiming bootability; the Ready state and the
   initial boot profile come from the existing preparation flow
   (`prepareReferencedImage`, `createInitialProfile: true`).

## Files changed

### PXECore
- `SourceObservationIdentityModels.swift` — new disposition case
  `.upgradedVerification`; result identity projection maps it to `.attached`.

### PXEServiceKit
- `ManagedLibrary.swift` —
  - `sourceInspectionMountLedger` (`State/source-iso-mount.json`) for
    user-owned source ISOs outside the managed library.
  - `classifySourceObservationWithMountedEvidence(bookmarkData:sourceFilename:expectedSeal:)`:
    resolves the request's file bookmark, cross-checks `lstat` seal vs the
    verified descriptor seal, mounts read-only via the ledger, classifies
    mounted, detaches + clears. Inspection failure is advisory (filename-only
    fallback); cancellation propagates with cleanup. Wired into the FULL
    verification path of `prepareLibrarySourceObservationReconciliation`
    (the metadata-fast path never mounts).
  - Commit wrapper rebuilds the cached catalog for `.upgradedVerification`
    as well as `.admittedReferenced`.
- `CatalogStore.swift` —
  - `commitLibrarySourceObservationReconciliation` gains the pending-upgrade
    branch: `verifyOnly` + known digest + `pendingVerification` identity →
    `upgradePendingReferencedImage` (in-place upgrade or dedup fold), then
    identity persisted `.attached`.
  - `readPendingReferencedImageRow` (digest must be NULL, byte count must
    match — else fail closed), `admissionClassification` (shared
    classification normalization), `replaceImageChildren` now also runs on
    admission + upgrade so firmware/required-path/kernel-argument rows land
    with the family verdict.
  - Referenced-only admission state is always `actionRequired`
    (schema-13 boot-claim invariant); the family verdict rides in the
    classification columns.
- `DiskImageMounter.swift` — `DiskImageMountLedger` gains
  `allowExternalSourceISOs`; external `.iso` paths (outside the managed
  root) become ledgerable only when the flag is set (managed-root rule stays
  strict). Ledger remains the crash-recovery boundary for inspection mounts.

### PXEStudioApp
- `StudioService.swift` (protocol + legacy XPC lane) and
  `InProcessStudioService.swift` — `addLibrarySourceObservationAsReference(
  source:observation:preferMetadataVerification:)`; the fast variant requires
  `identity == nil` and builds metadata-only admission evidence
  (fingerprint + byte count, `contentSHA256: nil`).
- `StudioAppModel.swift` — `fastAddLibrarySourceObservationAsReference(_:)`
  (fast add with snapshot + listing refresh; operation label
  "Adding <file> from folder metadata…"); the verify flow now refreshes the
  Image Library snapshot when the disposition is `.upgradedVerification` or
  `.attached`.
- `StudioISOFoldersSheet.swift` — new `Add to Library` (bordered) action for
  `identity == nil` rows alongside Verify Identity; accessibility id
  `images.discovered.<id>.fastAddReference`; pending rows keep "Verify Again".

## Tests added (all model-free; no real mounts)

- `Tests/PXEServiceKitTests/SourceObservationRuntimeTests.swift`
  - `verificationUpgradesPendingReferencedCardInPlace` — fast add → pending
    card (digest NULL) → verifyOnly → same card upgraded (digest bound,
    identity `.attached`, disposition `.upgradedVerification`, exactly one
    canonical image, snapshot projects it).
  - `verificationFoldsPendingCardIntoMatchingCanonicalImage` — second source
    with identical bytes → hashed image; original fast-add pending card →
    verifyOnly folds it into the hashed image (pending deleted, location
    count 2, identity attached to the match).
- `Tests/PXEServiceKitTests/SourceObservationMountedClassificationTests.swift`
  (new suite, 3 tests) — stub `ISOClassifying` + stub `DiskImageMounting`:
  - full-path admission classifies with mounted evidence (family recorded,
    firmware children persisted, actionRequired per schema 13, source ledger
    clean after detach);
  - a failed inspection mount falls back to filename-only and the admission
    still succeeds;
  - a swapped source file fails closed in the verification's bookmark layer
    before any mount.
- `Tests/PXEStudioAppTests/SourceRefreshTests.swift`
  - `fastAddAdmitsUnverifiedObservationFromFolderMetadata` — fast add issues
    `preferMetadataVerification: true`, applies the pending result, refreshes
    snapshot + listing.
  - `fastAddRequiresUnverifiedObservation` — verified observations are
    refused.
- `Tests/PXEStudioAppTests/StudioServiceStub.swift` — stub records the
  `preferMetadataVerification` flag.

## Verification

- Focused suites green: `SourceObservation*` (23 + 6), `SourceRefreshTests`
  (25), `CatalogStoreTests` (51), `LibrarySourceTests` (71), `InProcess*` (6+).
- Full `swift test`: only the pre-existing flip-era failures remain
  (ProductionCompositionTests/Integration, QualificationCaptureLaunchTests,
  LocalHelperPackagingTests, BackendLogic mount-timing) — none in this phase.
- `./Scripts/build-local-helper-installer.sh` — completed. Candidate
  `PXEStudio-local-helper-0.1.0-1-20260816T073357Z.pkg`; app CDHash
  `15e2e6e25aa54e5143a3fd5bdc99c48d446c69ea`, helper CDHash
  `a6854980b9a36b816e27b1caddfa1d8d26e7bbfe` (helper unchanged by this phase).

## Post-install hotfix (live-bug, same phase)

The operator's installed B candidate surfaced a blocking preflight on the real
`/Users/terry/Documents/ISOS` catalog: **"The catalog contains invalid
canonical image metadata."** Root cause and fix:

- The metadata-fast admission records the filename-known family verdict
  (CachyOS/Nobara → `custom`) on referenced-only cards. The SQLite schema-13
  layer allows that for identity-backed cards, but the persisted-model
  validation (`validateCatalogForPersistence`'s `managedFilenameIsValid`)
  was stricter and rejected every whole-catalog `save()` round-trip
  (reconcile/import paths) — blocking the app.
- Fix 1: the model-layer rule now only pins `state == .actionRequired` for
  nil-storedFilename cards; the identity exemption stays in the SQLite layer,
  which every load passes through.
- Fix 2 (latent): when a source scan marks the last active identity `stale`
  (the ISO changed on disk), `downgradeOrphanedReferencedImageClaims` resets
  the orphaned card's classification claims so the boot-claims check still
  passes instead of blocking the next load.
- Regression tests: `familyKnownFastCardSurvivesSaveRoundTrip` and
  `staleObservationDowngradesOrphanedClaims` (mounted-evidence suite).
- The operator's live catalog needs NO manual repair: the fixed candidate
  loads the existing rows as-is.

## Human gates

1. **RB7-HG-HELPER-ADMIN install gate**: after this phase's commit + build,
   the operator installs the candidate in their own Terminal:
   `sudo installer -pkg dist/local-helper/<candidate>.pkg -target /`
   then spot-checks against `/Users/terry/Documents/ISOS`: fast Add to
   Library on an unverified ISO → pending card; Verify Again → card upgraded
   in place (family verdict when the mount succeeds).
2. **HF/Gemma gate** (unchanged from phase A-NEXT): the model payload lands
   whenever the operator runs `./Scripts/convert-gemma-classifier.sh` after
   the browser-side license/token steps; until then the tier is inert and the
   deterministic mounted-evidence classification carries the flow.

## Next phases (handover order)

- C — user-level data plane (dnsmasq/HTTP as the user; Start from the
  in-process lane).
- D — mini-TFTP runner (Phase C).
- E — Advanced mode (Phase D).
- F — finish (Phase E: single .app, runbook remap).
