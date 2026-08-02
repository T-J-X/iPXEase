# Image-location semantic foundation validation — 2026-08-01

## Result

Status: `VALIDATED_LOCAL_PARTIAL_STRONGER`.

PXE Studio now has a typed, bounded, least-privilege image-location control
plane and preserves all persisted managed, referenced, and legacy hybrid
location rows. Storage mode is derived from the complete listing, including
separate managed and referenced rows. Raw bookmark bytes and their digest remain
inside the helper catalog and are never returned over XPC. Referenced mutations
are optimistic-revision bound and owner authorized. The native Image Library
can create a hybrid canonical image by attaching a user-owned ISO only after the
helper verifies a read-only descriptor's exact byte count and SHA-256. The same
workflow can detach a reference without deleting user bytes and select another
persisted managed primary while the data plane is offline.
Aggregate managed-copy removal resolves exact location IDs, seals each existing
file's device/inode/type/size/digest during preflight, protects every user-owned
referenced file, restores staged bytes on pre-commit failure, and records
committed deletion as Missing. Protocol v13 also authorizes one disclosed,
available, normalized non-primary managed location as an exact selective target;
that path preserves the retained managed primary and every referenced file. A
legacy combined hybrid row blocks managed-byte removal until it is normalized
into separate managed and referenced rows.

This is a working managed/hybrid control slice, not Image Library V2 completion.

## Proven by this slice

- schema-3 duplicate-content migration retains and lists both managed locations;
- redacted location listings are bounded to 256 rows and never disclose bookmark
  bytes or digests;
- ownerless and different-account list/attach/detach/primary requests fail before
  creating a managed-library root;
- native per-image location state is isolated, preserves stale authoritative data
  on refresh failure, and forwards exact revisions for mutations;
- descriptor attachment restores the caller's file offset, rejects non-read-only
  or non-regular inputs, cryptographically binds the bookmark target to the
  verified descriptor, rejects size/digest/stat races, and does not advance the
  catalog revision on failure;
- ordinary redacted listing and verification preflight use narrow catalog
  projections instead of loading every reusable bookmark or full canonical
  catalog, and the short mutation lane is not held while the ISO is hashed;
- referenced location attachment/detachment is transactional and managed/hybrid
  attachment fails closed;
- referenced-location detachment removes metadata without deleting user bytes;
- managed primary selection across migration-preserved duplicate locations
  survives compatibility-catalog saves and reopen;
- stale revisions, duplicate filenames, malformed ownership shapes, and missing
  primary locations fail closed;
- stale location state or same-path byte replacement invalidates an issued
  removal confirmation token without deleting replacement bytes;
- catalogue removal resolves every managed copy instead of only the compatibility
  primary;
- aggregate and selective managed deletion resolve exact audit IDs, persist
  those IDs in the durable operation journal, and demote each selected location
  to Missing;
- selective deletion is limited to one available, normalized, non-primary
  managed location; preflight verifies the retained primary's canonical bytes,
  binds both file identities, and returns a bounded redacted consequence naming
  the canonical image, exact copy, reclaimed bytes, and every remaining
  location;
- selective execution preserves the canonical image's ready/source-integrity
  state, extracted assets, managed primary, and every referenced user file;
- post-commit recovery and idempotent replay prove selective deletion from the
  exact journaled location's durable Missing state instead of falsely requiring
  canonical source-integrity failure;
- injected pre-commit removal failure restores every staged managed copy.

## Requirement status

| Requirement | Status after this slice | Truthful boundary |
|---|---|---|
| IL-11 | `PARTIAL_STRONGER` | Native UI and the redacted service contract expose managed and hybrid state; referenced-only import/boot is absent. |
| IL-12 | `COMPLETE_LOCAL` | PXE Studio-owned copies are modeled independently and may be deleted only through explicit aggregate or exact managed-copy confirmation. |
| IL-13 | `PARTIAL_STRONGER` | The owner-authorized native workflow records and detaches descriptor-verified user-owned references without deleting bytes; referenced-only boot remains absent. |
| IL-14 | `PARTIAL_STRONGER` | A verified reference can now create explicit hybrid state alongside a managed primary; referenced boot and complete cache/support ownership remain absent. |
| IL-15 | `PARTIAL_STRONGER` | Multiple locations persist, list, and present independent state; scanner/hash reconciliation and automatic availability propagation are incomplete. |
| IL-29 | `PARTIAL_STRONGER` | Authorized native/XPC reference detachment removes one recorded location and explicitly preserves user bytes; generalized source-linked detachment remains pending. |
| IL-30 | `COMPLETE_LOCAL` | Exact non-primary managed-copy deletion is owner-authorized, token-confirmed, identity-sealed, journaled, rollback-safe, replayable, and presented with canonical image, exact file, reclaimed bytes, retained boot copy, and every remaining location. |
| IL-31 | `PARTIAL_UNCHANGED` | Extracted assets can be removed safely, but cache classes are not modeled completely. |
| IL-32 | `OPEN_FAIL_CLOSED` | User-owned referenced-file deletion remains deliberately unavailable. |

## Explicit non-evidence

This slice does not prove referenced-only import, referenced boot,
security-scoped runtime boot access, scan-observation hash promotion,
source-linked availability reconciliation, cache/support-asset ownership, or
user-owned source deletion.

## Verification

All commands completed with exit status 0 from the authoritative `master`
worktree on 2026-08-01/02 using Xcode 27 beta 3 and the macOS 27 SDK:

- `swift test --filter ImageLocation`: 24 focused app, service, and core tests
  passed;
- `swift test --filter managedPrimarySelectionVerifiesCurrentBytes`: 1 focused
  managed-primary byte-identity test passed;
- the complete Swift package suite passed 474 tests across the
  release/integration, app, service, and core products (18 + 112 + 282 + 62);
- `./Scripts/check.sh`: manifest validation, the same complete Swift package
  suite, the Xcode application build, production fixture guard, and Q2 workflow
  smoke validation all passed. Xcode 27 beta 3 could not emit the requested
  x86_64 slice on this arm64e host, so the script's explicit arm64 fallback was
  used and verified;
- `xcodebuild ... build-for-testing` compiled the complete arm64 app, unit-test,
  and `PXEStudioUITests` targets with `** TEST BUILD SUCCEEDED **`; runtime UI
  automation remains blocked by the host's authenticated Automation Mode setup;
- `xcodegen generate --spec project.yml` incorporated every new source and test;
  the resulting `project.pbxproj` SHA-256 is
  `b49db5bf86ba603edaa0e0222f9ba474a318bca229c522cdfd9acbf6d94b89a0`;
- `git diff --check`: passed.

The Q2 smoke run emitted its complete local run root at
`.build/q2-workflow-smoke-20260802T060159Z-ScGaVX`. The harness removed the
ephemeral run root after validating it. That smoke output is build
evidence only; it does not upgrade any unexecuted hardware or VM acceptance
claim.
