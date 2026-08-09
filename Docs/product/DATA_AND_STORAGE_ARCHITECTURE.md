# Data and storage architecture

## Implementation status — 2026-08-02

This document describes the final authority and lifecycle contract. The current
implementation now persists and lists every image-location row in catalog
schema 12,
derives managed/referenced/hybrid storage state, applies revision-bound
referenced-location mutations, selects a primary across migration-preserved
managed locations, and resolves aggregate managed deletion to exact location
IDs and preflight-sealed file identities. Descriptor-verified scan observations
can attach to an existing canonical image, and an explicit second action can
admit an exactly reverified unmatched observation as a referenced-only canonical
record. Selective deletion by a disclosed non-primary managed location ID is
implemented. Legacy combined hybrid rows remain readable but block managed-byte
removal until normalized into separate managed and referenced rows.

Referenced-only admission is intentionally not referenced-media boot support:
the record remains unknown and `Action Required`, with no managed path, recipe,
profile, support assets, readiness claim, or publication. Complete cache
taxonomy and authorized user-owned file deletion are not implemented. Sections
below that describe those behaviors remain target-state design unless they
explicitly name an implemented slice.

## Authority and roots

The privileged daemon is the sole writer for machine-wide catalog, configuration, owner policy, scan/download state, and session ledgers. The sandboxed app owns user interaction and security-scoped bookmark creation, but cannot directly mutate daemon databases. Large ISO/WIM/tree bytes remain regular files.

Managed layout:

```text
PXE Studio/
  Library/
    Images/                 managed ISO copies
    Assets/<image-id>/      verified extracted/cache assets
    Boot/                   atomically generated iPXE scripts
    Support/                verified recipe/support packs
    Downloads/              partial and completed provider bytes
    catalog.sqlite3
  State/
    management.sqlite3
    iso-mount.json
    smb-shares.json
    *-process.json
```

User-owned referenced media stays outside this tree and is never implicitly deleted.

## Entity contracts

| Entity | Primary identity and important uniqueness | Relationships / lifecycle | Authoritative writer |
|---|---|---|---|
| `LibrarySource` | UUID; bookmark fingerprint unique when available | Has many locations/scans; enabled, unavailable, stale-bookmark, permission-denied, error | Daemon after app supplies bookmark data |
| `BootImage` | Stable UUID; verified SHA-256 is a dedupe key, not the sole primary key | Has locations/assets/categories/tags/profiles; survives path moves | Daemon |
| `ImageLocation` | UUID; unique source + volume identity + relative path | Belongs to source and optionally canonical image; referenced or managed | Daemon scanner/importer |
| `ImportJob` | UUID command ID | Produces a managed location/image; terminal jobs retained by policy | Daemon |
| `ScanJob` | UUID | Belongs to source; checkpoints and emits bounded scan events | Daemon |
| `ScanEvent` | source + monotonically increasing sequence | Append-only bounded history; hint events are not authoritative state | Daemon |
| `BootRecipe` | pack ID + recipe ID | Immutable within a pack version | Verified pack installer |
| `RecipePack` | pack ID + semantic version; unique content digest | installed/active/previous/rejected | Daemon |
| `Category` | UUID; unique parent + normalized name | Acyclic parent; deletion requires relation preflight | Daemon |
| `ImageCategory` | image + category | Manual/automatic provenance; manual override wins | Daemon |
| `Tag` | UUID; normalized name unique | Many-to-many images | Daemon |
| `ImageTag` | image + tag | Manual/automatic provenance | Daemon |
| `MetadataRule` | UUID | Ordered predicates/actions; disabled on invalid schema | Daemon |
| `DownloadProvider` | stable string ID | Built-in/user/community provenance and capability set | Daemon/config import |
| `DownloadJob` | UUID | Persistent state machine with validators, partial path, history | Daemon |
| `BootProfile` | UUID | Refers to image and filters; invalid if image not Ready | Daemon |
| `ClientIdentity` | normalized MAC plus optional firmware UUID | Has sessions; observed, never trusted as authorization | Daemon |
| `ClientSession` | UUID | Append-only stage history and transfer ownership | Daemon |
| `ManagementOwner` | singleton policy ID; approved UID unique | One active owner by default; replacement is a separate authorized operation | Daemon policy store |
| `PrivilegedOperationAudit` | monotonic row ID + operation UUID | Append-only caller UID, decision, target digest, timestamp/result | Daemon policy store |

## LibrarySource

Required persisted fields are: UUID, friendly name, enabled flag, opaque bookmark bytes, bookmark digest, display hint (not an authority path), recursive flag (false by default), include/exclude globs, created/updated dates, last attempted/successful scan dates, availability state, error code/message, volume identifier hint, and stale-bookmark state.

The app creates a read-only security-scoped bookmark after `NSOpenPanel` folder selection. The app resolves and refreshes stale bookmarks because it owns the sandbox grant. Enumeration occurs in a bounded app-side access session for the first slice. The daemon receives discovered metadata and, only when privileged inspection/import is requested, a read-only file descriptor. The daemon never treats a client path string as authority. Later revisions may use a brokered enumerator, but the trust boundary remains bookmark/descriptor based.

Slice 1 implements this boundary as `FoundationLibrarySourceAccessResolver` plus `LibrarySourceScanner`. A scan is non-recursive, visits at most 32,768 entries, returns at most 2,048 non-empty regular `.iso` records, skips hidden/package/directory/symlink candidates, applies bounded literal/`*`/`?` filename patterns, checks cancellation while enumerating, and balances every security-scope access. Results contain only source ID, filename-relative metadata, size/time, and bounded archived filesystem identifiers—never an absolute authority path and never ISO bytes. Existing single-file import remains the dedicated read-only `FileHandle` XPC operation.

The integration calls are explicit: configure `NSOpenPanel` for one directory, call `url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: …, relativeTo: nil)`, persist only the opaque bookmark through the source contract, resolve it with `URL(resolvingBookmarkData:options:.withSecurityScope,relativeTo:bookmarkDataIsStale:)`, call `startAccessingSecurityScopedResource()` for the bounded enumeration, and balance it with `stopAccessingSecurityScopedResource()` on every exit. A stale result is reported to the daemon and replaced only after the user selects/repairs the folder.

Logout, reboot, app crash, and external-volume removal end active security scopes. Stored bookmarks persist, but each new access must resolve again. A volume identity mismatch or stale bookmark becomes unavailable/action-required until the user repairs it. A daemon service lease never prolongs a GUI security-scoped access session.

The stable integration request kinds are `listLibrarySources`, `upsertLibrarySource`, `removeLibrarySource`, and `commitLibrarySourceScan`. All expose opaque bookmark grants only to the approved management owner; configuration/scan commits are serialized daemon mutations and audited as `changeLibraryConfiguration`. The UI/integration branch must create or repair the bookmark, send `LibrarySourceUpsertRequest`, run `LibrarySourceScanner` only during the balanced scope, and send `LibrarySourceScanCommitRequest`. It must not send a resolved folder path.

## Stable image identity

Identity reconciliation uses, in order:

1. a canonical `BootImage` UUID for user metadata;
2. a verified full-file SHA-256 for byte identity;
3. file resource identifier plus volume identifier for move/rename continuity;
4. source ID plus normalized relative path;
5. size and modification time only as a hash-cache hint;
6. recipe-detected product/release/architecture as descriptive evidence, never cryptographic identity.

Identical verified bytes may attach multiple locations to one image. Ambiguous resource identifiers or changed metadata invalidate cached hashes and enter `Changed`/`Discovering`, not silent merge. Extracted assets are keyed by canonical image and source digest. User metadata follows the canonical ID. No reconciliation path deletes user bytes.

## Integrity and readiness

Ready requires a verified managed/reference source state, a compatible trusted recipe, every required asset as a contained regular non-empty file, recorded size/digest, layout/architecture predicates, and a statically valid generated script. Revalidation compares asset digests and the source identity. Symlinks, missing/empty files, stale digests, or source changes demote the image. Secure Boot is a separate verified-child-payload state; bootstrap shim availability alone is insufficient.

## Removal transactions

The API distinguishes catalog record, one location, managed ISO copy, extracted/cache assets, and user-owned source file. Preflight returns exact resolved targets, dependent profiles/locations, active transfer/session blockers, expected revision, and a short-lived confirmation token. Execution rechecks all facts, stages daemon-owned paths to a same-volume operation directory, commits metadata, and then finalizes staged deletion. A metadata failure restores staged paths. User-owned referenced files have no implicit delete operation; a future explicit file deletion would require a separately authorized, exact descriptor-based flow.

## SQLite and recovery

The baseline schema-1 document remains readable throughout incremental migration. Catalog schema 2 adds normalized `library_source` and `discovered_library_image` tables. Bookmark digests are unique, discovered source/relative-path pairs are case-insensitively unique, and removing a source cascades only its metadata—never user files. Failed or cancelled scans retain the last successful discovered set; only a completed bounded result replaces it transactionally. New relational tables use foreign keys, explicit unique indexes, UTC audit timestamps plus monotonic runtime deadlines where elapsed time matters, and bounded text/blob sizes. Migrations are sequential and transactional. Database bytes are never auto-recreated over corrupt or unknown data. WAL/FULL durability remains enabled.

For the initial management owner, the sandboxed app sends an explicitly typed interactive claim request. The authenticated privileged daemon creates an `AuthorizationRef`, requests `system.privilege.admin` with Security Agent interaction, calls `AuthorizationMakeExternalForm`, and immediately verifies the resulting proof before discarding it. A non-sandboxed integration caller may still send the 32 opaque bytes directly. The daemon derives the owner UID from the authenticated XPC effective UID—not any payload UID—and stores it as the singleton owner. The UI must claim before enabling Start, Import, Remove, machine-wide storage changes, recipe-pack mutation, or future Windows-share mutation.

Authoritative reconciliation treats filesystem events as hints. Full scans establish truth. Interrupted jobs retain a last committed checkpoint; on restart they become interrupted/recoverable rather than silently succeeded. Source disappearance changes location availability without deleting the image or user metadata.
