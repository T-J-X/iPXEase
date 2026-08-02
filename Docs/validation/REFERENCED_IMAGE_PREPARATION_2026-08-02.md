# Referenced-image preparation — 2026-08-02

## Status

The protocol-v16/catalog-schema-12 implementation is
`FOCUSED_SOFTWARE_PASSED_FULL_GATE_AND_VISUAL_PENDING`.

This record covers an explicit managed-copy preparation workflow for a
previously admitted referenced-only ISO. It does not claim a published boot
generation, VM boot, physical ASUS boot, installer/live entrypoint, signed
release, or iVentoy parity. Those gates remain separate.

## User flow

Image Locations offers **Prepare for PXE** only when all current authoritative
state agrees:

- the canonical image is `Action Required` and referenced-only;
- its available referenced location is primary;
- an available attached source observation identifies that exact canonical
  image and location; and
- no preparation or conflicting location operation is active.

The confirmation explains that PXE Studio creates a verified managed copy and
leaves the original ISO untouched. Running state uses real indeterminate
progress and real cancellation. Failure remains inline, with Retry while the
exact candidate remains eligible. A mint Ready result is shown only after the
preparation command succeeds and the refreshed authoritative snapshot reports
Ready; a completed but non-Ready result stays amber and does not imply PXE menu
visibility.

## Authority and copy pipeline

The app reopens the existing source observation through its source-folder
security scope. Protocol v16 transfers a read-only descriptor and a pathless
request containing only exact identifiers, revisions, observation fingerprint,
canonical SHA-256/byte count, profile intent, and optional display name.

The helper binds all of the following to one stable regular file before copying
and again immediately before commit:

1. persisted source-folder bookmark;
2. validated source-relative path;
3. selected-file bookmark retained in the referenced location;
4. caller-supplied read-only descriptor;
5. source and catalog revisions;
6. attached observation fingerprint and location identity; and
7. canonical SHA-256 and byte count.

The descriptor is copied and hashed into an owner-controlled journaled temporary
file. The managed ISO is synchronized and moved to
`Library/Images/<canonical-image-id>.iso`. Only that managed copy is mounted
read-only. Classification, exact Windows qualification where applicable,
bounded required-asset extraction, recipe-pack binding, and readiness
assessment reuse the managed import pipeline's hardened components.

The original referenced ISO is never moved, renamed, modified, deleted, or
entered as a journal cleanup target.

## Atomic catalog result

A bounded relational transaction rechecks the full referenced-only preflight,
then:

- demotes the exact referenced primary without changing its bookmark,
  availability, verification, or creation evidence;
- inserts a distinct available managed primary with a predetermined location
  identifier and safe ISO filename;
- updates the existing canonical image rather than creating a duplicate;
- replaces classification, recipe, asset, and integrity children;
- creates one enabled manual initial profile only when requested and the image
  is genuinely Ready; and
- advances the catalog revision exactly once.

Cancellation and deadline checks run immediately before `COMMIT`. Any failure
before commit rolls back metadata and attempts to remove only exact managed
staging and targets; a cleanup failure remains durably pending for startup
retry. Unsupported or incompletely validated media remains visible but does not
receive a profile or publication claim.

## Journal, recovery, and replay

Preparation uses a distinct `prepareReferencedImage` durable operation kind.
Its record retains the bookmark-free validated request, a stable request digest,
the referenced location identifier, exact managed target identity, and the
command-bound result after commit.

The pre-existing canonical row is never commit evidence. Startup recovery and
retry require all of the following:

- the exact predetermined managed location exists and is the available primary;
- its filename, SHA-256, byte count, and journal target agree;
- the original referenced location still exists as a secondary reference; and
- the catalog has reached at least the operation's expected revision.

An exact command retry returns the durable result. Reusing the command ID for a
different image, location, source observation, revision, digest, size, or
profile intent is rejected. A post-commit publication failure remains retryable
and leaves the prior immutable Active generation authoritative.

## Retained focused evidence

- Core preparation contracts: 5/5 passed.
- Catalog preparation transaction/rollback tests: 4/4 passed.
- Daemon XPC v16 suite: 34/34 passed.
- Source-observation XPC suite: 4/4 passed.
- Image-location XPC suite: 8/8 passed.
- Native app suite: 126/126 passed, including 7 preparation presentation/model
  tests.
- Focused interruption, durable-journal, direct-preparation, and presentation
  run: 32/32 passed. This includes a validator interruption test, an exact
  preparation-result/managed-target binding test, and the direct managed-copy
  replay test.
- Direct source-observation-to-managed preparation and restart replay: passed;
  it proves byte-identical managed content, unchanged source bytes and file
  identity, retained bookmark authority, hybrid location state, distinct
  operation metadata, and no duplicate image/location on replay.
- Complete package gate: 545/545 passed (18 integration, 126 app, 328 service,
  and 73 core tests).
- `git diff --check`: passed.
- Complete `./Scripts/check.sh`: passed, including property-list/runtime
  validation, production-fixture guards, generated Xcode project validation,
  the unsigned arm64 Debug app build, and Q2 workflow smoke validation. The
  Xcode 27 beta installation could not complete its attempted arm64/x86_64
  build because its x86_64 compatibility libraries are arm64-only; the
  scripted arm64 fallback passed. This is not signed-release or Intel-runtime
  evidence.

## Remaining gates

Before this slice can be promoted to `GATE_PASSED_LOCAL`, retain populated
running-app evidence for confirmation, running/cancel, failure/retry, Ready, and
completed-but-blocked states at relevant widths and accessibility settings.
Verify that no action row overlaps or clips and that every accessibility
identifier resolves in the real app.

The broader product still requires a real Ready Ubuntu preparation, enabled
profile, atomic retained publication, packet capture of the ProxyDHCP → TFTP →
iPXE → HTTP route, BIOS and UEFI client menu evidence, installer/live entrypoint
proof, the controlled ASUS IPv4 test, the Windows qualification matrix,
automated-install adapter evidence, signed clean-Mac acceptance, and the soak
gate. This slice cannot be cited as closing Q0, Q1, Q2, or iVentoy parity.
