# Descriptor-verified source-observation reconciliation — 2026-08-02

## Status

This document records the implementation boundary for the source-observation
identity slice. The focused and complete local gates are still being run, so
this is not yet a new `GATE_PASSED_LOCAL` claim. No running-app visual inspection
is claimed here.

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
resource identifiers, before and after hashing. Hashing starts at offset zero,
is bounded by the admitted byte count, checks cancellation between 4 MiB chunks,
rejects short reads and trailing growth, rechecks the descriptor seal, and
restores the caller's original file offset on success and failure.

## Concurrency and commit authority

Multi-gigabyte SHA-256 work runs on the concurrent executor before the runtime
acquires its library-configuration mutation lane. `ManagedLibrary` likewise
enters its catalog mutation guard only for the short durable commit. This keeps
helper control work responsive without weakening serialization of catalog
changes.

The commit opens an immediate SQLite transaction and rechecks both the expected
source revision and the complete observation fingerprint derived from the
source/observation IDs, normalized relative path, filename, byte count,
modification time, and optional file/volume identifiers. It rejects a source or
observation that changed during verification. A successful commit advances the
source revision exactly once, advances the catalog revision, and supports only
an exact durable replay at the immediately following source revision.

## Durable identity and reconciliation semantics

Catalog schema 11 adds `source_observation_identity` with strict state, digest,
byte-count, canonical-image, and image-location shapes plus foreign-key,
uniqueness, index, and deletion-trigger checks.

Reconciliation is deliberately limited to existing canonical content:

- If SHA-256 and byte count match an existing canonical image, the catalog
  creates or safely reuses an `available`, referenced, non-primary image
  location and records the observation as `attached`.
- If there is no exact match, the catalog records `verifiedUnmatched` evidence
  only. It does not create a canonical image, create a location, copy the ISO,
  mark anything Ready, publish a menu item, or make the observed ISO bootable.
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
  offset restoration, cancellation, short/growing/changing files, and metadata
  races;
- schema-10-to-11 migration, rollback, schema-shape validation, attach/unmatched
  persistence, stale revision/fingerprint rejection, replay, location reuse,
  cascade behavior, and availability propagation; and
- native source-flow refresh where a verified observation links to an existing
  canonical image without starting managed import.

Passing focused-command output, the complete `./Scripts/check.sh` result,
generated-project repeatability, and Xcode build evidence must be recorded by the
final slice gate before this implementation is promoted beyond its current
candidate status.

## Remaining Image Library V2 work

This slice does not implement referenced-only canonical-image creation or boot
authority. It also does not complete cache taxonomy/deletion, separately
authorized deletion of user-owned files, or the external VM/physical/release
gates. Those items remain fail closed and prevent a collective Image Library V2
completion claim.
