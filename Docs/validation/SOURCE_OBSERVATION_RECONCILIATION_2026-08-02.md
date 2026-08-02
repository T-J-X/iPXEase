# Descriptor-verified source-observation reconciliation — 2026-08-02

## Status

The protocol-v14/catalog-schema-11 verify-only source-observation identity slice
is `GATE_PASSED_LOCAL`. The focused suites, complete repository gate,
generated-project repeatability, and universal unsigned Xcode build pass. The
later protocol-v15/schema-12 explicit referenced-admission extension is tracked
separately in
[`REFERENCED_IMAGE_ADMISSION_2026-08-02.md`](REFERENCED_IMAGE_ADMISSION_2026-08-02.md)
and must not inherit this earlier gate result. No running-app visual inspection
is claimed for either slice.

## Contract and trust boundary

XPC protocol v14 adds a dedicated source-observation reconciliation method that
requires a read-only file handle. The ordinary request path rejects this command
without that descriptor. The request also carries the source ID, observation ID,
expected source revision, and a bounded per-file security-scoped bookmark with
its digest.

The helper does not treat a path string supplied by the app as filesystem
authority. Before hashing, it independently binds all of the following to the
same regular file:

- the persisted security-scoped bookmark for the ISO source folder;
- the observation's validated relative path, opened one component at a time
  beneath the bookmarked folder with `openat` and `O_NOFOLLOW`;
- the per-file security-scoped bookmark created by the app; and
- the read-only file descriptor delivered by the dedicated XPC method.

The verifier compares device, inode, size, mode, ownership, link count, flags,
modification time, and change time across the independently opened descriptors.
It also checks the stored observation metadata, including file and volume
resource identifiers, before and after hashing. Offset-independent `pread`
hashing starts at byte zero without observing or mutating the caller's shared
file offset. It is bounded by the admitted byte count, checks cancellation
between 4 MiB chunks, rejects short reads and trailing growth, and rechecks the
descriptor seal.

## Concurrency and commit authority

Multi-gigabyte SHA-256 work runs on the concurrent executor before the runtime
acquires its library-configuration mutation lane. `ManagedLibrary` likewise
enters its catalog mutation guard only for the short durable commit. This keeps
helper control work responsive without weakening serialization of catalog
changes.

The commit opens an immediate SQLite transaction and rechecks both the expected
source revision and the complete observation fingerprint derived from the
source/observation IDs, validated relative path, filename, byte count,
modification time, and optional file/volume identifiers. It rejects a source or
observation that changed during verification. The transaction also reopens and
revalidates the saved source bookmark, relative-path descriptor chain, per-file
bookmark, caller descriptor, and post-hash authority seal immediately before
the irreversible decision. In-place mutation and atomic path replacement after
hashing therefore roll back without identity or catalog mutation.

The final transaction gate checks cancellation and the request deadline, records
the commit-decision time, inserts the replay receipt, and commits without a later
failure substitution. Once the handler has produced a terminal result, a late
XPC cancellation cannot replace that result. The app retries only transport
interruption or an indeterminate local descriptor deadline with the same command
ID; definitive helper errors are not broadly retried.

## Durable identity and reconciliation semantics

Catalog schema 11 adds `source_observation_identity` with strict state, digest,
byte-count, canonical-image, and image-location shapes plus foreign-key,
uniqueness, index, and deletion-trigger checks. It also adds a bounded,
command-bound `source_observation_reconciliation_receipt` table with no foreign
keys to mutable source, observation, image, or location rows. A same-command
retry returns the exact committed result before descriptor hashing or mutable
revision checks, including after daemon restart or source-row deletion. A
command collision is rejected, and a different command carrying the old source
revision cannot masquerade as replay.

New receipts use a versioned payload that round-trips response and decision
timestamps exactly while retaining the indexed schema-11 decision time. The
reader remains compatible with the earlier schema-11 result-only receipt shape
and fails closed if a versioned payload and its indexed timestamp disagree.

The default protocol-v14 verify-only reconciliation is deliberately limited to
existing canonical content:

- If SHA-256 and byte count match an existing canonical image, the catalog
  creates or safely reuses an `available`, referenced, non-primary image
  location and records the observation as `attached`.
- If there is no exact match, the catalog records `verifiedUnmatched` evidence
  only. It does not create a canonical image, create a location, copy the ISO,
  mark anything Ready, publish a menu item, or make the observed ISO bootable.
  Protocol v15 preserves this behavior for `verifyOnly`; it adds a distinct,
  evidence-bound `addReference` intent rather than weakening verification.
- A changed observation makes its identity `stale` and its linked location
  `changed`. A later explicit verification is required before it can be trusted
  again.

Authoritative source reconciliation now propagates observation availability to
linked referenced locations. Missing media becomes `missing`; source failure
maps to `offline` or `permissionBlocked` while preserving already-missing state;
and an unchanged, still-attached observation restores its linked location to
`available`.

## Native app surface

The ISO Folders sheet exposes the explicit **Verify Identity** action for an
available or changed observation when source management is authorized. Each row
reports one truthful identity state: unverified, verified with no existing
match, linked to a canonical image, or requiring reverification. The action
refreshes source data after the helper result; it does not invoke managed import.

This records source-level behavior only. A rendered macOS UI inspection has not
yet been retained for this slice.

## Deterministic coverage present in the tree

The slice adds or extends tests for:

- model validation, stable observation fingerprints, and XPC v14 request/result
  correlation;
- rejection of the ordinary no-descriptor route and descriptor-method payload
  mismatches;
- descriptor/bookmark/path identity, read-only and regular-file enforcement,
  offset-independent concurrent hashing, cancellation, short/growing/changing
  files, post-hash in-place mutation, atomic replacement, and metadata races;
- schema-10-to-11 migration, rollback, schema-shape validation, attach/unmatched
  persistence, stale revision/fingerprint rejection, command collision,
  restart/deletion replay, exact and legacy receipt timestamps, receipt-insert
  rollback, final deadline rollback, location reuse, cascade behavior, and
  availability propagation;
- completion-wins XPC delivery and strict client retry classification; and
- native source-flow refresh where a verified observation links to an existing
  canonical image without starting managed import.

The retained local gate on 2026-08-02 records:

- focused `LibrarySourceTests`: 12 tests passed;
- complete `./Scripts/check.sh`: passed 516 tests across the four test runs
  (18 integration, 115 app, 316 service, and 67 core), plus the production
  fixture guard, manifest/runtime validation, Q2 workflow smoke, and an unsigned
  universal `arm64 x86_64` Xcode build with `** BUILD SUCCEEDED **`;
- two consecutive `xcodegen generate --spec project.yml` runs produced the same
  project SHA-256,
  `33ce307f4e502df6d3e5ae96afa21c0281933a45b6103b5d4f4ae731f60506c4`.

## Later explicit referenced admission

Protocol v15/schema 12 builds on this passed foundation without changing its
verify-only semantics. Only an observation still carrying the exact prior
`verifiedUnmatched` fingerprint, content SHA-256, and byte count may request
**Add to Library as Reference**. The helper repeats the same descriptor,
bookmark, relative-path, metadata, and byte checks. The transaction then either
attaches to an exact canonical digest created in the meantime or creates one
referenced-only canonical record. The latter stays unknown, `Action Required`,
unpublished, and non-bootable, with no managed ISO filename, recipe, profile,
assets, or readiness claims. Schema-12 receipts bind the new intent and evidence;
schema-11 receipts migrate as verify-only.

This extension has its own software-gate and visual-pending record in
[`REFERENCED_IMAGE_ADMISSION_2026-08-02.md`](REFERENCED_IMAGE_ADMISSION_2026-08-02.md).
That record owns the exact current repository-gate counts and verifies the
admission path; do not cite the earlier result or the current empty-state visual
inspection as populated UI evidence.

## Remaining Image Library V2 work

The later extension implements referenced-only canonical-image creation, but not
referenced-media preparation or boot authority. Cache taxonomy/deletion,
separately authorized deletion of user-owned files, runtime UI/accessibility
evidence, and the external VM/physical/release gates also remain open. Those
items prevent a collective Image Library V2 or iVentoy-parity claim.
