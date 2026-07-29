# PXE Studio V2 master handoff

> **Historical handoff (2026-07-26):** paths, branches, build counts, demo
> composition, and phase status below describe that audit baseline. Use
> [`MASTER_PLAN_PXE_STUDIO_2026-07-29.md`](MASTER_PLAN_PXE_STUDIO_2026-07-29.md)
> for current execution truth.

**Handoff date:** 2026-07-26
**Audit branch:** `codex/audit-handoff-20260726`
**Audit worktree:** `/Users/terry/Documents/PXE-audit`
**Baseline code commit:** `3070c70283e575a536afbadbd01bba6700c3a8ff` (`PXEease`)
**Baseline tree:** `f5f80f075fd8a7aae0a801fc9e5e1c6ec68da5bf`
**Original repository:** `/Users/terry/Documents/PXE` (read-only reference during this audit)
**Parallel worktrees at handoff:** `/Users/terry/Documents/PXE-ui` and `/Users/terry/Documents/PXE-product`

## 1. How to use this handoff

This is the self-contained truth and continuation document for future PXE Studio implementation and integration chats. Read it before changing code. It consolidates the baseline implementation audit, product decisions, security context, V2 architecture, roadmap, tests, Phase 0 gate, and the first safe V2 slice.

During the audit, the UI and product/backend worktrees were isolated parallel ownership areas. This audit did not inspect or modify their uncommitted state and did not merge or rebase them. A later integration chat must integrate only explicit committed refs after checking the target worktree is clean and must never infer that a future branch change exists in the audited baseline.

The detailed companion records are:

- [`PXE_STUDIO_IMPLEMENTATION_AUDIT.md`](PXE_STUDIO_IMPLEMENTATION_AUDIT.md)
- [`REQUIREMENTS_LEDGER.md`](REQUIREMENTS_LEDGER.md)
- [`PHASE0_PHYSICAL_IPV4_TEST_PLAN.md`](PHASE0_PHYSICAL_IPV4_TEST_PLAN.md)
- [`audit/2026-07-26/INTERIM_AUDIT_CHECKPOINT.md`](audit/2026-07-26/INTERIM_AUDIT_CHECKPOINT.md)
- [`audit/2026-07-26/SECURITY_TRIAGE.md`](audit/2026-07-26/SECURITY_TRIAGE.md)

## 2. Non-negotiable evidence facts

- The original repository was clean on `master` at baseline commit `3070c70283e575a536afbadbd01bba6700c3a8ff`.
- `./Scripts/check.sh` succeeded at that baseline.
- The universal `arm64`/`x86_64` Debug application built successfully.
- All 55 repository tests passed: 27 `PXECore`, 28 `PXEServiceKit`.
- The tested application was development/unsigned evidence, not Developer ID/notarized acceptance.
- No VM or physical client has reached an iPXE menu or installer through PXE Studio.
- No Windows installation, Secure Boot boot, Wi-Fi PXE test, IPv6 PXE test, release-signed helper installation acceptance, notarization, or physical ASUS PXE test has occurred.
- PXE Studio is a substantial implementation foundation, not an end-to-end proven PXE server.
- Debug/demo images, sessions, ASUS names, throughput, and Windows Ready state are simulated UI data and are not runtime evidence.
- The security workstream is closed for this phase. Do not expand it to new discovery, production XPC floods, stress/exhaustion, hostile-LAN work, or formal disclosure reports.

Do not silently upgrade any claim beyond these facts.

## 3. Product definition

PXE Studio is principally a personal local-network macOS application for one Mac host, one approved management owner by default, and the owner's own network. It is not SaaS, a hosted PXE service, an internet-facing administration service, or a product dependent on cloud accounts or hosted databases. It may later be a free/open-source GitHub project for others to operate on their own networks.

The core objective is:

> Run PXE Studio on the Mac, add a supported OS image, boot an Intel ASUS laptop through wired IPv4 PXE without a USB drive, choose an image from a generated menu, and reach its installer/live/recovery environment without changing the router or operating a competing DHCP server.

Compatibility is recipe-driven and evidence-based. Arbitrary ISOs are not universally bootable and must never be presented that way.

## 4. Current implementation architecture and important paths

### 4.1 Targets and trust boundaries

| Target | Role | Important paths |
|---|---|---|
| `PXEStudioApp` | Sandboxed SwiftUI app, menu bar, helper approval, production/demo service composition | `Sources/PXEStudioApp/PXEStudioApp.swift`, `StudioAppModel.swift`, `StudioService.swift`, `StudioNetworkInterface.swift`, views/design system |
| `PXEStudioDaemon` | Root launch daemon, orphan cleanup, authenticated XPC listener, explicit inert preflight | `Sources/PXEStudioDaemon/PXEStudioDaemonMain.swift`, `Resources/Helper/dev.pxestudio.daemon.plist` |
| `PXEHTTPServer` | Non-root SwiftNIO HTTP child for managed content | `Sources/PXEHTTPServer/PXEHTTPServerMain.swift`, `Sources/PXEServiceKit/HTTPAssetServer.swift` |
| `PXECore` | Domain models, DTOs, network/path validation, lifecycle, recipes, dnsmasq/iPXE renderers | `Sources/PXECore/` |
| `PXEServiceKit` | Production runtime, XPC, catalog/import, dnsmasq/TFTP, HTTP, diagnostics, process/mount/share ownership | `Sources/PXEServiceKit/` |
| Runtime resources | Pinned dnsmasq 2.93, iPXE 2.0.0, wimboot 2.9.0, manifests/licenses | `Resources/App/ThirdParty/` |
| Build/release | SwiftPM, XcodeGen, universal app, signing, notarization, corresponding source | `Package.swift`, `project.yml`, `Scripts/` |

### 4.2 Production control/data path

```text
PXE Studio.app
  → ProductionStudioService
  → ServiceXPCClient
  → dev.pxestudio.daemon (reciprocal signed XPC)
  → DaemonServiceRuntime
      ├── ManagedLibrary → CatalogStore (SQLite) → hdiutil/classifier/assets
      └── PXEServiceCoordinator
          ├── DNSMasqSupervisor → dnsmasq proxyDHCP + TFTP
          ├── ChildProcessSupervisor → PXEHTTPServer as dedicated `_pxestudio`
          └── TemporarySMBShareManager (primitive only; Windows caller disabled)
```

Construction is data-plane inert. An authenticated explicit Start creates managed directories, validates/stages boot components, publishes scripts, creates a lease, and starts children.

### 4.3 Current ports and URLs

| Service | Current design |
|---|---|
| Existing router DHCP | Normal client IPv4 lease on UDP 67/68; external to PXE Studio |
| PXE Studio ProxyDHCP | dnsmasq proxy mode on selected wired interface; UDP 67 and PXE service behavior on UDP 4011 |
| TFTP | dnsmasq UDP 69 plus negotiated transfer sockets; read-only managed TFTP root |
| HTTP | Selected numeric IPv4, TCP 8080; GET/HEAD/ranges, 64-connection limit |
| Menu | `http://<numeric-mac-ip>:8080/boot/menu.ipxe` |
| Image script | `/boot/image/{imageUUID}.ipxe` |
| Assets | `/assets/{imageUUID}/{assetPath}` and `/assets/{imageUUID}/source.iso` |
| Windows SMB | Implemented contained primitive, not enabled by production orchestration |

### 4.4 Lifecycle

- The GUI lists active Ethernet interfaces; the daemon currently validates an active exact IPv4 name/address pair but does not independently prove Ethernet.
- The daemon binds a service session to the authenticated client PID/eUID and creates a 30-second lease.
- The app heartbeats every 10 seconds and attempts to Stop on wired-link/address change.
- Stop serializes mutation, stops dnsmasq and HTTP, removes owned shares, clears the lease, and records cleanup failure rather than silently reporting idle.
- Mount, child-process, and SMB ledgers support bounded orphan cleanup after crash/restart.
- Wall-clock lease expiry and Offline Quit/detached import behavior remain known hardening gaps.

## 5. Current capability evidence matrix

| Capability | State | Honest evidence |
|---|---|---|
| Native universal app | `VERIFIED_LOCAL` | Universal Debug build and local UI baseline. Production signing/clean-machine launch absent. |
| Service Management helper | `IMPLEMENTED_UNVERIFIED` | Registration/status/plist composition exists. No release-signed approval/update/uninstall acceptance. |
| Reciprocal XPC authentication | `IMPLEMENTED_UNVERIFIED` | Native signing requirements plus PID `SecCode` defense exist. No release-signed rejection/two-account acceptance. |
| Version/idempotency | `PARTIAL` | Actual protocol v1 and in-memory command fingerprint/cache work locally; richer DTO revision/subscription contract is not active or durable. |
| Lease/heartbeat | `VERIFIED_LOCAL` | Deterministic tests pass; live-child timing and monotonic expiry do not. |
| Wired selection | `PARTIAL` | GUI filters Ethernet, daemon does not. |
| ProxyDHCP | `IMPLEMENTED_UNVERIFIED` | Proxy-only renderer tests pass; no PCAP proves live behavior. |
| TFTP | `IMPLEMENTED_UNVERIFIED` | Verified artifacts are staged read-only; no client RRQ. |
| HTTP assets | `VERIFIED_LOCAL` | Route, traversal, symlink, range, quota, and publisher tests; no LAN transfer or soak. |
| iPXE loop prevention | `VERIFIED_LOCAL` | Option 175 and `tag:!ipxe` renderer tests; no firmware transaction. |
| BIOS | `IMPLEMENTED_UNVERIFIED` | Pinned/staged `undionly.kpxe`; no SeaBIOS/physical execution. |
| UEFI x86-64 | `IMPLEMENTED_UNVERIFIED` | Pinned/staged SNP/full/shim artifacts; no OVMF/physical execution. |
| Secure Boot | `PARTIAL` | Signed bootstrap exists; imported payload trust and physical firmware acceptance do not. |
| SQLite managed catalog | `VERIFIED_LOCAL` | WAL/FULL-sync v1 singleton payload; migration/corruption/storage tests pass. |
| Import/classification | `PARTIAL` | Read-only handle, copy/hash, mount, recipes, extraction, publisher. Trust/readiness and capacity findings remain. |
| Ubuntu/Debian | `IMPLEMENTED_UNVERIFIED` | Matching/rendering exists; no installer/live boot. |
| Fedora/Arch | `PARTIAL` | Detected but intentionally Action Required without full support trees. |
| Windows | `PARTIAL` | Metadata/wimboot/SMB primitive; no production boot entry/session workflow/installation. |
| Diagnostics | `PARTIAL` | Read-only host checks exist; no client reach/packet/content proof. |
| Sessions/telemetry | `MISSING` | Production snapshot has no sessions and zero throughput; demo state is simulated. |
| Updates | `PLAN_ONLY` | Sparkle is embedded but feed/key/checks are disabled. |
| Signing/notarization | `IMPLEMENTED_UNVERIFIED` | Build/notary/source-offer scripts exist; no accepted artifact. |

No capability is `VERIFIED_PHYSICAL`.

## 6. Protocol, media, and physical status

| Area | Status |
|---|---|
| IPv4 | Wired same-L2 proxy-only design. `en7` was recorded as `192.168.68.107/24` at the evidence cut. No live-router/client packet proof. |
| IPv6 | Product path is missing. Dependency DHCPv6 capability is not support. |
| BIOS | Artifact/configuration foundation only. |
| UEFI | Artifact/configuration foundation only. |
| Secure Boot | Do not claim support; signed initial artifacts do not validate imported child payloads. |
| Ubuntu | 24.04*/26.04* built-in LTS recipe. First Phase 0 candidate; no boot yet. |
| Debian | 12*/13* layouts; no boot and live-source caveat. |
| Fedora | 43*/44* detected, Action Required pending complete Anaconda tree. |
| Arch | 2026.* detected, Action Required pending complete archiso payload. |
| Bazzite/CachyOS/Pop!_OS/Nobara | Not implemented; V2 recipe-pack scope. |
| Windows 10/11 | Metadata and wimboot present; SMB orchestration disabled; no Setup/installation. |
| Wi-Fi | Experimental research only; ASUS firmware capability unknown. |
| Physical ASUS | No PXE Studio DHCP, TFTP, iPXE, menu, asset, or installer evidence. |

## 7. Known defects and security findings

### 7.1 Product defects/gaps

1. No VM/physical end-to-end chain has run.
2. Empty or unverified boot assets can become Ready.
3. Daemon-side active-Ethernet enforcement is missing.
4. Start is not authoritatively gated on successful router-DHCP diagnostics.
5. Production sessions, transfer telemetry, event subscription, and persistent history are absent.
6. Windows orchestration is disabled.
7. Secure Boot UI truth exceeds imported-payload evidence.
8. Production boot profiles are derived and not persistently editable.
9. Import source growth, extracted-asset capacity, and mounted-metadata symlink hardening remain.
10. Lease expiry is wall-clock based.
11. Offline Quit may miss detached helper import work.
12. XPC aggregate work has no admission limits/reserved control lane.
13. Management-owner/admin authorization is not enforced for root start/import/remove.
14. Public `BootImage.recipeID` is mapped to OS-family text rather than the actual matched recipe ID, though internal publishing uses the correct classification field.
15. No signed/notarized clean-machine, update, firewall, sleep/wake, crash, uninstall, or soak acceptance exists.

### 7.2 Closed thirteen-candidate inventory

| Candidate | Scan / reliability | Product-facing conclusion | Phase 0 blocker? |
|---|---|---|---|
| `cand-authz-remove` | High / High | Authentic local standard-user app can delete root-managed PXE Studio data after helper enablement. No LAN route, arbitrary host write/delete, or root execution was demonstrated. | No; do not test removal. |
| `cand-authz-start` | Medium / Medium | Authentic local app can start constrained listeners; no public/LAN management endpoint or arbitrary service configuration. | No; one owner, `en7`, capture, cleanup. |
| `cand-authz-import` | Policy-dependent Medium/Low / Low–Medium | Machine-wide import lacks a separate owner/admin right; policy must be finalised. | No; one trusted owner/media. |
| `cand-iso-readiness` | Medium / Medium | Empty/unverified assets can become Ready. | No only with publisher hash and manual non-empty/plausibility checks. |
| `cand-xpc-inflight` | Low / Medium | Missing aggregate admission limits; 32 requests admitted in a bounded fixture; no measured DoS. | No; no concurrency/stress. |
| `cand-interface-binding` | Low / Medium | Daemon accepts non-wired/stale active binding. | No only with explicit `en7` and listener/packet proof. |
| `cand-offline-quit-import` | Low / Medium | Detached import can outlive an Offline Quit view. | No; finish import before Start, do not Quit during import. |
| `cand-lease-wallclock` | Low / Low | Backward wall time can extend elapsed lease. | No; monitored short run plus explicit Stop/Quit. |
| `cand-iso-metadata-symlink` | Low / Low | Crafted media metadata can influence classification from a guessed host path; no contents disclosure. | No; official trusted ISO only. |
| `cand-source-growth` | Low / Medium | Mutable descriptor can exceed admission size; reserve crossing unproved. | No; stable immutable verified ISO. |
| `cand-asset-capacity` | Low / Medium | Extracted bytes are not reserved; reserve/orphan behavior possible. | No; ample space, one image, cleanup evidence. |
| `cand-secureboot-claim` | Low / Medium | False capability label; no Secure Boot bypass. | No; Secure Boot excluded. |
| `cand-termination-admission` | Rejected / Low note | Admission remains open during privileged shutdown timing, but no realistic durable sink was proved. | No; normal Stop/Quit only. |

For deployment-specific treatment, use the complete table in `Docs/audit/2026-07-26/SECURITY_TRIAGE.md`. None blocks the controlled Phase 0 gate. All twelve reportable items remain applicable release-quality work before the relevant shared/source/beta/binary claims.

## 8. V2 final product requirements

### 8.1 Image Library V2

V2 must support:

- any number of source folders;
- recursive/non-recursive scans, include/exclude rules, enabled/disabled sources;
- manual and automatic refresh;
- filesystem-event hints plus authoritative reconciliation;
- explicit external-volume and network-share states;
- managed, referenced, and hybrid storage modes;
- security-scoped bookmarks;
- one canonical image with multiple locations;
- SHA-256 and stable/provisional identity;
- exact/probable duplicate detection;
- categories, nested categories, tags, and a normal user-editable Gaming category;
- search, filters, sorting, favourites, recently used, hidden, offline, missing, changed, duplicate, corrupt, unsupported, and Action Required states;
- native Command-toggle and Shift-range multi-selection;
- bulk category, tag, boot-profile, integrity, rebuild, hide/show, removal, and permitted deletion actions;
- explicit distinction among catalogue removal, location removal, managed-copy deletion, cache deletion, and deletion of a user-owned referenced ISO;
- no implicit deletion of a user-owned source file.

Deletion of a user-owned referenced ISO is a separate, path-specific, high-friction action with current security-scope authority; it is never the default Remove action.

### 8.2 Expanded Linux recipe support

Plan trusted declarative recipe packs for Bazzite, CachyOS, Pop!_OS, Nobara, Fedora derivatives, Arch derivatives, and Ubuntu derivatives. Parent support is not derivative evidence.

“Install what is required” means update trusted declarative recipe data and verified bootstrap/support assets inside PXE Studio's managed support area. It never means execute ISO code or install arbitrary system-wide software.

Each recipe declares:

- identifier/version and schema;
- provenance and trusted hash/signature;
- supported release range;
- firmware modes and Secure Boot policy;
- required files plus non-empty/plausibility/trust checks;
- kernel/initrd/WIM paths and destination names;
- typed kernel arguments;
- installation-source strategy;
- bounded extraction/capacity/rollback rules;
- deterministic regression fixtures and acceptance evidence;
- rollback compatibility.

Recipe packs are atomic, versioned, reversible data. No executable plugin loading.

### 8.3 Direct ISO downloads

Provide a native provider catalogue prioritising official Microsoft sources, official distribution/project sources, official mirrors, and explicit user-configured providers. Support product, version, edition, architecture, variant, mirror, pause/resume/cancel, storage preflight, SHA-256, publisher signatures where available, provenance, automatic import choice, compatibility display, and download history.

Community manifests are optional data with explicit provenance; they cannot override official sources silently or execute code. A Massgrave-related integration, if ever considered, may surface lawful links to official media only. It must not bundle activation bypasses, executable activation tools, hidden scripts, redistributed ISOs, or license circumvention.

Download integrity and boot compatibility are separate states.

### 8.4 Wi-Fi and IPv6

Wired same-L2 IPv4 ProxyDHCP remains primary. Wi-Fi and IPv6 are research tracks only. Research genuine ASUS preboot Wi-Fi, UEFI wireless drivers/security, DHCPv6 PXE, UEFI HTTP Boot, iPXE wireless support, wired-bootstrap/alternate-transfer paths, and physical acceptance. Do not claim support without a complete tested path.

### 8.5 UI direction

The agreed direction is a premium native macOS network-control utility with graphite/OLED surfaces, cyan network status, indigo/violet primary actions, restrained Liquid Glass, native sidebar/toolbar/table/list/outline/inspector/commands/context menus/keyboard behavior, dense readable operational layouts, accessibility, and deterministic visual regression.

Parallel UI work is a future integration input, not baseline evidence.

## 9. Proposed V2 data model

### 9.1 Core entities

| Entity | Purpose and key fields |
|---|---|
| `LibrarySource` | `id`, display name, non-authoritative path hint, enabled flag, scan policy, storage preference, availability, created/updated/last-scan dates, scan generation, last error. Bookmark bytes are app-private authority and are not included in normal daemon snapshots. |
| `CanonicalImage` | Stable product identity keyed by content SHA-256 when verified; display metadata, OS/release/edition/architecture, integrity, compatibility, visibility/favourite/recent state, selected recipe/evidence. |
| `ImageLocation` | One managed/referenced/download location for a canonical image: source ID, ownership, path hint, volume/resource identity, size/mtime, online/missing/changed state, hash state, last seen. |
| `ManagedArtifact` | Managed ISO, extracted tree, kernel/initrd/WIM/support asset, cache, recipe-pack asset; owner, path, hash, size, regeneration/deletion policy. |
| `Category` | UUID, optional parent UUID, user-editable name, sort order. Gaming is seeded as ordinary data. |
| `ImageCategory` | Many-to-many canonical-image/category membership. |
| `Tag` / `ImageTag` | User-editable tag and many-to-many membership. |
| `BootProfile` | Persistent profile, canonical image/recipe, enabled/default/order, firmware and typed arguments, evidence/capability gate. |
| `RecipePack` / `RecipeRecord` | Pack provenance/signature/version/rollback state and immutable recipe documents/fixtures. |
| `DownloadProvider` | Official/community/user provenance, manifest trust, enabled state, update history. |
| `DownloadJob` | Provider selection, resolved mirror, destination ownership, progress/resume data, expected/actual hashes/signature, import result/history. |
| `BootEvidence` | Exact image/recipe/release/firmware/client/build/result and retained evidence reference. Drives support claims. |
| `LibraryMutation` | Auditable idempotent change with owner identity, target set, operation semantics, result, and rollback/partial-failure detail. |

### 9.2 Identity rules

1. Before hashing, a scan observation has a provisional `locationStableKey` derived from volume/resource identifier when available, with size/mtime/name as change signals.
2. SHA-256 upgrades observations to canonical content identity.
3. Multiple equal-hash locations attach to one `CanonicalImage`.
4. A changed location does not mutate the old canonical image into new content. It becomes Changed and is rehashed/reconciled to another/new canonical image.
5. Managed catalogue IDs from V1 remain stable and migrate as canonical images with one managed location.
6. Display names never determine identity.

### 9.3 Ownership/deletion rules

Every location/artifact records one of:

- `userReferenced`: never implicitly deleted;
- `pxeManaged`: deletable only by explicit managed-copy deletion;
- `pxeCache`: regenerable and separately clearable;
- `downloadStaging`: job-owned and cleaned by explicit job lifecycle;
- `supportAsset`: recipe/download subsystem-owned with version/rollback rules.

Catalogue removal, location detachment, managed deletion, cache clearing, and user-source deletion are different mutations and UI commands.

## 10. SQLite migration architecture

### 10.1 Current state

`CatalogStore` currently uses SQLite `PRAGMA user_version = 1`, WAL, FULL synchronous mode, and a single `catalog_state` row containing a bounded canonical JSON `ImageCatalog` payload plus independent schema/revision metadata. Legacy `catalog.json` is migrated once and retained as a backup. ISO bytes remain files.

### 10.2 Migration principles

- Migrations are explicit, sequential, transactional, idempotent under restart, and never silently create an empty replacement for corrupt/future data.
- Before the first V2 migration, create a consistent SQLite backup using the SQLite backup API or `VACUUM INTO` while mutation is quiescent; do not copy a live WAL database with ordinary file copy.
- The V1 `catalog_state` record remains intact through the first library-source slice.
- A failed migration rolls back `user_version` and schema changes and leaves boot behavior/catalog bytes unchanged.
- Older binaries reject a future schema, so binary rollback requires restoring the consistent pre-migration backup. This must be documented and tested.
- Later normalization migrates V1 managed images into canonical/location rows without deleting or relocating their files in the same transaction.

### 10.3 Proposed schema sequence

| Version | Scope |
|---:|---|
| 1 | Existing `catalog_state` singleton payload. |
| 2 | First slice: persistent `library_source` and `discovered_image` observation tables; existing catalogue payload untouched. |
| 3 | Canonical image/location/integrity tables and one-time V1 managed-image projection. |
| 4 | Categories/tags/selection-safe bulk mutation metadata. |
| 5 | Recipe packs, provider/download history, boot evidence/session references. |

Later chats may combine versions only if fixtures prove upgrade, interruption, rollback, and older-schema rejection.

## 11. Scan and reconciliation architecture

### 11.1 Authority boundary

The sandboxed app owns security-scoped bookmark bytes and enumerates referenced user folders. The root daemon must not receive an arbitrary folder path and become a confused-deputy scanner. It receives bounded, validated source metadata and scan observations over signed XPC. Existing managed import continues to transfer a read-only file handle.

### 11.2 Reconciliation loop

1. Resolve the app-private bookmark; refresh it if stale.
2. Open security-scoped access for the bounded operation.
3. Enumerate according to source policy; first slice is one folder, manual, non-recursive, immediate regular `.iso` files only.
4. Reject/mark aliases, symlinks, packages, permission failures, and escaping paths deterministically.
5. Read bounded resource values: resource/volume identity, name, size, mtime, regular/symlink state.
6. Sort observations deterministically and assign one scan generation.
7. Submit bounded observations; daemon commits a generation transactionally.
8. Rows not seen in the committed generation become Missing/Offline according to source availability, never deleted implicitly.
9. Hash work is scheduled separately, bounded/cancellable, and reconciles locations to canonical images.
10. Close security-scoped access even on cancellation/error.

Filesystem events later enqueue dirty source/subtree hints. They never mutate authoritative catalogue state directly; debounce and run reconciliation. Periodic/relaunch/volume-reconnect scans repair missed events.

### 11.3 External/network sources

Source state must distinguish bookmark permission failure, volume offline, network share unavailable, folder missing, partial permission, scan cancelled, reconciliation required, and healthy. An offline source retains prior observations as Offline, not Removed.

## 12. Recipe-pack architecture

- Bundle a minimal trusted root manifest and verification keys in the sealed app.
- Install packs atomically beneath a managed support root by pack ID/version.
- Verify manifest schema, canonical bytes, signature/hash, every support asset, declared total capacity, and rollback compatibility before activation.
- Store previous known-good active version; activation is a small atomic pointer/DB transaction.
- Recipe evaluation is pure data matching and typed rendering. It cannot launch arbitrary commands, load dynamic libraries, or run ISO scripts.
- Required-file validation supports type, minimum/maximum size, hash/signature/provenance policy, and path containment.
- A recipe support claim references exact regression fixtures and `BootEvidence` rows.
- Derivatives receive distinct IDs, release ranges, arguments/source strategies, and evidence.

## 13. Download-provider architecture

- Provider adapters resolve typed catalogue entries to official/mirror candidates; adapters do not execute downloaded scripts.
- Provider trust levels are Official Built-in, Official User-Configured, Community Signed, and User-Trusted.
- A `DownloadJob` uses a managed staging file, resumable metadata, expected size, bounded retries/concurrency, and cancellation.
- Storage preflight includes download + import/copy + extraction + reserve + rollback.
- Verify final byte count, SHA-256, and publisher signature where available before exposing Import.
- Record the resolved URL/mirror and verification output. URLs may expire; provenance/history remains.
- Automatic import is an explicit per-job choice and uses the existing read-only handle import boundary.
- A failed/cancelled job cannot create a Ready image and cleans only its job-owned staging bytes.
- Provider compatibility display is a recipe/evidence lookup, not a promise based on product name.

## 14. Category, tag, selection, and removal model

- Categories form an acyclic parent tree with stable UUIDs and user-defined order. Gaming is seeded as editable ordinary data.
- Tags are flat user labels in V2 unless a later decision adds hierarchy.
- Selection is a set of canonical image IDs plus an anchor for Shift range; views derive row order separately.
- Refresh preserves selected existing IDs, removes vanished display rows safely, and never changes underlying files.
- Bulk mutation resolves exact targets from IDs at execution time, presents ownership and consequence counts, uses one command ID, and returns per-target outcome.
- Catalogue removal hides/detaches catalogue representation only.
- Location removal detaches one location only.
- Managed-copy deletion affects exact `pxeManaged` bytes and associated non-shared derived assets after confirmation.
- Cache deletion affects only regenerable cache.
- User-source deletion requires current bookmark authority, an online exact target, explicit path-level confirmation, management-owner authorization, and no ambiguous symlink/identity change.
- No source disable/removal, dedupe, tag/category action, or scan can delete user-owned media.

## 15. UI integration requirements

The V2 native UI should use:

- sidebar sections for Library, Sources, Downloads, and operational areas;
- a table/outline that can show canonical images and optionally expand locations;
- native Command/Shift multi-selection, keyboard focus, context menus, drag/drop, and commands;
- a source inspector with access, scan policy, last scan, availability, errors, and Refresh;
- an image inspector with canonical identity, all locations, integrity, recipe/evidence, categories/tags, ownership, and exact action semantics;
- a bulk action bar/sheet that explains target count, ownership, destructive scope, and partial failure;
- explicit state labels/icons beyond colour;
- deterministic empty/offline/missing/changed/duplicate/corrupt/unsupported/action-required states;
- graphite/OLED operational surfaces, cyan status, indigo/violet actions, and restrained Liquid Glass;
- VoiceOver, full keyboard operation, Reduce Motion/Transparency, Increase Contrast, and deterministic screenshot fixtures.

The UI must never infer live sessions or Secure Boot from demo data in production.

## 16. Ordered implementation roadmap

### Gate 0 — physical IPv4 feasibility

Review and execute exactly one controlled `en7`/ASUS/verified-Ubuntu run using `Docs/PHASE0_PHYSICAL_IPV4_TEST_PLAN.md`. Retain PCAP, media provenance, scripts, assets, screens, and cleanup. Do not install.

### Slice 1 — safe library source foundation

After Phase 0 review, implement the persistent `LibrarySource`/SQLite/bookmark/manual non-recursive discovery slice defined in Section 19. No boot behavior change.

### Slice 2 — canonical locations and reconciliation

Add SHA-256 canonical images, multiple locations, managed/referenced/hybrid ownership, offline/missing/changed/duplicate states, authoritative reconciliation, and safe location/catalogue operations.

### Slice 3 — organisation and native bulk UX

Add nested categories, editable Gaming seed, tags, favourites/recent/hidden, search/filter/sort, Command/Shift selection, bulk actions, and explicit removal/deletion flows.

### Slice 4 — trusted recipe packs

Add signed/hash-pinned declarative packs, managed support assets, rollback, fixtures, derivative recipes, and evidence-driven compatibility.

### Slice 5 — official download providers

Add official providers first, resumable jobs, storage reservations, verification/provenance/history, and optional automatic import. Community manifests follow only after trust UX/validation.

### Slice 6 — boot truth and telemetry hardening

Fix readiness non-empty/trust checks, daemon wired enforcement, router-DHCP Start gate, session/transfer telemetry, persistent events/evidence, monotonic lease, XPC admission/control lane, and authoritative Quit/import cancellation.

### Slice 7 — VM/firmware matrix

SeaBIOS, OVMF UEFI, then Secure Boot only after payload trust. Expand Linux evidence per recipe/release and physical adapters/hardware.

### Slice 8 — Windows

Implement contained WinPE/wimboot, injection/config, per-session read-only SMB, setup launch, driver/source handling, cleanup, and complete Windows 10/11 installations on real hardware.

### Slice 9 — Wi-Fi/IPv6 research

Keep experimental until full firmware/network/installer/cleanup acceptance exists.

### Slice 10 — release

Management-owner authorization, signed two-account acceptance, Developer ID/notarization/stapling, update/rollback/uninstall, corresponding source, accessibility, visual regression, firewall/sleep/wake/address-change/crash/concurrency, and 24-hour soak.

## 17. Tests and acceptance criteria

### 17.1 Deterministic tests

- Model Codable/validation and future-schema rejection.
- Every SQLite migration from each supported prior version, interrupted transaction, corruption, backup/rollback, and data preservation.
- Bookmark creation/resolution/stale refresh/access balancing without exposing bookmark bytes in snapshots/logs.
- Scanner recursion rules, case-insensitive `.iso`, regular-file/symlink/alias/package handling, permission errors, cancellation, source replacement, deterministic sort, and resource bounds.
- Reconciliation generations, dropped event repair, offline/missing/changed transitions, duplicate/canonical promotion, and no implicit deletion.
- Category acyclicity/order, tag uniqueness, selection preservation, bulk per-target results, and each removal semantic.
- Recipe schema/provenance/signature/hash/release/path/size/argument/extraction/rollback and derivative fixtures.
- Provider catalogue schema, mirror choice, pause/resume/cancel, range/retry, storage reservation, checksum/signature, provenance/history, cleanup, and automatic import choice.
- Existing renderer, path, import, catalog, lifecycle, XPC, HTTP, dnsmasq, SMB, and package tests remain green.

### 17.2 Integration tests

- Signed XPC owner authorization and rejection across two local accounts.
- Global/per-connection admission caps, permit release, connection invalidation, and reserved Stop/heartbeat/cleanup lane.
- Managed/reference/hybrid import/relaunch/reconcile across internal, external, and network volumes.
- Live filesystem events plus authoritative repair.
- HTTP/TFTP telemetry and session attribution from synthetic/VM PXE traffic.
- Listener binding and proxy-only packet semantics.
- Stop/Quit/crash/reboot/update/uninstall cleanup.

### 17.3 Physical/release acceptance

- Phase 0 exact ASUS/Ubuntu path.
- SeaBIOS and OVMF UEFI.
- Secure Boot only with complete trust-chain proof.
- Supported Linux matrix per release/recipe/firmware.
- Complete Windows 10/11 Setup/install path.
- Multiple physical vendors/adapters, firewall, sleep/wake, address changes, crash/force quit, concurrent clients, and 24-hour soak.
- Developer ID/notary/staple, clean macOS 26/27 install including Intel macOS 26, update/upgrade/downgrade rejection/uninstall.
- Accessibility and deterministic visual regression.

### 17.4 Standard commands

After production/config changes:

```zsh
swift test
./Scripts/check.sh
git diff --check
```

Use focused tests during development, then the complete gate. Documentation-only changes use Markdown/path/link validation plus `git diff --check` and cite the frozen baseline build rather than pretending to rebuild code.

## 18. Phase 0 physical test summary

The exact procedure is `Docs/PHASE0_PHYSICAL_IPV4_TEST_PLAN.md`. Its mandatory flow is:

1. same controlled wired L2, existing router DHCP, explicit `en7`;
2. official Ubuntu 24.04.x LTS Desktop amd64;
3. signed publisher checksum verification plus local SHA-256/size record;
4. import completes; manually prove managed kernel/initrd are regular, non-empty, plausible, and match the generated script;
5. start bounded PCAP before Start;
6. prove router normal lease separately from PXE Studio boot metadata;
7. prove architecture-specific TFTP bootstrap;
8. prove option-175 loop prevention and HTTP menu;
9. select the one Ubuntu image; prove image script and asset requests;
10. stop at installer/live entrypoint with no disk mutation;
11. Stop, Quit, and prove listeners/processes/shares/mounts/ledgers are clean;
12. classify PASS/FAIL/INCONCLUSIVE without broadening the claim.

Windows, Secure Boot, IPv6, Wi-Fi, stress, multi-user, deletion, and installation are excluded.

## 19. First safe V2 implementation slice

### 19.1 Objective

After Phase 0 is reviewed, add one persistent user-selected library folder and a manual, non-recursive `.iso` discovery view while preserving the entire V1 managed import and boot behavior byte-for-byte.

### 19.2 Exact proposed files and symbols

| File | Proposed change |
|---|---|
| `Sources/PXECore/LibraryModels.swift` (new) | Add `LibrarySource`, `LibrarySourceScanMode`, `LibraryStoragePreference`, `LibrarySourceAvailability`, `DiscoveredImageDescriptor`, `DiscoveredImageState`, and `LibrarySourceScanResult`. Validate display lengths, path hints, generation, sizes, names, stable keys, and enum values during decoding. |
| `Sources/PXECore/ServiceModels.swift` | Add `librarySources: [LibrarySource]` and `discoveredImages: [DiscoveredImageDescriptor]` to `ServiceSnapshot` with backward-compatible decode defaults. Do not change images/profiles/sessions/boot state. |
| `Sources/PXECore/ServiceDTOs.swift` | Add typed `UpsertLibrarySourceRequest`, `RecordLibrarySourceScanRequest`, and `SetLibrarySourceEnabledRequest`. Bookmark data is intentionally absent. |
| `Sources/PXEServiceKit/CatalogStore.swift` | Bump DB schema from 1 to 2; implement transactional 1→2 migration and typed CRUD/reconciliation methods for source/discovery tables while leaving `catalog_state` payload unchanged. Add consistent pre-v2 backup creation/validation. |
| `Sources/PXEServiceKit/ManagedLibrary.swift` | Expose source snapshot/upsert/enable/record-scan methods through `CatalogStore`; no source-folder filesystem access and no change to `importISO`, `removeImage`, readiness, or publishing. |
| `Sources/PXEServiceKit/DaemonXPC.swift` | Add request kinds `.upsertLibrarySource`, `.recordLibrarySourceScan`, `.setLibrarySourceEnabled`; retain 2 MiB envelope. |
| `Sources/PXEServiceKit/DaemonServiceRuntime.swift` | Decode/validate the three source requests, apply management mutation serialization/idempotency, include sources/discoveries in snapshots, and enforce first-slice maximum 512 observations/1 MiB scan payload with an all-or-nothing error. No bookmark/path traversal or boot republish. |
| `Sources/PXEStudioApp/StudioLibrarySourceAccessStore.swift` (new) | Persist `sourceID → security-scoped bookmark Data` in the app's sandbox Application Support with mode 0600; resolve/refresh stale bookmarks; balance access on every path; never log or include raw bookmark bytes in snapshots. |
| `Sources/PXEStudioApp/StudioLibrarySourceScanner.swift` (new) | Enumerate one selected directory non-recursively; immediate regular files only; case-insensitive `.iso`; skip hidden files, packages, aliases, and symlinks; capture bounded resource/volume ID, filename, size, mtime; deterministic sort; cancellation; max 512 explicit Action Required result rather than partial commit. |
| `Sources/PXEStudioApp/StudioModels.swift` | Add presentation models/adapters for source and discovered unverified image rows. |
| `Sources/PXEStudioApp/StudioService.swift` | Extend facade and production XPC adapter for upsert/record/enable requests. Existing `importImage(from:)` remains the only managed import path and still passes a read-only file handle. |
| `Sources/PXEStudioApp/StudioAppModel.swift` | Add `addLibrarySource`, `refreshLibrarySource`, and `setLibrarySourceEnabled`; use `NSOpenPanel` folder selection and app-private bookmark store. |
| `Sources/PXEStudioApp/StudioImageLibraryView.swift` | Add a Sources section and discovered-image table/empty/error state; display rows as Unverified/Discovered and never as Ready or boot profiles. Existing managed library remains present. |
| `Tests/PXECoreTests/LibrarySourceTests.swift` (new) | Model validation/Codable/backward snapshot defaults. |
| `Tests/PXEServiceKitTests/CatalogStoreTests.swift` | Add V1 fixture → V2 migration, payload-byte preservation, backup, reopen, transactional failure, future schema, source/discovery CRUD/reconciliation, disabled/offline persistence. |
| `Tests/PXEStudioAppTests/LibrarySourceAccessAndScannerTests.swift` (new) | Bookmark round-trip/stale/error/access balance and deterministic manual scan fixtures. |
| `Package.swift`, `project.yml` | Add `PXEStudioAppTests` only if needed to test app-private bookmark/scanner behavior; no production target dependency or entitlement changes. |

If the implementation chooses to move the pure scanner into `PXEServiceKit` for existing test-target access, retain the same authority boundary: only the sandboxed app invokes it on user-selected sources, and the daemon receives observations, not arbitrary directory authority.

### 19.3 Exact V2 schema migration

Keep `catalog_state` unchanged and add:

```sql
CREATE TABLE library_source (
    id TEXT PRIMARY KEY NOT NULL,
    display_name TEXT NOT NULL CHECK (length(display_name) BETWEEN 1 AND 200),
    path_hint TEXT NOT NULL CHECK (length(path_hint) BETWEEN 1 AND 4096),
    is_enabled INTEGER NOT NULL CHECK (is_enabled IN (0, 1)),
    scan_mode TEXT NOT NULL CHECK (scan_mode = 'manual_non_recursive'),
    storage_preference TEXT NOT NULL CHECK (storage_preference IN ('managed', 'referenced', 'hybrid')),
    availability TEXT NOT NULL,
    scan_generation TEXT NOT NULL,
    created_at REAL NOT NULL,
    updated_at REAL NOT NULL,
    last_scan_at REAL,
    last_error TEXT
) WITHOUT ROWID;

CREATE TABLE discovered_image (
    source_id TEXT NOT NULL REFERENCES library_source(id) ON DELETE CASCADE,
    stable_key TEXT NOT NULL CHECK (length(stable_key) BETWEEN 1 AND 1024),
    filename TEXT NOT NULL CHECK (length(filename) BETWEEN 1 AND 255),
    byte_count INTEGER NOT NULL CHECK (byte_count >= 0),
    modified_at REAL,
    resource_identity BLOB,
    state TEXT NOT NULL,
    seen_generation TEXT NOT NULL,
    PRIMARY KEY (source_id, stable_key)
) WITHOUT ROWID;

CREATE INDEX discovered_image_source_state
    ON discovered_image(source_id, state, filename);

PRAGMA user_version = 2;
```

`scan_generation` is stored as canonical decimal text/UUID according to the chosen model, consistent with the current UInt64-overflow-safe revision approach. The implementation must choose one representation and test it; do not mix forms.

Bookmark bytes do not go in this root-owned database. `path_hint` is presentation/recovery context only and grants no authority.

### 19.4 API/XPC behavior

- `UpsertLibrarySourceRequest`: source public metadata; creates/updates the source after the app has safely persisted its bookmark.
- `RecordLibrarySourceScanRequest`: source ID, generation, source availability, bounded deterministic observations, scan time/error. The daemon transaction upserts observations and marks prior unseen rows Missing/Offline; it never deletes files or managed images.
- `SetLibrarySourceEnabledRequest`: metadata state only. Disabling a source stops future scans and retains observations.
- Requests use existing command IDs/fingerprints and mutation serialization.
- Scan payload >512 observations or >1 MiB returns a stable Action Required/busy-style error and commits nothing. Pagination is a later slice.
- No request contains raw source path authority, bookmark bytes, folder file handles, boot profile changes, deletion intent, or arbitrary SQL.
- Existing managed import stays `importImage(readOnlyFileHandle:payload:)` and is not rewritten.

### 19.5 User flow

1. User chooses Add Source and selects one folder with native folder UI.
2. App creates/persists a security-scoped bookmark and sends public source metadata.
3. User chooses Refresh.
4. App resolves bookmark, opens bounded access, scans only immediate regular `.iso` files, closes access, and submits observations.
5. UI displays Discovered/Unverified rows and source health.
6. Existing Import ISO remains unchanged. Optionally, a discovered row can invoke the existing managed import by resolving the bookmark and passing a read-only file handle; this is allowed only if it does not expand the first slice.
7. No discovered row enters the boot menu until a later explicit managed/reference import and compatibility pipeline approves it.

### 19.6 Acceptance criteria

- A V1 database migrates to V2 without changing the decoded `ImageCatalog`, managed ISO bytes, assets, image IDs, readiness, generated menu, or profiles.
- Migration interruption leaves a valid V1 database; successful migration records version 2 and a consistent pre-v2 backup.
- Relaunch restores one source through its app-private bookmark and displays its last committed observations.
- Manual scan finds only immediate case-insensitive `.iso` regular files, deterministically sorted.
- Nested `.iso`, symlinks, aliases, directories named `.iso`, packages, hidden files, and escaping paths are not accepted.
- Removing/renaming/disconnecting the folder changes observation/source state without deleting the source file, managed image, or catalogue row.
- Disable/enable persists and causes no file deletion.
- A folder over the first-slice cap yields Action Required and no partial generation commit.
- Existing managed Import ISO behavior and tests remain unchanged.
- Given the same V1 managed catalogue, `BootScriptPublisher` output is byte-for-byte unchanged before and after migration.
- No Start/Stop/heartbeat/dnsmasq/TFTP/HTTP/SMB/signing/entitlement behavior changes.
- All tests and `./Scripts/check.sh` pass.

### 19.7 Non-goals

- recursive/automatic/FSEvents scanning;
- include/exclude rules;
- multiple sources in the UI even though schema IDs allow it;
- canonical dedupe/hash promotion or multiple locations;
- referenced/hybrid boot;
- source-file deletion;
- categories/tags/Gaming/multi-selection/bulk actions;
- recipe-pack/provider/download work;
- readiness, boot scripts, network, Windows, Secure Boot, Wi-Fi, or IPv6 changes;
- pagination beyond the explicit first-slice cap.

### 19.8 Rollback

- Before schema migration, create and validate a consistent `catalog.sqlite3.pre-v2-backup` using SQLite facilities while catalogue mutation is quiescent.
- If migration fails, transaction rollback leaves `user_version=1`; surface the error and do not create source state.
- To roll the binary back after a successful V2 open, stop PXE Studio/helper cleanly and restore the validated pre-v2 database through a documented recovery path. Do not ask users to copy live `-wal`/`-shm` files.
- App bookmark store is additive and may be removed independently; removal does not delete source folders or managed library files.
- Because boot behavior and `catalog_state` are unchanged, rollback never needs to move or delete ISO/assets.

### 19.9 Test commands

```zsh
swift test --filter LibrarySource
swift test --filter CatalogStore
swift test
./Scripts/check.sh
git diff --check
```

Review generated project diff after XcodeGen and require no unintended signing, entitlement, resource, launchd, or scheme changes.

## 20. Copy-paste opening prompt for the integration/verification chat

Copy everything inside the following block into the later chat. A standalone copy is also preserved at `Docs/PXE_STUDIO_V2_INTEGRATION_CHAT_PROMPT.md`.

```text
PXE Studio integration/verification assignment

Repository context:
- Original repository: /Users/terry/Documents/PXE
- Audited baseline commit: 3070c70283e575a536afbadbd01bba6700c3a8ff
- Audit branch/worktree used for documentation: codex/audit-handoff-20260726 at /Users/terry/Documents/PXE-audit
- Parallel UI worktree: /Users/terry/Documents/PXE-ui
- Parallel product/backend worktree: /Users/terry/Documents/PXE-product

Before changing anything, establish the current repository root, branch, HEAD, worktree status, remotes, and the exact committed refs the user wants integrated. Do not inspect, overwrite, or depend on uncommitted state in another worktree. Do not merge or rebase an unspecified branch. Preserve unrelated user changes.

Read these documents completely:
1. Docs/MASTER_HANDOFF_PXE_STUDIO_V2.md
2. Docs/PXE_STUDIO_IMPLEMENTATION_AUDIT.md
3. Docs/REQUIREMENTS_LEDGER.md
4. Docs/PHASE0_PHYSICAL_IPV4_TEST_PLAN.md
5. Docs/audit/2026-07-26/INTERIM_AUDIT_CHECKPOINT.md
6. Docs/audit/2026-07-26/SECURITY_TRIAGE.md
7. README.md, Docs/Architecture.md, Docs/Development.md, Docs/Security.md

Frozen evidence that must remain explicit:
- The baseline repository was clean at commit 3070c70283e575a536afbadbd01bba6700c3a8ff.
- ./Scripts/check.sh succeeded at that baseline.
- The universal arm64/x86_64 Debug app built.
- All 55 repository tests passed.
- No VM or physical client has reached an iPXE menu or installer through PXE Studio.
- No Windows installation, Secure Boot boot, Wi-Fi/IPv6 PXE test, release-signed helper acceptance, notarization, or physical ASUS PXE run has occurred.
- The project is a substantial implementation foundation, not an end-to-end proven PXE server.

Security discovery is closed for this phase. Preserve the thirteen-candidate product triage; do not launch new discovery, create new candidates, run production XPC floods/stress/exhaustion/hostile-LAN tests, or inflate the findings. cand-authz-remove remains High but did not demonstrate a LAN route, arbitrary host write/delete, or root execution. cand-xpc-inflight is Low security/Medium reliability with no measured DoS. cand-iso-readiness requires manual Phase 0 media/asset discipline.

Mission:
1. Inspect only the explicit committed integration inputs and summarise their diffs against the chosen integration base.
2. Resolve overlaps while preserving the audited product truth, proxy-only safety, XPC/authentication boundaries, cleanup behavior, and user data.
3. Do not claim parallel-branch UI/product work exists until its commit is actually integrated and verified.
4. Validate the required document paths and keep the capitalised Docs/ root.
5. Run tests proportionate to changed files. For any production/configuration change run swift test, ./Scripts/check.sh, and git diff --check. Record exact results.
6. Do not execute the physical Phase 0 test without explicit user authorization. If authorised later, follow Docs/PHASE0_PHYSICAL_IPV4_TEST_PLAN.md exactly and stop at the Ubuntu installer/live entrypoint without disk mutation.
7. After Phase 0 evidence is reviewed, implement the first safe V2 slice exactly as bounded in the master handoff: persistent LibrarySource, SQLite V1→V2 migration, one app-bookmarked folder, manual non-recursive .iso discovery, discovered-image display, preserved managed import, deterministic tests, and no boot behavior change.
8. Keep arbitrary ISOs, derivatives, Windows, Secure Boot, Wi-Fi, and IPv6 evidence-based and recipe/path-specific. Do not upgrade support claims from source or unit tests.

For the first V2 slice, report:
- branch and commit before/after;
- exact files/symbols/schema/API changed;
- migration/backup/rollback behavior;
- bookmark authority boundary and proof it is not exposed to the root daemon snapshot;
- scanner containment/resource bounds and reconciliation behavior;
- proof existing managed catalogue and BootScriptPublisher output are unchanged;
- focused and full test/build results;
- remaining gaps and the next safe acceptance step.

Do not push or create a remote unless the user explicitly asks.
```

## 21. Handoff decision

The next safe action is not broad feature development and not more security scanning. It is:

1. review the exact Phase 0 procedure;
2. run the one bounded physical IPv4 gate only with explicit authorization;
3. review retained evidence and narrow result;
4. implement the first V2 library-source slice without changing boot behavior;
5. integrate later committed UI/product work through a dedicated verification chat using the prompt above.
