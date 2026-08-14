# PXE Studio V2 backend implementation plan

Status date: 2026-07-26
Current progress updated: 2026-08-10
Branch: `codex/iventoy-v2-20260726`
Baseline: `3070c70283e575a536afbadbd01bba6700c3a8ff`

## Evidence and boundaries

The baseline `./Scripts/check.sh` completed successfully: property-list and runtime-manifest validation passed, SwiftPM built, all 55 tests passed, and the unsigned universal arm64/x86_64 Xcode application built. No helper was installed, no PXE/HTTP/SMB listener was started, and no external image was mounted.

This branch owns backend/domain/service work. It does not edit `Sources/PXEStudioApp/**`, visual assets, design documents, the audit worktree, or the UI worktree. The daemon remains the authoritative writer for machine-wide state. ISO bytes remain files.

## Architecture inventory at baseline

| Concern | Baseline implementation | Consequence for V2 |
|---|---|---|
| Domain models | `PXECore/DomainModels.swift` and a second service-specific model set in `PXEServiceKit/ServiceModels.swift` | Preserve wire compatibility while converging new V2 contracts in `PXECore`; adapters remain explicit. |
| SQLite | `CatalogStore` schema 1 contains one `catalog_state` row with a bounded Codable payload; legacy `catalog.json` migrates once | New relational state requires ordered SQLite migrations. Never silently replace an unknown version. |
| Recipes | `BootRecipeManifest.builtIn` is compiled Swift; no pack/resource installer | Introduce a signed, declarative pack boundary before downloadable updates. |
| Import | A read-only descriptor is copied and hashed, optionally mounted read-only, classified, and selected assets copied | Preserve this single-file managed import path; add stronger readiness and source-growth checks. |
| Storage | `Library/Images/<UUID>.iso`, `Library/Assets/<UUID>/…`, `Library/Boot/…`, `State/…` | Add source/location metadata without copying discovered files automatically. |
| Jobs | Import jobs are daemon-memory-only and capped after completion | Persist scan/download recovery checkpoints in later slices; retain bounded presentation history. |
| XPC | Snapshot/start/stop/heartbeat/import/remove/diagnostics; 2 MiB envelope; signed-peer validation | Add user authorization, stable busy errors, work admission, task ownership, source/scan contracts, and explicit removal requests. |
| HTTP | `/boot/menu.ipxe`, `/boot/image/<id>.ipxe`, `/assets/<id>/<path>`, `/healthz`; GET/HEAD only | Stable IDs already fit the V2 menu plan; only Ready images may be published. |
| Removal | `removeImage` deletes managed ISO and assets before saving the catalog | Replace with exact-target preflight, active-work rejection, staged rollback, and auditable results. |
| Lease | Wall-clock expiry in `ServiceLeaseManager` | Use monotonic elapsed time for enforcement; wall dates are presentation/audit fields only. |
| Interface | Name/address match is checked with `getifaddrs` | Also require active/running, non-loopback, daemon-discovered Ethernet. |
| Tests | 27 core and 28 service tests | Add deterministic fixtures; never bind PXE ports or use live download sites. |

## Finding-to-code map

| Finding/invariant | Primary code | Required correction |
|---|---|---|
| Unauthorized start/import/remove | `DaemonServiceRuntime`, `DaemonXPC` | Explicit one-owner policy, caller UID audit, authorization proof abstraction, idempotent owner claim. |
| Filename/empty-asset readiness | `ISOClassifier`, `ManagedLibrary`, `BootScriptPublisher` | Regular non-empty contained assets, digests, layout/recipe checks, static script validation. |
| Secure Boot overclaim | `ISOClassifier`, snapshot mapping | Do not advertise Secure Boot until child-payload trust is verified. |
| Destructive removal | `ManagedLibrary`, remove XPC path | Separate catalog/source/managed ISO/cache/user-file semantics and stage recoverably. |
| Unbounded inflight work | `DaemonXPC`, `DaemonServiceRuntime` | Admission before `Task`, global/per-connection/category limits, reserved control lane, invalidation cancellation. |
| Detached import/Quit | runtime/coordinator snapshots and shutdown | Track connection work and treat running imports as authoritative active work. |
| Wall-clock lease | `ServiceLeaseManager` | Enforce with monotonic deadlines. |
| Interface binding | `IPv4InterfaceResolver` | Require active Ethernet and exact address in the daemon. |
| Source growth/capacity | `ManagedLibrary.copyAndHash` | Bound reads to admitted size, detect trailing growth, account for extracted bytes. |
| Metadata symlink | `ISOClassifier` | Reject symlinks and non-regular metadata/boot files before reading or copying. |

## Ordered delivery slices

Each item ends with focused tests, `./Scripts/check.sh`, and a clean commit. A later item must not start with a broken schema or partially committed invariant.

1. **0A — management-owner authorization.** Add persistent owner/audit records, an authorization-verifier abstraction, owner-claim XPC contract, mutation gates, and policy tests. Rollback: disable the new request kinds and migrate the policy database down only while empty; never guess a replacement owner.
2. **0B — readiness and safe removal.** Record integrity, validate extracted assets and generated scripts, suppress Secure Boot claims, introduce exact removal preflight/result contracts, and stage managed deletion for rollback. Rollback: old catalog records decode as unverified/Action Required; never restore optimistic Ready state.
3. **0C — bounded lifecycle/interface.** Add XPC admission/task ownership, busy/retry errors, monotonic lease enforcement, active-work accounting, and Ethernet validation. Rollback: limits may be relaxed by constants; monotonic enforcement and interface truth must not be downgraded.
4. **1 — LibrarySource/manual discovery.** SQLite migration, bookmark/access contracts, CRUD XPC/domain contracts, bounded non-recursive manual `.iso` scan, discovered metadata, cancellation, and availability state. Rollback: retain the migration tables but disable the feature flag; no discovered file is deleted.
5. **2 — reconciliation/identity.** `BootImage` plus multiple `ImageLocation` records, safe hash cache, recursive scan, event hints, authoritative reconciliation, disappearance/reappearance, rename/move/change detection, checkpoints, and sleep/wake recovery. Rollback: stop reconcilers and retain location history.
6. **3 — categories/tags/bulk.** Hierarchies, relations, automatic rules with manual overrides, richer states, query contracts, selection tokens, and destructive bulk preflight. Rollback: retain relations and ignore rules; never collapse user assignments.
7. **4 — trusted recipe packs.** Core pack resource, pack verification/install/rollback, compatibility range, fixture suites, and explicit derivative outcomes. Fedora/Arch families remain Action Required until complete payload strategies pass fixtures and physical gates. Rollback: atomically select the previous verified pack.
8. **5 — download providers.** Provider metadata, fake provider engine, persistent jobs, resumable range state, checksum/signature verification, provenance, and post-verification discovery. Rollback: pause jobs and retain partial files plus validators; never import unverified bytes.
9. **6 — catalog menus.** Ready-only category/profile menus, stable IDs, escaping, preview contract, and deterministic tests. Rollback: atomically republish the previous menu generation.
10. **7 — Windows staging.** Detection metadata, deterministic WinPE startup staging, opaque share state/ledger, read-only configuration generation, and fake `/usr/sbin/sharing` tests. `supportsWindowsSMB` remains false. Rollback: remove only ledger-owned staging/share records.
11. **8 — Wi-Fi/IPv6 research.** Capability modelling and evidence gates only. No listeners or product support claims.

## Migration sequence

| Database/version | Slice | Additions | Rollback rule |
|---:|---|---|---|
| catalog 1 | Baseline/0B | `catalog_state`; optional backward-compatible integrity/removal evidence in its bounded payload | Existing records without integrity are demoted, never optimistically restored. |
| management 1 | 0A | singleton management owner and privileged-operation audit records | Retain once an owner/audit exists; replacement is a future separately authorized operation. |
| catalog 2 | 1 | library sources, access metadata, scan records/events | Feature can be disabled without dropping source identity. |
| catalog 3 | 2 | canonical images, image locations, identity/hash checkpoints | Never merge/split canonical identities during rollback. |
| catalog 4 | 3 | categories, tags, rules, join tables, bulk audit | Retain user metadata. |
| catalog 5 | 4 | recipe packs, active/previous pack selection | Select last verified compatible pack transactionally. |
| catalog 6 | 5 | providers, download jobs/history/provenance | Retain partial/resume metadata until explicit cleanup. |
| catalog 7 | 7 | Windows staging/share session ledger | Cleanup only exact ledger ownership. |

Migrations execute one version at a time inside an exclusive transaction, verify expected columns/indexes/foreign keys, and bump `user_version` only at commit. Unknown future versions fail closed. Migration tests create the exact previous schema and verify both success and injected rollback.

The table above preserves the original delivery sequence. The implemented
catalog has since advanced to schema 12. Schema 11 adds strict
`source_observation_identity` rows so descriptor-verified observations can be
recorded as attached, verified-but-unmatched, or stale without creating an
optimistic canonical image. It also adds bounded command-bound reconciliation
receipts, written in the same transaction and deliberately independent of
mutable catalog rows so exact replay survives restart and later source changes.
Schema 12 binds those receipts to either verify-only or explicit referenced
admission intent plus the exact prior verification evidence. The latter may
create a referenced-only `Action Required` canonical record, but never boot
authority.
Schema 14 also persists a bounded, advisory partition-layout fact for prepared
media; it is shown in Image Library but never changes readiness or publication.

## Test and commit gates

- Focused model/codec tests precede storage tests.
- Every destructive path uses temporary directories and fake active-transfer inventories.
- Authorization tests use a fake verifier and synthetic UIDs; no root helper or real Authorization Services prompt.
- Scanner tests use deterministic folders, symlinks, empty files, cancellation, and unavailable volumes.
- Recipe/provider/download tests use local bytes and fake transports only.
- Full `./Scripts/check.sh` runs after each major slice and before handoff.

## Progress ledger

| Slice | State | Evidence / next condition |
|---|---|---|
| Baseline/inventory | Complete | 55 tests and universal build green; inventory above. |
| Required design documents | Complete | Plan, data/storage, recipe-pack, provider, and Wi-Fi/IPv6 specifications pass consistency review. |
| 0A owner authorization | Complete | Persistent owner/audit policy, explicit proof contract, UID gates, and deterministic tests. |
| 0B readiness/removal | Complete | Integrity revalidation, bounded source copying, fail-closed menus, exact removal preflight/staging/rollback tests. |
| 0C lifecycle/interface | Complete | Admission occurs before task creation with global/client/class caps and a reserved control lane; invalidation cancels owned tasks, runtime waiters are bounded, leases enforce monotonic time, and daemon start requires active Ethernet. Full gate: 45 service + 27 core tests and universal arm64/x86_64 build. |
| 1 LibrarySource/manual discovery | Complete | Catalog schema 2 migration/rollback, persistent source/discovery metadata, owner-gated XPC CRUD/commit contracts, balanced bookmark resolver, bounded non-recursive manual scanning, stable discovered IDs, filters, cancellation, and stale/unavailable states. Existing descriptor import and boot publication are unchanged. |
| 2 reconciliation/identity | In progress | Managed-location control plane implemented locally: bounded/redacted listings, native per-image location management, owner-gated revision-bound mutations, descriptor-verified hybrid attachment, byte-preserving reference detachment, offline managed-primary selection, and aggregate plus exact non-primary managed-copy deletion with retained-primary verification, complete consequence disclosure, identity sealing, rollback, and replay. The schema-11/protocol-v14 verify-only source-observation slice passed its complete local gate: it adds offset-independent hashing, post-hash authority revalidation, revision/fingerprint-checked matching to existing canonical content, referenced non-primary attachment, verified-unmatched persistence, linked-location availability propagation, atomic command-bound receipts, restart/deletion replay, final deadline rollback, and completion-wins XPC delivery. Protocol v15/schema 12 implements explicit admission of an exactly reverified unmatched ISO as a referenced-only, unknown, `Action Required`, unpublished canonical record. Protocol v16 adds explicit managed-copy preparation: exact source authority is rechecked, copied and hashed into journaled managed storage, inspected and asset-extracted, atomically promoted to a managed primary while preserving the reference, and optionally given an initial manual profile only when Ready. Durable replay requires the exact managed location rather than the pre-existing canonical row. Focused Core, catalog, runtime, XPC, and app tests pass; full-gate and populated UI evidence are tracked separately. Remaining: retained publication and physical boot evidence, cache taxonomy/deletion, separately authorized user-file deletion, and final collective IL-11–IL-15/IL-29–IL-32 closure. |
| 3–8 | Partially implemented locally; external gates open | Categories/tags, trusted recipe packs, verified downloads, generation-bound menus, Windows staging foundations, and capability research are present in the synchronized PXEase integration. Client automation, Q0/Q1/Q2, physical PXE, Secure Boot acceptance, helper lifecycle, signed distribution, and final release audit remain open; see the current status table below. |

## 2026-08-09 integration status

The original branch ledger above is retained as historical provenance. The
PXEase integration has since completed the locally verifiable portions of the
plan through the synchronized source/test checkpoint `1f51b77`; the remaining
entries below are still bounded by their evidence gates.

| Area | Current local status | Evidence / boundary |
|---|---|---|
| Management, readiness, lifecycle, source discovery, reconciliation | Complete locally | Current-branch canonical arm64 gate: 21 + 178 + 389 + 79 test products (667 total), arm64 Debug build, fixture guard, and Q2 workflow smoke; retained at `.build/validation/check-arm64-launcher-2fc95d2-20260810.log` and documented in `Docs/validation/ARM64_CANONICAL_GATE_2026-08-10.md`. |
| Trusted recipes, downloads, immutable menus, Windows staging | Complete as fail-closed local foundations | Focused Stage-4 download/source gate, exact Windows orchestration, CachyOS derivative metadata, multi-ISO batch/drop import tests, and the all-family client-qualification block are retained in `Docs/validation/ISO_IMPORT_BOOT_CONFIGURATION_SCOPE_2026-08-09.md` and `Docs/validation/STAGE5_FAMILY_QUALIFICATION_2026-08-10.md`; every family remains policy-blocked until its required evidence tier is retained. |
| Action Required image configuration | Partial, fail-closed | Image Library can create and edit a disabled draft for an unpublished image, including validated firmware where available, draft-only BIOS/UEFI intent for unvalidated media, kernel arguments, and custom iPXE text. It now also presents a persisted, advisory GPT/MBR/Hybrid header fact. It never changes digest-bound identity/readiness or enables publication; GPT/MBR mutation, Windows storage-driver injection, unattended seeds, and arbitrary signed recipe authoring remain open. Focused ProfileMutation coverage passed 8/8 in `action-required-firmware-focused-20260809.xcresult`; the canonical arm64 gate is `check-action-required-firmware-final-20260809.log`. |
| Active client menu | Generation-bound and truthful | Active entries are read from the immutable generation metadata; mutable desired profiles are presented separately and never substituted when Active metadata is missing or legacy. |
| Helper packaging and local identity | Preflight only | Arm64 local package 18 and exact ad-hoc peer identity checks are retained in `Docs/validation/LOCAL_HELPER_PACKAGE18_PREFLIGHT_2026-08-09.md`; package 16 remains the installed local lane. No SMAppService approval, replacement, rollback, or signed distribution is claimed. |
| Unattended installation, Windows driver injection, custom boot adapters | Open; inventory, owner-gated records, and read-only review surface complete locally | Multiple-source/batch import, exact Windows presentation metadata, disabled custom iPXE drafts, a bounded read-only Windows driver inventory, schema-16 durable source records, and a Storage settings review surface are implemented. Extracted directories yield hash-bound INF provider/class/version, architecture, and hardware-ID metadata; a supplied driver executable is hashed and classified as requiring extraction without execution. Source records persist only bounded facts/display hints and are revisioned behind the existing management-owner mutation gate; they carry no path/bookmark authority or image association. Safe extraction, device matching, WinPE injection, rollback, unattended seeds, and Rufus-like hardware-requirement bypasses remain open. Typed manual/automated profile contracts remain fail-closed; no adapter or driver bundle is advertised as publishable without end-to-end validation and recovery evidence. See `Docs/validation/WINDOWS_DRIVER_INVENTORY_2026-08-10.md` and `Docs/validation/WINDOWS_DRIVER_SOURCE_RECORDS_2026-08-10.md`. |
| Q0/Q1/Q2, representative physical IPv4 PXE, Secure Boot, Windows qualification | Open external gates | The bounded Ubuntu firmware/ISO rerun reached SeaBIOS/iPXE and GRUB, while OVMF reached its EFI shell/CD mapping; no guest marker/reboot or PXEase Q0/Q1 verdict was retained. Representative supported x86_64 client/LAN, bridged capture, capability-based firmware, and signed firmware paths remain required. |

The plan therefore tracks the implemented local backend and its explicit
boundaries without converting fixture, user-net, or workflow-scaffold results
into client-boot qualification.

The synchronized `master` was also verified from a no-hardlink depth-one fresh
clone at exact `b1dee188a0315e273267a24e9a0894e202ab25a8`: the direct arm64
gate passed 19/162/364/77 tests (622 total), the Debug build, production
fixture guard, and Q2 workflow smoke. This confirms checkout reproducibility;
it does not close the external Stage 5/6/7 gates listed above.

---

## Current R0 execution status — 2026-08-13 (supersedes current-status prose)

The baseline, branch ledger, old counts, and historical 2026-08-09 rows above
remain retained provenance. This appended crosswalk is the current checklist
consumer for the canonical R0 execution and is reconciled against the prior
traceability checkpoint `49b4a96` and current source/evidence tip `5837420`,
the authoritative audit
`Docs/validation/R0-GATE-AUDIT-CURRENT-2026-08-12.md`, and the current
inventory `Docs/validation/TEST_INVENTORY_CURRENT_2026-08-12.md`.
Each deliverable is deliberately classified as `COMPLETE (local/software)`,
`PASS (bounded subset)`, `OPEN`, `BLOCKED/HUMAN GATE`, or `OUT`; no status here
is inferred from implementation presence or a structural workflow manifest.

| iVentoy-killer deliverable | Current R0 classification | Exact current evidence / boundary |
|---|---|---|
| Reference-in-place sources, SourceLease/cache, and authenticated publication lifecycle | `PASS (bounded subset)` | Stage 4 functional/source and installed lifecycle evidence in `Docs/validation/R0-GATE-AUDIT-CURRENT-2026-08-12.md`; bounded current-tip results include `/Users/terry/Documents/PXE-Evidence/2026-08-12/stage4-sourcelease-leasecache-20260812/Stage4SourceLeaseCurrentTip-4660612-v1-20260812.xcresult` and installed evidence under `/Users/terry/Documents/PXE-Evidence/2026-08-12/stage4-installed-runtime-4660612-20260812/`. Network/client publication and final release are not proved. |
| Installed stop/quit/relaunch, software volume reconnect, and sleep/wake truth | `PASS (bounded subset)` | `HG-S4-IRL` evidence under `/Users/terry/Documents/PXE-Evidence/2026-08-12/stage4-installed-runtime-4660612-20260812/`; software eject/remount only, not physical unplug/replug. |
| Typed Boot/Install Customization Profiles and Action Required editor | `COMPLETE (local/software)` | Source checkpoint `293eb39` (ledger `2026-08-12T11:36`); Stage 5 results `Stage5CoreFull-v5.xcresult` (91/91), `Stage5ServiceKitFull-v5.xcresult` (414/414), and `Stage5AppFull-v6.xcresult` (185/185) under `/Users/terry/Documents/PXE-Evidence/2026-08-12/stage5-profile-action-required-20260812/`. This is a software/editor exit only. |
| Vendor-neutral Windows DriverSource/DriverPackage catalog and exact selection contracts | `PASS (bounded subset)` | Current-tip beta-5 result `/Users/terry/Documents/PXE-Evidence/2026-08-13/stage6-driver-contracts-1472e8d-20260813T0915Z/WindowsDriverCurrentTip-1472e8d.xcresult` and public `WindowsDriverCurrentTip-1472e8d-summary.json` prove 17/17, 0 failed/skipped on My Mac arm64 at `1472e8d`; the retained older 13/13 and 17/17 results remain supporting evidence. Authenticode/catalog/revocation and guest servicing remain open. |
| Windows worker identity and ADK/WinPE readiness | `PASS (bounded subset)` | Owner-attested `/Users/terry/Documents/PXE-Evidence/2026-08-13/stage6-windows-worker-20260813/worker-identity-v1.md`; ADK `10.1.26100.2454`, matching WinPE add-on, and KB5101684 patches. This is not guest Setup/DISM proof. |
| Swift 6.4 compiler/toolchain and API-currency qualification | `COMPLETE (local/software)` | Commit `5837420`; `/Users/terry/Documents/PXE-Evidence/2026-08-13/swift64-5837420-20260813T1230Z/qualification-record.txt` binds Xcode `27A5237l`, Apple Swift `6.4 (swiftlang-6.4.0.30.4)`, SDK 27.0, Package tools 6.4, `.v6` / `SWIFT_VERSION=6.0`, and complete strict concurrency. The public `/Users/terry/Documents/PXE-Evidence/2026-08-13/swift64-5837420-20260813T1230Z/public-summary.json` proves 717/717 current non-UI tests passed, 0 failed/skipped. This is not final release or client qualification. |
| Q2 workflow/scaffold and track traceability | `PASS (bounded subset)` | `/Users/terry/Documents/PXE-Evidence/2026-08-13/q2-compatibility-20260813T063511Z/q2-completion-manifest.json` reports scaffold completeness only; the authorized Q0 bridge subset at `/Users/terry/Documents/PXE-Evidence/2026-08-13/q0-vmnet-native-admin-en7-20260813T0940Z/` additionally proves disposable QEMU→iPXE link/DHCP on `en7`, but PXEase published no menu because no profile was eligible. This does not prove PXEase network boot, WinPE/Setup, SMB, or client outcome. |
| Q0 transport bridge and iPXE DHCP reachability | `PASS (bounded subset)` | Native-admin authorized QEMU probe reached iPXE on bridged `en7`, link up, and DHCP `192.168.68.116/24`; cleanup passed. PXEase read-only network checks passed, but the installed server remained Offline because no eligible profile existed and iPXE reported `Nothing to boot`. This is transport readiness only, not PXEase publication/client qualification. |
| Current source/test baseline | `PASS (bounded subset)` | Commit `5837420`; `/Users/terry/Documents/PXE-Evidence/2026-08-13/swift64-5837420-20260813T1230Z/public-summary.json` proves 717/717, 0 failed/skipped under the exact Swift 6.4/Xcode beta-5 gate. Source/test evidence only. |
| Candidate local-helper package | `PASS (bounded subset)` | Built at `/Users/terry/Documents/PXE-Evidence/2026-08-13/local-helper-6e469b9-20260813T0820Z/` and installed through the authorized native Installer. Retained verification `/Users/terry/Documents/PXE-Evidence/2026-08-13/local-helper-install-6e469b9-20260813T0900Z/installed-media-profile-checkpoint.md` records receipt, package SHA-256 `8f0db45456d7115d754ee23520eae2a3beb31b19f8ac541e956a1e55b4d37f84`, app/helper CDHashes, and exact peer-pair match. This is not final package/fresh-clone/release qualification. |
| Live IPv4 PXE client/data plane, including DHCP/ProxyDHCP, TFTP, HTTP, interface binding, admission and resource selection | `OPEN` | The authorized bounded probe at `/Users/terry/Documents/PXE-Evidence/2026-08-13/stage6-windows-worker-20260813/qemu-live-pxe-bridged-en7-20260813T0745Z.log` started the installed PXEase server on `192.168.68.107 · en7`, but the installed catalog had 0 eligible/0 enabled profiles and published 0 immutable entries; the worker was stopped cleanly without a PXE transaction. Required ports/data-plane and wrong-client/interface/resource evidence remain open. |
| Windows UEFI WinPE/Setup entry, authenticated SMB2/3 browsing/teardown, derived DISM/WIM servicing, and attended/unattended completion | `OPEN` | Current implementation remains fail-closed for credentialed SMB admission; no guest Setup or derived-image proof exists. |
| Driver Authenticode/catalog/revocation qualification and exact guest driver outcomes | `OPEN` | Local parser/trust contracts are bounded only; supported Windows worker verification and guest evidence remain open. |
| Physical supported x86_64 client, physical Secure Boot, and firmware-specific outcomes | `OPEN` | Capability-based vendor-neutral scope applies; no ASUS-specific requirement is reinstated. Physical/Secure-Boot predicates remain open or conditional in the R0 scope. |
| 14/14 UI methods, accessibility, and deferred visual refinement | `OPEN` | Baseline is 9 PASS / 5 FAIL with interrupted complete-suite summary; current-tip 14/14 proof is absent. |
| Final package/install, fresh-clone, freeze, and release claim | `OPEN` | The current candidate package is installed and pair-verified, but current source/test tip is not fresh-clone or final-release qualified. |
| Uninterrupted 24-hour S39 soak and Section 19.1 completion audit | `OPEN` | S39 is not restarted until the final candidate/configuration is frozen and hash-bound; Section 19.1 remains open. |

The last reconciled source/evidence tip for this crosswalk is now `5837420`.
The next dependency-critical work remains Stage 6 Windows qualification and
then the live Linux/Windows IPv4 client lanes. Any later evidence change must
update this crosswalk in the same meaningful checkpoint as the authoritative
R0 audit and execution ledger.

## Current R0 execution status — Slice J checkpoint 2026-08-13T12:11:25+01:00

This append-only correction supersedes the prior current-tip count and binds
the checklist to source checkpoint `7fb8517`. Historical baseline rows remain
unchanged. The current inventory is
`Docs/validation/TEST_INVENTORY_CURRENT_2026-08-13.md`: 734 non-UI (22
integration, 191 app, 430 service, 91 core), 14 UI methods, and 21
ReleaseTooling tests. The full current beta-5 result is
`/Users/terry/PXE-Evidence/2026-08-13/q0-product-full-nonui-current-rerun2/public-summary.json`
(734/734 passed); focused ReleaseTooling is
`/Users/terry/PXE-Evidence/2026-08-13/q0-product-release-tooling-current-rerun3/public-summary.json`
(21/21 passed).

| iVentoy-killer deliverable | Current classification | Exact boundary |
|---|---|---|
| Bounded Q0 product transaction launcher and host transport | `PASS (bounded subset)` | `Scripts/run-q0-product-transaction.sh` and live `/Users/terry/PXE-Evidence/2026-08-13/q0-linux-pxe-product-20260813T-current-rerun/qemu-vmnet-bridged-authorized.log` prove attended bridged QEMU reached iPXE, DHCP, and the PXEase HTTP path. No eligible profile was published; “Nothing to boot” is retained as the truthful outcome. |
| PXEase live IPv4 PXE client/data plane and Q0/Q1 Ubuntu outcome | `OPEN` | No product-published menu entry, TFTP/HTTP boot-resource selection, or BIOS/UEFI Ubuntu terminal result exists yet. |
| Current source/test baseline | `PASS (bounded subset)` | Current-tip beta-5 public summary is 734/734 with 0 failed/skipped; source/test evidence only. |
| Windows Q2 positive provider/SMB/WinPE/Setup path | `OPEN` | Local contracts and worker readiness do not prove live SMB2/3 browsing, DISM/driver trust, or attended/unattended guest completion. |
| UI 14/14, final package/install/fresh-clone/release, 24-hour soak, Section 19.1 | `OPEN` | Existing baseline and release boundaries remain unchanged; no final candidate/soak claim is made here. |

Last reconciled against source/evidence tip: `7fb8517`.

## Current R0 execution status — Q2 transaction checkpoint 2026-08-13

This superseding traceability row is reconciled against implementation commit
`f51dc61` and the current evidence tip. Earlier baseline prose, historical
counts, and prior crosswalk rows remain provenance and are not rewritten.

| Deliverable | Classification | Exact evidence / boundary |
|---|---|---|
| Client-bound Windows SMB admission and transaction safety contract | `PASS (bounded subset)` | Focused beta-5 `/Users/terry/PXE-Evidence/2026-08-13/q2-transaction-tests-20260813T-current-rerun/WindowsInstallTests.xcresult` — 21/21 passed, 0 failed/skipped. This proves only the local contract: inactive reservation before admission, bounded cancellation, typed client conflict, rollback ordering, retry, and durable non-secret reconciliation. |
| Current non-UI/toolchain baseline | `PASS (bounded subset)` | Full beta-5 `/Users/terry/PXE-Evidence/2026-08-13/q2-full-nonui-20260813T-current/public-summary.json` — 733/733 passed, 0 failed/skipped; inventory `Docs/validation/TEST_INVENTORY_CURRENT_2026-08-13.md`. Source/test evidence only. |
| Real SMB provider/ACL worker, live Setup browse/teardown, WinPE/DISM/driver trust | `OPEN` | No qualified provider, authenticated SMB2/3 browse, derived WIM servicing, Authenticode/catalog/revocation, or attended/unattended guest result exists. |
| Live IPv4 PXE client/data plane | `OPEN` | The previous QEMU bridge/iPXE run proved only host transport and DHCP; the installed server had zero eligible entries. A new product-published Linux transaction is next. |
| UI, final package/install/fresh-clone/release, uninterrupted S39, Section 19.1 | `OPEN` | Existing baseline and installed bounded evidence remain unchanged; no final candidate or 24-hour soak claim is made. |

Last reconciled against `f51dc61`. This row must be updated with the next
authoritative audit/ledger checkpoint when evidence changes; it must not be
read as completion of the real Windows or PXE client gates.

## Current R0 execution status — Image Library layout-stability checkpoint 2026-08-13T12:33:00+01:00

This append-only traceability row binds the bounded UI correction to source
checkpoint `ca44b34`. Historical crosswalk rows and the 14-method baseline are
unchanged. The focused beta-5 Image Library result is
`/Users/terry/PXE-Evidence/2026-08-13/image-library-jump-fix-focused-v3/public-summary.json`
(12/12 passed); the full current non-UI result is
`/Users/terry/PXE-Evidence/2026-08-13/image-library-jump-fix-full-nonui/public-summary.json`
(734/734 passed, 0 failed/skipped).

| iVentoy-killer deliverable | Current classification | Exact boundary |
|---|---|---|
| Image Library refresh/layout stability | `PASS (bounded source/test subset)` | `ca44b34` stabilizes top alignment, disables refresh-driven card reflow animation, and reserves variable qualification-detail height. This does not claim installed-binary visual proof. |
| Current non-UI beta-5 regression | `PASS (source/test subset)` | Current public summary proves 734/734 passed with 0 failed/skipped. |
| UI 14/14, accessibility, final package/install/fresh-clone/release, 24-hour soak, Section 19.1 | `OPEN` | The baseline and release boundaries remain unchanged; current-candidate visual confirmation and final matrix evidence are absent. |

Last reconciled against source/evidence tip: `ca44b34`.

## Current R0 execution status — Stage 6 Windows boundary checkpoint 2026-08-13T13:03:14Z

This append-only checkpoint supersedes only the immediately preceding
Stage 6/current-test boundary and is reconciled against clean source tip
`d0e7211`. The current dynamic inventory remains 734 non-UI declarations (22
integration, 191 app, 430 service, 91 core), 14 UI methods, and 21
ReleaseTooling tests.

| iVentoy-killer deliverable | Current classification | Exact evidence / boundary |
|---|---|---|
| Boot publication, qualification-context, vendor-neutral driver inventory, and Windows session transaction contracts | `PASS (bounded subset)` | `/Users/terry/PXE-Evidence/2026-08-13/stage6-windows-boundary-d0e7211-20260813T130000Z/public-summary.json` and retained `WindowsBoundaryCurrentTip.xcresult` prove 53/53 passed, 0 failed/skipped under Xcode beta 5. This is source/test contract evidence only. |
| Real SMB provider/credential ACL, live SMB2/3 Setup browse/teardown, WinPE/DISM/driver trust, attended/unattended guest completion | `OPEN` | No qualified provider or guest outcome is proved; production capability remains fail-closed. |
| Live IPv4 PXE client data plane and Q0/Q1 outcome | `OPEN` | Earlier bridged QEMU evidence remains transport-only and published no eligible menu. |
| UI 14/14/accessibility, final package/install/fresh-clone/release, 24-hour soak, Section 19.1 | `OPEN` | Existing baseline and release boundaries remain unchanged. |

Last reconciled against source/evidence tip: `d0e7211`.

## Current R0 execution status — UI workspace transition checkpoint 2026-08-13T13:57:00+01:00

This append-only consumer row binds the bounded UI correction to source commit
`159960b`. Historical iVentoy baseline rows and the earlier 14-method baseline
are unchanged. The correction removes adaptive Image Library card reflow,
reserves a stable 4-column wide / 3-column compact topology, adds
Reduce Motion-aware workspace transitions, and bounds the UI resize helper.

| iVentoy-killer deliverable | Current classification | Exact evidence / boundary |
|---|---|---|
| Workspace/Image Library transition stability | `PASS (bounded source/test subset)` | `/Users/terry/PXE-Evidence/2026-08-13/image-library-jump-fix-ui-v8/WideNetworkWorkspace.xcresult` public summary: 1/1 passed, 0 failed/skipped; `/Users/terry/PXE-Evidence/2026-08-13/image-library-jump-fix-focused-v7/InspectorPresentationTests.xcresult` public summary: 8/8 passed, 0 failed/skipped. |
| Installed visual recheck, UI 14/14, accessibility, final package/install/fresh-clone/release, live PXE, Windows guest, 24-hour soak, Section 19.1 | `OPEN` | Commit `159960b` was not installed. The existing 9 PASS / 5 FAIL baseline, interrupted complete-suite result, and all live-client/release boundaries remain authoritative. |

Last reconciled against source/evidence tip: `159960b`.

## Current R0 execution status — Swift 6.4 fixture-boundary checkpoint 2026-08-13T14:45:00Z

This append-only checklist consumer records source/test checkpoint `c5a55f6`
(`Harden sandboxed test fixture boundaries`). Historical baseline rows remain
unchanged. The ReleaseTooling and component test fixtures are now staged into
their owning test bundles, and child output capture is bounded without an
undrained pipe. The generated project was regenerated twice deterministically;
the verifier log is retained at
`/Users/terry/PXE-Evidence/2026-08-13/fixture-boundary-fix-159960b-v1/verify-generated-scheme.log`.

| iVentoy-killer deliverable | Current classification | Exact evidence / boundary |
|---|---|---|
| Current Swift 6.4 non-UI source/test baseline | `PASS (bounded subset)` | `/Users/terry/PXE-Evidence/2026-08-13/ui-transition-159960b-full-nonui-v5-20260813T1443Z/public-summary.json` reports 735/735 top-level passed, 0 failed, 0 skipped. Inventory: 22 integration, 192 app, 430 service, 91 core; 14 UI methods and 21 ReleaseTooling tests are separate. Dynamic-parameter device aggregate 740 is not the declaration floor. |
| ReleaseTooling harness and fixture isolation | `PASS (21/21)` | `/Users/terry/PXE-Evidence/2026-08-13/releasetooling-harness-fix-159960b-v8/ReleaseTooling.xcresult` and `xcodebuild.log` report 21/21 passed, 0 failed/skipped. |
| Workspace/Image Library jump correction | `PASS (bounded source/test subset)` | `159960b` UI evidence remains bounded to the retained WideNetworkWorkspace and InspectorPresentation results; it is not installed-binary or 14/14 acceptance. |
| Live IPv4 PXE/Q0/Q1 client/data plane | `OPEN` | The earlier QEMU/iPXE evidence reached DHCP and the PXEase HTTP path but had no eligible published menu and ended “Nothing to boot”; no Ubuntu BIOS/UEFI terminal result is proved. |
| Windows Q2 provider/SMB2/3/WinPE/DISM/attended/unattended path | `OPEN` | Local contracts and worker readiness remain bounded subsets; no live provider, Setup browse, derived-WIM servicing, trust/revocation, or guest completion is proved. |
| UI 14/14/accessibility, final package/install/fresh-clone/release, frozen 24-hour soak, Section 19.1 | `OPEN` | The historical 9 PASS/5 FAIL UI baseline and interrupted complete-suite truth remain authoritative. The installed binary was not replaced by `c5a55f6`; package/install/final-release and soak remain deferred until a genuinely frozen candidate. |

Last reconciled against source/test checkpoint `c5a55f6` and the exact evidence
paths above. The full run was captured immediately before that commit, so this
row is source/test evidence only and must not be reused as package, installed,
fresh-clone, client, or final-release qualification.

## Current R0 execution status — Stage 6 durable reservation checkpoint 2026-08-13T19:30Z

This append-only checklist consumer supersedes the preceding current-status
rows for source commit `6a9326b`, while preserving historical baselines and
earlier classifications. It is reconciled against the authoritative audit
checkpoint and retained beta-5 evidence below. Status is not inferred from
implementation presence.

| iVentoy-killer deliverable | Current R0 classification | Exact current evidence / boundary |
|---|---|---|
| SourceLease/cache and authenticated local publication lifecycle | `PASS (bounded subset)` | Existing Stage 4 local/installed evidence remains bounded. Stage 6 recovery coverage is additionally in `/Users/terry/PXE-Evidence/2026-08-13/stage6-smb-transaction-fix-worktree-rerun2/WindowsInstallTests.xcresult` (23/23); no network/client/final-release claim is inferred. |
| Windows SMB admission/transaction safety contract | `PASS (bounded subset)` | Commit `6a9326b`; focused public XCResult proves durable inactive reservations, crash-window cleanup/idempotency, stop-during-admission invalidation, rollback, timeout, client conflict, and non-Windows startup. Production provider capability remains false. |
| Current non-UI Swift 6.4 source/test baseline | `PASS (bounded subset)` | `/Users/terry/PXE-Evidence/2026-08-13/stage6-smb-transaction-fix-swift64-20260813T1930Z/nonui.xcresult`: 741/741 passed, 0 failed/skipped. Inventory: 22 integration, 194 app, 434 service, 91 core; 14 UI methods and 21 ReleaseTooling tests are separate. |
| Exact Apple Swift 6.4 compiler/toolchain/API currency | `COMPLETE (local/software)` | `/Users/terry/PXE-Evidence/2026-08-13/stage6-smb-transaction-fix-swift64-20260813T1930Z/qualification-record.txt` binds Xcode `27A5237l`, Apple Swift 6.4, SDK 27.0, tools 6.4, `.v6`/`SWIFT_VERSION=6.0`, and complete strict concurrency. This does not qualify final release or clients. |
| Q0 product launcher | `INCONCLUSIVE (server-offline preflight)` | `/Users/terry/Documents/PXE-Evidence/2026-08-13/q0-product-seabios-20260813T182311Z/` contains only a failed connection preflight to `192.168.68.107:9091`; QEMU never started. Corrected launcher cleanup is in `6a9326b`. |
| Live vendor-neutral IPv4 PXE client data plane | `OPEN` | Requires installed PXEase online, a product-published menu, DHCP/ProxyDHCP/TFTP/HTTP/interface binding, and client/resource outcome evidence. |
| Real SMB provider/ACL worker, live SMB2/3 Setup browse, WinPE/DISM, driver trust, attended/unattended completion | `OPEN` | Local contracts and worker identity do not prove provider, credential/ACL, Setup, servicing, signature/revocation, or guest outcomes. |
| Current-tip package/install/fresh-clone/release, UI 14/14/accessibility, frozen soak, Section 19.1 | `OPEN` | `6a9326b` is not installed; installed `b47e389` is not current-tip qualified. Final freeze, package/install/fresh-clone, UI, 24-hour S39, and Section 19.1 remain open. |

Last reconciled against source/evidence tip `6a9326b`. Historical rows remain
append-only; future evidence changes must update this table with the
authoritative audit at the next meaningful checkpoint.

## Current R0 execution status — clean-tip Swift 6.4 gate and HG-Q0-START — 2026-08-13T19:04:36Z

This append-only checklist update binds source commit `9e1d2ff` and the
retained clean-tip qualification. It does not promote any live, installed, or
release boundary.

| iVentoy-killer deliverable | Current R0 classification | Exact current evidence / boundary |
|---|---|---|
| SwiftPM fixture isolation and local gate execution | `PASS` | Clean-tip `9e1d2ff` resolves SwiftPM fixture roots explicitly and stages the exact built Sparkle framework at the test product's declared package-framework rpath. `Scripts/check.sh` passes the complete local manifest, SwiftPM, XcodeGen, arm64 build, fixture-guard, and Q2 scaffold gate. |
| Current non-UI source/test baseline and exact Swift toolchain | `PASS (source/test/toolchain)` | `/Users/terry/Documents/PXE-Evidence/2026-08-13/canonical-completion-20260813T185532Z/swift64-9e1d2ff-20260813T2005Z/public-summary.json` proves 741/741 passed, 0 failed, 0 skipped; the retained record binds Xcode beta 5 `27A5237l`, Apple Swift 6.4, SDK 27.0, tools 6.4, `.v6`, `SWIFT_VERSION=6.0`, and complete strict concurrency. |
| Live vendor-neutral IPv4 PXE/Q0/Q1/Q2 and Windows provider/guest path | `OPEN / HG-Q0-START` | No live client result, real SMB provider/ACL, Setup browse, WinPE/DISM, driver trust, or attended/unattended guest result is inferred. Proceed only after the exact handover command at `HG-Q0-START`. |
| UI 14/14/accessibility, final package/install/fresh-clone/release, S39 soak, Section 19.1 | `OPEN` | No installed candidate was replaced by `9e1d2ff`; current installed identity remains separate and historical. Final freeze is prohibited until every applicable MUST gate and Section 19.1 have retained authoritative proof. |

Status headings for this checkpoint: `COMPLETE since the last update` is the
clean-tip gate and retained proof above; `CURRENTLY RUNNING` is none;
`STILL OPEN/NEXT` is the live/client, Windows, UI, release, soak, and Section
19.1 matrix; `BLOCKED/HUMAN GATE` is the exact `HG-Q0-START` command in the
current handover. R0 remains open.

## Current R0 execution status — HG-Q0-START offline preflight and exact HEAD qualification — 2026-08-13T19:12:22Z

This append-only checklist update records the human-authorized gate attempt and
binds the software qualification to exact HEAD `0984846`. It preserves the
vendor-neutral IPv4, reference-in-place, and fail-closed scope.

| iVentoy-killer deliverable | Current R0 classification | Exact current evidence / boundary |
|---|---|---|
| Exact current source/test/toolchain qualification | `PASS (741/741)` | `/Users/terry/Documents/PXE-Evidence/2026-08-13/canonical-completion-20260813T185532Z/swift64-0984846-20260813T190959Z/public-summary.json` proves 741/741 passed, 0 failed, 0 skipped under Xcode beta 5/Apple Swift 6.4; the qualification record binds exact HEAD and clean status. |
| HG-Q0-START health and client transaction | `INCONCLUSIVE` | Fresh roots `q0-product-seabios-20260813T190843Z`, `...190917Z`, and `...191002Z` failed to connect to `192.168.68.107:9090`; QEMU did not start and cleanup retained no owned process. No PXE/client result is claimed. |
| Live vendor-neutral IPv4 PXE/Q0/Q1/Q2 | `OPEN` | Requires an online installed server, retained health/menu, eligible product publication, QEMU/client serial evidence, and cleanup. The earlier fallback-only/`Nothing to boot` result remains non-acceptance evidence. |
| Windows provider/guest, UI/accessibility, final release/fresh clone/install, S39, Section 19.1 | `OPEN` | No advancement is allowed from an offline or transport-only Q0 attempt. |

Status headings for this checkpoint: `COMPLETE since the last update` is the
exact-tip 741/741 software proof; `CURRENTLY RUNNING` is none;
`STILL OPEN/NEXT` is the online Q0/Q1 gate and all dependent gates;
`BLOCKED/HUMAN GATE` is the offline `HG-Q0-START` requiring a later online
rerun. R0 remains open.

## Current R0 execution status — repeated HG-Q0-START offline preflight — 2026-08-13T19:15:06Z

| iVentoy-killer deliverable | Current R0 classification | Exact current evidence / boundary |
|---|---|---|
| HG-Q0-START execution | `INCONCLUSIVE` | `/Users/terry/Documents/PXE-Evidence/2026-08-13/q0-product-seabios-20260813T191436Z/` records the exact authorized command failing health preflight at `192.168.68.107:9090`; QEMU did not start and cleanup proves no owned process remained. |
| Live vendor-neutral IPv4 PXE/Q0/Q1/Q2 | `OPEN` | No eligible menu, client serial result, or PXE resource outcome exists. The command must not be retried until the installed server is online. |
| Windows provider/guest, UI/accessibility, final release/fresh clone/install, S39, Section 19.1 | `OPEN` | These dependent gates remain unchanged and cannot advance from an offline preflight. |

Status headings for this checkpoint: `COMPLETE since the last update` is the
retained offline gate result; `CURRENTLY RUNNING` is none;
`STILL OPEN/NEXT` is the online Q0/Q1 gate and all dependent gates;
`BLOCKED/HUMAN GATE` is the exact HG-Q0-START precondition requiring the
installed server to be online. R0 remains open.

## Current R0 execution status — attended PXEase Stop and exact-tip 741/741 requalification — 2026-08-13T20:42:00Z

| iVentoy-killer deliverable | Current R0 classification | Exact current evidence / boundary |
|---|---|---|
| Exact current-tip Swift 6.4/source-test qualification | `PASS (741/741 source/test/toolchain)` | `/Users/terry/Documents/PXE-Evidence/2026-08-13/canonical-completion-20260813T185532Z/swift64-eba2e08-20260813T1945Z/public-summary.json` reports 741 passed, 0 failed, 0 skipped; `qualification-record.txt` binds source HEAD `eef1ac298da25d5bd1a215c76940201efae0c36f`, Xcode beta 5 `27A5237l`, Apple Swift 6.4, SDK 27.0, Package tools 6.4, `.v6`, `SWIFT_VERSION=6.0`, and complete strict concurrency. |
| Installed PXEase Stop/cleanup | `PASS (bounded runtime state)` | `/Users/terry/Documents/PXE-Evidence/2026-08-13/canonical-completion-20260813T185532Z/swift64-eba2e08-20260813T1945Z/runtime-stop-verification.txt` records attended Stop and Quit, Offline state, no listeners on 9090/67/69/4011, and absence of the app/HTTP/dnsmasq processes; the installed root helper remains intentionally and is not an uninstall proof. |
| Live vendor-neutral IPv4 Q0/Q1/Q2 | `OPEN / HG-Q0-START` | `/Users/terry/Documents/PXE-Evidence/2026-08-13/q0-product-seabios-20260813T191924Z/` remains fallback-only (`No bootable device`); no eligible BIOS publication/resource/client outcome exists. |
| Windows provider/guest, physical S31/S32, UI/accessibility, release/install/fresh-clone, S39, and Section 19.1 | `OPEN` | No dependent gate advances from the fallback-only transaction or software-only qualification. |

Status headings for this checkpoint: `COMPLETE since the last update` is the
attended Stop proof and exact-tip 741/741 source/test/toolchain result;
`CURRENTLY RUNNING` is none; `STILL OPEN/NEXT` is authorized eligible
publication followed by Q0/Q1 and the remaining dependency-ordered matrix;
`BLOCKED/HUMAN GATE` is the bounded absent-publication condition under
`HG-Q0-START`. R0 remains open; Section 19.1 remains open.

## Current R0 execution status — online HG-Q0-START fallback-only transaction and launcher correction — 2026-08-13T19:24:00Z

This append-only checklist update records the first online HG-Q0-START
transaction in this continuation. It preserves the vendor-neutral IPv4,
reference-in-place, and fail-closed scope; transport reachability is not
promoted to a client or publication PASS.

| iVentoy-killer deliverable | Current R0 classification | Exact current evidence / boundary |
|---|---|---|
| HG-Q0-START SeaBIOS transaction | `INCONCLUSIVE (fallback-only)` | `/Users/terry/Documents/PXE-Evidence/2026-08-13/q0-product-seabios-20260813T191924Z/` retains health/menu, SeaBIOS/iPXE, DHCP `192.168.68.123/24`, `Nothing to boot`, `No bootable device`, and cleanup with no remaining owned process. The raw `menu.ipxe` says no BIOS-compatible profiles are enabled and contains only `Boot from local disk`. |
| Q0 launcher menu eligibility guard | `PASS (fail-closed harness correction)` | `Scripts/run-q0-product-transaction.sh` now requires a non-`--gap`, non-`local` iPXE item before launching QEMU. `/Users/terry/Documents/PXE-Evidence/2026-08-13/q0-launcher-eligibility-fix-20260813T1925Z/public-summary.json` proves 21/21 focused ReleaseTooling tests passed, 0 failed/skipped, under Xcode beta 5. |
| Live vendor-neutral IPv4 PXE/Q0/Q1/Q2 | `OPEN` | No eligible product publication, resource selection, Ubuntu terminal outcome, or Q0 acceptance exists. The corrected launcher must not be rerun until an authorized qualifying capture/publication boundary is retained. |
| Windows provider/guest, physical S31/S32, UI/accessibility, final release/fresh clone/install, frozen soak, Section 19.1 | `OPEN` | No dependent gate advances from fallback-only transport evidence. |

Status headings for this checkpoint: `COMPLETE since the last update` is the
online transport/cleanup subset and the 21/21 launcher correction test;
`CURRENTLY RUNNING` is none; `STILL OPEN/NEXT` is eligible publication then
Q0/Q1; `BLOCKED/HUMAN GATE` is the `HG-Q0-START` fallback-only boundary and
the bounded absent-publication blocker. R0 remains open.

## Current R0 execution status — exact-tip qualification runner boundary after launcher checkpoint — 2026-08-13T20:31:00Z

| iVentoy-killer deliverable | Current R0 classification | Exact current evidence / boundary |
|---|---|---|
| Exact current-tip Swift 6.4 qualification | `INCONCLUSIVE (hosted-app runner failure)` | `/Users/terry/Documents/PXE-Evidence/2026-08-13/canonical-completion-20260813T185532Z/swift64-eba2e08-20260813T2025Z/nonui.xcresult` retains Core 91/91, Service 434/434, and App 194/194 green component results, but the hosted app exited before Integration bootstrap completed; no 741/741 PASS is claimed. |
| Q0 launcher correction | `PASS (focused)` | `/Users/terry/Documents/PXE-Evidence/2026-08-13/q0-launcher-eligibility-fix-20260813T1925Z/public-summary.json` proves 21/21 ReleaseTooling tests passed, 0 failed/skipped, under Xcode beta 5. |
| Installed runtime Stop/cleanup | `OPEN` | No listeners remain on 9090/67/69/4011, but installed PXEase app/helper/runtime processes are still observed; the required app Stop/uninstall proof is not inferred and the helper was not killed. |
| Live vendor-neutral IPv4 PXE/Q0/Q1/Q2, Windows/physical, UI, final release, frozen soak, Section 19.1 | `OPEN` | The online Q0 transaction remains fallback-only and no dependent MUST gate advances. |

Status headings for this checkpoint: `COMPLETE since the last update` is the
focused launcher correction and green component test subset; `CURRENTLY
RUNNING` is none; `STILL OPEN/NEXT` is app/runtime Stop, a clean 741/741
requalification, then the eligible Q0 publication boundary; `BLOCKED/HUMAN
GATE` is the bounded hosted-app bootstrap failure and required installed-app
Stop boundary. R0 remains open.

## Current R0 execution status — current-HEAD composite local gate and publication boundary — 2026-08-13T19:57:16Z

| iVentoy-killer deliverable | Current R0 classification | Exact current evidence / boundary |
|---|---|---|
| Current-HEAD local software/scaffold gate | `PASS (bounded local subset)` | `DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer ./Scripts/check.sh` passed manifests/entitlements, SwiftPM, XcodeGen determinism, arm64/x86_64 build, production fixture guard, and Q2 scaffold smoke. Generated scaffold output: `/Users/terry/Documents/PXE/.build/q2-workflow-smoke-20260813T195655Z-HO41BC/`. |
| Live vendor-neutral IPv4 Q0/Q1 | `OPEN / HG-Q0-START` | `/Users/terry/Documents/PXE-Evidence/2026-08-13/q0-product-seabios-20260813T191924Z/` remains fallback-only; no eligible product publication or client/resource outcome exists. |
| Windows provider/guest, physical S31/S32, UI/accessibility, release/install/fresh-clone, S39, and Section 19.1 | `OPEN` | No dependent gate advances from local software/scaffold evidence. |

Status headings for this checkpoint: `COMPLETE since the last update` is the
current composite local gate; `CURRENTLY RUNNING` is none; `STILL OPEN/NEXT`
is an authorized qualifying publication followed by Q0/Q1; `BLOCKED/HUMAN
GATE` is the bounded absent-publication condition and the administrator/
network-lifecycle authorization required for the capture. R0 remains open;
Section 19.1 remains open.

## Current R0 execution status — installed catalog publication boundary revalidated — 2026-08-13T20:05:03Z

| iVentoy-killer deliverable | Current R0 classification | Exact current evidence / boundary |
|---|---|---|
| Installed Ubuntu readiness/publication truth | `PASS (fail-closed boundary only)` | Installed PXEase UI shows Ubuntu `Ready`, but Boot Profiles reports `0 eligible · 1 enabled`, Ubuntu is disabled/`Not eligible`, and Active Client Menu reports zero immutable entries with an explicit retained-evidence reason. |
| Exact Ubuntu identity and qualifying publication | `OPEN / administrator Human Gate` | Exact image UUID/profile rows are not exposed in the non-root UI view. The required next evidence is a read-only query of the root-owned installed catalog, followed by an attended exact-image qualifying capture; no source/profile mutation is inferred. |
| Live vendor-neutral IPv4 Q0/Q1/Q2 | `OPEN / HG-Q0-START` | Prior SeaBIOS evidence remains fallback-only (`No bootable device`); no client/resource outcome or eligible product publication exists. |
| Windows provider/guest, physical S31/S32, UI/accessibility, release/install/fresh-clone, S39, and Section 19.1 | `OPEN` | No dependent MUST gate advances from the fail-closed publication boundary. |

Status headings for this checkpoint: `COMPLETE since the last update` is the
installed readiness/fail-closed boundary; `CURRENTLY RUNNING` is none;
`STILL OPEN/NEXT` is the root catalog identity read, exact-image capture, then
Q0/Q1; `BLOCKED/HUMAN GATE` is the bounded administrator catalog/capture
authorization. R0 remains open; Section 19.1 remains open.

## Current R0 execution status — exact-image capture startup boundary — 2026-08-13T20:20:01Z

| iVentoy-killer deliverable | Current R0 classification | Exact current evidence / boundary |
|---|---|---|
| Exact Ubuntu capture attempt | `INCONCLUSIVE (offline health preflight)` | Fresh roots `/Users/terry/Documents/PXE-Evidence/2026-08-13/q0-product-seabios-20260813T201637Z/` and `.../q0-product-seabios-20260813T201700Z/` retain empty `healthz.json`, capture-app logs, and cleanup with no QEMU or remaining owned process. No menu, serial, or live client result exists. |
| Installed PXEase lifecycle | `OPEN / bounded startup blocker` | No listeners remain, but the installed GUI process stayed resident after attended Quit requests while the capture executable exited. No shell kill was used. |
| Live vendor-neutral IPv4 Q0/Q1/Q2 | `OPEN / HG-Q0-START` | The capture did not reach eligible publication or QEMU; the prior online attempt remains fallback-only. |
| Windows provider/guest, physical S31/S32, UI/accessibility, release/install/fresh-clone, S39, and Section 19.1 | `OPEN` | No dependent MUST gate advances from this startup-only result. |

Status headings for this checkpoint: `COMPLETE since the last update` is the
retained exact-image startup evidence and clean cleanup; `CURRENTLY RUNNING` is
none; `STILL OPEN/NEXT` is fully quit the resident GUI, recapture, then Q0/Q1;
`BLOCKED/HUMAN GATE` is the bounded installed single-instance startup boundary.
R0 remains open; Section 19.1 remains open.

## Current R0 execution status — current-tip installed pair verified; HG-Q0-START ready — 2026-08-13T22:20:17Z

This append-only checkpoint records the administrator-approved installation and
shell-authoritative identity verification. It does not claim live server,
client, physical, release, or Section 19.1 completion, and it preserves the
frozen vendor-neutral IPv4, reference-in-place, and fail-closed scope.

| iVentoy-killer deliverable | Current R0 classification | Exact current evidence / boundary |
|---|---|---|
| Current-tip app/helper installation | `PASS (bounded install identity)` | `/Users/terry/PXE-Evidence/2026-08-13/current-tip-install-fd06f9b-20260813T222017Z/installed-current-tip-record.md`; installed app/helper hashes and CDHashes match the retained package identities and `/Library/Application Support/PXEase/peer-pair.plist`. |
| Idle runtime safety boundary | `PASS (bounded idle check)` | Protected helper PID `44160` is the exact root helper; no QEMU/dnsmasq process and no TCP 9090 listener were present. The helper is protected and must not be signalled. |
| Exact Ubuntu BIOS capture and live vendor-neutral IPv4 Q0/Q1/Q2 | `OPEN / named Human Gate` | `HG-Q0-START` is ready: attended UI must launch the installed candidate and visibly confirm `Online`, `192.168.68.107`, `en7`, and HTTP `9090` before the exact capture command is run. |
| Windows/physical, UI/accessibility, release/update/fresh-clone, S39 soak, and Section 19.1 | `OPEN` | No downstream MUST gate advances from install identity or the prior startup-only/inconclusive Q0 evidence. |

Status headings: `COMPLETE since the last update` are current-tip package installation and exact app/helper identity verification; `CURRENTLY RUNNING` is none; `STILL OPEN/NEXT` is attended `HG-Q0-START`, then `HG-Q0-CAPTURE-START`; `BLOCKED/HUMAN GATE` is the required attended server start and visible online confirmation. R0 remains open; Section 19.1 remains open.

## Current R0 execution status — HG-Q0-START passed; exact Q0 transaction ready — 2026-08-13T22:26:34Z

This append-only checkpoint records the attended server-start gate and an
end-to-end HTTP health response. It does not claim Q0 capture success or any
dependent MUST gate, and it preserves the frozen vendor-neutral IPv4,
reference-in-place, router-DHCP, and fail-closed scope.

| iVentoy-killer deliverable | Current R0 classification | Exact current evidence / boundary |
|---|---|---|
| `HG-Q0-START` attended server start | `PASS` | `/Users/terry/PXE-Evidence/2026-08-13/current-tip-install-fd06f9b-20260813T222017Z/hg-q0-start-record.md`; PXEase visibly reported `Online`, `192.168.68.107`, `en7`, and `ProxyDHCP only`. |
| HTTP service reachability | `PASS (bounded preflight)` | `curl http://192.168.68.107:9090/healthz` returned `HTTP/1.1 200 OK` with `{"status":"ok"}`. The UI TCP diagnostic text and standalone `lsof` output did not show a listener row; this discrepancy is retained without weakening the end-to-end result. |
| Exact Ubuntu BIOS Q0 capture and live vendor-neutral IPv4 Q1/Q2 | `OPEN / next named gate` | Ready for the exact `HG-Q0-CAPTURE-START` transaction using the installed current-tip candidate. No boot-menu, client, serial, resource, or capture result has yet been retained. |
| Windows/physical, UI/accessibility, release/update/fresh-clone, S39 soak, and Section 19.1 | `OPEN` | These dependent MUST gates remain blocked behind Q0/Q1/Q2 evidence. |

Status headings: `COMPLETE since the last update` are `HG-Q0-START` and bounded HTTP reachability; `CURRENTLY RUNNING` is none; `STILL OPEN/NEXT` is the exact `HG-Q0-CAPTURE-START` transaction; `BLOCKED/HUMAN GATE` is none at this checkpoint. R0 remains open; Section 19.1 remains open.

## Current R0 execution status — authoritative installed catalog identity captured — 2026-08-13T20:14:55Z

| iVentoy-killer deliverable | Current R0 classification | Exact current evidence / boundary |
|---|---|---|
| Ubuntu canonical identity | `PASS (authoritative read-only catalog identity)` | Root catalog query returns `1C7E610D-0161-4A2C-B6C2-490F1F3FFD1F`, Ubuntu, `ubuntu-24.04.4-desktop-amd64.iso`, `ready`, `ubuntu`, `x86_64`. |
| Ubuntu profile publication policy | `PASS (fail-closed, not published)` | Profiles `0BFDAEAB-C108-4093-AC39-72D73A86B121` and `2B3C1B1E-2B62-412A-B43B-D1678BD074D2` both have `enabled=0`, `is_default=0`, and `legacyBIOS,uefiX64`; the enabled/default profile is Windows 11 IoT. |
| Exact-image qualifying capture and live Q0/Q1 | `OPEN / HG-Q0-CAPTURE-START` | Exact UUID is resolved, but no capture, durable profile enablement, or live client/resource outcome has occurred. The next action requires attended confirmation and must remain exact-image, bounded, and fail-closed. |
| Windows provider/guest, physical S31/S32, UI/accessibility, release/install/fresh-clone, S39, and Section 19.1 | `OPEN` | No dependent MUST gate advances until the Ubuntu capture and Q0/Q1 evidence are retained. |

Status headings for this checkpoint: `COMPLETE since the last update` is the
authoritative catalog identity and disabled-profile proof; `CURRENTLY RUNNING`
is none; `STILL OPEN/NEXT` is attended exact-image capture then Q0/Q1;
`BLOCKED/HUMAN GATE` is `HG-Q0-CAPTURE-START`. R0 remains open; Section 19.1
remains open.

## Current R0 execution status — current-HEAD composite gate revalidated — 2026-08-13T20:13:47Z

| iVentoy-killer deliverable | Current R0 classification | Exact current evidence / boundary |
|---|---|---|
| Current-HEAD local software/scaffold gate | `PASS (bounded local subset)` | At `f95a1105e13ab2ce9c05278c3a0b4ed71bde9792`, `DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer ./Scripts/check.sh` passed manifests/entitlements, SwiftPM, ReleaseTooling, XcodeGen, arm64/x86_64 build, fixture guard, and Q2 scaffold smoke. Retained Q2 scaffold evidence: `/Users/terry/Documents/PXE-Evidence/2026-08-13/q2-compatibility-f95a110-20260813T2112Z/q2-completion-manifest.json`. |
| Live vendor-neutral IPv4 Q0/Q1/Q2 | `OPEN / HG-Q0-START` | Q2 output is explicitly scaffold-only; the retained online Q0 transaction remains fallback-only and no eligible product publication or client/resource outcome exists. |
| Exact Ubuntu identity/publication | `OPEN / administrator Human Gate` | Root-owned catalog identity rows are still required before an exact-image capture; no source/profile mutation is inferred. |
| Windows provider/guest, physical S31/S32, UI/accessibility, release/install/fresh-clone, S39, and Section 19.1 | `OPEN` | No dependent MUST gate advances from this bounded local result. |

Status headings for this checkpoint: `COMPLETE since the last update` is the
current-HEAD local gate and retained scaffold; `CURRENTLY RUNNING` is none;
`STILL OPEN/NEXT` is the root catalog identity, exact publication, then Q0/Q1;
`BLOCKED/HUMAN GATE` is the bounded administrator catalog/capture gate. R0
remains open; Section 19.1 remains open.

## Current R0 execution status — attended GUI termination and fresh exact-image capture boundary — 2026-08-13T20:25:51Z

| iVentoy-killer deliverable | Current R0 classification | Exact current evidence / boundary |
|---|---|---|
| Installed PXEase runtime cleanup | `PASS (bounded attended lifecycle boundary)` | Activity Monitor `Quit` terminated the user-owned PXEase GUI; fresh process/listener revalidation finds no PXEase GUI, no QEMU, no TCP 9090, and no UDP 67/69/4011. The installed root helper remains and was not touched. |
| Exact Ubuntu BIOS capture attempts | `INCONCLUSIVE (offline health preflight)` | `/Users/terry/Documents/PXE-Evidence/2026-08-13/q0-product-seabios-20260813T201637Z/` and `...201700Z/` retain only `capture-app.log`, `cleanup.txt`, and empty `healthz.json`; no menu, manifest, serial, or live client result exists. |
| `HG-Q0-CAPTURE-START` exact-image publication/capture | `OPEN / named Human Gate` | Rerun from the already-authenticated root shell with the exact Ubuntu UUID `1C7E610D-0161-4A2C-B6C2-490F1F3FFD1F`, `--firmware seabios`, and bounded capture duration; do not launch a separate GUI instance and do not enable a profile durably. |
| Live vendor-neutral IPv4 Q0/Q1/Q2, Windows/physical, UI/accessibility, release/install/fresh-clone, S39 soak, and Section 19.1 | `OPEN` | No dependent MUST gate advances from the inconclusive startup-only captures or the earlier fallback-only menu. |

Status headings for this checkpoint: `COMPLETE since the last update` is the
attended GUI termination and clean no-listener boundary; `CURRENTLY RUNNING` is
none; `STILL OPEN/NEXT` is the exact-image capture, then BIOS/UEFI Q0 and Q1;
`BLOCKED/HUMAN GATE` is the named `HG-Q0-CAPTURE-START` user terminal action.
R0 remains open; Section 19.1 remains open.

## Current R0 execution status — fresh exact-image startup result and capture-lane correction — 2026-08-13T20:35:49Z

| iVentoy-killer deliverable | Current R0 classification | Exact current evidence / boundary |
|---|---|---|
| Exact Ubuntu BIOS capture retry | `INCONCLUSIVE (offline health preflight)` | `/Users/terry/Documents/PXE-Evidence/2026-08-13/q0-product-seabios-20260813T202820Z/` contains only `capture-app.log`, `cleanup.txt`, and empty `healthz.json` (`e3b0c442…b855`); no menu, manifest, serial, QEMU, or client result exists. |
| Capture launcher and diagnostics correction | `PASS (bounded source/test/toolchain subset)` | Commit `3275d32` launches the capture app in the logged-in console user’s bootstrap session, records launcher/app identities, rejects duplicate GUI instances, and logs asynchronous capture startup errors. Beta-5 `Scripts/check.sh` passed 22 ReleaseTooling, 194 App, 434 Service, 91 Core tests, XcodeGen, arm64/x86_64 build, fixture guard, and Q2 scaffold smoke. |
| `HG-Q0-CAPTURE-START` exact-image publication/capture | `OPEN / named Human Gate` | Rerun the exact Ubuntu UUID `1C7E610D-0161-4A2C-B6C2-490F1F3FFD1F` capture using the corrected repository launcher; no durable profile enablement or source mutation is permitted. |
| Live vendor-neutral IPv4 Q0/Q1/Q2, Windows/physical, UI/accessibility, release/install/fresh-clone, S39 soak, and Section 19.1 | `OPEN` | No dependent MUST gate advances from the third startup-only capture. |

Status headings for this checkpoint: `COMPLETE since the last update` is the
retained inconclusive retry plus the committed console-session launcher
correction and beta-5 local gate; `CURRENTLY RUNNING` is none;
`STILL OPEN/NEXT` is the corrected exact-image capture, then BIOS/UEFI Q0 and
Q1; `BLOCKED/HUMAN GATE` is the named `HG-Q0-CAPTURE-START` user terminal
action. R0 remains open; Section 19.1 remains open.

## Current R0 execution status — current-HEAD beta-5 composite revalidation while HG-Q0 remains open — 2026-08-13T20:44:10Z

| iVentoy-killer deliverable | Current R0 classification | Exact current evidence / boundary |
|---|---|---|
| Current-HEAD local software/scaffold gate | `PASS (bounded local subset)` | Clean HEAD `3e9cd57c8bf7488f79ab2342a0b77c00e2169d1d`; `DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer ./Scripts/check.sh` exited 0 under Xcode beta 5 `27A5237l` / Apple Swift 6.4 and passed 22 ReleaseTooling, 194 App, 434 Service, 91 Core, XcodeGen determinism, arm64/x86_64 build, fixture guard, and Q2 scaffold smoke. The new Q2 run directory was ephemeral and cleaned; no new retained Q2 manifest is claimed. |
| Live vendor-neutral IPv4 Q0/Q1/Q2 and exact Ubuntu capture | `OPEN / named Human Gate` | No fresh root exists after `/Users/terry/Documents/PXE-Evidence/2026-08-13/q0-product-seabios-20260813T202820Z/`; it remains startup-only/inconclusive with no eligible menu, manifest, resource requests, serial outcome, or client result. |
| Windows/physical, UI/accessibility, release/install/fresh-clone, S39 soak, and Section 19.1 | `OPEN` | These dependent MUST gates cannot advance from a local/scaffold PASS or the absent live Q0 boundary. |

Status headings for this checkpoint: `COMPLETE since the last update` is the
current-HEAD beta-5 local composite PASS; `CURRENTLY RUNNING` is none;
`STILL OPEN/NEXT` is the exact-image capture, then BIOS/UEFI Q0 and Ubuntu Q1;
`BLOCKED/HUMAN GATE` is the named `HG-Q0-CAPTURE-START` user terminal action.
R0 remains open; Section 19.1 remains open.

## Current R0 execution status — duplicate-instance capture boundary and attended GUI termination — 2026-08-13T20:54:10Z

| iVentoy-killer deliverable | Current R0 classification | Exact current evidence / boundary |
|---|---|---|
| Exact Ubuntu BIOS capture retry | `INCONCLUSIVE (duplicate-instance startup boundary)` | Fresh root `/Users/terry/Documents/PXE-Evidence/2026-08-13/q0-product-seabios-20260813T205029Z/` contains only `cleanup.txt` (283 bytes, SHA-256 `60d917ea…7dd16`); it proves no QEMU/capture app remained, but no health, menu, manifest, serial, or client outcome exists. |
| Attended stale-GUI termination | `PASS (bounded lifecycle boundary)` | Activity Monitor attended action force-quit user-owned PXEase PID 98811 after normal Quit did not terminate it. Post-action revalidation finds only root helper PID 66435 and no PXE listeners; the root helper was not touched. |
| `HG-Q0-CAPTURE-START` exact-image publication/capture | `OPEN / named Human Gate` | Rerun the exact Ubuntu UUID `1C7E610D-0161-4A2C-B6C2-490F1F3FFD1F` capture now that the duplicate GUI is gone; no durable profile enablement or source mutation is permitted. |
| Live vendor-neutral IPv4 Q0/Q1/Q2, Windows/physical, UI/accessibility, release/install/fresh-clone, S39 soak, and Section 19.1 | `OPEN` | No dependent MUST gate advances from a duplicate-instance preflight or attended process termination. |

Status headings for this checkpoint: `COMPLETE since the last update` is the
retained duplicate-instance cleanup boundary plus attended stale-GUI
termination; `CURRENTLY RUNNING` is none; `STILL OPEN/NEXT` is the exact
capture, then BIOS/UEFI Q0 and Ubuntu Q1; `BLOCKED/HUMAN GATE` is the named
`HG-Q0-CAPTURE-START` user terminal action. R0 remains open; Section 19.1
remains open.

## Current R0 execution status — repeated duplicate-instance boundaries and clean runtime revalidation — 2026-08-13T21:00:56Z

| iVentoy-killer deliverable | Current R0 classification | Exact current evidence / boundary |
|---|---|---|
| Exact Ubuntu BIOS capture retry | `INCONCLUSIVE (duplicate-instance startup boundary)` | Fresh roots `/Users/terry/Documents/PXE-Evidence/2026-08-13/q0-product-seabios-20260813T205742Z/`, `...205802Z/`, and `...205903Z/` each contain only `cleanup.txt`; the retained records prove no QEMU/capture app remained, but no health, menu, manifest, serial, resource, or client outcome exists. |
| Runtime cleanup/revalidation | `PASS (bounded read-only lifecycle boundary)` | Current process/listener revalidation finds no user PXEase, no QEMU, and no TCP 9090 or UDP 67/69/4011 listener; only the protected installed root helper remains. |
| `HG-Q0-CAPTURE-START` exact-image publication/capture | `OPEN / named Human Gate` | Rerun the exact Ubuntu UUID `1C7E610D-0161-4A2C-B6C2-490F1F3FFD1F` capture from the clean authenticated root shell without launching a separate GUI instance or enabling a profile durably. |
| Live vendor-neutral IPv4 Q0/Q1/Q2, Windows/physical, UI/accessibility, release/install/fresh-clone, S39 soak, and Section 19.1 | `OPEN` | No dependent MUST gate advances from duplicate-instance preflight boundaries or runtime cleanup. |

Status headings for this checkpoint: `COMPLETE since the last update` is the
three retained duplicate-instance boundaries and clean runtime revalidation;
`CURRENTLY RUNNING` is none; `STILL OPEN/NEXT` is the exact capture, then
BIOS/UEFI Q0 and Ubuntu Q1; `BLOCKED/HUMAN GATE` is the named
`HG-Q0-CAPTURE-START` user terminal action. R0 remains open; Section 19.1
remains open.

## Current R0 execution status — LaunchServices console-user capture correction — 2026-08-13T21:54:15Z

This append-only checkpoint records the launcher correction after the prior
direct-executable startup boundary. It does not claim a live Q0 result.

| iVentoy-killer deliverable | Current R0 classification | Exact current evidence / boundary |
|---|---|---|
| Q0 capture launcher identity and credentials | `PASS (bounded source/test correction)` | Commit `b1ddc85` launches the installed app through `launchctl asuser` + non-interactive console-user `sudo` + `/usr/bin/open -n -a ... --args`, preserving the live ruid/euid identity assertion and fail-closed cleanup. |
| Current beta-5 local gate | `PASS (bounded local subset)` | Xcode beta 5 `27A5237l` / Apple Swift 6.4 focused `ReleaseToolingTests` passed 22/22 after the correction; the previously retained composite `Scripts/check.sh` gate also passed the current source checkpoint. |
| Exact Ubuntu BIOS capture and live vendor-neutral IPv4 Q0/Q1/Q2 | `OPEN / named Human Gate` | No post-`b1ddc85` evidence root exists. The latest capture root remains `q0-product-seabios-20260813T214158Z/` with empty health/capture logs and no menu, manifest, serial, resource, or client outcome. |
| Windows/physical, UI/accessibility, release/install/fresh-clone, S39 soak, and Section 19.1 | `OPEN` | No dependent MUST gate advances from the absent post-correction Q0 result. |

Status headings for this checkpoint: `COMPLETE since the last update` is the
committed LaunchServices correction and green beta-5 local subset;
`CURRENTLY RUNNING` is none; `STILL OPEN/NEXT` is the exact attended capture,
then BIOS/UEFI Q0 and Ubuntu Q1; `BLOCKED/HUMAN GATE` is the named
`HG-Q0-CAPTURE-START` user terminal action. R0 remains open; Section 19.1
remains open.

## Current R0 execution status — qualification-window startup correction and beta-5 composite PASS — 2026-08-13T22:03:38Z

This append-only checkpoint records the bounded parser/scene correction after
the LaunchServices retry. It does not claim a live Q0 result or alter the
frozen vendor-neutral IPv4, reference-in-place, or fail-closed scope.

| iVentoy-killer deliverable | Current R0 classification | Exact current evidence / boundary |
|---|---|---|
| Qualification capture startup path | `PASS (bounded source/test correction)` | Current source accepts the script's `seabios` marker and opens the main qualification `WindowGroup` when the exact capture marker is present; the focused `QualificationCaptureLaunchTests` passed 3/3. |
| Current beta-5 local gate | `PASS (bounded local subset)` | `DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer ./Scripts/check.sh` exited 0 under Xcode beta 5 `27A5237l` / Apple Swift 6.4, passing manifest, SwiftPM, XcodeGen, arm64/x86_64 build, fixture guard, and Q2 scaffold smoke validation. |
| Exact Ubuntu BIOS capture and live vendor-neutral IPv4 Q0/Q1/Q2 | `OPEN / named Human Gate` | Latest attended retry root `/Users/terry/Documents/PXE-Evidence/2026-08-13/q0-product-seabios-20260813T215530Z/` remains `INCONCLUSIVE`: `capture-app.log` and `healthz.json` are empty, with no eligible menu, manifest, serial, resource, or client outcome. The installed candidate must first be replaced with the current source build. |
| Windows/physical, UI/accessibility, release/install/fresh-clone, S39 soak, and Section 19.1 | `OPEN` | No dependent MUST gate advances from the startup-only Q0 boundary or local/scaffold PASS. |

Status headings for this checkpoint: `COMPLETE since the last update` are the
bounded `seabios` parser/main-window correction and green Xcode beta-5
composite gate; `CURRENTLY RUNNING` is none; `STILL OPEN/NEXT` is installation
of the current candidate, then the exact `HG-Q0-CAPTURE-START` retry and its
authoritative evidence; `BLOCKED/HUMAN GATE` is the named attended installed-
candidate replacement followed by `HG-Q0-CAPTURE-START`. R0 remains open;
Section 19.1 remains open.

## Current R0 execution status — current-tip local package retained for administrator installation — 2026-08-13T22:09:09Z

This append-only checkpoint records package preparation only. It does not claim
installation, live client qualification, or release completion.

| iVentoy-killer deliverable | Current R0 classification | Exact current evidence / boundary |
|---|---|---|
| Current-tip local app/helper package | `PASS (bounded package/preflight subset)` | `/Users/terry/PXE-Evidence/2026-08-13/current-tip-package-fd06f9b-20260813T220618Z/PXEStudio-local-helper-0.1.0-1-20260813T220625Z.pkg`; SHA-256 `8102890e230c5c25a49e997717da4691ab0c5e25b416a9e7cafd9f03e20aa6ca`; source `fd06f9b`; Xcode beta 5 `27A5237l` / Apple Swift 6.4; app/helper CDHashes `c7088e07…f2b` / `2b5c94d8…beb1`. The retained package record and peer-pair manifest bind these identities. |
| Administrator-approved installed-candidate replacement | `OPEN / named Human Gate` | The package is not installed. `/Applications/PXE Studio.app` remains the older candidate; no installed-current-tip claim is permitted until the administrator installation and pair verification are retained. |
| Exact Ubuntu BIOS capture and live vendor-neutral IPv4 Q0/Q1/Q2 | `OPEN / named Human Gate` | After installation, perform the attended `HG-Q0-START` server action and exact `HG-Q0-CAPTURE-START` command. The prior root `q0-product-seabios-20260813T215530Z/` remains startup-only/inconclusive. |
| Windows/physical, UI/accessibility, release/update/fresh-clone, S39 soak, and Section 19.1 | `OPEN` | These dependent MUST gates cannot advance from package/preflight evidence. |

Status headings for this checkpoint: `COMPLETE since the last update` is the
hash-bound current-tip package and local app/helper preflight; `CURRENTLY
RUNNING` is none; `STILL OPEN/NEXT` is administrator installation and exact
pair verification, then the attended Q0 start/capture; `BLOCKED/HUMAN GATE` is
the named administrator-approved installed-candidate replacement followed by
`HG-Q0-START` / `HG-Q0-CAPTURE-START`. R0 remains open; Section 19.1 remains
open.

## Current R0 execution status — current-tip administrator installation and identity binding — 2026-08-13T22:48:16Z

This append-only checkpoint records the installed candidate. It does not claim
that the server is online or that a live Q0 client boot has passed.

| iVentoy-killer deliverable | Current R0 classification | Exact current evidence / boundary |
|---|---|---|
| Administrator-installed current candidate | `PASS (identity/install subset)` | Package SHA-256 `83412b92934908e6b584b737f28c829a1e8fedcdb633a4779b6de4efbe5081ac`; receipt `dev.pxestudio.local-helper.component`; installed app CDHash `230c09e49ad49720b2d7a91bd871119c4d8f04d9`; helper CDHash `2b5c94d8b0528a1b07c97286d5c5c5fe8c96beb1`; peer-pair manifest binds the exact pair. |
| `HG-Q0-START` attended server action | `OPEN / named Human Gate` | Launch the installed PXEase app and use the normal **Start PXE server** action. Confirm UI `Online`, `192.168.68.107`, `en7`, ProxyDHCP-only, and HTTP port `9090` before starting the transaction. |
| `HG-Q0-CAPTURE-START` exact Ubuntu BIOS capture | `OPEN / named Human Gate` | After `HG-Q0-START`, run the exact handover command for image UUID `1C7E610D-0161-4A2C-B6C2-490F1F3FFD1F`; retain menu, health, manifest, serial, hashes, and cleanup evidence. |
| Remaining BIOS/UEFI Q0, Ubuntu Q1, Windows/physical, UI/accessibility, release/install/fresh-clone, S39 soak, claims/cleanup audit, and Section 19.1 | `OPEN` | No dependent MUST gate advances from installation identity alone. |

Status headings for this checkpoint: `COMPLETE since the last update` is the
administrator-installed, hash-bound app/helper pair; `CURRENTLY RUNNING` is
none; `STILL OPEN/NEXT` is the attended `HG-Q0-START`, then the exact
`HG-Q0-CAPTURE-START` transaction; `BLOCKED/HUMAN GATE` is the attended PXEase
server start. `Latest evidence path/result` is
`/Users/terry/PXE-Evidence/2026-08-13/current-tip-install-98703a1-20260813T224816Z/`
(`PASS` for install/identity only). R0 remains open; Section 19.1 remains
open.

## Current R0 execution status — corrected marker-launch source and rebuilt beta-5 package — 2026-08-13T22:41:58Z

This append-only checkpoint supersedes the prior package-preparation row for
the current source tip. It records package readiness only; it does not claim
administrator installation, live client qualification, release completion, or
Section 19.1 closure.

| iVentoy-killer deliverable | Current R0 classification | Exact current evidence / boundary |
|---|---|---|
| Qualification capture startup correction | `PASS (bounded source/test correction)` | Source commit `98703a1297f99337cd5bb86492a5a53b2b730883` starts the qualification request from the marker-launch path while preserving the main-window policy and model de-duplication. Focused `QualificationCaptureLaunchTests` passed 3/3. |
| Current beta-5 local validation | `PASS (bounded local subset)` | Xcode beta 5 `27A5237l` / Apple Swift 6.4; `DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer ./Scripts/check.sh` exited 0, including manifest, SwiftPM, full app/service/integration suites, ReleaseTooling, arm64/x86_64 archive, fixture guard, and Q2 scaffold smoke. |
| Current-tip package | `PASS (package/preflight subset)` | Package `/Users/terry/PXE-Evidence/2026-08-13/current-tip-package-98703a1-20260813T223905Z/PXEStudio-local-helper-0.1.0-1-20260813T223911Z.pkg`; SHA-256 `83412b92934908e6b584b737f28c829a1e8fedcdb633a4779b6de4efbe5081ac`; package record retained beside it. |
| Administrator-installed current candidate | `OPEN / named Human Gate` | The package is not installed. Do not claim current-tip installed identity until the user performs the administrator installation and the app/helper/pair hashes and receipt are revalidated. |
| `HG-Q0-START` and `HG-Q0-CAPTURE-START` exact Ubuntu BIOS capture | `OPEN / named Human Gate` | After installed-pair verification, the user must perform the attended Start PXE server action and run the exact command from the handover. The latest retry root `q0-product-seabios-20260813T223242Z/` is startup-only/inconclusive: fallback menu, empty health/capture logs, and no QEMU outcome. |
| Remaining BIOS/UEFI Q0, Ubuntu Q1, Windows/physical, UI/accessibility, release/install/fresh-clone, S39 soak, claims/cleanup audit, and Section 19.1 | `OPEN` | No dependent MUST gate advances from package evidence or a fallback-only/incomplete Q0 result. |

Status headings for this checkpoint: `COMPLETE since the last update` are the
marker-launch correction, beta-5 composite PASS, clean runtime revalidation,
and hash-bound rebuilt package; `CURRENTLY RUNNING` is none; `STILL OPEN/NEXT`
is administrator installation and exact installed-pair verification, then
`HG-Q0-START` / `HG-Q0-CAPTURE-START`; `BLOCKED/HUMAN GATE` is the
administrator-approved current-tip installation followed by the named
attended Q0 gates. `Latest evidence path/result` is
`/Users/terry/PXE-Evidence/2026-08-13/current-tip-package-98703a1-20260813T223905Z/`
(`PASS` for package/preflight only). R0 remains open; Section 19.1 remains
open.

## Current R0 execution status — 2026-08-14 clean-tip non-UI & UI qualification checkpoint

This append-only checkpoint records the full non-UI qualification run and UI suite progress
at HEAD `84a28d4` with Xcode 27 beta 5 `27A5237l`, Apple Swift 6.4 (`swiftlang-6.4.0.30.4`),
macOS SDK 27.0, and strict concurrency enabled.

| iVentoy-killer deliverable | Current R0 classification | Exact current evidence / boundary |
|---|---|---|
| Full non-UI qualification campaign (745 declarations) | `PASS (source/test subset)` | `/Users/terry/Documents/PXE-Evidence/2026-08-14/swift64-42d64ae-20260814T0840Z/nonui.xcresult` and `public-summary.json`: 743 top-level / 748 device aggregate passed, 0 failed, 0 skipped across PXECore (91), PXEServiceKit (436), PXEStudioApp (195), and PXEStudioIntegration (23). |
| ReleaseTooling test suite | `PASS (22/22)` | `/Users/terry/Documents/PXE-Evidence/2026-08-14/swift64-42d64ae-20260814T0840Z/ReleaseTooling.xcresult` and `ReleaseTooling-summary.json`: 22 passed, 0 failed, 0 skipped. |
| ProductionLaunch UI test campaign (14 methods) | `PARTIAL (10/14 passed)` | `/Users/terry/Documents/PXE-Evidence/2026-08-14/ui-testing-20260814T0915Z/`: 10 passed, 4 failed on window resize controller; improved baseline over prior 9/5. |
| Windows driver & install orchestration suites | `PASS (40/40 passed)` | Focused execution of WindowsDriver (17 tests) and WindowsInstall (23 tests) passed 100% under Swift 6.4. |
| `HG-Q0-START` attended server action | `OPEN / named Human Gate` | Awaiting attended Start PXE server in GUI (`Online · 192.168.68.107 · en7 · 9090`). |
| `HG-Q0-CAPTURE-START` exact Ubuntu BIOS capture | `OPEN / named Human Gate` | Awaiting attended sudo command execution from handover. |
| Remaining BIOS/UEFI Q0, Ubuntu Q1, Windows/physical, release/install/fresh-clone, S39 soak, and Section 19.1 | `OPEN` | Dependent MUST gates remain open pending live network transactions. |

Status headings for this checkpoint: `COMPLETE since the last update` is the full 745 non-UI
qualification pass, 22/22 ReleaseTooling pass, 40/40 Windows suites pass, and 10/14 UI test pass;
`CURRENTLY RUNNING` is none; `STILL OPEN/NEXT` is `HG-Q0-START` and `HG-Q0-CAPTURE-START`;
`BLOCKED/HUMAN GATE` is `HG-Q0-START`. `Latest evidence path/result` is
`/Users/terry/Documents/PXE-Evidence/2026-08-14/swift64-42d64ae-20260814T0840Z/` (non-UI `PASS`)
and `/Users/terry/Documents/PXE-Evidence/2026-08-14/ui-testing-20260814T0915Z/` (UI `PARTIAL 10/14`).
R0 remains open; Section 19.1 remains open.

