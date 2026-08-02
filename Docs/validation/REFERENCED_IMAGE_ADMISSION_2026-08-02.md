# Explicit referenced-image admission — 2026-08-02

## Status

The protocol-v15/catalog-schema-12 implementation is
`GATE_SOFTWARE_PASSED_VISUAL_PENDING`.
Commits `dc07f90` and `1290259` contain the model, catalog, runtime, XPC, and
native-app implementation. The complete repository software gate passes, but a
populated running-app inspection of both affected surfaces remains open, so this
record is not `GATE_PASSED_LOCAL`.

The built Debug app using the production service composition was inspected in
its real disconnected/empty Image Library and ISO Folders states. That
inspection found no overlap or clipping at the default app size or the sheet's
680-point minimum width. It did not render a verified-unmatched row, the new
admission button, or a referenced-primary Image Locations row, and it is not a
runtime accessibility/performance pass. This document also does not claim a VM
boot, physical ASUS boot, installer/live entrypoint, signed release, or soak
result.

The later protocol-v16 managed-copy workflow is recorded separately in
[`REFERENCED_IMAGE_PREPARATION_2026-08-02.md`](REFERENCED_IMAGE_PREPARATION_2026-08-02.md).
It does not change the admission evidence or retroactively promote this record's
visual gate.

## User flow and authority

ISO Folders remains an ordinary library-management surface rather than an
onboarding requirement. The owner may add any number of source folders and scan
them for `.iso` observations. Discovery alone never creates or advertises a boot
image.

For an unmatched discovered ISO, the flow is deliberately two-step:

1. **Verify Identity** binds the persisted source-folder bookmark, safe relative
   path, per-file bookmark, and read-only XPC descriptor to one regular file,
   hashes its exact bytes, and records `verifiedUnmatched` evidence.
2. **Add to Library as Reference** sends a distinct intent bound to that exact
   prior observation fingerprint, SHA-256, and byte count. The helper repeats
   the current authority, metadata, and byte checks before mutation.

The second action is rejected if the observation changed, the prior identity is
stale or absent, the source revision changed, bookmark/descriptor identity no
longer agrees, the deadline or cancellation gate fires, or the request evidence
does not exactly match the stored verification.

## Atomic catalog result

The schema-12 transaction takes one of two outcomes:

- if an exact digest and byte count already exists, including one created by a
  concurrent command, the verified source is attached to that canonical image;
- otherwise, one canonical image and one referenced primary location are
  created and the observation identity becomes attached.

The new referenced-only image has:

- no managed `storedFilename` or relative managed ISO path;
- an unknown classification derived only for truthful display;
- `Action Required` state and a preparation-required status message;
- no recipe, boot profile, extracted assets, integrity/readiness assertions, or
  generated boot authority; and
- one user-owned referenced primary, valid only while no managed copy exists.

The source file is not copied, moved, renamed, or deleted. Catalog visibility is
not boot preparation.

## Non-publication safeguards

Catalog persistence validates the referenced-only shape and rejects optimistic
boot claims. Readiness validation, boot publication, Windows session setup, and
runtime consumers continue to require a managed ISO path. Whole-catalog save and
migration paths preserve a referenced primary without synthesizing a managed
copy. The native Image Locations surface labels it as a primary reference and
does not offer the ordinary detach action for the only primary location.

Consequently an IPv4 PXE client cannot see this newly admitted image in the boot
menu until a separate, verified preparation workflow creates the required
managed/support assets, profile, readiness evidence, and atomic publication.

## Replay and migration contract

Schema 12 extends source-observation reconciliation receipts with:

- request intent (`verifyOnly` or `addReference`);
- expected observation fingerprint;
- expected content SHA-256; and
- expected verified byte count.

The receipt is written in the same transaction as canonical image, location,
identity, source revision, and catalog revision changes. Exact command replay
returns the committed result without rehashing; changing the intent or evidence
under the same command ID is a collision. Schema-11 receipts migrate with the
default `verifyOnly` intent and no fabricated admission evidence.

## Retained software evidence

The 2026-08-02 local run records:

- `CatalogStore`: 43 tests, including schema-11-to-12 rollback/recovery,
  precommit rollback, pathless referenced-only shape, no boot claims, exact
  replay, and intent/evidence collision;
- source-observation runtime: 10 tests, including a warmed-cache admission whose
  user file and `Images`, `Assets`, and `Boot` directory listings remain
  unchanged;
- Core source-observation contracts: 6 tests;
- source-refresh app model: 13 focused tests and 119 complete app tests,
  including committed-success handling when either projection refresh fails;
- `./Scripts/check.sh`: 524 tests total (68 Core, 319 service, 119 app, and 18
  integration), production fixture/content checks, Q2 workflow smoke validation,
  and an unsigned universal `arm64 x86_64` build ending in
  `** BUILD SUCCEEDED **`;
- two consecutive XcodeGen runs with project SHA-256
  `33ce307f4e502df6d3e5ae96afa21c0281933a45b6103b5d4f4ae731f60506c4`;
  and
- clean `git diff --check` output.

## Visual gate still required

Before promotion to `GATE_PASSED_LOCAL`, retain a populated running-app
inspection of ISO Folders and Image Locations at relevant window sizes and
accessibility settings. It must visibly exercise the verified-unmatched action,
its progress/disabled states, the post-admission linked state, the
referenced-primary label, and the absence of an invalid Detach action.

The broader product still requires bridged VM evidence, the controlled physical
ASUS IPv4 path, exact Linux/Windows compatibility qualification, the final UI
accessibility/performance audit, qualified automated-install adapters, signed
clean-Mac release acceptance, and the 24-hour soak. This slice therefore cannot
be cited as iVentoy parity by itself.
