# V14 changelog

## 2026-09-01 — Pass 09 final integration

- Finalized native Pass 09 source at
  `a99952844c2e9d1825a054200d3e35507fc82551`, tree
  `6ec0b5fe14e622ead2b32f5620d04a3d95944128`.
- Reconciled the final interaction ledger, evidence index, limitations, result,
  and Pass 10 unattended-first handover.
- Added a V10-schema evidence manifest with canonical hashes for selected
  XCResults and complete Instruments trace bundles. The manifest is truthfully
  `SUBSET` at legacy Codex execution-substrate scope; artifact and authority
  verification passes.
- Corrected Pass 03's manifest hash and restored exact Pass 04–08 image,
  profile, source, package, and evidence-root identities.
- Made V14 the sole active Pass 10–16 route and removed active V13 prompt
  dependencies from the Pass 10 handover.
- Updated fresh-task selection to `gpt-5.6-sol`, `ultra` reasoning, and Fast
  mode when selectable.
- Repaired final validation so the recorded remote integration boundary may be
  an ancestor of the later attestation commit and document hashes are verified
  from immutable Git blobs at the declared documentation commit.
- Required the finalized packet to be tracked and clean, with the exact
  identity bytes introduced by an immediate env-only attestation commit that
  is present on fetched `origin/master`.
- Bound every other required V14 packet file byte-for-byte to the declared
  documentation commit so later committed drift cannot enter the final ZIP
  under an older content boundary.
- Made finalization read payloads from one captured, verified Git commit and
  revalidate unchanged `HEAD` before publishing outputs, closing the mutable
  working-tree validation-to-package race.

## 2026-08-31 — initial operator packet

- Rebased the active route to begin with fresh tasks at Pass 10.
- Recorded pushed Phase A entry commit
  `1b4afb398cd284a2f8182f135a943c890d173ba4` and tree
  `cca910c08d1fba2478f1a96ce6391887d4744539` as non-final saved-checkout
  truth.
- Reconciled Passes 00–09 into a no-replay historical ledger.
- Preserved Build 95 Q2 evidence and Build 97's narrower engineering role.
- Incorporated the completed Pass 09 native SwiftUI control-room scope and its
  bounded accessibility/contrast automation limits.
- Centralized every unresolved final Pass 09 source/document/evidence value in
  `PASS09_FINAL_IDENTITY.env`; no provisional SHA is presented as final.
- Made the latest protected-SMB sequence explicit: unattended replacement
  first, with no guest input.
- Added the old unattended Windows image retention rule. Replacement acceptance
  does not itself authorize deletion or emptying Trash.
- Deferred activation/sign-in/licensing and physical-laptop/Secure Boot work to
  Pass 14 immediately before soak.
- Kept Test Boot disabled pending a separately reviewed generic client-only
  launcher.
- Added pass-specific prompts, skill routing, checkpoints, build audit,
  structural validation, and deterministic post-integration finalization.
- Added a root README operator link and clarified that `PXEase-Website/` is a
  separate product folder in the same repository.

## Initial publication state

This changelog records package authorship, not R0 closure. At creation time:

- Pass 09 final integration identity is pending;
- Build 98 has no V14-created package or live result;
- no V14 package SHA-256 list or ZIP has been generated;
- Passes 10–16 remain to be executed.

The initial pending bullets are retained as authorship history. After the
dedicated env-only attestation is committed, published, and verified by strict
`PASS_FINAL`, the operational state is `PASS09_FINALIZED / READY_FOR_PASS_10`;
Build 98 and Passes 10–16 remain unexecuted by V14 itself.
