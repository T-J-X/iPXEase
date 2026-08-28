# Change Phase L2 — Schema-13 referenced-card claims (P2)

- Commit: `99c9e05`
- Date: 2026-08-16
- Program: PXEase in-app architecture (design 13c/13d)
- Preceded by: phase L1 (heartbeat warmup grace)
- Evidence: `PXE-Evidence/2026-08-16/p2-schema13-claims-*/`

## Why

The live catalog violated schema 13: `canonical_image` carried boot claims
(`os_family='custom'` on Bazzite/CachyOS/Nobara, `kernel_arguments_present`,
firmware/kernel-argument rows) on referenced-only cards with **zero**
`source_observation_identity` rows. Mechanism proven: the daemon admission
path persists identity rows in the same transaction as the card, but
**removing a library source cascades** `library_source` →
`discovered_library_image` (ON DELETE CASCADE) → `source_observation_identity`,
orphaning the card's persisted claims. The next catalog load then threw
`catalogCorrupt: SQLite schema 13 contains boot claims for a referenced-only
canonical image` — the catalog was bricked until the operator's catalog was
repaired.

## What shipped

1. **Admission gating** (`insertReferencedCanonicalImage` /
   `admissionClassification`): the referenced card is persisted with no
   identity binding yet, so only the reference and display name are recorded
   — family/architecture `unknown`, no firmware/observed-firmware/kernel
   arguments/recipe/integrity fields, `state = actionRequired`. The
   in-session assessment is unaffected; the identity-backed verification
   upgrade (`upgradePendingReferencedImage` / `upgradeClassification`) is the
   admission-adjacent path that persists the mounted-evidence classification.

2. **Self-healing validator** (`verifyExpectedSchema` /
   `downgradeUnidentifiedReferencedImageClaims`): on any load, referenced-only
   cards without an active identity binding that still carry claims are
   downgraded to the legal minimal shape (display name + actionRequired;
   claim columns cleared; `image_firmware` / `image_observed_firmware` /
   `image_required_path` / `image_kernel_argument` / `image_asset_integrity`
   / `boot_profile` rows removed) instead of throwing `catalogCorrupt`.
   Anything the downgrade cannot clear still fails closed.

3. **Live repair** (operator's catalog, app quit): the 3 named cards were
   cleared to `unknown`/`unknown`/0 with `updated_at` bumped; the 0-byte
   `PXEase/catalog.sqlite3` stub was removed. Post-repair: claims predicate 0,
   `PRAGMA integrity_check` ok. Pre-repair database snapshot retained in the
   evidence root.

## Verification

- `SourceObservationMountedClassificationTests`: 6/6 — updated
  `fullPathAdmissionUsesMountedEvidence` (claims withheld at verified
  admission), rewritten `familyKnownFastCardSurvivesSaveRoundTrip` (claim-free
  admission + save round-trip + upgrade records claims), new
  `selfHealingValidatorDowngradesOrphanedClaims` (metadata-fast admission →
  upgrade with claims → source removal orphaning → load self-heals).
- PXEServiceKitTests: 523 tests — only the documented pre-existing failures
  remain (LocalHelperPackaging, Mini-TFTP known issue).
- Live catalog: claims predicate 3 → 0; integrity ok.

## Human gate / follow-ups

1. The next installer build carries the gated admission + self-healing
   validator; the operator's catalog is already repaired, so the first app
   launch after the install gate should load cleanly.
2. Follow-ups: P3 failure-insight producer, P4 data-root ownership.

**Operator confirmation (2026-08-16, after the RB7-HG-HELPER-ADMIN gate)**:
the new pair (`3fd56a17…`/`2cce4430…`) is installed and the operator
confirmed it is working — "all working" — including the post-gate live
checks (app launch, catalog load, no PXE server/QEMU running). The
repaired catalog loads cleanly on the new build; the self-healing
validator and the gated admission are live in the installed pair.
