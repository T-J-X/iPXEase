# PXEase complete project status and next-chat handoff

**Date:** 11 August 2026

**Repository:** /Users/terry/Documents/PXE

**Branch:** master

**HEAD and origin/master when written:** abe3c5a0acf78c8d70aa65245ca3f268ee0a8e03

**Latest source-changing commit:** 2fc95d2

**Canonical visible product spelling:** **PXEase**

This is the consolidated handoff Terry requested after the long PXEase implementation, qualification, helper, media, UI, and evidence programme. It is meant to be attached to a new planning chat, which should produce a new canonical completion plan; that plan can then be used to start a fresh Goal Mode task.

This document is deliberately broader than release notes. It records:

- what is implemented and proven;
- what was attempted but failed, stalled, or was superseded;
- the current protocols and schemas;
- what every known subagent contributed;
- the exact evidence boundary;
- every major missing contract or delivery slice;
- the PXE Studio to PXEase rebrand boundary;
- the UI and media-library work still required;
- the VM, physical, helper, Windows, driver, unattended-install, and release blockers;
- Xcode 27 beta 5 migration work;
- recommended skills, MCPs, and project-local skills;
- links to retained reports, screenshots, result bundles, and external evidence;
- prompts for the next planning chat and the later Goal Mode task.

## 1. Authority and truth rules

The live repository and retained evidence always override prose. Read these in order:

1. this status document;
2. [PXEase master handoff, 9 August](PXEASE_MASTER_HANDOFF_2026-08-09.md);
3. [iVentoy-killer implementation plan](product/IVENTOY_KILLER_IMPLEMENTATION_PLAN.md);
4. [current known limitations](KNOWN_LIMITATIONS_2026-08-09.md);
5. [supported image matrix](SUPPORTED_IMAGE_MATRIX_2026-08-09.md);
6. [canonical master plan, 29 July](MASTER_PLAN_PXE_STUDIO_2026-07-29.md);
7. [next-chat prompt, 29 July](NEXT_CHAT_PROMPT_2026-07-29.md);
8. live source, tests, Git history, installed-artifact inspection, and retained evidence.

The July plan and prompt are useful foundations, but they are not current status. The 9–10 August implementation materially changed the UI, schemas, helper identity, media import, menu truth, and family qualification policy.

Evidence language in every future chat must use these meanings:

- **Implemented locally** means source and focused tests exist.
- **Canonical gate passed** means the exact retained local software gate passed.
- **Live on this Mac** means the installed app/helper path was directly observed.
- **Smoke** means a workflow or transport precursor ran, not that an installer/client outcome passed.
- **Qualified** means the declared Q0/Q1/Q2 or physical gate produced retained terminal evidence.
- **Complete** is reserved for the evidence-based definition of done in section 28.

Passing unit tests, a generated menu, a running daemon, a screenshot, a Q2 scaffold manifest, or an unsigned build is progress—not proof that a PXE client booted.

## 2. Executive status

PXEase is now a substantial native macOS product with a strong local control-plane, media, publication, helper, safety, and UI foundation. It can:

- run as a native SwiftUI macOS application;
- use an administrator-installed local privileged helper;
- establish a management owner;
- run diagnostics;
- explicitly start and stop ProxyDHCP, TFTP, and HTTP services;
- inspect exact media safely;
- manage multiple ISO discovery folders;
- import or reference media;
- maintain catalog/location/source identity;
- show bounded metadata and progress;
- build immutable boot generations;
- distinguish the active client menu from the next desired plan;
- fail closed for every OS family until qualification evidence exists;
- expose disabled boot-profile drafts without advertising unqualified media;
- inventory extracted Windows INF driver sources without executing installers;
- preserve truthful stale/disconnected states;
- render a substantially redesigned PXEase UI with focused Settings, navigation, and layout regressions.

It is **not finished**. The largest remaining outcome gaps are:

- no production-unlocked OS family;
- no retained PXEase data-plane VM boot;
- no physical ASUS PXE boot;
- no Linux installer/live terminal acceptance through PXEase;
- no Windows WinPE/Setup/source acceptance;
- no Secure Boot acceptance;
- no driver extraction/injection workflow;
- no finished unattended-install workflow;
- no source-in-place serving/cache contract that avoids managed full-media copies;
- no complete PXEase internal compatibility migration;
- no full helper replacement/rollback/uninstall/clean-Mac matrix;
- no Developer ID/notarized public distribution;
- no 24-hour soak;
- no final accessibility/performance/localization UI acceptance;
- no final-tip clean-clone release audit.

### Current phase status

| Track | Status | Truthful summary |
|---|---|---|
| Stage 1 / local foundation | Complete locally | Build, unit/integration gate, helper fundamentals, truthful base state |
| Stage 2 / UI | Partial | Major redesign and focused regressions exist; full matrix, accessibility, performance, and final visual acceptance remain |
| Stage 3 / correctness and security | Partial, strong foundation | Extensive cleanup/security tests; real lifecycle matrix, soak, and current toolchain parity remain |
| Stage 4 / library and downloads | Partial | Multiple sources/import/reference/progress/download foundations exist; source-in-place serving, full reconciliation UX, broader metadata/catalog remain |
| Stage 5 / profiles and automation | Fail-closed foundation | Immutable menu truth and drafts exist; every family and every automated adapter remain blocked |
| Stage 6 / VM and physical boot | Open | Firmware/transport smoke only; no accepted PXEase client boot |
| Stage 7 / helper and packaging | Partial on this Mac | Personal local helper lane works; signed distribution and lifecycle matrix remain open |
| Stage 8 / final audit | Open | Final clean-clone, release, evidence, documentation, and external gates not complete |
| Q0 | Precheck/smoke only | User-net/firmware work, no accepted PXEase data plane |
| Q1 | Not executed | No accepted Linux VM client outcome |
| Q2 | Not executed | Structural workflow smoke is not Windows client evidence |
| R0 | In progress | Not yet a fully qualified personal product |
| X0 | Incomplete | Competitive expansion tracks remain open |

### iVentoy-killer slice mapping

The ordered 0A–8 slices in [IVENTOY_KILLER_IMPLEMENTATION_PLAN.md](product/IVENTOY_KILLER_IMPLEMENTATION_PLAN.md) are not all equivalent to an accepted end-to-end product outcome:

| Slice | Current status | What is done | What remains |
|---|---|---|---|
| 0A — management-owner authorization | Implemented locally and exercised live | Durable owner/audit policy, verifier abstraction, claim/reclaim XPC path, mutation gates, expiry/replay tests | Full install/replace/rollback/clean-Mac lifecycle |
| 0B — readiness and safe removal | Strong local foundation | Integrity/readiness, extracted-asset and script validation, Secure Boot suppression, preflight/removal contracts, staged managed deletion | Broader live removal/recovery matrix and client-generation evidence |
| 0C — bounded lifecycle/interface | Strong local foundation | XPC admission, task/lease/accounting foundations, busy/retry semantics, wired interface truth | Soak, crash/reboot/interface-change and installed-helper lifecycle matrix |
| 1 — LibrarySource/manual discovery | Implemented locally | Schema, bookmarks/access contracts, CRUD, bounded scan, metadata, cancellation, source availability | Final transactional folder UX and large-source acceptance |
| 2 — reconciliation/identity | Partial, substantial | Multiple locations, hashes, recursive/manual reconciliation, missing/reappearing, rename/move/change foundations, checkpoints | Durable watchers/event hints, sleep/wake, progress over XPC, scale and cache taxonomy |
| 3 — categories/tags/bulk | Partial foundation | Categories/tags, multi-selection, organization/removal surfaces, safety foundations | Full large-selection token workflow, all destructive preflight/results, populated UX acceptance |
| 4 — trusted recipe packs | Implemented locally, client-gated | Signed declarative packs, fixtures, install/activate/rollback, explicit derivative outcomes | Custom-authoring trust/editor and real family qualification |
| 5 — download providers | Partial, strong foundation | Provider metadata, durable/resumable jobs, verification/provenance, exact official artifacts | Broader catalog, signature paths, full UI/error matrix, post-download qualification |
| 6 — catalog menus | Implemented locally and fail closed | Ready/eligibility planning, stable IDs, escaping, immutable Active menu, firmware previews, deterministic tests | No production family is unlocked; real client evidence is absent |
| 7 — Windows staging | Local foundation only | Windows detection, WinPE/wimboot/session scaffolding, read-only staging/ledger/cleanup tests | supportsWindowsSMB remains false; real WinPE/Setup/source/driver/Q2 outcome |
| 8 — Wi-Fi/IPv6 research | Modeling/evidence gate only by design | Capability modeling and explicit non-claims | No listeners or supported product claim unless a later plan deliberately expands scope |

### Historical S2–S13 mapping

The July validation files record useful local software gates:

- S0/S1: recovered baseline and local gate;
- S2–S7: catalog, source, pack, download, menus, and Windows-staging software foundations;
- S8: visual implementation passed its then-local checks, with current visual acceptance still open;
- S9: Windows workflow foundation implemented locally, no Windows Setup result;
- S10: Secure Boot modeling/tests, activation externally blocked;
- S11: helper/install foundation, lifecycle incomplete;
- S12: operational/UI foundation, final UI acceptance incomplete;
- S13: security/reliability foundation.

These historical labels do not supersede the current Stage/Q/R status table above.

## 3. Current repository and build snapshot

- Worktree was clean and synchronized when this document was started.
- HEAD and origin/master were both abe3c5a0acf78c8d70aa65245ca3f268ee0a8e03.
- The audited macOS-27 programme contains roughly 160 commits, 206 changed files, 17,859 insertions, and 1,613 deletions.
- Approximately 94 Swift source files and 78 Swift test files exist.
- The Swift codebase is roughly 98,000 lines.
- The latest source-changing commit is 2fc95d2. Later commits record evidence and documentation.

The current retained canonical arm64 gate at source commit 2fc95d2, documented through abe3c5a, passed:

- 21 integration tests;
- 178 app tests;
- 389 service tests;
- 79 core tests;
- **667 tests total**;
- arm64 Debug Xcode build;
- production-fixture/content guard;
- structural Q2 workflow smoke.

See [ARM64 canonical gate, 10 August](validation/ARM64_CANONICAL_GATE_2026-08-10.md). The local log is:

- [.build/validation/check-arm64-launcher-2fc95d2-20260810.log](../.build/validation/check-arm64-launcher-2fc95d2-20260810.log)

The Q2 item above checks workflow/scaffold structure only. It is not a Windows boot, WinPE, Setup, SMB, installer, or cleanup pass.

## 4. Product decisions that are already settled

- The customer-facing brand is **PXEase**.
- ProxyDHCP is the only supported address-allocation mode; the router remains DHCP authority.
- Launching the GUI never implicitly starts network listeners.
- Start and Stop are explicit.
- Helper registration and server operation are separate.
- Only authoritative current evidence may render healthy/online/green.
- Raw phase may be retained only where needed for conservative Stop behavior.
- Media readiness, firmware observation, firmware qualification, Secure Boot capability, and client publication are separate truths.
- User-owned media must never be deleted by discovery or reconciliation.
- Automation, custom scripts, Secure Boot, and unqualified image families fail closed.
- Desired profile state is not the same as the immutable active client menu.
- A local recipe tier is not a client-boot qualification claim.
- Driver EXE files are never executed merely to inspect them.
- A filename, LLM, or provider hint may suggest metadata but may not unlock publication.
- Historical evidence must not be rewritten to pretend it always used the PXEase name.

## 5. Work completed: native app and UI

### 5.1 Major product integration

Commit 4b6e435 performed the large product/UI integration:

- renamed the app entry source to [PXEaseApp.swift](../Sources/PXEStudioApp/PXEaseApp.swift);
- added the native menu-bar surface;
- rebuilt the main sidebar, headers, navigation, toolbar dock, Network page, Settings, About identity, and design tokens;
- added/expanded UI and presentation tests;
- updated icon and release/build paths;
- replaced broad fixture-like copy with production-state presentation.

The visible app name and common product copy now say PXEase. The application remains native SwiftUI/AppKit, not a web wrapper.

### 5.2 Settings sidebar toggle

The original duplicate/non-working Settings sidebar control was replaced with a Settings-scoped native implementation:

- one 36×36 control;
- native toolbar placement;
- clear of the traffic lights;
- local capture of the Settings window NSSplitViewController;
- direct native toggleSidebar action;
- native slide animation;
- no global NSApp responder-chain dispatch;
- suppression of the automatic duplicate;
- persistence through tab changes and Settings reopen;
- independence from the main sidebar and right inspector.

Source:

- [StudioNativeSettingsView.swift](../Sources/PXEStudioApp/StudioNativeSettingsView.swift)
- [ProductionLaunchUITests.swift](../Tests/PXEStudioUITests/ProductionLaunchUITests.swift)

Evidence:

- [Settings sidebar toggle validation](validation/SETTINGS_SIDEBAR_TOGGLE_2026-08-09.md)
- [Live Debug UI audit](validation/LIVE_DEBUG_UI_AUDIT_2026-08-09.md)

The final focused current-tree test passed 1/1. Older Dock/source copies and several obsolete UI assertions caused earlier false impressions, failures, and stalls; those are not the accepted implementation.

### 5.3 Navigation, layouts, ownership, and truth

Implemented:

- macOS 27 navigation identity stabilization;
- stable main-window identity;
- distinct main sidebar, Settings sidebar, and workspace inspector ownership;
- wide/compact Network layout controlled by the root layout policy;
- prevention of the collapsed Network rail retaining the wide layout at minimum width;
- toolbar search/dock space reservation;
- right-panel controls that do not mutate Settings;
- native traffic-light-safe titlebar controls;
- inline passive library errors instead of disruptive error sheets;
- truthful stale/disconnected presentation across the server toggle, inspector, Overview, Network, onboarding, and client/session surfaces;
- menu-bar health projection;
- active-generation health and generation-bound menu presentation.

Evidence includes:

- [macOS 27 navigation stability](validation/MACOS_27_NAVIGATION_STABILITY_2026-08-09.md)
- [stale inspector presentation](validation/STALE_INSPECTOR_PRESENTATION_2026-08-10.md)
- [active generation health](validation/ACTIVE_GENERATION_HEALTH_2026-08-09.md)

### 5.4 Image Library

Implemented:

- grid and table layouts;
- search, filters, sorting, and wide/compact controls;
- multi-selection and range selection;
- bulk organization and removal entry points;
- source locations;
- multiple ISO folders;
- single and multi-file ISO import;
- drag/drop;
- progress and current-file reporting;
- cancellation and partial-success accounting;
- reference admission;
- explicit preparation to a managed copy;
- truthful Action Required/Unsupported/Ready presentation;
- disabled boot-draft entry for Action Required media;
- Windows 11 normalization fixes;
- derivative filename hints;
- partition-layout and observed-firmware facts.

### 5.5 Recipe Packs and profiles

Implemented:

- an installed-pack summary;
- a bundled recipe catalog;
- disclosure of family, boot strategy, firmware declarations, source strategy, local tier, and qualification caveat;
- signed declarative pack validation/install/activate/rollback foundations;
- disabled manual/automated boot-profile drafts;
- custom iPXE draft support behind fail-closed validation;
- BIOS and UEFI next-menu previews;
- immutable active menu versus desired next plan;
- exact default fallback behavior.

### 5.6 Network, Diagnostics, Activity, and helper UI

Implemented:

- wired interface and address binding;
- ProxyDHCP safety explanation;
- ordered boot dependency chain;
- live PID/generation evidence;
- service health inspector;
- copyable diagnostics;
- Activity history;
- helper lifecycle/ownership state;
- management-owner claim/reclaim surface;
- explicit Start/Stop;
- installer-managed helper copy.

Current live use has shown:

- Diagnostics 10/10 before start;
- Online service state after explicit Start;
- owned listeners no longer falsely reported as conflicts;
- explicit Stop returning Offline;
- management owner Established;
- helper Enabled and managed by local installer.

## 6. Work completed: media, sources, and catalog

### 6.1 Safe macOS 27 ISO mounting

Implemented:

- direct macOS 27 disk-image attachment;
- hybrid ISO/UDF handling;
- device/attachment association hardening;
- cleanup and mount ownership;
- Windows session-safe mounting;
- exact Ubuntu and Windows media inspection.

See [macOS 27 hybrid ISO mounting](validation/MACOS_27_HYBRID_ISO_MOUNTING_2026-08-09.md).

### 6.2 Multiple ISO folders

Implemented:

- multiple folder records;
- stable order;
- recursive and non-recursive scans;
- include/exclude patterns;
- manual refresh;
- retained security-scoped access/bookmark concepts;
- authoritative source identity;
- missing/reappearing observations;
- rename/move/change detection foundations;
- deterministic migration;
- owner-gated mutations;
- source-listing revision control;
- immediate discovery counts;
- source warning and repair surfaces.

Current behavior is intentionally non-destructive: removing an ISO from a watched folder marks/hides the location according to reconciliation state; PXEase does not delete the user’s file.

See:

- [ISO source pattern editor](validation/ISO_SOURCE_PATTERN_EDITOR_2026-08-10.md)
- [ISO import and boot configuration scope](validation/ISO_IMPORT_BOOT_CONFIGURATION_SCOPE_2026-08-09.md)
- [Image inspector preparation](validation/IMAGE_INSPECTOR_PREPARATION_2026-08-10.md)

### 6.3 Import and concurrency

Implemented:

- multiple file selection;
- sequential authoritative commits;
- duplicate handling;
- import progress;
- cancellation;
- partial-success summaries;
- bounded retry/rebase after one concurrent catalog revision change;
- operation history/events;
- managed and referenced location identity.

The previous “image catalog changed before save” failure was addressed with a bounded authoritative rebase. It must continue to fail rather than loop if the catalog changes again.

### 6.4 Managed, referenced, and hybrid storage

Implemented:

- managed copies;
- referenced locations;
- hybrid preparation;
- multiple image locations;
- exact source and content identity;
- explicit “Review locations & Prepare…” flow;
- safe missing/reference state;
- no implicit deletion of user-owned media.

Current limitation: a referenced ISO avoids the initial copy, but the trusted publication path still prepares a full managed copy. True source-in-place/on-demand serving is a separate protocol described in section 17.

### 6.5 Metadata correctness

Implemented:

- mounted Windows release/build/edition/language parsing;
- UTF-16 metadata handling;
- Windows 10 versus Windows 11 normalization;
- prevention of filename/provider hints overwriting authoritative mounted inspection;
- CachyOS/derivative filename suggestions while remaining Action Required;
- GPT/MBR/hybrid advisory fact;
- observed BIOS/UEFI loader facts;
- separate observed versus qualified firmware truth;
- exact size/hash/integrity/provenance boundaries.

Evidence:

- [Windows identity normalization](validation/WINDOWS_IDENTITY_NORMALIZATION_2026-08-10.md)
- [Derivative filename metadata](validation/DERIVATIVE_FILENAME_METADATA_2026-08-10.md)
- [Firmware loader observation](validation/FIRMWARE_LOADER_OBSERVATION_2026-08-10.md)
- [ISO partition metadata repair](validation/ISO_PARTITION_METADATA_REPAIR_2026-08-10.md)

## 7. Work completed: downloads and recipes

Implemented download/provider foundations:

- official provider metadata;
- bounded redirects;
- persistent jobs;
- resumable state;
- checksums;
- provider fingerprints;
- user-trusted custom sources;
- post-verification discovery;
- exact Ubuntu 24.04.4 and 22.04.5 catalog entries;
- Debian 13.6;
- Arch 2026.07.01.

See [official download catalog](validation/OFFICIAL_DOWNLOAD_CATALOG_2026-08-09.md).

Implemented recipe-pack foundations:

- canonical manifests;
- publisher signatures;
- compatibility ranges;
- fixtures;
- support-asset hashes;
- application-sealed bundled pack;
- install, activation, and rollback foundations;
- exact Ubuntu and Windows recipes;
- detection-only Fedora, Debian, Arch, CachyOS, Bazzite, Nobara, and Pop!_OS outcomes.

The pack saying a recipe is locally Ready does not mean that PXEase may advertise it to a client.

## 8. Work completed: boot profiles, publication, and fail-closed policy

Implemented:

- stable boot-profile IDs;
- order, enabled state, configured default, and timeout;
- firmware subsets;
- manual and automated typed modes;
- deterministic iPXE rendering and escaping;
- immutable generation staging, validation, sealing, and atomic Active swap;
- Previous generation;
- exact profile/image route manifests;
- generation schema 3 menu metadata;
- ServiceSnapshot schema 3 active menu;
- desired/active mismatch detection;
- deterministic eligible default;
- empty-generation activation;
- route revocation after demotion;
- durable publication retry receipt;
- enabled-but-blocked drafts;
- firmware-specific preview;
- no reconstruction of Active from mutable catalog state.

Production family policy is deliberately fail closed:

- Windows requires retained Q2 evidence;
- Ubuntu requires retained Q0/Q1 evidence;
- other Linux/derivative/custom families require their declared evidence;
- Secure Boot is blocked;
- automated adapters are blocked;
- unqualified custom scripts are blocked.

This means a locally Ready image can still be “Not advertised.” That is correct until the qualification-evidence protocol is implemented and populated.

Evidence:

- [Stage 5 family qualification](validation/STAGE5_FAMILY_QUALIFICATION_2026-08-10.md)
- [Active menu manifest](validation/ACTIVE_MENU_MANIFEST_2026-08-09.md)
- [Catalog publication recovery](validation/CATALOG_PUBLICATION_RECOVERY_2026-08-10.md)
- [Demoted profile publication](validation/DEMOTED_PROFILE_PUBLICATION_2026-08-10.md)
- [Firmware branch preview](validation/FIRMWARE_BRANCH_PREVIEW_2026-08-10.md)

## 9. Work completed: helper, authorization, service safety, and packaging

### 9.1 Local helper identity

Implemented:

- Developer-ID/team requirement path retained;
- mutually exclusive local ad-hoc path;
- exact app/helper CDHash pair manifest;
- stable ad-hoc signing identifiers for embedded daemon and HTTP helper;
- strict code-signature validation;
- exact expected product identifiers;
- protected fixed-path inspection;
- fail-closed mismatch diagnostics;
- no “any ad-hoc” or identifier-only fallback;
- native XPC signing requirements plus PID/SecCode defense in depth.

See [local helper ad-hoc identity](validation/LOCAL_HELPER_ADHOC_IDENTITY_2026-08-09.md).

### 9.2 Installer and lifecycle

Implemented:

- local helper package builder;
- root-owned legacy LaunchDaemon lane;
- install-time pair manifest;
- receipt and ownership;
- app UI recognizing installer-managed lifecycle;
- explicit activation failure;
- helper-repair guidance;
- uninstall script foundations;
- launcher refusing unsafe source-built pairing when an installed helper exists;
- direct Xcode product bundle validation.

### 9.3 Management owner

Implemented:

- persistent owner/audit policy;
- authorization verifier abstraction;
- owner claim/reclaim contract;
- helper-side same-call administrator authorization;
- mutation gates;
- expiry/replay protection;
- policy tests.

Earlier external-form authorization proofs expired before helper use. Moving authorization into the unsandboxed helper call fixed the live owner-claim flow.

See [local helper interactive authorization](validation/LOCAL_HELPER_INTERACTIVE_AUTHORIZATION_2026-08-09.md).

### 9.4 dnsmasq and diagnostics

Implemented:

- managed dnsmasq lease path;
- managed lease parent provisioning;
- no dependency on the missing default /var/lib/misc path;
- explicit runtime directory permissions;
- fresh-run ENOENT fix;
- diagnostics recognize only coordinator-observed PXEase-owned listeners;
- online services do not fail their own preflight as “another process.”

See:

- [dnsmasq lease parent](validation/DNSMASQ_LEASE_PARENT_2026-08-09.md)
- [owned-port diagnostics](validation/OWNED_PORT_DIAGNOSTICS_2026-08-10.md)

### 9.5 Current live installed state observed during the audit

Read-only inspection found:

- package receipt dev.pxestudio.local-helper.component;
- receipt version 1;
- root:wheel pair manifest at /Library/Application Support/PXEase/peer-pair.plist;
- app identifier dev.pxestudio.app;
- helper identifier dev.pxestudio.daemon;
- app CDHash 5acdf1728510e8b1990cc62f4769557c893081f5;
- helper CDHash e2c222b090f5067631fa27da59edf33912c8ca1f;
- launchd job system/dev.pxestudio.daemon running;
- installed app path /Applications/PXE Studio.app.

These details are a current personal-Mac observation, not a public distribution claim.

### 9.6 Window close, Quit, and server ownership still need a settled UX

The user encountered a confusing state where closing the window did not obviously quit PXEase and the server could remain running. The final product must make these actions explicit:

- Close Window: hide the main window while the menu-bar app/helper state remains observable.
- Quit PXEase: terminate the GUI only, with an explicit explanation if services will remain running.
- Stop Server and Quit: stop listeners, verify cleanup, then terminate the GUI.
- Cancel: leave both unchanged.

If leaving services running after GUI Quit is supported, the menu-bar/helper must make that state obvious and provide a safe Stop path. If it is not supported, Quit must stop and verify cleanup. Add lifecycle tests for window close, reopen, menu bar, explicit Quit, online Quit choices, crash, login, and stale Dock copies.

The supported daily launcher should resolve the exact latest validated app. [Scripts/open-latest-local-app.sh](../Scripts/open-latest-local-app.sh) is the current source-owned launcher. A Dock item must point to the installed validated app, not an old DerivedData/source copy. The visible application path remains /Applications/PXE Studio.app until the brand migration changes it safely.

## 10. Work completed: Windows driver/VMD foundation

The user requested Intel RST/VMD, storage-controller, and broader Windows driver support. Implemented so far:

- bounded read-only INF tree inventory;
- provider, class, version, architecture, and hardware-ID extraction;
- regular-file and symlink safety;
- maximum file/count/size limits;
- exact hashes;
- EXE/RST source hashing;
- EXE marked Requires Extraction;
- no installer execution;
- architecture/hardware-ID selection planning;
- rejection of ambiguous/partial unsafe coverage;
- catalog schema 16 durable bounded summaries;
- owner-gated mutation;
- read-only Storage Settings presentation.

Source:

- [WindowsDriverInventory.swift](../Sources/PXEServiceKit/WindowsDriverInventory.swift)
- [CatalogMetadataModels.swift](../Sources/PXECore/CatalogMetadataModels.swift)

Evidence:

- [Windows driver inventory](validation/WINDOWS_DRIVER_INVENTORY_2026-08-10.md)
- [Windows driver source records](validation/WINDOWS_DRIVER_SOURCE_RECORDS_2026-08-10.md)

Not implemented:

- safe RST/EXE extraction;
- source bookmarks/authority;
- driver-source edit UI;
- automatic device inventory;
- per-image/profile association;
- boot.wim/install.wim injection;
- Setup-time browsable driver folder;
- signed-driver policy;
- rollback;
- VM/physical result.

## 11. Current protocol and schema ledger

| Contract | Current version | Meaning |
|---|---:|---|
| XPC control-plane protocol | 19 | Current app/helper compatibility boundary; v18 and older are rejected |
| Core Service DTO protocol | 2.0 | Older domain/service facade version; do not confuse with XPC 19 |
| Catalog SQLite schema | 16 | Source order, partition facts, observed firmware, driver-source summaries |
| Boot generation manifest | 3 | Immutable exact menu metadata; v2 reads as legacy/unavailable |
| ServiceSnapshot schema | 3 | Generation-bound active menu and observation truth |
| Management owner database | 2 | Durable owner/audit policy |
| XPC peer-pair manifest | 1 | Exact local app/helper artifact identity |
| Operation journal | 1 | Durable media/library operation recovery |
| Service event journal | 1 | Durable operational history |
| Recipe pack/archive/manifest | 1 | Signed declarative pack |
| Download provider/archive | 1 | Provider/catalog contract |
| App preferences | 1 | Preferences migration foundation |

Catalog migration highlights:

- schema 13: watched-folder sort order;
- schema 14: GPT/MBR/hybrid advisory fact;
- schema 15: observed BIOS/UEFI loaders;
- schema 16: Windows driver-source summaries.

Any future protocol bump must include:

- exact current-version assertions;
- old-version rejection tests;
- backward payload decode only where explicitly safe;
- helper repair/upgrade messaging;
- installed old-app/new-helper and new-app/old-helper rejection;
- rollback behavior;
- documentation and package migration.

## 12. Superseded, failed, stalled, and negative work

These attempts are important history, but they are not passes:

- Global NSApp Settings dispatch and overlay geometry were superseded by the Settings-local native split controller.
- Several Settings UI runs failed obsolete duplicate/geometry assertions or stalled in Window/frontmost automation. Only the named final focused passes count.
- Package 5 SMAppService registration failed with security error -67068 and no approval sheet.
- Package 7 exposed repeated XPC resume misuse; the connection lifecycle was fixed.
- Package 9 was built but not installed.
- Package 10 used an external authorization proof that expired; package 11’s helper-side authorization superseded it.
- The first ad-hoc archive gave the daemon a generated identifier; post-build stable re-signing fixed it.
- The first identity build used unavailable kSecCSNoNetworkAccess; it did not pass. The corrected focused test passed 3/3.
- The old dnsmasq default lease path failed with ENOENT; managed lease path and parent provisioning superseded it.
- Single ISO import revision conflict was fixed by one bounded authoritative rebase.
- Windows 11 was initially shown as Windows 10; mounted metadata normalization superseded that state.
- Source-built apps paired against an installed helper are not a valid installed-product test.
- A test run with zero executed tests never counts.
- A stalled XCUI runner never counts.
- Q2 workflow smoke never counts as Q2.
- The Ubuntu NoCloud VM fetched transport but produced no install marker/reboot.
- Disk-only boot of that qcow2 stopped after SeaBIOS “Booting from Hard Disk…”.
- User-net Q0 work reached firmware/iPXE/GRUB only.
- Secure Boot OVMF work retained rejection/negative evidence only.

The audited August range contains no Git revert. A much older revert c56944e removed an earlier catalog-v3 attempt; the current normalized catalog is the later replacement.

## 13. PXEase rebrand: complete visible and internal migration plan

### 13.1 Current state

The common visible product name is PXEase:

- Info.plist display/name;
- menus;
- settings copy;
- alerts;
- onboarding;
- app UI;
- server/help language;
- icon/brand surfaces.

The rebrand is not complete. Approximate repository occurrences still include:

- “PXE Studio”: 264;
- “PXEStudio”: 311;
- “pxestudio”: 328;
- “dev.pxestudio”: 161;
- “org.pxestudio”: 75.

Many are tests, historical evidence, modules, identifiers, and compatibility keys. They must not all be replaced.

### 13.2 User-facing rename candidates

These should become PXEase:

- PRODUCT_NAME in [project.yml](../project.yml), currently PXE Studio;
- Finder/app output, currently PXE Studio.app;
- executable/process/crash name, currently PXE Studio;
- release archive, zip, pkg, and xcarchive filenames;
- visible /Library/Application Support/PXE Studio path;
- root runtime path where shown to users;
- daemon process display name where practical;
- normal errors containing PXEStudioDaemon or old app paths;
- README/dist commands;
- raw recipe IDs shown prominently;
- old brand in current non-historical documentation;
- unused legacy icon asset after dependency verification.

### 13.3 Compatibility identifiers that require migration or deliberate retention

Do not globally replace:

- dev.pxestudio.app;
- dev.pxestudio.daemon;
- dev.pxestudio.http;
- launchd labels and Mach services;
- package IDs and receipts;
- service account/group _pxestudio;
- Bonjour _pxestudio._tcp;
- recipe/provider/publisher IDs org.pxestudio.*;
- XPC and error domains;
- dispatch queue labels where diagnostic stability matters;
- UserDefaults keys PXEStudio.*;
- source-identity domain separator;
- SMB share prefix PXEStudio-;
- /private/var/run/PXEStudio;
- Swift modules, targets, schemes, plist/entitlement filenames;
- historical validation paths and old evidence.

### 13.4 Required brand-migration protocol

Create a typed ProductBrandMigration manifest and tests covering:

1. canonical display brand PXEase;
2. new app output PXEase.app;
3. dual-read/one-time-write migration for preferences and state;
4. old and new Application Support roots;
5. old launchd bootout before new label install;
6. prohibition on both helpers/listeners running;
7. app/helper pair-manifest migration;
8. package receipt supersedence;
9. keychain/sandbox access groups if bundle IDs change;
10. recipe/provider aliases;
11. Bonjour transition;
12. SMB/session cleanup;
13. service-account ownership;
14. rollback to the exact previous installed pair;
15. old-app/new-helper and new-app/old-helper rejection;
16. diagnostics translating internal identifiers to PXEase copy;
17. historic evidence left unchanged and labeled historical.

A protocol v20 bump is likely if helper behavior or identity semantics change. Decide this in the plan; do not bump only for cosmetic source renames.

### 13.5 Internal code/module refactor

After the compatibility migration is proven:

- rename PXEStudioApp module/target/scheme if desired;
- rename PXEStudioDaemon and HTTP products;
- migrate tests mechanically;
- split the operation into bounded commits;
- regenerate the Xcode project deterministically;
- preserve aliases where external automation expects old scheme names;
- run the full canonical gate after every boundary;
- inspect app/helper codesign and package payloads;
- run old-state migration tests.

Use a batch-refactor skill only after the migration contract exists. A global textual replacement is unsafe.

## 14. Remaining immediate UI defects and polish

### 14.1 Concrete current defects

- [StudioNativeSettingsView.swift](../Sources/PXEStudioApp/StudioNativeSettingsView.swift) literally renders “• (limitation)” instead of the recipe’s real limitation text.
- Raw org.pxestudio.* recipe identifiers are too prominent.
- Recipe Packs needs search, family/tier filters, denser collapsed rows, clearer hierarchy, and clearer “local recipe” versus “client qualified” language.
- Image cards are cramped and visually heavy while the wide canvas is mostly empty.
- Image-card artwork/family/firmware/source hierarchy is weak.
- Helper-disconnected copy should explain why local read-only Settings/Diagnostics may still work while authoritative helper state is unavailable.
- The installed-product search capsule/right-inspector overlap should be rechecked at the exact user viewport.
- Action Required editor is only a disabled-draft foundation.
- Folder “OK” currently closes after already committed changes; it is not a transactional confirmation.

### 14.2 Required Image Library redesign

Preserve truthful information, but improve:

- adaptive card width and grid density;
- family icon/artwork fallback;
- OS/version/architecture hierarchy;
- compact source/readiness/firmware chips;
- visible import/preparation progress;
- clear managed/reference/hybrid badge;
- missing/offline/changed state;
- real selected/multi-selected states;
- card context menu;
- drag/drop target;
- wide and minimum-window composition;
- populated libraries with hundreds/thousands of images;
- table column customization;
- keyboard and VoiceOver selection.

### 14.3 Required Recipe Packs redesign

- Search by name, family, publisher, and ID.
- Filter by locally verified, client qualified, Action Required, detection only, and custom.
- Hide technical IDs behind Advanced or Copy Technical ID.
- Render the actual limitation strings.
- Explain why a locally Ready recipe is still publication-gated.
- Add a custom recipe draft/editor only after the trust contract exists.
- Expose pack version, signature, active/previous, compatibility, fixture outcome, and rollback.
- Do not imply a detection-only recipe boots.

### 14.4 Required Settings and folder transaction UX

Choose one truthful model:

1. **Immediate save:** rename OK to Done, show saved state, provide Undo/audit/revert actions; or
2. **Staged transaction:** maintain a draft source list and implement real Apply/Cancel in the backend.

Do not add a Cancel button that cannot undo already committed XPC mutations.

### 14.5 Accessibility and UI acceptance still required

Run the final installed build through:

- 900×620 and 1420×880;
- every destination;
- Settings every tab;
- Image Library empty/populated/large/missing/importing;
- Network offline/starting/online/stale/error;
- Light and Dark;
- Increase Contrast;
- Reduce Transparency;
- Reduce Motion;
- large text;
- VoiceOver;
- Accessibility Inspector;
- Full Keyboard Access;
- focus restoration after filtering/deletion/sheets/errors;
- shortcuts and context menus;
- localization/pseudolocalization;
- screenshots and AX manifests;
- current helper close-window/menu-bar/explicit-Quit behavior.

### 14.6 Performance/refactoring

No Instruments-backed performance acceptance exists. Measure before rewriting:

- SwiftUI body/update counts;
- Time Profiler;
- hangs;
- allocations/leaks;
- thousands of images;
- large Activity history;
- rapid source observation;
- one-second TimelineView surfaces;
- full snapshot replacement;
- filtering and sorting;
- image-card rendering;
- import progress.

[StudioAppModel.swift](../Sources/PXEStudioApp/StudioAppModel.swift) is roughly 3,505 lines on the main actor. After behavior is covered, split it into narrow stores/presenters and reduce view dependencies. Do not perform a broad aesthetic rewrite before regression and Instruments evidence.

## 15. Space-saving ISO folders and source-in-place serving

The user’s desired model is:

- add multiple folders;
- discover all supported ISOs;
- do not copy every large ISO into PXEase-managed storage;
- retain references;
- use the source media when a client needs it;
- cache/extract only what is required;
- mark removed/offline/changed media correctly;
- never delete user-owned files.

Current behavior only partly meets this. References can avoid the initial copy, but publication preparation creates a full managed copy because the trusted server currently serves only managed-root material.

### Required SourceLease and OnDemandMediaCache protocol

Define:

- source record ID;
- security-scoped bookmark;
- file resource identifier;
- normalized path only as display metadata;
- exact size and SHA-256;
- last observed timestamp;
- mounted-media descriptor;
- source online/offline/changed/missing state;
- immutable lease ID and expiry;
- owner/session;
- read-only mount;
- allowed extracted asset list;
- per-asset digest;
- cache reservation and capacity;
- cache generation;
- route ownership;
- cleanup receipt;
- crash replay;
- source revocation;
- old-route revocation;
- no-delete guarantee.

Rules:

- re-resolve bookmark and resource identity before use;
- re-hash when identity, size, or modification evidence changes;
- never grant arbitrary path authority;
- never publish from a missing/changed source;
- mount read-only;
- extract only recipe-declared bounded assets where feasible;
- use a session-scoped full-media lease only if the delivery strategy truly requires it;
- atomically revoke routes if the source changes;
- preserve desired profiles as blocked drafts;
- surface storage estimates and cache consequences;
- clear only PXEase-owned cache assets.

### Required UX

- per-source default: Managed, Referenced, Ask Every Time, or Hybrid;
- single import choice: Reference in Place or Copy to Managed Library;
- estimated space;
- explanation of offline consequences;
- source-health badge;
- Prepare/Cache action;
- Eject/release;
- cache size and Clear Cache;
- missing media Repair;
- explicit Prune Missing Records;
- no hidden destructive reconciliation.

## 16. Metadata, firmware, custom images, recipes, and optional local AI

### 16.1 Deterministic metadata must remain primary

Order of trust:

1. mounted-media manifests and exact files;
2. signed recipe-pack rules;
3. exact digest qualification;
4. deterministic filename/provider hints;
5. optional local model suggestion;
6. user-reviewed override.

Only levels 1–3 may directly affect readiness/qualification. A user override can create a disabled draft but may not bypass qualification.

### 16.2 Action Required image editor

Implement a safe editor for:

- display name and notes;
- suggested versus authoritative family;
- derivative/base family;
- version/edition/language/architecture;
- observed BIOS and UEFI loaders;
- declared firmware intent;
- partition fact;
- Secure Boot state as Unknown/Unsupported/Qualified, never a checkbox claim;
- kernel, initrd, boot WIM, install WIM, EFI, and support assets;
- recipe choice;
- custom recipe draft;
- boot arguments;
- firmware branches;
- driver-source association;
- manual versus unattended mode;
- source/storage policy;
- validation preview;
- exact reasons publication remains blocked.

### 16.3 Optional small local model

Whisper is a speech model and does not fit ISO metadata inference. The proposed Gemma-family 4-bit models can be multi-gigabyte and are not “tiny” relative to deterministic parsers.

If a model is added:

- keep it optional and downloaded separately;
- prefer an MLX-compatible quantized model suitable for the installed Mac;
- run entirely locally;
- never send ISO names/paths/content externally without explicit consent;
- provide bounded text facts, not raw full-media content;
- return typed suggestions with provenance and confidence;
- require user review;
- never alter hashes, readiness, firmware qualification, Secure Boot, recipe trust, or publication;
- retain model/version/prompt digest;
- allow deletion/disable;
- add deterministic fallback.

Before implementation, research current primary-source MLX/Core ML options and measure download, memory, latency, and accuracy against a curated ISO corpus. Do not add a model merely to compensate for missing deterministic parsers.

## 17. Windows drivers, VMD, and unattended Windows

### 17.1 Driver workflows required

Support two modes:

- **Setup-available drivers:** expose a verified session-scoped driver folder so the user can click Load Driver in Windows Setup.
- **Injected drivers:** inject an approved exact driver set into boot.wim and optionally install.wim.

Required protocols:

1. driver source grant/bookmark;
2. safe archive/EXE extraction sandbox;
3. extracted-tree manifest;
4. signature/catalog verification;
5. hardware/device inventory;
6. architecture/HWID matching;
7. user approval;
8. WIM mount/inject/verify/commit journal;
9. rollback and cleanup;
10. Windows session driver-share lease;
11. exact image/profile binding;
12. Q2 result/evidence binding.

RST/VMD EXEs must never be run as installers. Extract them with a tightly bounded tool/process, then inventory INF/CAT/SYS payloads.

The supported inventory should cover Intel RST/VMD and appropriate Intel, AMD, NVMe, SATA, RAID, chipset, USB, and network/storage driver packages, while selecting only exact architecture/HWID matches. “All drivers” must not mean blindly injecting every package: that increases WIM size, conflicts, attack surface, and boot risk.

### 17.2 Windows unattended/Rufus-like options

The user requested:

- manual or unattended toggle;
- local account creation;
- bypass TPM 2.0 requirement;
- bypass Secure Boot requirement;
- bypass RAM/CPU requirements where supported;
- privacy/OOBE choices;
- driver availability or injection;
- visible progress in PXEase.

Implement as a typed WindowsUnattendedPolicy:

- manual versus unattended;
- edition/language;
- local account settings;
- secret handles in Keychain, never plaintext snapshots/logs;
- requirement-bypass flags with strong warning and exact Windows-build applicability;
- partition/disk intent;
- product key handling;
- driver selection;
- network/OOBE policy;
- immutable unattend XML generation;
- exact XML digest in the generation;
- session-scoped read-only delivery;
- redacted diagnostic export;
- guest marker/reboot/timeout;
- rollback and cleanup;
- user confirmation before advertising.

Do not describe bypass options as universally supported or as Microsoft-supported. Keep them explicit, optional, and test-bound.

## 18. Protocols and domain contracts still to invent

These are first-class missing engineering contracts.

### 18.1 QualificationEvidenceRecord

Bind:

- exact image SHA-256 and byte count;
- recipe ID/version;
- pack ID/version/manifest digest;
- firmware mode;
- NIC/model;
- VM/physical topology;
- app/helper/build/toolchain identity;
- requested gate Q0/Q1/Q2/physical/Secure Boot;
- declared entry point;
- observed terminal outcome;
- packet/console/screenshot bundle digest;
- cleanup result;
- reviewer/disposition;
- creation, expiry, and revocation.

Only the daemon may author accepted qualification. Existing generic compatibility evidence is insufficient and dormant.

### 18.2 SourceLease and OnDemandMediaCache

Defined in section 15.

### 18.3 WindowsDriverExtraction and Injection

Defined in section 17.

### 18.4 UnattendedInstallBundle

Typed adapters, immutable assets, secret handles, markers, timeout, recovery, and evidence for Ubuntu autoinstall, Preseed, Kickstart, Ignition, and Windows unattend. All current adapters remain disabled.

### 18.5 CustomRecipeDraft and LocalRecipeTrust

Draft schema, declarative limits, asset containment, safe iPXE grammar, local signing/trust, fixtures, activation, rollback, and no qualification bypass.

### 18.6 SecureBootQualification

Bootloader chain, certificates, key provenance, firmware target, expiry/revocation, exact artifacts, terminal evidence, and independent publication capability.

### 18.7 WindowsSessionQualification

WinPE, wimboot, read-only SMB/install source, admission, expiry, concurrency, cleanup, Setup entry, reboot, and old-route revocation.

### 18.8 FolderReconcilerLifecycle

Event hints, bounded rescan, progress, cancellation, checkpoint, sleep/wake, source replacement, rename/move, cache invalidation, and audit.

### 18.9 MetadataSuggestion

Provenance, confidence, model/parser version, accepted/rejected user review, and strict non-authority.

### 18.10 SignedDistributionIdentity and HelperUpgrade

Developer ID, Team ID, notarization, app/helper pair, SMAppService or package lane, upgrade reservation, stop/unregister/replace/register, rollback, uninstall, receipt, and negative pair tests.

### 18.11 BootEvidenceManifest

Machine-readable evidence bundle with hashes, commands, toolchain, topology, PCAP, console, screenshots, entrypoint, cleanup, and reviewer result.

### 18.12 UIAcceptanceManifest

Build hash, window sizes, appearance/accessibility settings before/during/after, screenshots, AX assertions, route/state matrix, keyboard/VoiceOver outcome.

### 18.13 ToolchainCompatibilityRecord

Xcode/macOS/Swift/XcodeGen versions, project generation digest, dependency resolution, gate results, warnings/deprecations, app/helper signatures.

### 18.14 ProductBrandMigration

Defined in section 13.

### 18.15 ImportProgressSnapshot

If current app-local progress cannot cover helper-owned concurrent imports, create a bounded XPC snapshot with aggregate/file progress, bytes, phase, cancellation, partial outcome, and durable operation ID.

## 19. VM, physical, and Secure Boot evidence status

### 19.1 Ubuntu unattended attempt

The isolated NoCloud VM:

- served/fetched seed metadata and user-data;
- reached Ubuntu live/login state;
- did not emit the required marker;
- did not produce an observed installer reboot;
- was stopped intentionally after bounded waiting;
- produced a roughly 3.27 GiB qcow2;
- failed a later disk-only boot after SeaBIOS “Booting from Hard Disk…”.

This is transport-only negative evidence. See [Ubuntu unattended NoCloud VM](validation/UBUNTU_UNATTENDED_NOCLOUD_VM_2026-08-09.md).

### 19.2 Q0

Observed:

- SeaBIOS/iPXE user-net;
- Ubuntu GRUB;
- OVMF EFI shell/missed optical paths;
- current QEMU preflight;
- vmnet and BPF limitations.

Missing:

- real PXEase ProxyDHCP;
- TFTP request;
- HTTP menu/assets;
- client session;
- packet capture;
- terminal client result;
- cleanup.

See [current Q0 readiness](validation/Q0_VM_READINESS_CURRENT_2026-08-10.md).

### 19.3 Q1

Not accepted. It requires a PXEase-served Linux VM path with:

- BIOS and UEFI as declared;
- menu selection;
- kernel/initrd/asset fetch;
- installer/live entry;
- marker or equivalent;
- PCAP/console/screenshots;
- cleanup;
- generation-bound evidence.

### 19.4 Q2

Not accepted. Structural workflow files exist, but no:

- Windows client menu selection;
- wimboot/WinPE;
- SMB/install source;
- Windows Setup;
- Load Driver;
- VMD/RST proof;
- concurrent/expired-session cleanup;
- install/reboot result;
- physical ASUS result.

### 19.5 Physical ASUS

The user can place the ASUS in network-boot mode when requested. Before that:

- confirm no valuable disk is at risk;
- use the controlled wired topology on en7;
- decide BIOS versus UEFI;
- capture PCAP and console/video;
- start with non-destructive live/installer entry;
- do not run unattended disk actions without a final explicit confirmation.

### 19.6 Secure Boot

Retained evidence is negative:

- current CA-2011-related first-stage path is expired/incompatible;
- OVMF rejected/fell back before an accepted iPXE chain;
- no firmware-compatible first stage has been proven;
- no Q2-SB acceptance exists.

Do not infer Secure Boot from GPT, UEFI loaders, or a signed inner asset.

## 20. Packaging and release status

Implemented:

- Debug and explicit arm64 Release build paths;
- archive tooling;
- local helper installer tooling;
- product-content verifier;
- appcast/notarization scaffolding;
- latest-local-app launcher;
- direct Xcode product validation;
- arm64 fallback when the beta universal lane attempts unsupported x86_64 dependencies.

Open:

- Developer ID Application identity;
- Developer ID Installer identity;
- Team ID;
- notarization;
- staple;
- Gatekeeper verification;
- Sparkle/appcast end-to-end;
- Homebrew cask/formula if desired;
- clean-machine install;
- helper approval/repair/remove;
- upgrade and rollback;
- uninstall;
- no-listener-before-Start;
- explicit Quit cleanup;
- 24-hour soak;
- release notes/matrix/known limitations at final hash.

The current personal ad-hoc helper lane is useful on this Mac. It is not a public distribution lane.

## 21. Xcode 27 beta 5 migration

Authoritative retained builds currently use:

- /Applications/Xcode-27-beta-3.app;
- Xcode 27.0 beta 3;
- retained build identity 27A5218g.

Also installed:

- /Applications/Xcode.app;
- Xcode 26.6.

The user reported downloading Xcode 27 beta 5. During this audit, no beta-5 app, XIP, or DMG was found under Applications, Downloads, Desktop, Documents, or mounted volumes. Therefore beta 5 is **not yet an evidence-qualified toolchain**.

### Beta 5 adoption procedure

1. Locate/download the official Apple beta artifact.
2. Verify source and checksum/signature using Apple’s normal distribution path.
3. Extract to a versioned path such as /Applications/Xcode-27-beta-5.app.
4. Run first launch/setup if required.
5. Record exact Xcode and build versions.
6. Keep beta 3 installed as rollback.
7. Export the beta-5 Apple coding-assistant skills:

~~~sh
/Applications/Xcode-27-beta-5.app/Contents/Developer/usr/bin/xcrun \
  agent skills export --replace-existing \
  ~/Library/Developer/Xcode/CodingAssistant/codex/skills/__xcode
~~~

8. Rediscover skills after export.
9. Regenerate the project with XcodeGen and require a clean deterministic diff.
10. Resolve dependencies.
11. Run direct beta-5 Swift build/tests.
12. Run the canonical arm64 gate.
13. Run Xcode Debug build.
14. Run build-for-testing.
15. Run explicit arm64 Release.
16. Verify production app contents.
17. Run the focused Settings sidebar UI test.
18. Run media, helper identity, management owner, menu publication, and driver focused suites.
19. Build the local helper package and inspect app/helper identifiers/CDHashes.
20. Compare warnings, deprecations, SDK API changes, and behavior with beta 3.
21. Only make beta 5 canonical after all gates pass and a committed toolchain record exists.

Do not use the default xcrun blindly if it resolves an incompatible arm64e tool. Keep using the direct Xcode binary path until beta 5 is proven.

## 22. Skills, MCPs, and tooling for the next tasks

No repository-local PXEase skills currently exist. The runtime skills catalog changes between tasks, so every new planning/Goal task should:

1. inspect the current available skills;
2. map relevant skills to the active slice;
3. read each selected SKILL.md completely;
4. read required linked references;
5. announce the skill use;
6. avoid unrelated plugins;
7. research/install a better supported skill only when it materially helps.

### Relevant available skills

- swift-concurrency-expert;
- swiftui-ui-patterns;
- swiftui-performance-audit;
- swiftui-view-refactor;
- swiftui-liquid-glass, only if a selected design actually uses it;
- ios-debugger-agent;
- macos-spm-app-packaging;
- product-design:index and product-design:audit;
- computer-use:computer-use;
- codex-security:threat-model;
- codex-security:security-diff-scan;
- codex-security:fix-finding;
- codex-security:validation;
- codex-security:propose-security-hardening;
- project-skill-audit;
- orchestrate-batch-refactor;
- review-and-simplify-changes;
- bug-hunt-swarm/review-swarm for bounded read-only parallel audits;
- GitHub skills only for authorized remote/CI work;
- Hugging Face/MLX-related skills only for the optional advisory metadata model.

### Recommended project-local skills to create

- pxease-canonical-gate;
- pxease-helper-lifecycle;
- pxease-pxe-evidence;
- pxease-media-import;
- pxease-ui-regression;
- pxease-release-identity;
- pxease-protocol-migration;
- pxease-brand-migration;
- pxease-windows-driver;
- pxease-unattended;
- pxease-qemu-data-plane;
- pxease-physical-asus-gate.

Each should encode exact commands, evidence paths, pass/fail language, cleanup, and non-claims.

### MCP/tool research priorities

Research current supported options, preferring primary/official sources:

- XcodeBuildMCP or equivalent current Xcode 27 build/test/xcresult tooling;
- Apple-exported Xcode skills from beta 5;
- native macOS computer-use/Accessibility tooling;
- codesign, notary, package, launchd, and SMAppService inspection tooling;
- QEMU orchestration and deterministic serial/monitor control;
- PCAP/BPF evidence capture with correct administrator workflow;
- GitHub CI for arm64/self-hosted Mac gates if authorized;
- Swift package/API documentation tools;
- local MLX/Core ML only for optional advisory metadata.

The recommended-but-uninstalled business plugins listed in the runtime—Airtable, Apollo, Asana, Slack, Stripe, and similar—do not solve the native PXEase engineering problem. Do not install them merely to inflate tool count.

### Security skill routing

Use a threat model before:

- source-in-place serving;
- custom recipe authoring;
- driver extraction/injection;
- unattended secret handling;
- bundle-ID/helper migration;
- signed distribution;
- remote administration;
- model downloads/execution.

Run security diff scan and finding remediation on each security-sensitive slice, then validation.

## 23. Subagent and parallel-task ledger

The following contributions are consolidated from this chat. Unless noted, these agents performed read-only reviews; production edits were integrated by the main task or another explicitly reported implementation slice.

### Integration and Settings

- **integration_audit**
  - verified remote/backup integrity;
  - identified UI-test source-scope compile failure;
  - identified the ambiguous NSApp Settings action;
  - found insufficient focused test coverage;
  - found Network layout and stale-health gaps;
  - identified dead/no-op code.
- **settings_scope_audit**
  - designed the Settings-local NSSplitViewController capture;
  - specified native animation and local fallback;
  - designed singleton/tab/reopen/main-panel-isolation coverage;
  - clarified label versus identifier queries and traffic-light geometry.
- **focused Settings/UI exploration**
  - confirmed a stale Dock/source copy caused one apparent regression;
  - was stopped before an independent committed slice;
  - should not be credited with a separate production change.

### Readiness, integration, and docs

- **stage_readiness**
  - produced the Stages 2–8 evidence matrix;
  - separated locally achievable work from physical/admin/signing blockers;
  - found the collapsed Network rail/wide-layout transition;
  - designed the focused UI regression;
  - reviewed test efficiency.
- **docs_readiness_review**
  - corrected false Settings evidence claims;
  - corrected test counts;
  - removed Stage 2–5 overclaims;
  - made the August handoff authoritative;
  - corrected arm64/universal archive claims;
  - aligned helper, telemetry, product name, Secure Boot, matrix, and accessibility wording;
  - identified current docs drift.
- **harness_review**
  - reviewed the Xcode 27 UI-runner workaround;
  - confirmed it did not alter shipping app security;
  - distinguished runner stalls from product failures;
  - refined Network UI-test scoping/waits;
  - avoided broad interruption monitors.

### Truth and publication

- **stale_truth_plan**
  - mapped raw-phase truth leaks;
  - implemented/reviewed age-aware shell status across toggle, inspector, onboarding, Overview, and Network;
  - expanded focused tests;
  - found stale telemetry presentation gaps.
- **stage5_menu_truth**
  - discovered desired profiles could diverge from the active client menu;
  - found Windows/local-ready mismatch;
  - found capacity and demotion replacement gaps;
  - designed family qualification and route-revocation tests.
- **stage5_evidence_model**
  - proved current compatibility evidence cannot safely unlock Ubuntu;
  - specified exact evidence bindings and revocation;
  - recommended keeping Ubuntu blocked.
- **stage5_active_projection**
  - designed the immutable active-menu DTO/manifest;
  - specified schema 3 with legacy schema-2 reading;
  - designed mismatch and empty-generation behavior.

### Catalog/source work

- **stage4_source_order**
  - audited source ordering and upsert/reconciliation behavior;
  - identified stale revision and failure-state concerns;
  - recommended protocol 17 boundary;
  - reviewed later Stage-5 projection reuse/default issues.
- **stage4_followup_review**
  - started an independent follow-up but was interrupted;
  - produced no independent final change.

### Helper/security/VM

- **stage7_identity_audit**
  - established that no safe “same ad-hoc signer” concept exists;
  - specified exact CDHash pair identity;
  - separated Developer ID and local modes;
  - identified fixed-path/root-owned requirements;
  - documented upgrade/rollback implications and local certificate alternative.
- **identity web lookup**
  - confirmed the no-Team-ID boundary;
  - later web lookup failed;
  - made no changes.
- **supplemental live Debug auditor**
  - exercised every main destination;
  - confirmed disabled/non-green helper-unavailable state;
  - round-tripped Network rail/inspector;
  - verified Settings tab toggle;
  - added the Live Debug UI audit;
  - reran the arm64 gate and exact Windows test.
- **VM evidence work**
  - stopped QEMU/HTTP cleanly after no marker/reboot;
  - performed negative disk-only boot;
  - retained a strict transport-only non-claim.

### Current handoff agents

- **history_protocols**
  - audited roughly 160 commits;
  - assembled the schema/protocol and completed-work ledger;
  - classified failed/superseded paths;
  - made no edits.
- **stages_evidence**
  - audited phase status, canonical gates, installed helper, Xcode state, evidence roots, and blockers;
  - made no edits.
- **ui_branding_audit**
  - audited UI completion, current defects, Settings toggle, rebrand boundary, performance risks, and screenshot inventory;
  - made no edits.

## 24. Evidence and screenshot index

### 24.1 Core committed ledgers

- [PXEase master handoff](PXEASE_MASTER_HANDOFF_2026-08-09.md)
- [iVentoy-killer plan](product/IVENTOY_KILLER_IMPLEMENTATION_PLAN.md)
- [Known limitations](KNOWN_LIMITATIONS_2026-08-09.md)
- [Supported image matrix](SUPPORTED_IMAGE_MATRIX_2026-08-09.md)
- [Release notes](RELEASE_NOTES_2026-08-09.md)
- [User request register](validation/USER_REQUEST_REGISTER_2026-08-09.md)
- [Canonical arm64 gate](validation/ARM64_CANONICAL_GATE_2026-08-10.md)

There are approximately 69 committed validation Markdown files. The July S2–S13 files are valuable software-foundation history, but their phase labels must not be confused with current VM/physical/release completion.

### 24.2 Tracked screenshot evidence

- [S5 Boot Profiles empty](validation/evidence/S5_BOOT_PROFILES_EMPTY_2026-07-29.jpg)
- [S6 Image Library empty](validation/evidence/S6_IMAGE_LIBRARY_EMPTY_2026-07-29.jpg)
- [S6 Library organization Settings](validation/evidence/S6_LIBRARY_ORGANIZATION_SETTINGS_2026-07-29.jpg)
- [S7 Recipe Pack Settings](validation/evidence/S7_RECIPE_PACK_SETTINGS_2026-07-29.jpg)

### 24.3 Current local ignored UI evidence

These links work on Terry’s Mac but are under ignored build output and can disappear:

- [.build/ui-audit-20260802](../.build/ui-audit-20260802)
- [.build/ui-audit-20260809](../.build/ui-audit-20260809)
- [.build/ui-audit-image-locations-current](../.build/ui-audit-image-locations-current)
- [.build/validation](../.build/validation)

Notable local PXEase images:

- [Network reference viewport](../.build/validation/PXEaseNetwork-reference-viewport-current.jpeg)
- [Network reference comparison](../.build/validation/PXEaseNetwork-reference-vs-current.png)
- [Network navy comparison](../.build/validation/PXEaseNetwork-reference-vs-wide-navy-final.png)
- [Network wide](../.build/validation/PXEaseNetwork-wide-current.jpeg)
- [Network wide navy](../.build/validation/PXEaseNetwork-wide-navy-final.png)
- [Settings aligned sidebar](../.build/validation/PXEaseSettings-aligned-sidebar-final.jpeg)
- [Settings native toggle](../.build/validation/PXEaseSettings-native-toggle-final.jpeg)
- [Centered sidebar brand](../.build/validation/PXEaseSidebar-centered-brand.jpeg)

The UI audit folder includes:

- onboarding/router safety;
- every main route;
- Settings pages;
- live control room;
- light/dark variants;
- manually exercised accessibility variants.

Before a clean build erases them, copy only accepted final captures into a committed Docs/validation/evidence directory with a manifest.

### 24.4 External UI collections

- [2026-07-26 before set](/Users/terry/Documents/PXE-ui-artifacts-20260726/before)
- [2026-07-26 after matrix](/Users/terry/Documents/PXE-ui-artifacts-20260726/after)
- [Recovered visual baseline](/Users/terry/Documents/PXE-shared-context-20260726/visual-baseline)
- [S12 production UI audit](/Users/terry/Documents/PXE-Evidence/2026-08-01/s12-production-ui-audit-20260801T220052Z)

### 24.5 Useful Desktop screenshots

- [Management-owner admin alert](</Users/terry/Desktop/Screenshot 2026-08-09 at 14.42.33.png>)
- [Expired authorization proof](</Users/terry/Desktop/Screenshot 2026-08-09 at 15.00.11.png>)
- [dnsmasq/crash state](</Users/terry/Desktop/Screenshot 2026-08-09 at 15.15.55.png>)
- [dnsmasq diagnostic crop](</Users/terry/Desktop/Screenshot 2026-08-09 at 15.15.59.png>)
- [Helper-disconnected inspector](</Users/terry/Desktop/Screenshot 2026-08-09 at 15.16.05.png>)
- [Old app path and dnsmasq lease ENOENT](</Users/terry/Desktop/Screenshot 2026-08-09 at 15.24.57.png>)
- [Router-safety onboarding](</Users/terry/Desktop/Screenshot 2026-08-09 at 15.36.28.png>)
- [Library-source uniqueness failure](</Users/terry/Desktop/Screenshot 2026-08-09 at 15.38.00.png>)
- [ISO Folders showing discovered media](</Users/terry/Desktop/Screenshot 2026-08-09 at 15.40.23.png>)

The temporary screenshots named “Screenshot 2026-08-09 at 15.41.35.png” and “15.43.44.png” came from temporary NSIRD paths and are no longer durable.

The many “PXEase Appshot 2026-08-09/10…” images embedded in this chat are valuable conversation evidence, including:

- management owner Not Established and Established;
- dnsmasq error;
- ISO catalog revision conflict;
- TFTP permission error;
- Network Online;
- Diagnostics 10/10 and self-owned-listener false failures;
- Image Library Windows 10/11 normalization;
- Recipe Packs placeholder limitations;
- Settings sidebar toggle;
- helper disconnected versus locally available read-only controls.

They were not all found as standalone filesystem files. Do not invent links. Export them deliberately if they are needed in the final evidence archive.

### 24.6 VM and Secure Boot images

- [Ubuntu unattended VM working directory](../.build/vm/ubuntu-autoinstall-q1-20260809)
- [Secure Boot engineering evidence](/Users/terry/Documents/PXE-Evidence/2026-07-29/S10-engineering-ipxe-2.0.0)
- [Q0 user-net screenshots](/Users/terry/Documents/PXE-Evidence/2026-08-02/q0-usernet-product-data-plane-20260802T114500Z/screenshots)

### 24.7 Evidence roots

- [Current Q0](/Users/terry/Documents/PXE-Evidence/2026-08-10/q0-vm-readiness-current-aacb4ed)
- [vmnet attempt](/Users/terry/Documents/PXE-Evidence/2026-08-09/q0-vmnet-attempt-final)
- [Phase-0/BPF attempt](/Users/terry/Documents/PXE-Evidence/2026-08-09/phase0-run-20260809T071000Z)
- [Q2 scaffold](/Users/terry/Documents/PXE-Evidence/2026-08-09/q2-run-20260809T071200Z)
- [Real Ubuntu local pipeline](/Users/terry/Documents/PXE-Evidence/2026-08-02/real-ubuntu-pipeline-20260802T110500Z)

The external evidence store contains dozens of run roots and hundreds of files. Preserve the distinction between local pipeline evidence and client evidence.

### 24.8 Relevant XCResult bundles

Do not bulk-claim the roughly 84 result bundles as passes. Accepted/relevant examples:

- [Settings current tip](../.build/validation/settings-current-tip-dbf592b.xcresult)
- [Settings native final](../.build/validation/settings-toolbar-native-final-20260809.xcresult)
- [Settings batch focused](../.build/validation/settings-native-batch-focused-pass-20260809.xcresult)
- [Settings isolated pass 5](../.build/validation/settings-isolated-focused-pass5.xcresult)
- [Devices stability](../.build/ui-audit-20260809/DevicesStability-final3.xcresult)
- [Main window identity](../.build/ui-audit-20260809/MainWindowIdentity-final2.xcresult)
- [Inspector presentation](../.build/ui-audit-20260809/InspectorPresentation-final2.xcresult)

Some family-qualification docs reference /tmp result bundles that no longer exist. Their committed ledgers/logs remain, but future accepted results must be copied to a durable evidence root.

## 25. Ordered remaining delivery slices

Every slice should end with focused tests, the canonical arm64 gate, documentation/evidence, a clean commit, and push. Do not begin a later slice with a broken schema or partially committed invariant.

### Slice A — reconcile truth and current docs

- update Architecture schema 12 claim to 16;
- reconcile installed package/helper state;
- reconcile current 667-test gate;
- preserve historical ledgers;
- retain this handoff;
- final-tip fresh-clone baseline.

### Slice B — Xcode 27 beta 5 qualification

- locate/install/export skills;
- run the procedure in section 21;
- fix only proven SDK/toolchain issues;
- retain beta 3 rollback.

### Slice C — immediate UI truth defects

- real recipe limitation text;
- technical-ID disclosure;
- helper-disconnected explanation;
- folder Done/Apply/Cancel truth;
- search/inspector viewport regression;
- current installed-product Settings toggle regression.

### Slice D — visible PXEase brand

- output/app/executable/release artifact names;
- normal user-facing paths/copy;
- raw error translation;
- no internal ID migration yet;
- focused product-name/package/content tests.

### Slice E — ProductBrandMigration protocol

- state/bundle/helper/receipt/Bonjour/recipe aliases;
- old/new pair rejection;
- rollback;
- likely protocol v20 only if required;
- installed migration evidence.

### Slice F — source-in-place media

- SourceLease and OnDemandMediaCache threat model;
- backend implementation;
- mount/cache/cleanup/replay;
- offline/change revocation;
- storage UX;
- large ISO space evidence.

### Slice G — folder reconciler and import UX

- durable events;
- sleep/wake;
- progress/cancel over XPC if needed;
- move/rename scale;
- staged or immediate-save UI contract;
- populated/missing/offline tests.

### Slice H — metadata and Action Required editor

- deterministic parsers;
- suggestion provenance;
- safe family/firmware/recipe draft editor;
- no unlock;
- optional local-model experiment only after deterministic baseline.

### Slice I — qualification evidence

- QualificationEvidenceRecord;
- daemon authority;
- exact artifact/topology/result binding;
- revocation;
- Studio projection;
- no family unlock without accepted evidence.

### Slice J — Ubuntu manual Q0/Q1

- real PXEase data-plane QEMU;
- a terminal-visible operator launcher with serial/monitor output so Terry can watch the connection and boot;
- BIOS/UEFI;
- PCAP/serial;
- live/installer entry;
- cleanup;
- accepted evidence record;
- unlock only the exact qualified path.

### Slice K — Ubuntu unattended

- typed NoCloud/autoinstall bundle;
- secrets/redaction;
- marker/reboot;
- recovery;
- manual/unattended toggle;
- Q1 accepted run.

### Slice L — Windows session Q2

- wimboot/WinPE;
- session-scoped SMB/install source;
- admission/expiry/concurrency;
- cleanup;
- Setup entry;
- accepted evidence.

### Slice M — drivers

- safe extraction;
- exact source authority;
- Setup-available folder;
- injection;
- rollback;
- VMD/RST VM and physical evidence.

### Slice N — Windows unattended

- typed unattend;
- local account/privacy options;
- explicit requirement bypasses;
- immutable/redacted assets;
- terminal outcome.

### Slice O — custom recipe and custom boot

- bounded editor;
- local trust/signing;
- fixtures;
- activation/rollback;
- exact evidence qualification.

### Slice P — Secure Boot

- supported signed first stage;
- key/certificate provenance;
- OVMF acceptance;
- physical firmware acceptance;
- revocation/expiry.

### Slice Q — physical ASUS

- safe topology;
- BIOS/UEFI;
- non-destructive first outcome;
- Windows/Linux paths as declared;
- PCAP/video;
- cleanup.

### Slice R — helper lifecycle and public packaging

- current personal lane replacement/rollback/uninstall;
- clean-Mac;
- SMAppService decision;
- Developer ID/notarization if credentials available;
- Homebrew decision;
- upgrade/rollback.

### Slice S — final UI and performance

- card/recipe redesign;
- full accessibility matrix;
- keyboard/VoiceOver;
- localization;
- Instruments;
- large-library/performance fixes;
- final screenshots.

### Slice T — soak and final audit

- 24-hour soak;
- sleep/wake/network changes/crash/reboot;
- final-tip fresh clone;
- Release;
- content/signature/package verification;
- docs/matrix/limitations/release notes;
- clean synchronized master;
- evidence-based R0 decision.

### Slice U — X0 competitive expansion

Only after R0 or an explicit re-prioritization:

- IA32 and ARM64 UEFI;
- direct ISO HTTP/range/cache where technically valid;
- NFS/iSCSI;
- client inventory/groups/policies;
- menu passwords;
- full unattended adapters;
- signed injection;
- client log upload;
- remote administration;
- menu themes;
- other iVentoy-competitive work.

## 26. External blockers and user participation

Continue every independent lane before asking Terry. User participation is genuinely needed for:

- administrator approval/password during helper/package lifecycle;
- Developer ID/notarization credentials through Keychain;
- selecting/confirming a final design direction if the visual language materially changes;
- putting the ASUS into BIOS/UEFI PXE mode;
- confirming no valuable disk is at risk;
- connecting the controlled wired topology;
- allowing PCAP/BPF/privileged bridge capture;
- confirming unattended destructive disk actions;
- allowing the 24-hour soak to remain running;
- licensing/providing missing media.

The user has broadly authorized software downloads, VM creation, tool installation, document access, and local computer use. That authorization does not justify destructive disk operations, publishing secrets, bypassing macOS security, or making unsupported product claims.

## 27. Documentation drift to fix

- [Architecture](Architecture.md) still mentions catalog schema 12; current schema is 16.
- Some docs say package 16 is installed; current receipt/installed pair should be freshly recorded.
- Some docs retain old 583/584-era test counts; current canonical source gate is 667.
- Current app display copy says PXEase, but app/output/identifier/state paths retain PXE Studio/pxestudio.
- Final-tip fresh-clone evidence is not at abe3c5a.
- /tmp XCResult references are not durable.
- Accessibility variants were manually exercised but did not retain complete before/during/after system-settings output.
- Historical S2–S13 gates must be labeled software-foundation history rather than present client qualification.
- Q2 completion-manifest wording must always say scaffold/workflow completeness.

## 28. Evidence-based definition of done

Do not claim the project complete until:

- the chosen product scope is explicit;
- every accepted image family has exact qualification evidence;
- manual and automated claims match real terminal outcomes;
- Q0/Q1/Q2 requirements are satisfied or explicitly de-scoped in a new signed-off plan;
- ASUS physical gates are satisfied or explicitly removed from product claims;
- Secure Boot is either proven or remains visibly Unsupported;
- source-in-place/reference behavior is safe and documented;
- Windows driver and unattended claims have real outcomes;
- helper lifecycle passes install, repair, replace, rollback, stop, remove, uninstall, and cleanup;
- public signing/notarization passes if public distribution is claimed;
- final installed UI passes the acceptance matrix;
- performance has Instruments evidence;
- 24-hour soak passes;
- final fresh clone passes the canonical gate and Release verification;
- production-content guard passes;
- supported-image matrix, known limitations, security, architecture, release notes, and evidence all agree;
- master is clean, committed, and synchronized;
- no false-green, false-Ready, false-Secure-Boot, false-unattended, or false-client-menu claim remains.

## 29. Prompt for the next planning chat

Copy this into a new chat and attach this document:

~~~text
You are preparing the new canonical completion plan for PXEase in
/Users/terry/Documents/PXE.

Read Docs/PXEASE_COMPLETE_PROJECT_STATUS_AND_NEXT_CHAT_HANDOFF_2026-08-11.md
completely, then read the live copies of:

- Docs/PXEASE_MASTER_HANDOFF_2026-08-09.md
- Docs/product/IVENTOY_KILLER_IMPLEMENTATION_PLAN.md
- Docs/MASTER_PLAN_PXE_STUDIO_2026-07-29.md
- Docs/NEXT_CHAT_PROMPT_2026-07-29.md
- Docs/KNOWN_LIMITATIONS_2026-08-09.md
- Docs/SUPPORTED_IMAGE_MATRIX_2026-08-09.md
- Docs/validation/USER_REQUEST_REGISTER_2026-08-09.md
- README.md
- Docs/Architecture.md
- Docs/Security.md
- Docs/Development.md

Inspect the live source, tests, Git history, installed helper state, available
skills, current Xcode installations, and retained evidence. Treat the 11 August
handoff and live source/evidence as authoritative over old phase labels.

Write one new evidence-bound canonical plan that:

1. preserves all completed work;
2. fixes current doc drift;
3. qualifies Xcode 27 beta 5 without discarding beta 3;
4. completes the PXEase visible and compatibility-safe internal rebrand;
5. implements source-in-place/on-demand media safely;
6. implements qualification evidence before unlocking any OS family;
7. completes Q0/Q1/Q2, ASUS, Windows drivers, unattended installs, Secure Boot,
   helper lifecycle, signed distribution, UI/accessibility/performance, soak,
   and final audit;
8. includes every protocol/schema migration, tests, rollback, evidence artifact,
   and user intervention;
9. keeps all unsupported claims fail closed;
10. orders slices so no later slice starts on a broken schema or partial invariant.

Research current official/primary sources and better supported Swift/Xcode,
XcodeBuildMCP, computer-use, QEMU/evidence, code-signing, security, and local-ML
skills/MCPs. Install or create a skill only when it materially improves this
native macOS project. Do not use unrelated web/business plugins.

Do not implement code in the planning chat. Produce the complete plan, updated
Goal Mode objective, exact first task prompt, and file/skill/tool preflight.
Do not claim R0 or X0 complete.
~~~

## 30. Suggested Goal Mode objective after the new plan exists

The new planning chat should refine this against the final plan:

~~~text
Complete PXEase from the current clean master and retained 11 August 2026
evidence through every remaining canonical local, UI, media, qualification,
VM, physical, helper, packaging, and final-audit gate. Preserve the completed
control-plane, catalog, publication, helper, and UI work. Finish the
compatibility-safe PXEase rebrand; source-in-place media leases and bounded
caches; deterministic metadata and Action Required editing; qualification
evidence; Q0/Q1/Q2; Ubuntu and Windows manual/unattended paths; Windows
RST/VMD driver availability and injection; custom recipe/boot authoring;
Secure Boot; physical ASUS evidence; helper lifecycle; signed distribution
where credentials permit; accessibility, performance, localization, soak,
and final clean-clone audit.

Never mark progress, tests alone, a generated menu, a running helper, a smoke
workflow, or a UI prototype as completion. Keep unsupported families,
automation, Secure Boot, and client publication fail closed until exact
generation-bound evidence is retained. Continue across automatic turns and
compactions, work on independent lanes while an external gate is waiting,
preserve all user changes, and request Terry only for genuinely necessary
administrator, credential, physical-device, destructive-action, or final
visual-selection steps.

Completion requires the evidence-based definition of done in
Docs/PXEASE_COMPLETE_PROJECT_STATUS_AND_NEXT_CHAT_HANDOFF_2026-08-11.md,
the new canonical plan, clean committed and pushed master, and a usable final
installed PXEase application.
~~~

## 31. Exact startup checklist for the later Goal Mode task

1. Read the new canonical plan completely.
2. Read this handoff completely.
3. Inspect Git status/HEAD/origin.
4. Verify no unrelated user changes.
5. Inspect current Goal Mode objective/status.
6. Inventory installed Xcode versions, including beta 5.
7. Inventory/export current Apple Xcode skills.
8. Read every selected SKILL.md.
9. Inspect installed app/helper/receipt/pair/launchd/listeners.
10. Verify current canonical gate evidence.
11. Create a fresh validation root.
12. Start with the first bounded plan slice.
13. End each slice with focused tests, canonical gate, evidence, docs, clean commit, and push.
14. Never leave a partially migrated schema or helper identity.
15. Keep external/physical blockers explicit and continue independent work.

## 32. Key source-change index

Git remains the complete audit trail. This table indexes the principal milestones discussed in this handoff:

| Commit | Principal change |
|---|---|
| c9eaf631 | macOS 27 hybrid ISO mounting replacement |
| 61170fb | attachment filtering and association hardening |
| 4b6e435 | major PXEase product/UI integration |
| 2071a25 | passive inline library failure presentation |
| 62585d2 | macOS 27 navigation stabilization |
| bdda748 | Settings-local sidebar split-controller bridge |
| 866693e | Network compact/wide policy regression work |
| 4244027 | stale-status truth integration and tests |
| dc4fb57 | stale-evidence/source-order integration |
| 7e4e5f4 | source-order follow-up |
| 127594d | source-order integration checkpoint |
| f7122e3 | protocol 17 ordered-source/upsert boundary |
| 0d0ac3d | protocol 18 Windows Q2 publication block |
| 23f88dc | protocol 19 Ubuntu Q0/Q1 block and Settings toolbar refinement |
| 5254f73 | remaining OS families fail closed |
| 5bd056a | boot manifest schema 3 immutable menu metadata |
| c468f68 | ServiceSnapshot schema 3, active menu, batch progress/cancellation |
| 8e317d5 | catalog schema 14 partition-layout fact |
| 0036ff1 | partition metadata repair |
| 31ee2c6 | catalog schema 15 observed firmware loaders |
| 20385cb | catalog schema 16 driver-source records |
| 38a7c07 | read-only Windows driver-source Settings UI |
| 35b8830 | multiple folder/helper runtime/interactive authorization integration |
| 9dd372b | batch ISO import and singleton Settings toolbar follow-up |
| a0c2f0c | recursive batch derivative discovery |
| 8b80a1b | bounded concurrent import revision rebase |
| fed8f74 | ISO source include/exclude pattern editor |
| de8eed5 | image-location review/preparation inspector entry |
| 30f0b42, 0f1ffd7 | mounted Windows identity projection foundations |
| 3036872, 648a95d | Windows 10/11 identity corrections |
| 8e91ea2, 6e87b24 | later Windows normalization hardening |
| b26339d, 1a19c00, 8f4d7bc | derivative metadata truth refinements |
| 330c2e7 | Ubuntu 22.04.5 exact artifact |
| a22772e | official Debian and Arch catalog |
| 83c5131 | bounded Debian mirror redirect |
| 363b788 | active-generation health propagation |
| f69c088 | disabled drafts for Action Required media |
| 2f659fb | draft-only BIOS/UEFI intent |
| 883b703 | firmware-specific next-menu preview |
| f4b8b5b | durable publication retry receipt |
| 8cb6295 | demotion replacement, empty generation, old-route revocation |
| 8a4667a | exact local ad-hoc XPC peer identity |
| 9b1a5f3 | helper registration-readiness clarification |
| 8c7c7a2 | activation failure and legacy package contract |
| a9a1793 | installer-managed helper lifecycle UI |
| bfb2cec | idempotent XPC resume/invalidate |
| b0db2b0 | Debug launcher guard with installed helper |
| b1cf2e9 | dnsmasq lease-parent provisioning |
| d40f7aa | diagnostics recognize owned listeners |
| 51e2de1 | bounded read-only Windows driver inventory |
| 3c8d1e6 | architecture/HWID driver selection plan |
| e4dd4b7 | driver safety and partial-coverage blocking |
| e1469b8, e5bb218 | search/toolbar overlap corrections |
| b2e0d71 | bundled Recipe Packs browser |
| bc271d7 | explicit arm64 archive fallback |
| 05d8181 | latest-local-app launcher |
| 2fc95d2 | direct-Xcode product validation and latest source tip |
| daedefc, abe3c5a | final launcher/canonical-gate documentation checkpoints |

To inspect the complete range rather than this milestone index:

~~~sh
cd /Users/terry/Documents/PXE
git log --reverse --stat c9eaf631^..abe3c5a
git log --reverse --oneline c9eaf631^..abe3c5a
~~~

<details>
<summary>Complete audited 160-commit ledger</summary>

- c9eaf63 — Fix macOS 27 hybrid ISO inspection
- 62585d2 — Fix macOS 27 navigation stability
- 2071a25 — Keep passive library failures inline
- 4b6e435 — Update project implementation
- bdda748 — Fix Settings sidebar toggle scope and coverage
- 61170fb — Harden ISO attachment filtering and validation
- 1239cbe — Document PXEase validation checkpoint
- 4244027 — Harden stale shell status and compact layouts
- 866693e — Strengthen Network UI assertions
- 3e2b61a — Record final pushed validation hash
- dc4fb57 — Make stale telemetry and source order explicit
- 7e4e5f4 — Persist and present library source order
- 127594d — Add source-order migration coverage
- 481cc7b — Record final validation revision
- f7122e3 — Harden ordered library source integration
- b5f0128 — Record final fresh-clone verification
- 0d0ac3d — Fail closed for unqualified Windows client menus
- 23f88dc — Fail closed for Ubuntu menus and fix Settings toolbar
- 8a4667a — Implement bounded local helper identity lane
- de9cb75 — Record local helper installation verification
- 9b1a5f3 — Clarify notarization-gated helper readiness
- cf008d8 — Record current local helper package preflight
- 227fd88 — Record local helper package installation preflight
- 8c7c7a2 — Fail closed when helper registration does not activate
- a9a1793 — Document installer-managed local helper lifecycle
- 2f17ee4 — Record package 7 helper activation evidence
- bfb2cec — Harden XPC client lifecycle and record validation
- b0db2b0 — Guard debug launcher when local helper is installed
- 8534637 — Record final fresh-clone validation
- 35b8830 — Improve ISO source import workflow and local helper runtime
- 9dd372b — Fix native Settings toggle and batch ISO import
- 7046c75 — Align release note gate evidence
- 363b788 — Propagate active boot generation health
- 5bd056a — Bind immutable client menu metadata
- c468f68 — Improve ISO metadata, batch import progress, and active menu truth
- 2698885 — Record final metadata import gate
- e67373b — Record arm64 archive and helper package preflight
- bf28256 — Record fresh clone arm64 gate
- a435603 — Record focused download and source gates
- bc5bf61 — Record helper lifecycle focused gate
- c24a564 — Document current PXEase implementation status
- 2158c43 — Align validation ledger with final arm64 gate
- 30f0b42 — Expose validated Windows media metadata in Image Library
- a7c213b — Record validated metadata gate in product ledgers
- aacd631 — Record final iVentoy alignment gate
- eb39806 — Align ledgers with pushed documentation tip
- c607fc0 — Cover pure Windows menu qualification
- bc2f3f3 — Record pure menu qualification gate
- d46c5bf — Align current tip references
- d406341 — Keep evidence references source-bound
- a0c2f0c — Improve derivative ISO metadata and batch drops
- b1dee18 — Record derivative metadata and batch import gate
- 6ca2c48 — Document reproducible fresh-clone arm64 gate
- e1469b8 — Keep image search clear of workspace dock
- 6ce5ad9 — Record image-library search gate
- b2e0d71 — Expose bundled recipe catalog in Settings
- 45b9fe8 — Record recipe browser arm64 gate
- f69c088 — Allow disabled drafts for action-required images
- eba5a01 — Document action-required profile draft checkpoint
- 8e317d5 — Persist bounded ISO partition layout metadata
- 4ae0f69 — Record partition metadata validation checkpoint
- e5bb218 — Keep wide image search clear of toolbar dock
- 2f659fb — Allow firmware intent in disabled image drafts
- 0f1ffd7 — Decode UTF-16 Windows build metadata
- b26339d — Show CachyOS Arch derivative metadata
- bdcab82 — Record CachyOS metadata gate evidence
- 43b1971 — Record package 15 dnsmasq lease fix preflight
- c90daba — Record package 15 installation result
- 3036872 — Improve mounted Windows metadata identity
- db0c559 — Record package16 and Q0 readiness evidence
- ee36633 — Record current arm64 release and Stage 5 reruns
- 8542d21 — Record verified Ubuntu Q0 emulator refresh
- 330c2e7 — Add verified older Ubuntu download artifact
- a85f953 — Record current arm64 release build
- 589d9a7 — Align authoritative handoff with current checkpoint
- f7665d4 — Update handoff checkpoint hash
- 02d32c9 — Avoid self-referential handoff hash
- d08fe02 — Record current arm64 and emulator gate
- 059f0f6 — Record installed package 16 helper lane
- d66bda4 — Align active menu limitation with implementation
- 188d66a — Record arm64 release build evidence
- ec47363 — Record final fresh-clone arm64 gate
- 648a95d — Preserve Windows 11 identity when mounted metadata is sparse
- 0d4ccec — Record Windows metadata slice and current gate
- 0bce3b1 — Align validation ledger with synchronized tip
- 8b80a1b — Rebase ISO imports across concurrent catalog writes
- 89831b6 — Document concurrent import rebase gate
- 44a23c8 — Record final fresh-clone arm64 gate
- 7bc2815 — Clarify source and documentation checkpoints
- b1cf2e9 — Provision the managed dnsmasq lease directory
- b4adeb8 — Align plan status with the dnsmasq gate
- 8eb7738 — Record the current Settings regression rerun
- e1678f1 — Record the current local helper preflight
- 26f59c6 — Record bounded Ubuntu Q0 firmware probe
- 4d2bdd7 — Align current gate and Q0 evidence docs
- e72cf76 — Record vmnet privilege boundary
- ca533bd — Record synchronized arm64 release verification
- 3fae00f — Avoid stale moving checkpoint hash in docs
- 0ec1d05 — Record fresh current arm64 canonical gate
- cc82316 — Keep device telemetry stale-aware
- c879943 — Record current Stage 4 and 5 gate evidence
- 7da36e2 — Record current release and UI runner evidence
- d6f79c5 — Clarify release evidence source tip
- bc271d7 — Make local archive fallback arm64-safe
- 33d8c85 — docs: record local helper package 18 preflight
- f8c5b03 — docs: record synchronized arm64 gate
- a22772e — feat: expand official download provider catalog
- 83c5131 — fix: bound Debian provider mirror redirect
- f4b8b5b — feat: durably retry catalog boot publication
- 6e3e0a2 — fix: keep inspector health evidence freshness-aware
- 8cb6295 — fix: revoke routes for demoted boot profiles
- d5a77bc — fix: keep menu bar telemetry freshness-aware
- 4c9a7bb — cleanup: remove unused raw work-count presenters
- 5fbe383 — docs: record current arm64 gate
- 0c69de1 — docs: record release and identity evidence
- 1434893 — docs: record exact current arm64 gate
- 8e8203e — docs: distinguish validated source tip
- 620f0b2 — docs: record local helper package 19 preflight
- aacb4ed — docs: avoid stale gate tip wording
- b822002 — docs: retain current-tip arm64 gate
- 9b282c5 — docs: retain current Q0 VM readiness smoke
- 05d8181 — chore: add latest local app launcher
- dbf592b — docs: record local build launcher
- 39275db — docs: retain current Settings regression pass
- 84beb74 — docs: retain current fresh-clone arm64 gate
- cc990b0 — docs: retain exact pushed-tip canonical gate
- a21a8cb — docs: retain Q0 VM continuation boundary
- 90384c8 — docs: retain exact a21a8cb fresh-clone gate
- 8e91ea2 — fix: preserve authoritative Windows import identity
- 6d4fb8f — docs: retain exact 8e91ea2 fresh-clone gate
- 6e87b24 — fix: reconcile persisted Windows identity
- 3c7ff12 — docs: retain exact 6e87b24 fresh clone gate
- f9ea576 — docs: retain arm64 release artifact gate
- cad9ca2 — docs: record release content verification
- b4feb55 — docs: retain current q0 vm smoke boundary
- 5254f73 — fix: fail closed for unqualified client menu families
- 9ad1114 — docs: retain arm64 release qualification evidence
- ba404eb — docs: align implementation checkpoint status
- 2baf735 — docs: record local helper package repair
- d40f7aa — fix diagnostics self-owned listener reporting
- 0036ff1 — repair legacy ISO partition metadata
- 883b703 — fix firmware-specific boot menu preview
- de8eed5 — expose referenced image preparation from inspector
- fed8f74 — expose ISO source pattern controls
- 1a19c00 — expose derivative metadata without readiness claims
- 8f4d7bc — repair persisted derivative metadata on catalog load
- 31ee2c6 — record observed firmware loaders separately from readiness
- 3d2e1fe — align product ledger with observed firmware gate
- 90e7f25 — record advisory firmware and driver boundaries
- 51e2de1 — add bounded Windows driver inventory
- 3c8d1e6 — add safe Windows driver selection planning
- e4dd4b7 — tighten Windows driver selection safety
- 57e53e5 — clarify helper connection startup state
- 20385cb — persist owner-gated Windows driver source records
- 38a7c07 — add read-only Windows driver source review
- 19d1d0b — record arm64 release and publication evidence
- f622435 — record final arm64 canonical gate
- 2fc95d2 — open the newest direct Xcode product
- daedefc — record launcher arm64 gate
- abe3c5a — refresh canonical gate count

</details>

## 33. Final status sentence

PXEase is a large, well-tested, partially live native macOS PXE product with a proven local control-plane and personal helper lane, but it is not yet a qualified end-to-end PXE installer platform or finished release. The next programme must convert its fail-closed foundations into generation-bound client evidence, complete the compatibility-safe brand and media contracts, finish the UI and lifecycle acceptance, and only then decide R0 and X0.
