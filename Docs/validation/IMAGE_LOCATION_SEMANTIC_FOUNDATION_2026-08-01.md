# Image-location semantic foundation validation — 2026-08-01

## Result

Status: `VALIDATED_LOCAL_PARTIAL`.

PXE Studio now has a typed service-layer image-location contract and preserves
all persisted managed, referenced, and legacy hybrid location rows. Storage
mode is derived from the complete listing, including separate managed and
referenced rows. Referenced mutations are revision-bound. New managed/hybrid
rows remain blocked until a verified managed-library workflow exists.
Aggregate managed-copy removal resolves exact location IDs, seals each existing
file's device/inode/type/size/digest during preflight, protects every user-owned
referenced file, restores staged bytes on pre-commit failure, and records
committed deletion as Missing. Direct selective deletion by disclosed location
ID is absent from the authorized request contract. A legacy combined hybrid row also blocks managed-byte removal
until it is normalized into separate managed and referenced rows.

This is a foundation, not Image Library V2 completion.

## Proven by this slice

- schema-3 duplicate-content migration retains and lists both managed locations;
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
- aggregate managed deletion resolves exact audit IDs, persists those IDs in
  the durable operation journal, and demotes each persisted location to Missing;
  direct selective deletion remains unavailable;
- injected pre-commit removal failure restores every staged managed copy.

## Requirement status

| Requirement | Status after this slice | Truthful boundary |
|---|---|---|
| IL-11 | `PARTIAL` | Storage modes exist in the service model; no complete app/import/boot workflow. |
| IL-12 | `PARTIAL_STRONGER` | Exact managed copies are modeled and explicitly deleted; final UI consequence presentation remains. |
| IL-13 | `PARTIAL` | Referenced metadata can persist and detach without deleting user bytes; authoritative user workflow is absent. |
| IL-14 | `PARTIAL` | Hybrid mode is derived from separate managed/referenced rows and legacy hybrid rows remain readable; new hybrid-row creation and complete import/cache/support behavior are absent. |
| IL-15 | `PARTIAL_STRONGER` | Multiple locations persist and list independently; scanner/hash reconciliation is incomplete. |
| IL-29 | `PARTIAL` | Store-level referenced detachment preserves bytes; authorized app/XPC removal remains blocked. |
| IL-30 | `PARTIAL_STRONGER` | Aggregate multi-copy deletion seals exact identities, rolls back, and records Missing state; selective location-ID deletion and complete remaining-location confirmation are absent. |
| IL-31 | `PARTIAL_UNCHANGED` | Extracted assets can be removed safely, but cache classes are not modeled completely. |
| IL-32 | `OPEN_FAIL_CLOSED` | User-owned referenced-file deletion remains deliberately unavailable. |

## Explicit non-evidence

This slice does not prove referenced or hybrid import, referenced boot,
security-scoped runtime access, scan-observation hash promotion, native location
management, cache/support-asset ownership, or user-owned source deletion.

## Verification

All commands completed with exit status 0 from the authoritative `master`
worktree on 2026-08-01/02 using Xcode 27 beta 3 and the macOS 27 SDK:

- `swift test --filter CatalogStoreTests`: 35 tests passed;
- `swift test --skip-build --filter RemovalTests`: 13 tests passed;
- `swift test --skip-build --filter OperationJournalTests`: 12 tests passed;
- `swift test --parallel`: 384 tests passed across the release/integration,
  app, service, and core products (18 + 78 + 243 + 45);
- `./Scripts/check.sh`: manifest validation, the same complete Swift package
  suite, the universal arm64/x86_64 Xcode application build, production fixture
  guard, and Q2 workflow smoke validation all passed;
- `git diff --check`: passed.

The Q2 smoke run emitted its complete local run root at
`.build/q2-workflow-smoke-20260801T231801Z-VKOqUk`. That smoke output is build
evidence only; it does not upgrade any unexecuted hardware or VM acceptance
claim.
