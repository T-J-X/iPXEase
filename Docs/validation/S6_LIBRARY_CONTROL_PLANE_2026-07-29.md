# S6 library control plane — 2026-07-29

## Result

S6 is `GATE_PASSED_LOCAL`.

Library sources now reconcile recursively without treating a failed or offline
scan as deletion. Categories and tags are durable daemon-owned metadata, and
the native app can manage them and apply category/tag changes to multiple
images through one typed command with an explicit outcome for every target.

## Source and discovery evidence

S6 covers:

- revision-bound source create, edit, removal, and scan commits so a stale UI
  cannot overwrite a newer source configuration;
- recursive or immediate-folder discovery with include/exclude glob filters;
- containment checks and rejection of symbolic links, aliases, packages,
  hidden entries, and unsafe relative paths;
- stable discovered-image identity derived from a normalized nested relative
  path rather than an ambient absolute path;
- authoritative successful reconciliation that distinguishes new, unchanged,
  changed, and missing media;
- explicit `available`, `changed`, `missing`, `offline`, and
  `permissionBlocked` observations;
- failure reconciliation that preserves the previous inventory and changes
  its availability state instead of silently deleting records;
- explicit source removal as the only source operation that cascades its
  discovered inventory.

Focused tests cover recursive/nonrecursive traversal, filtering, symlink
rejection, stable identity, balanced security-scoped access on cancellation,
missing/changed/offline transitions, and stale revision rejection.

### Canonical-location boundary — 2026-08-01

`DiscoveredLibraryImage` records remain source observations. They are not
automatically canonical referenced locations, and scan reconciliation does not
yet hash and attach them to canonical images. The later image-location APIs are
currently service-layer persistence operations only; they have no XPC/native
app workflow and do not make referenced media bootable. The S6 source,
taxonomy, and bulk-metadata gate remains valid, but it is not evidence that
IL-13–IL-15 are complete.

### Source-observation identity extension — 2026-08-02

A later bounded slice now adds explicit descriptor-verified reconciliation for
an individual discovered ISO. XPC protocol v14 binds the persisted source-folder
bookmark, the stored safe relative path, a per-file bookmark, and a read-only
file descriptor to the same regular file before hashing. Multi-gigabyte hashing
runs outside the runtime mutation lane; the durable schema-11 commit rechecks the
source revision and complete observation fingerprint.

An exact digest-and-size match may attach or reuse a referenced, non-primary
location on an existing canonical image. An unmatched observation persists only
`verifiedUnmatched` evidence and remains non-canonical and non-bootable. Later
source scans propagate missing, offline, permission-blocked, changed, and
restored availability to linked locations; changed observations become stale and
require explicit reverification. The ISO Folders sheet exposes that explicit
Verify Identity action.

This extension does not alter the historical S6 gate result above and is not
evidence for referenced-only canonical creation or boot. Its implementation
boundary and passing complete local gate are recorded in
[`SOURCE_OBSERVATION_RECONCILIATION_2026-08-02.md`](SOURCE_OBSERVATION_RECONCILIATION_2026-08-02.md).

### Explicit referenced admission extension — 2026-08-02

Protocol v15/catalog schema 12 adds a separate **Add to Library as Reference**
intent after an unmatched observation has passed Verify Identity. The request
must repeat the exact prior fingerprint, digest, and byte count; the helper
rehashes and revalidates the current descriptor/bookmark/path authority before
the short transaction. A matching canonical image created in the meantime is
reused. Otherwise the catalog creates one referenced-only canonical image whose
sole location is the user-owned primary reference.

That record remains unknown and `Action Required`. It has no managed ISO path,
recipe, profile, extracted assets, integrity/readiness claim, or boot publication,
and no user-owned bytes are copied or deleted. Schema-12 replay receipts bind
the command intent and admission evidence while migrated schema-11 receipts stay
verify-only. This is a later Image Library extension, not a change to the
historical S6 gate. Its complete repository software gate passes; populated
rendered-UI and runtime accessibility evidence remain pending in
[`REFERENCED_IMAGE_ADMISSION_2026-08-02.md`](REFERENCED_IMAGE_ADMISSION_2026-08-02.md).

## Durable taxonomy and bulk evidence

Catalog schema 5 adds source revisions and discovery availability timestamps
through a deterministic migration with rollback and reopen coverage. The
existing relational category/tag tables remain the authoritative taxonomy:

- categories support optional parents, validated acyclic nesting, user sort
  order, rename, move, and explicit deletion;
- tags remain flat editable labels;
- membership changes never delete or move ISO bytes;
- the daemon accepts one bounded bulk command for up to 512 ordered image
  targets and category/tag add, remove, or replace semantics;
- every target runs in its own savepoint, so an invalid or missing image has a
  failure outcome while valid targets commit;
- the result preserves target order, command identity, membership counts, and
  an explicit message for each failure;
- owner authorization, response caching, daemon restart persistence, and XPC
  request/response correlation are covered end to end.

## Native app evidence

Storage settings now expose source scanning and safe recursive discovery,
alongside native category and tag editors. The Image Library supports
multi-selection organization with add/remove/replace controls, explains that
the operation changes metadata only, retains still-visible selection after a
refresh, and presents every per-image outcome.

[Library organization settings in the exact arm64 production build](evidence/S6_LIBRARY_ORGANIZATION_SETTINGS_2026-07-29.jpg)

[Image Library empty state in the exact arm64 production build](evidence/S6_IMAGE_LIBRARY_EMPTY_2026-07-29.jpg)

The Storage and Image Library screens were inspected in the running unsigned
arm64 build. The source-stale state, category and tag sections, empty library,
toolbar, content, and inspector remain readable and aligned without overlap or
cropping. A privileged helper was not installed for this visual inspection;
populated source, taxonomy, bulk sheet, XPC, and persistence behavior is covered
by deterministic app and service tests.

## Commands and exact results

### Swift package

The complete package suite passed serially with the Xcode 27 beta 3 Swift
toolchain and matching SDK/framework/library paths:

| Test target | Passed |
|---|---:|
| `PXEStudioIntegrationTests` | 2 |
| `PXEStudioAppTests` | 20 |
| `PXEServiceKitTests` | 170 |
| `PXECoreTests` | 35 |
| **Total** | **227** |

Focused regressions also passed for schema-5 migration rollback/recovery,
source reconciliation, bulk partial success, XPC v7 round trips, management
authorization and restart persistence, and app selection/outcome handling.

### Generated application

The Xcode project was regenerated from `project.yml`, including the new native
screen and tests. The unsigned arm64 Debug application completed with
`** BUILD SUCCEEDED **`:

```text
/Applications/Xcode-27-beta-3.app/Contents/Developer/usr/bin/xcodebuild
  -project PXEStudio.xcodeproj
  -scheme "PXE Studio"
  -configuration Debug
  -derivedDataPath .build/xcode-s6-arm64
  build ARCHS=arm64 ONLY_ACTIVE_ARCH=YES
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
```

`Scripts/verify-production-app-content.sh` passed on the resulting
application, both in the build phase and as an explicit post-build check.

## Reliability and practical security closure

The S6 review stayed bounded to source authority, safe path traversal,
reconciliation truth, metadata integrity, command authorization, and bounded
per-target outcomes under the intended home-LAN appliance model. The scanner
does not follow filesystem indirection or leak absolute authority paths, while
ordinary offline media remains recoverable rather than being misreported as
deleted. No executable-plugin boundary, credential path, or additional network
listener was introduced.

## Gate decision

The S6 software gate is closed locally: recursive revision-bound sources,
non-destructive reconciliation, explicit discovery states, durable nested
categories and flat tags, per-target bulk outcomes, native app control,
schema-5 migration and negative cases, owner-gated XPC round trips, the complete
package suite, a production-composition arm64 build, and native visual
inspection all pass. S7 may build on this evidence.
