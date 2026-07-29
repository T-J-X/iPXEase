# PXE Studio — Master Completion Plan

> **Historical plan:** superseded on 2026-07-29 by
> [`MASTER_PLAN_PXE_STUDIO_2026-07-29.md`](MASTER_PLAN_PXE_STUDIO_2026-07-29.md).
> Preserve this file for provenance; do not use its baseline, phase ledger, or
> completion claims as current state.

Status: historical execution plan

Plan date: 2026-07-28

Integrated baseline: master at eff139c44a8f948b5a0f190fe6dfc15d2f102fff

Product: native macOS SwiftUI PXE appliance and control plane

Release principle: prove every claim with backend evidence and boot-test evidence

This document is the source of truth for finishing PXE Studio. It supersedes the
implementation status and sequencing in older handoff documents. Those documents
remain useful as historical design and research records, but their branch names,
baseline commits, and completion claims must not be treated as current.

The goal is not to imitate iVentoy screen for screen. The goal is to deliver a
safer, more observable, genuinely native Mac product that is at least as easy to
operate, handles the important network-boot workflows end to end, and never
pretends unsupported or unobserved behavior is working.

---

## 1. Executive decision

PXE Studio is not finished. The merged repository is a strong safety-oriented
foundation with a coherent native shell, guarded file operations, a privileged
daemon, catalog persistence, source discovery, HTTP range support, dnsmasq
configuration, managed imports, diagnostics, and substantial unit coverage.

It is not yet an iVentoy replacement because the current executable still contains
and selects fabricated data, production RPC contracts disagree, service health is
inferred by the UI, boot profiles and client sessions are not durable, publication
is not generation-atomic, Windows boot is incomplete, Secure Boot is claimed
without proof, and no VM or physical client has reached a qualified installer.

The only safe route to completion is:

1. Make production truth unambiguous.
2. Repair the daemon/app contract and transactional boundaries.
3. Persist the real catalog, operations, profiles, sessions, and evidence.
4. Finish and qualify Linux and Windows boot paths.
5. Rebuild the UI around those real contracts.
6. Harden, sign, notarize, install, update, and test on real machines.
7. Expand from a trustworthy 1.0 into full competitive parity.

No compatibility label, green status, throughput number, session, checksum,
client identity, or success message may appear unless an authoritative component
observed it or a deterministic validation produced it.

---

## 2. Repository and branch integration ledger

### 2.1 Integrated

The original master at 3070c70283e575a536afbadbd01bba6700c3a8ff was
fast-forwarded to:

- eff139c44a8f948b5a0f190fe6dfc15d2f102fff
- commit subject: feat: complete PXE Studio native workflow polish
- source branch: codex/commit-a-recovery-20260726

That history already contains the accepted audit, backend, product, UI,
integration, and recovery work. No additional product-code branch needs merging.

### 2.2 Intentionally not merged

- codex/commit-a-detached-safety-20260726 diverges from the old baseline, conflicts
  in major UI files, and is semantically superseded.
- codex/commit-b-ui-20260726 has two commits beyond the integrated baseline, but
  they add only an obsolete handoff, validation scripts, and an AGENTS.md that
  permanently forbids the combined implementation and merge workflow requested
  here. Do not merge that branch wholesale.
- Do not cherry-pick either remaining Commit-B commit. If useful, review the
  validator script blobs at 7d48cff and introduce selected content in a new,
  scoped commit after semantic review. The Commit-B slice validator is obsolete.

### 2.3 Preserved worktrees

The following dirty worktrees contain experiments or precursor copies and must not
be cleaned, reset, rebased, or deleted automatically:

- ~/.codex/worktrees/3549/PXE
- ~/.codex/worktrees/9210/PXE
- /Users/terry/Documents/PXE-integration

The detached worktree at 3549 contains an unvalidated sidebar/design experiment.
Its four unstaged files are two validator-script variants plus unique changes in
StudioDesignSystem.swift and StudioRootView.swift. It may be studied as visual
input, but it is not a merge source. Worktree 9210 has seven unstaged runtime
files that are preserved byte-for-byte by eff139c. PXE-integration has six
unstaged files: StudioAppModel.swift matches eff139c and five are divergent
precursor variants. Recheck every worktree status before acting; do not assume a
listed state is still current. The primary worktree should be clean after the
canonical plan commit.

### 2.4 Branch rule from this point

- master is the sole integration line.
- Create short-lived branches only for isolated risky work or parallel agents.
- Rebase or merge a slice only after its tests and acceptance gate pass.
- Never merge documentation merely because it is newer; compare it to this plan.
- Never resolve a conflict by taking an entire side without semantic review.
- Keep commits reversible and aligned to one acceptance gate.

---

## 3. Evidence snapshot on the integrated baseline

### 3.1 Verified

- Swift package product PXEStudio builds with the direct Xcode 27 beta Swift
  toolchain.
- The full Xcode project builds successfully for arm64 with code signing disabled.
- The integrated native app launches and all seven primary routes plus Settings
  render.
- Core tests pass: 30 of 30.
- ServiceKit tests pass: 51 of 52.
- The UI exposes a coherent graphite/cyan/indigo design, native sidebar,
  inspector, diagnostics, network service state, Settings, and onboarding.
- Accessibility inspection exposes many controls and labels to macOS automation.

### 3.2 Failing

One reproducible ServiceKit test fails:

- BackendLogicTests.swift:477
- scenario: orphaned ISO cleanup detaches only the exact ledgered image association
- failure: the test cannot read State/iso-mount.json, Cocoa error 257 / EPERM
- investigation anchor: Sources/PXEServiceKit/DiskImageMounter.swift:179-188
- current write options include completeFileProtectionUnlessOpen

The write option is a hypothesis, not a proven cause. Reproduce the failure in
isolation and inspect ownership, ACLs, mode, extended attributes, atomic
replacement, and test-process sandbox behavior. The repair must preserve atomic
replacement, durability, and private 0600 storage while fixing the proven cause.

### 3.3 Toolchain caveat

The normal /usr/bin/swift and xcrun path is currently broken because the selected
Xcode 27 beta installation mixes an arm64e process with an arm64 libxcrun. This is
an environment packaging problem, not evidence of a repository failure.

Until the developer directory is repaired, use the direct toolchain binary with:

    SDKROOT=/Applications/Xcode-27-beta-3.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk
    DYLD_FRAMEWORK_PATH=/Applications/Xcode-27-beta-3.app/Contents/Developer/Platforms/MacOSX.platform/Developer/Library/Frameworks
    DYLD_LIBRARY_PATH=/Applications/Xcode-27-beta-3.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib
    /Applications/Xcode-27-beta-3.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --parallel

Do not weaken build scripts to accommodate a broken local beta installation.
Fix or replace the selected Xcode toolchain before release qualification.

An unsigned universal arm64+x86_64 Xcode build was also attempted. All source
compilation reached the link stage, but the x86_64 PXEServiceKit link failed
because this Xcode beta contains arm64-only Swift compatibility and clang runtime
archive members. The same project succeeds when built arm64-only. Treat universal
qualification as blocked on installing a complete stable Xcode toolchain; do not
remove x86_64 support from the product to make the beta pass.

### 3.4 Real-data UI audit result

The app was launched with demo mode disabled and service mode set to production.
The visible app still presented Local Preview and fabricated Ubuntu, Fedora,
Windows, ASUS, ThinkPad, MAC address, IP address, throughput, readiness, and
activity data.

That is a stop-ship failure. The next implementation must add an automated
composition test that proves no ordinary Debug, Release, archive, or installed
scheme can instantiate LocalStudioService.

The fresh visual evidence is saved in:

- /tmp/pxe-studio-audit.5UGcYU/01-overview.png
- /tmp/pxe-studio-audit.5UGcYU/02-image-library.png
- /tmp/pxe-studio-audit.5UGcYU/03-boot-profiles.png
- /tmp/pxe-studio-audit.5UGcYU/04-devices-sessions.png
- /tmp/pxe-studio-audit.5UGcYU/05-network-services.png
- /tmp/pxe-studio-audit.5UGcYU/06-activity.png
- /tmp/pxe-studio-audit.5UGcYU/07-diagnostics.png
- /tmp/pxe-studio-audit.5UGcYU/08-settings.png

The minimum-size audit was inconclusive because macOS restored the previous window
frame instead of honoring the test launch size.

### 3.5 Missing evidence

- No UI or UI-automation test target.
- No end-to-end production adapter/daemon contract suite.
- No signed XPC integration test.
- No clean-machine helper install, upgrade, recovery, or uninstall test.
- No automated VM boot to an installer.
- No successful physical-client boot.
- No validated Windows Setup path.
- No validated Secure Boot chain.
- No 24-hour soak, multi-client saturation, or network-failure matrix.
- No signed and notarized release artifact, appcast, SBOM, or installer.

---

## 4. What “iVentoy killer” means

The current external benchmark is iVentoy 1.0.38, released 2026-07-23. Its
published surface includes broad Legacy/UEFI/ARM64 client support, more than 110
advertised OS types, concurrent clients, third-party DHCP cooperation, device
filtering, matrix boot, unattended installs, file/script injection, direct access
to files inside ISOs, NFS, iSCSI, boot-log upload, and Windows media mounting.

Official benchmark references:

- https://www.iventoy.com/en/index.html
- https://www.iventoy.com/en/doc_news.html
- https://www.iventoy.com/en/doc_edition.html
- https://www.iventoy.com/en/doc_http_url.html
- https://www.iventoy.com/en/doc_unattend_install.html
- https://www.iventoy.com/en/doc_injection.html

PXE Studio wins only if it delivers both:

### 4.1 Trustworthy 1.0

- One-click native setup on a supported Mac.
- Safe proxyDHCP coexistence with the existing router.
- Linux and Windows x86_64 boot paths proven to an installer.
- Durable library, profiles, jobs, sessions, events, and settings.
- Real-time, evidence-backed observability and recovery.
- Clear capability and compatibility states.
- No fabricated production data or inert controls.
- Signed/notarized install, update, repair, and uninstall lifecycle.
- A polished, accessible, responsive Mac experience.

### 4.2 Competitive 2.0

- Legacy BIOS, x86_64 UEFI, IA32 UEFI, and ARM64 UEFI client qualification.
- Rich policy routing by device/group/time/architecture.
- Matrix boot and unattended deployment orchestration.
- Script, config, and driver injection.
- Authenticated remote administration if explicitly enabled.
- NFS/iSCSI or another proven high-performance media path.
- Direct, bounded access to ISO-internal files without unsafe extraction.
- Boot-log upload and richer client inventory.
- Extensible, signed community recipe/provider ecosystem.
- No arbitrary client cap and no artificial commercial-use restriction.

The 2.0 items must not distract from making 1.0 truthful and releasable first.
Architecture should accommodate them, but UI must hide them until implemented.

---

## 5. Non-negotiable product rules

1. Native SwiftUI/AppKit remains the primary UI. Do not replace this project with
   React, Electron, a web dashboard, or a cross-platform shell.
2. The privileged daemon is the sole writer for privileged configuration,
   services, catalog storage, managed media, publication, and operational state.
3. The app is an unprivileged typed client and presentation layer.
4. The product operates in proxyDHCP mode by default and does not silently become
   the LAN DHCP server.
5. No fake data may compile into the shipping app target.
6. Test fixtures belong in test support or a separately compiled visual-test app.
7. Unknown, unavailable, stale, unsupported, and failed are first-class states.
8. A formatter may format backend truth; it may not infer backend truth.
9. Every mutation has an operation ID, durable phase, typed outcome, and audit
   record.
10. Every destructive operation has exact ownership, preview, confirmation,
    idempotency, crash recovery, and a rollback or cleanup story.
11. Support claims are evidence records tied to an exact image digest, recipe
    version, architecture, firmware, and test result.
12. Unsupported controls are hidden or disabled with an honest reason. Inert
    controls are forbidden.
13. Start is one primary action. Do not repeat the same command in toolbar,
    content, and inspector.
14. The UI must remain useful when the daemon is missing, disconnected, stopped,
    stale, empty, busy, or partially failed.
15. Secrets never appear in menus, snapshots, logs, diagnostics bundles, or
    client-visible URLs.
16. Accessibility, keyboard operation, reduced motion, high contrast, and Dynamic
    Type-like size accommodation are release requirements.
17. A feature is not done when it compiles. It is done only when its acceptance
    evidence is stored and reproducible.

### 5.1 Protected safety invariants

The completion rewrite must preserve and continuously retest:

- signed-peer XPC validation and server-derived caller identity
- read-only descriptor imports with no client-supplied privileged source path
- symlink, regular-file, ownership, and managed-root containment checks
- proxyDHCP-only default behavior and refusal to become a second LAN DHCP server
- bounded XPC messages, HTTP ranges, process output, queues, and concurrent work
- Ready-only publication
- exact ledger-owned detach/removal/cleanup
- authenticated authorization before privileged mutation

Every phase that touches one of these boundaries must run its protected regression
tests in that phase. A late security audit is not permission to weaken an existing
guard temporarily.

---

## 6. Stop-ship defect ledger

These issues are P0 and must be completed before feature expansion or visual
implementation beyond concept work.

### P0-1 — Eliminate shipping fixtures

Evidence:

- Sources/PXEStudioApp/StudioService.swift:41-168 and 251-269
- Sources/PXEStudioApp/StudioModels.swift:283-485
- Sources/PXEStudioApp/StudioService.swift:303-316
- Sources/PXEStudioApp/PXEStudioApp.swift:23-30
- Sources/PXEStudioApp/StudioAppModel.swift:113-116

Required:

- Move LocalStudioService, visualFixture, fake clients, fake images, and fake
  diagnostics out of PXEStudioApp.
- Create PXEStudioTestSupport or a dedicated PXEStudioVisualHarness target.
- Make ProductionStudioService the only ordinary application composition.
- Provide an explicit disconnected/empty snapshot from production models.
- Add a binary/string guard that fails CI if known fixture names, fixture IPs, or
  demo-service symbols appear in the archived application.
- Add composition tests for Debug, Release, archive, and installed builds.

Acceptance:

- A fresh launch without the helper shows an honest setup/disconnected state.
- A connected empty helper shows a real zero-image empty state.
- The production archive contains no LocalStudioService symbol or fixture strings.

### P0-2 — Repair image removal RPC

Evidence:

- daemon returns ImageRemovalAuditResult at
  Sources/PXEServiceKit/DaemonServiceRuntime.swift:175-185
- app decodes ServiceSnapshot at
  Sources/PXEStudioApp/StudioService.swift:427-431 and 517-522

Required:

- Define one typed request and one typed response per RPC.
- Prefer ImageRemovalResponse containing audit result, operation ID, catalog
  revision, and optional fresh snapshot; otherwise fetch the snapshot explicitly.
- Validate protocol version, command ID, response kind, and correlation ID.
- Make retry idempotent after a committed deletion.

Acceptance:

- Production adapter-to-daemon test covers preflight, commit, response decode,
  retry, UI refresh, dependency reporting, and cleanup-pending state.

### P0-3 — Stop fabricating health and telemetry

Evidence:

- Sources/PXEStudioApp/StudioService.swift:525-572
- Sources/PXEServiceKit/ServiceModels.swift:259-277
- Sources/PXEServiceKit/DaemonServiceRuntime.swift:702-729

Required:

- Backend exposes per-service lifecycle, PID, bind address/port, observation time,
  last transition, last error, active generation, and health evidence.
- Telemetry values use available/unavailable/stale states. Missing is not zero.
- Until the Phase 3 event pipeline exists, sessions and rates remain unavailable.
- After Phase 3, sessions and rates come from that daemon pipeline only.
- Menu-bar counts and badges use the same authoritative snapshot.

Acceptance:

- Killing one child produces only that child’s failure.
- Disconnecting the daemon produces stale then unavailable state, never healthy.
- UI tests cover partial service failure and unavailable telemetry.

### P0-4 — Fix the ISO mount ledger

Required:

- Reproduce the failure in isolation and inspect ownership, ACLs, permissions,
  extended attributes, atomic replacement, and test-process sandbox behavior.
- Fix the proven cause; do not assume the write option is solely responsible.
- Preserve owner-only 0600 permissions.
- Preserve atomic replacement and fsync/durability requirements.
- Test create, update, reopen, crash recovery, orphan cleanup, corrupt ledger, and
  wrong-owner/wrong-permission cases.

Acceptance:

- All 82 current package tests pass repeatedly and in parallel.

### P0-5 — Journal import/removal and publication

Evidence:

- Sources/PXEServiceKit/ManagedLibrary.swift:276-281 and 374-468
- Sources/PXEServiceKit/DaemonServiceRuntime.swift:263-292 and 541-548

Required:

- Phase 0 containment: if durable journaling is not implemented immediately,
  disable production import/removal paths that can commit and then report a
  generic failure. Explain the temporary capability state in the UI.
- Phase 3 owns the final operation journal and outcome-aware audit model.
- Phase 4 owns recoverable importer/removal filesystem effects and publication.
- Persist stages: requested, staged, validated, catalogCommitted,
  publicationPending, published, cleanupPending, complete, failed.
- Never report a generic failure after catalog or removal commit.
- Startup reconciler resumes publication and cleanup idempotently.
- Store exact target identity and digest for destructive retries.
- Reserve capacity across the complete import, including extraction expansion.

Acceptance:

- Fault injection at every file, database, publish, swap, deletion, and cleanup
  boundary yields a truthful durable operation state and recoverable restart.

### P0-6 — Publish complete generations atomically

Evidence:

- Sources/PXEServiceKit/BootScriptPublisher.swift:21-75

Required:

- Phase 0 containment: if generation-atomic publication is deferred, disable
  production mutations that can expose a mixed generation.
- Phase 4 owns the final implementation and fault-injection gate.
- Build a complete immutable generation in a staging directory.
- Validate all scripts, routes, asset digests, permissions, and configuration.
- Fsync the generation and atomically switch one active pointer/directory.
- Retain at least one known-good generation for rollback.
- Route HTTP/TFTP requests through the active generation only.
- Demotion or removal must reconcile before the catalog claims consistency.

Acceptance:

- Readers see either generation N or N+1, never a mixture.
- Injected failures preserve the previous bootable generation.
- Removed or demoted image routes are unreachable after activation.

### P0-7 — Remove unproved Secure Boot and Windows claims

Evidence:

- Sources/PXEServiceKit/DaemonServiceRuntime.swift:394-413
- Sources/PXEServiceKit/DNSMasq.swift:41-74
- Sources/PXECore/Recipes.swift:351-469
- Sources/PXEServiceKit/BootReadinessValidator.swift:211-249

Required:

- Phase 0 replaces hard-coded booleans/claims with unknown or unsupported and
  disables unproved paths.
- Phase 10 makes Secure Boot selection materially change the boot chain and
  verifies imported payload signatures and revocation status.
- Keep Windows and Secure Boot Action Required until their release matrices pass.
- Change Overview copy that currently implies validated Windows support.

Acceptance:

- No “Ready” claim derives from filename, recipe metadata, or a hard-coded flag.

### P0-8 — Correct swallowed source refresh errors

Evidence:

- Sources/PXEStudioApp/StudioAppModel.swift:352-365

Required:

- Correct the inverted/suppressed error condition.
- Return structured source errors with source ID, phase, retryability, and recovery.
- Keep last known listing with a visible stale marker instead of silently hiding
  failure.

Acceptance:

- UI tests cover helper-disabled, helper-enabled-but-failed, disconnected volume,
  stale scan, and permission-denied paths.

---

## 7. Target architecture

### 7.1 Process topology

PXEStudioApp:

- Native window, commands, menu bar, onboarding, Settings.
- Renders immutable view state from typed domain snapshots.
- Sends typed intents and observes typed operations/events.
- Does not edit system configuration, managed files, or SQLite directly.

PXEStudioDaemon:

- Privileged policy and orchestration boundary.
- Owns authorization, catalog, operations, services, publication, telemetry,
  diagnostics, audit, update-helper lifecycle, and data retention.
- Runs a non-starvable emergency stop/shutdown lane.

Child services:

- dnsmasq in constrained proxyDHCP/TFTP responsibility.
- HTTP asset server with bounded range handling and telemetry.
- Session-scoped SMB only when a Windows workflow requires it.
- Future NFS/iSCSI helpers remain capability-gated and separately sandboxed.

SQLite:

- Source of truth for normalized durable state.
- WAL mode with explicit backup/restore and migration policy.
- No singleton JSON catalog as the long-term model.

Publication store:

- Immutable, content-addressed generations.
- One atomic active-generation pointer.
- Previous known-good generation retained for rollback.

### 7.2 XPC protocol v2

Every request includes:

- protocol version
- command kind
- command/correlation UUID
- opaque continuity/session identifier, when required
- deadline
- expected catalog revision when mutating
- idempotency key
- typed payload

Actor UID/account identity is never trusted from request payload data. The daemon
derives caller identity from the validated XPC connection/audit token, maps it to
the stable authorized account record, and writes that server-derived identity to
authorization and audit records. Forged UID/account fields are rejected or
ignored and covered by tests.

Every response includes:

- protocol version
- echoed command/correlation UUID
- response kind
- server timestamp
- current catalog revision
- typed success payload or structured error
- retryability and optional retryAfter

Required request families:

- negotiate/capabilities
- snapshot and freshness
- start/stop/restart/emergency stop
- diagnostics
- catalog image/location/source CRUD and scan leases
- import/download/removal operations
- profile CRUD/order/default/publish preview
- operation query/cancel/retry
- session/event page and subscription cursor
- settings/ownership/update lifecycle
- audit query/export

Client requirements:

- deadlines and cancellation
- response correlation verification
- malformed/duplicate/late response handling
- connection invalidation and exponential reconnect
- no automatic retry of non-idempotent commands without an idempotency key

### 7.3 Capabilities and freshness

Capabilities are explicit and versioned:

- supported firmware architectures
- supported boot transports
- installed helper version
- available service binaries
- Windows staging availability
- Secure Boot evidence availability
- updater configuration
- storage/migration state
- remote-management availability
- feature flags with reason and source

Every snapshot carries:

- generatedAt
- monotonically increasing revision/sequence
- per-section observedAt
- connection state
- staleAfter threshold
- active publication generation

The app renders loading, live, stale, disconnected, unsupported, unauthorized, and
failed independently.

Readiness vocabulary is precise and non-interchangeable:

- Configured: required settings are present.
- Preflight Passed: a time-bound check passed for an exact configuration
  fingerprint.
- Serving: the observed service set and active generation are running now.
- Qualified: an exact image digest, recipe version, architecture, and firmware
  combination has stored successful qualification evidence.
- Physical Boot Observed: a named physical test record observed the required
  milestone.

Configuration, a checklist, preflight, or a running service cannot confer
qualification or physical-boot status. The UI may combine these dimensions for a
summary only if it shows the underlying evidence and freshness.

### 7.4 Normalized data model

Schema migrations must create durable, foreign-keyed tables for:

- schema_migrations
- accounts and management_ownership
- settings and settings_revisions
- canonical_images
- image_locations
- image_integrity_records
- image_compatibility_evidence
- library_sources
- source_scan_leases
- discovered_locations
- categories
- tags
- image_tags
- boot_profiles
- boot_profile_entries
- client_groups
- client_policies
- recipe_packs
- recipes
- download_providers
- download_artifacts
- operations
- operation_phases
- publication_generations
- publication_members
- client_sessions
- session_events
- transfer_samples
- audit_events
- cleanup_tombstones

Core invariants:

- Canonical image identity is digest-based after verified hashing, never
  filename-only.
- One image may have multiple managed or referenced locations.
- A location records volume identity, bookmark digest, ownership, availability,
  size, modification evidence, and last verified time.
- Exactly one enabled default profile per policy scope.
- Revisions use optimistic concurrency.
- Foreign keys and uniqueness constraints enforce invariants.
- All list APIs use stable ordering and cursor pagination.
- Timestamps are UTC and durations/ordering use monotonic time where appropriate.

### 7.5 Migration and backup

Before any automatic migration step in the first new build:

- Quiesce writers.
- Detect and preserve the untouched starting schema. A version 1 database must be
  backed up before the existing version 1 to 2 migration; backing up only the
  resulting version 2 database is not acceptable.
- Use SQLite backup API or VACUUM INTO for a consistent pre-step backup.
- Validate integrity_check, schema version, key row counts, revision, and reopen.
- Store manifest and hash beside the backup.
- Keep a documented binary rollback procedure.
- Never copy a live database and WAL as ordinary files.
- Inventory the separate management-policy database. Preserve and migrate its
  owner, authorization policy, and audit rows transactionally; an upgrade must
  never silently reset management ownership.
- Record a coordinated manifest for catalog and management backups so they can be
  restored to a mutually compatible revision.

Test:

- version 1 to current
- version 2 to current
- legacy JSON import
- disk full
- interruption
- corrupt backup
- corrupt source database
- downgrade refusal
- restore with the previous signed app

### 7.6 Operations and transactional outbox

All mutations become durable operations. A database transaction commits domain
state and an outbox event together. A reconciler performs filesystem/publication
effects and advances phases. UI observes operation progress from the same records.

Required properties:

- idempotent phase handlers
- bounded retry with typed backoff
- explicit cancellation windows
- committed-but-pending state
- exact cleanup ownership
- crash-safe tombstones
- user-visible remediation
- startup reconciliation before declaring Ready

### 7.7 Telemetry and events

Instrument:

- DHCP discovery/offer path where observable
- architecture and client identifier
- TFTP bootstrap request/result
- HTTP GET/HEAD/range bytes, status, latency, failure, cancellation
- menu/profile selection where observable
- Windows SMB share creation/access/expiry
- job and publication state
- service process state
- client-supplied boot logs only after explicit opt-in

Persist:

- stable session ID
- privacy-preserving client identity
- profile/image identity
- stage
- first/last seen
- bounded events
- transfer totals and sampled rates
- outcome and evidence

Protect:

- redact secrets and unnecessary identifiers
- document retention
- bound subscriber buffers
- provide cursors/replay
- expose dropped-event counters

### 7.8 Service and filesystem identity

- Replace nobody with a dedicated _pxestudio user/group or a narrowly scoped ACL.
- Managed media must not be world-readable.
- Data-plane children receive read-only access only to active-generation roots.
- No supplementary groups.
- Separate service log and state directories with owner-only metadata.
- Provide clean install, upgrade, repair, ownership transfer, emergency stop, and
  uninstall paths.

---

## 8. Execution phases

The phases are ordered by dependency. Visual concept work may run alongside early
backend phases, but production UI implementation may not invent contracts ahead
of the backend.

### Phase 0 — Truthful baseline

State: **Complete — 2026-07-28**

Closure evidence:

- Production composition is disconnected/empty in every ordinary build; the
  Debug and Release artifact scanner rejects fixture markers.
- Removal uses correlated typed responses and durable operation IDs.
- Service health is child-specific and absent telemetry remains unavailable.
- The ISO ledger, import/removal journal, and immutable Active/Previous boot
  generations pass crash/replay, ownership, permission, route, and rollback
  tests.
- Bundle metadata supplies version, build, and release channel; app,
  integration, and UI-test targets compile without inert production controls.
- One direct Xcode 27 Swift package gate passed 139 tests (33 core, 92 service,
  12 app, and 2 integration). The arm64 Xcode Debug build-for-testing gate also
  compiled the app, integration, and UI-test targets.

Scope:

- Complete the containment gate for P0-1 through P0-8.
- Remove fixtures and repair the removal RPC.
- Expose real per-service state and render absent telemetry unavailable.
- Fix the ledger and source-refresh errors.
- Suppress all unproved Windows and Secure Boot claims.
- If durable operations or generation publication are not implemented early,
  disable affected production mutations with an honest capability reason until
  Phases 3 and 4 complete them.
- Fix the one failing test.
- Add app test and integration-test targets.
- Make production disconnected/empty the default.
- Remove prototype and validated-Windows copy.
- Derive version/build/channel from the bundle.

Primary files:

- Sources/PXEStudioApp/StudioService.swift
- Sources/PXEStudioApp/StudioModels.swift
- Sources/PXEStudioApp/PXEStudioApp.swift
- Sources/PXEStudioApp/StudioAppModel.swift
- Sources/PXEServiceKit/DaemonServiceRuntime.swift
- Sources/PXEServiceKit/DiskImageMounter.swift
- Package.swift
- project.yml

Gate:

- All existing tests pass.
- New composition and removal-contract tests pass.
- Production app launches without fixture strings.
- No inert visible control remains.

Rollback:

- Each P0 repair is isolated in its own commit.
- Preserve the eff139c commit as the pre-completion baseline.

### Phase 1 — XPC v2, capabilities, and stop recovery

Work:

- Introduce versioned request/response envelopes and typed payloads.
- Keep a temporary v1 adapter only while all clients migrate.
- Add deadlines, cancellation, correlation, structured errors, retryAfter.
- Add dedicated stop/shutdown admission lane.
- Allow a newly signed app process for the same approved account to reclaim or
  stop a live lease.
- Add admin-authorized ownership transfer/reset and bounded emergency stop.
- Invalidate listener before shutdown cleanup; drain/cancel bounded work.
- Derive caller identity only from the validated XPC connection/audit token.
- Establish the dedicated _pxestudio identity/private ACL model before new storage
  or real-media workflows are added.
- Consolidate to one dnsmasq renderer and direct log-dhcp output to a private,
  bounded, redacted sink before telemetry consumes it.

Tests:

- Round trip for every request kind.
- Version mismatch, wrong command ID, malformed, duplicate, late, never-returning.
- Saturation proves stop completes within a fixed bound.
- App crash/relaunch, two users, UID reuse, owner removal, helper upgrade.
- Forged caller UID/account fields cannot change authorization or audit identity.
- Protected XPC, path, proxyDHCP, work-bound, Ready-only, and cleanup regressions.

Gate:

- No production client decodes an untyped Data payload by convention.
- Stop works after app relaunch and under maximum work admission.

### Phase 2 — Catalog v3 and canonical identity

Work:

- Implement normalized migrations and consistent backup.
- Back up the untouched starting catalog before each migration step, including
  version 1 before version 1 to 2.
- Migrate/preserve the separate management-policy database, owner, and audit rows.
- Introduce canonical images and multiple locations.
- Model managed, referenced, and hybrid ownership explicitly.
- Enforce stable volume identity and bookmark digest.
- Add integrity/provenance/evidence records.
- Add pagination and stable sorting.
- Migrate existing catalog without changing user-owned source files.
- Apply the Phase 1 private ownership/ACL model to migrated state and managed
  media without making user-referenced locations daemon-writable.

Tests:

- Duplicate content under different names.
- Same name with different content.
- Move, rename, disconnect, reconnect, volume replacement.
- Hash interruption and cache invalidation.
- Migration, backup, restore, rollback, disk-full.

Gate:

- No runtime path treats filename as identity.
- UI can explain why locations are merged or distinct.
- Exact removal never affects another image/location.

### Phase 3 — Durable jobs, audit, sessions, and event stream

Work:

- Persist operation journal and outcome-aware audit.
- Add event subscription, cursor replay, retention, and export.
- Instrument HTTP and child processes.
- Implement a production dnsmasq parser consuming the real private log/event
  stream; test it with synthetic redacted fixtures.
- Persist sessions and availability-aware throughput.
- Replace app-local activity and timers.

Tests:

- Restart during each operation phase.
- Loopback HTTP GET/HEAD/range/concurrency/stall telemetry.
- Parser fixtures with redaction.
- Dropped subscriber and cursor replay.
- Bounded retention and export.

Gate:

- Activity, Sessions, menu bar, progress, and audit all derive from daemon records.
- Missing telemetry renders unavailable, not zero.

### Phase 4 — Recoverable importer and generation publisher

Work:

- Hold capacity reservations through extraction and publication.
- Validate source identity and content before commit.
- Create immutable publication generations.
- Atomically activate and roll back.
- Reconcile catalog readiness, routes, dnsmasq, HTTP, and TFTP.
- Persist cleanup tombstones.

Tests:

- Sparse/growing files, source disconnect, cancellation, low space.
- Failure injection at every filesystem/database boundary.
- Concurrent readers during generation swap.
- Crash after catalog commit and before activation.
- Removal/demotion makes all stale routes unreachable.

Gate:

- A failed import/removal always has a truthful recoverable state.
- One active self-consistent generation serves all clients.

### Phase 5 — Real boot profiles and policy

Work:

- Persist profile name, enabled state, ordered entries, default, timeout, firmware,
  architecture, kernel arguments, client group, and revision.
- Owner-authorized CRUD with optimistic concurrency.
- Backend-generated menu preview from the same renderer used in production.
- Dependency-aware image removal.
- Deterministic publish order and exactly-one-default invariant.

Tests:

- CRUD, conflicts, ordering, duplicate defaults, empty profile, unsupported entry.
- Profile deletion/removal dependency.
- Golden menu scripts.
- Multiple client-group resolution.

Gate:

- Production profile editing works and survives restart.
- Publisher consumes profiles, not a synthesized first-image list.

### Phase 6 — Source reconciliation and library operations

Work:

- Daemon-issued scan generation/lease with expected source revision and bookmark
  digest.
- Reject stale and out-of-order scan commits.
- Recursive bounded discovery with checkpoints and cursor pagination.
- Treat FSEvents as hints, not truth.
- Add categories, tags, saved filters, bulk verify, bulk reconcile, bulk remove.
- Surface missing, stale, changed, duplicate, and permission states.

Tests:

- Slow scan racing a new scan.
- Rename/move/disconnect/reappear and volume replacement.
- Huge source pagination.
- Permission change and partial enumeration.
- Bulk partial failure with per-item results.

Gate:

- No old scan can overwrite newer source truth.
- Every library toolbar/context action performs a real backend operation.

### Phase 7 — Signed recipes and Linux qualification

Work:

- Complete the recipe-pack, imported-payload, unattended-install, and boot-script
  threat models before implementing or trusting those paths.
- Define signed recipe-pack manifest, trust store, compatibility constraints,
  renderer version, and rollback.
- Remove implicit trust in built-in metadata.
- Implement exact detection and boot paths for the supported Linux matrix.
- Start with Ubuntu LTS Desktop/Server, Debian stable, Fedora Workstation/Server,
  Rocky/Alma, RHEL-compatible, Arch, openSUSE, Kali, and selected rescue tools.
- Make extraction/copy/direct-serve strategy explicit per recipe.
- Add unattended configuration adapters only after interactive boot is proven.

Tests:

- Signed, expired, revoked, tampered, incompatible recipe packs.
- Exact ISO digests and variants.
- SeaBIOS and OVMF boot to installer/live environment.
- Kernel/initrd/argument and mirror URL validation.

Gate:

- Each Ready badge links to a stored successful test record.
- Unsupported variants remain Action Required with a specific reason.

### Phase 8 — Download providers and provenance

Work:

- Complete the provider, redirect, partial-file, signature, and supply-chain
  threat model before implementation.
- Implement signed provider manifests and allowlisted HTTPS endpoints.
- Fetch metadata, variants, sizes, checksums, signatures, and release notes.
- Support pause/resume with validators and safe partial files.
- Verify checksum/signature before catalog import.
- Store provider, URL, timestamps, version, digest, and license/source metadata.
- Keep provider fixtures and transports in tests only.

Tests:

- Range resume, changed ETag, truncated file, redirect policy, TLS failure.
- Wrong checksum/signature and mirror disagreement.
- Cancellation, low space, restart, concurrent downloads.

Gate:

- A downloaded image cannot become Ready before integrity/provenance validation.

### Phase 9 — Windows and WinPE end to end

Work:

- Complete the WinPE, SMB, credential-delivery, unattended, and driver-injection
  threat model before implementation.
- Detect exact Windows media edition, build, language, architecture, and boot
  assets.
- Implement deterministic wimboot script generation.
- Stage WinPE startup scripts without mutating the original ISO.
- Create session-scoped read-only opaque SMB shares with expiry and crash cleanup.
- Use ephemeral per-session credentials by default. Scope them to one session and
  exact media root; deliver them into WinPE through a protected mechanism, rotate
  or revoke them on terminal state, and never expose them through snapshots,
  menus, logs, diagnostics, or another client. A trusted-LAN guest posture is
  allowed only as an explicit documented product decision with separate threat
  acceptance, never as an accidental default.
- Mount installation media in WinPE and launch Setup.
- Add optional unattended XML and driver injection with secret redaction.
- Keep all Windows profiles disabled until validated.

Tests:

- Windows 10/11 and current Server x86_64 media.
- WinPE variants with explicit support state.
- SMB credentials absent from logs/snapshots/menu.
- Unauthorized and expired clients cannot read a session share; credentials
  rotate/revoke and remain protected in delivery.
- App/daemon crash and share cleanup.
- VM reaches Setup and can read install media.
- Physical NIC-driver failure produces an actionable diagnosis.

Gate:

- A clean VM completes network access to Windows Setup.
- At least two physical client/NIC families reach Setup.
- Only exact tested image digests receive verified status.

### Phase 10 — Secure Boot evidence chain

Work:

- Enforce the third-party executable manifest allowlist before qualification.
- Inventory every binary/payload in the chain.
- Verify signing chain, hashes, architecture, revocation policy, and expiry.
- Make firmware/Secure Boot profile selection choose the correct chain.
- Define update/rotation/revocation response.
- Store test evidence per recipe/image digest.

Tests:

- OVMF Secure Boot positive and negative cases.
- Tampered shim/iPXE/kernel/initrd/WIM refusal.
- Revoked/expired material.
- Physical Secure Boot on supported hardware.

Gate:

- Secure Boot remains unknown/unsupported until the complete child-payload chain
  passes.

### Phase 11 — Settings, onboarding, update, and lifecycle contracts

Work:

- Complete the updater/helper/installer/uninstaller/ownership/storage-migration
  threat models before implementing those paths.
- Persist server, port, interface policy, startup, menu bar, update, diagnostics,
  logging, retention, privacy, and storage preferences.
- Define evidence-backed onboarding state and transitions.
- Implement helper install/repair/upgrade/ownership transfer/uninstall.
- Implement Sparkle fully with signed appcast/key/rollback, or remove Sparkle until
  that infrastructure exists.
- Derive displayed version from signed bundle metadata.
- Add storage migration and safe media-retention choices during uninstall.

Tests:

- Clean install, upgrade, downgrade refusal, repair, uninstall.
- User cancels authorization.
- Missing helper or service binary.
- Settings migration and multi-account ownership.
- Update signature/tamper/rollback/offline.

Gate:

- Settings/onboarding contracts are durable and capability-backed before their
  Phase 12 UI is implemented.
- No placeholder updater or hard-coded prototype version remains.
- A new user can reach Configured, Preflight Passed, and Serving without Terminal
  instructions when the environment permits. Qualified and Physical Boot
  Observed remain separate evidence-backed states.

### Phase 12 — Native UI “Control Room 2.0”

Dependency:

- Begin visual concepts after Phase 0 truth contracts are known.
- Implement production screens after Phases 1-6 and Phase 11 expose stable APIs.

Design workflow:

1. Use the current app screenshots only as layout/context references; they contain
   fabricated records and are not product-truth references.
2. Generate three genuinely distinct native Mac visual concepts.
3. If concepts need populated data, run it only in the separately compiled visual
   harness and label it visibly as fixture content.
4. Compare concepts at identical 900x620, approximately 1180-wide, 1440x900, and
   ultrawide/full-screen states.
5. Select the strongest direction before broad implementation.
6. Build reusable SwiftUI components and route shells.
7. Compare final reference and implementation screenshots side by side using
   production composition in the same disconnected or real-daemon state.
8. Exercise continuous live resizing across breakpoints, Settings’ smaller window,
   sheets, popovers, and the menu-bar surface.
9. Run keyboard, VoiceOver, appearance, contrast, transparency, reduced-motion,
   truncation, empty, stale, disconnected, error, loading, busy, and large-data
   states.

Default direction if no new product decision is supplied:

- “PXE Studio Control Room 2.0”
- precise native utility, not a web dashboard
- graphite foundation with restrained cyan/indigo accents
- semantic color reserved for status/action
- table-first dense information with calm hierarchy
- fewer cards, smaller radii, less empty space
- contextual inspector that collapses when irrelevant
- one prominent server action and one global status summary

Detailed route specifications appear in section 9.

Gate:

- All visible data is real or explicitly empty/unavailable.
- No sidebar truncation at supported minimum size.
- No dead controls, duplicate primary actions, or permanent empty inspector.
- Live resizing preserves focus, selection, filter, sort, and scroll without
  clipping or hiding required actions.
- UI automation and accessibility suites pass.

### Phase 13 — Security, privacy, reliability, and supply chain

Work:

- Verify the earlier dedicated identity, canonical renderer, and private structured
  logging remain intact; this phase hardens them rather than introducing them.
- Run dnsmasq --test against golden fixtures for every supported network mode.
- Health endpoint bound to exact generation and child state.
- Embed only manifest-allowlisted third-party executables.
- Verify hashes/signatures/licenses and create SBOM/source-offer.
- Add static analysis, dependency audit, secret scan, fuzz/property tests for
  parsers and path handling.
- Threat-model XPC, filesystem, HTTP ranges, SMB, recipes/providers, updates,
  injection, remote management, and diagnostic export.

Tests:

- Symlink/path traversal and TOCTOU.
- Malicious ISO metadata and decompression bombs.
- Oversized/malformed XPC and HTTP requests.
- Unauthorized local user.
- Log/diagnostic secret leakage.
- Binary substitution and extra executable payload.
- Sleep/wake, address change, firewall, child crash, daemon crash, app force quit.

Gate:

- No high/critical unresolved security finding.
- SBOM, licenses, hashes, signing, notarization, and provenance are attached to
  the release candidate.

### Phase 14 — Qualification matrix

Automated VM matrix:

- SeaBIOS x86_64
- OVMF x86_64
- OVMF x86_64 Secure Boot
- multiple virtual NIC models
- concurrent boot clients
- slow/interrupted network

Physical matrix:

- Apple Silicon and Intel Mac server where supported
- at least three Ethernet adapters/chipsets
- at least three router/DHCP implementations
- desktop/laptop/workstation clients from multiple vendors
- Legacy BIOS, UEFI, and Secure Boot where applicable
- Windows, Linux, rescue media, multiple simultaneous clients

Reliability:

- 24-hour running soak
- repeated 500 start/stop cycles
- repeated import/remove/publish cycles
- disk pressure and log rotation
- sleep/wake and network reconfiguration
- crash/restart at injected operation phases

Performance budgets:

- App interactive launch under 2 seconds on reference hardware after first run.
- Snapshot UI update under 250 ms after receipt.
- Start/stop command acknowledgement under 1 second; bounded completion reported.
- Emergency stop begins within 2 seconds under saturation.
- Catalog browsing remains smooth with 10,000 locations.
- Event list remains responsive with retained maximum.
- Multi-client throughput budget is recorded per reference NIC/storage profile.

Gate:

- Results are committed as machine-readable release evidence.
- Flaky failures are defects, not rerun-away noise.

### Phase 15 — Release candidate and 1.0

Work:

- Freeze capabilities and compatibility matrix.
- Generate signed/notarized universal app, helper, installer, uninstaller.
- Publish signed update feed and rollback artifact.
- Produce release notes, setup guide, recovery guide, privacy statement, license
  notices, SBOM, source offer, and known limitations.
- Test a clean machine from download through first successful physical boot.

Gate:

- Every item in section 12 is checked.
- Product claims exactly match stored qualification evidence.
- No fake data, prototype copy, test-only service, or hidden demo switch ships.

### Phase 16 — Competitive 2.0 expansion

Only begin after 1.0 is supportable.

Tracks:

- IA32 UEFI and ARM64 UEFI client boot chains.
- Direct read-only ISO-internal HTTP service with bounded cache and strict paths.
- NFS and/or iSCSI transports with separate capability/security review.
- Client inventory and privacy-preserving vendor attribution.
- Client groups, MAC filters, schedules, per-device defaults, and matrix boot.
- System/profile passwords using modern password hashing and no plaintext menus.
- Linux cloud-init/autoinstall, Kickstart, Preseed, Ignition, and Windows unattend.
- Script/config/driver injection with signed bundles and previewable contents.
- Boot-log upload with client consent, retention, and redaction.
- Optional authenticated remote administration, disabled by default.
- Custom boot menu themes using signed assets and accessible fallbacks.

Every track repeats the same contract:

- backend capability
- durable model
- threat model
- recovery
- native UI
- automated tests
- VM proof
- physical proof
- documentation

---

## 9. UI overhaul specification

### 9.1 Current design health

General health: promising native foundation, not production-grade yet.

Strong:

- coherent dark visual language
- useful route structure
- native sidebar and inspector concept
- diagnostics and service dependency mental model
- many controls expose accessibility labels

Weak:

- normal-width sidebar labels truncate
- nearly every view is a large rounded card, reducing information density
- large blank regions in Library, Profiles, and Activity
- inspector consumes space even without useful context
- repeated Start actions compete
- small fixed metadata typography is hard to scan
- Activity lacks useful event detail
- no honest disconnected/stale/live-empty production states were demonstrated

### 9.2 Shell

- Use NavigationSplitView with measured minimum sidebar width that fits all route
  labels without ellipsis.
- Sidebar supports text labels and standard SF Symbols; selected state is subtle.
- Main toolbar contains server state, environment/freshness, one Start/Stop action,
  contextual search/filter, and route actions.
- Inspector is selection-driven, resizable, remembers width, and auto-hides below
  the safe content width.
- Do not show the same primary action in more than one region.
- Use sheets only for focused creation/confirmation. Use popovers for lightweight
  configuration and menus for secondary actions.
- Preserve focus, selection, scroll, sort, and filter across snapshot refreshes.
- Provide a global Operations center reachable from the toolbar and menu bar when
  work exists or requires attention.
- The menu-bar popover uses authoritative freshness/counts, shows unavailable,
  busy, and error states, and enables commands from the same capability/operation
  rules as the main window.

### 9.3 UI state architecture

- Replace the current monolithic StudioAppModel with feature-scoped stores or
  reducers for shell, overview, library, profiles, sessions, network, activity,
  diagnostics, operations, Settings, onboarding, and menu bar.
- Use typed loadable state that carries value, loading/reloading, error,
  observedAt, revision, and freshness without discarding last-known truth.
- Track command state per operation/target. One import, scan, diagnostic run, or
  profile edit must not disable unrelated actions.
- Reconcile mutation responses by operation ID, correlation ID, and snapshot
  revision; ignore or explicitly resolve late and superseded responses.
- Preserve route/selection state independently of snapshot refresh.
- Derive presentation state from immutable domain data. Views and formatters do
  not invent operational defaults.

Gate:

- No single global busy flag blocks unrelated work.
- Feature-store tests cover overlapping commands, stale responses, reconnection,
  revision conflict, cancellation, and partial failure.

### 9.4 Design tokens

- Centralize spacing, corner radius, type scale, divider, material, color, status,
  animation, and layout breakpoints.
- Reduce large panel radius; prefer native group boxes, tables, separators, and
  inset lists.
- Use monospaced digits for rates, IPs, ports, sizes, and timestamps where useful.
- Status color is never the only carrier; pair icon and text.
- Accent color is for selection and primary action, not every border.
- Respect Increase Contrast, Differentiate Without Color, Reduce Motion, and
  system accent.
- Support light and dark appearance, Reduce Transparency, largest supported text
  accommodation, long strings, and pseudolocalization without clipping.
- Preserve visible keyboard focus/order/restoration.
- Announce meaningful asynchronous state changes through VoiceOver without
  repeating noisy transfer samples.
- Expose sortable-table semantics and an accessible textual summary for every
  retained chart.

### 9.5 Overview

Purpose: answer “Can a client boot now, and if not, exactly why?”

Layout:

- Compact status header separating Configured, Preflight Passed, Serving,
  Qualified, and Physical Boot Observed with truthful freshness.
- Four service rows with individual evidence, not four decorative cards.
- Current active generation and selected interface/address.
- Blockers ordered by severity with direct remediation.
- Real active sessions and last five operational events.
- Library/profile counts only when available.

Remove:

- fabricated Windows readiness
- generic “everything is ready” language
- duplicate Start controls
- decorative empty graphs

### 9.6 Image Library

Purpose: manage canonical images and their locations.

Layout:

- Table-first view with Name, OS/version, architecture, readiness, locations,
  integrity, provenance, last verified, and size.
- Expand a canonical image to reveal managed/referenced locations.
- Source/sidebar filter for All, Managed, Referenced, Missing, Changed, Duplicate,
  Action Required, Downloads.
- Provide explicit Catalog, Sources, Downloads, and Recipe Packs subroutes/tabs:
  Sources shows configuration, volume identity, permission, scan lease/generation,
  last reconciliation, errors, and reconnect actions; Downloads shows provider
  variants, integrity/signature/license/provenance and transfer operations; Recipe
  Packs shows signer/trust, version, compatibility, enabled state, update, rollback,
  and affected images/profiles.
- Search, sort, tags, categories, saved filters, and bulk selection.
- Inspector shows identity/digest, exact readiness evidence, source/location,
  dependencies, operations, and remediation.

Actions:

- Add local image
- Add source
- Download integrity-verified image
- Verify
- Reconcile
- Move/copy ownership
- Edit metadata/tags
- Preview removal dependencies
- Remove exact targets

Every action is backend-backed and reports a durable operation.

### 9.7 Boot Profiles

Purpose: define what each client or group sees and boots.

Layout:

- Master-detail list of persistent profiles.
- Drag or keyboard reorder with explicit save/revision.
- Entries show image state and incompatibility inline.
- Default, timeout, firmware, architecture, client group, and kernel arguments.
- Live backend-generated menu preview.
- Revision conflict UI with compare/reload/overwrite choices.

No synthesized profiles and no inert context-menu items.

### 9.8 Devices & Sessions

Purpose: observe current and historical client boots.

Layout:

- Sortable table with client label, privacy-safe identity, IP, architecture,
  profile, image, stage, bytes, rate, started, last event, outcome.
- Live/history segmented control.
- Expandable event timeline with exact source and timestamps.
- Availability badges distinguish not observed from zero.
- Filters for outcome, profile, image, time, architecture.
- Export uses redacted structured data.

### 9.9 Network & Services

Purpose: configure and understand the real data plane.

Layout:

- Interface selector with wired/wireless, link, IPv4, route, and observation time.
- Explicit router DHCP/proxyDHCP explanation.
- Per-service rows for proxyDHCP/DNS, TFTP, HTTP, SMB and future transports.
- State, PID, bind endpoint, active generation, last transition, last error.
- Preflight creates a configuration fingerprint/token consumed by Start.
- Restart only the failed child when safe; full restart when dependencies require.
- Advanced config is capability-gated and validates before save.

### 9.10 Activity

Purpose: searchable operational audit, not a decorative feed.

Layout:

- Dense chronological table/timeline.
- Severity, operation, actor, target, phase, outcome, timestamp.
- Filter/search/export.
- Select an event to see structured evidence and related session/operation.
- Show cursor/freshness/dropped-event status.

### 9.11 Operations Center

Purpose: make every durable background mutation visible and recoverable.

Layout:

- Active, Requires Attention, and History groupings.
- Operation, target, phase, progress/availability, requested by, started/updated,
  cancellation window, retryability, and outcome.
- Detail timeline shows staged, validated, committed, publication pending,
  cleanup pending, complete, or failed with structured evidence.
- Per-operation Cancel, Retry, Resume, Reveal Target, View Related Event, and
  remediation actions appear only when the backend permits them.
- Bulk operations show per-item results and partial success without collapsing to
  one generic error.
- Cleanup-pending and committed-but-publication-pending remain prominent across
  app relaunch.

### 9.12 Diagnostics

Purpose: turn failure into a precise next action.

Layout:

- Last run, configuration fingerprint, evidence timestamps, and overall result.
- Checks grouped by Host, Network, Services, Publication, Storage, Security,
  Compatibility.
- Each row has stable diagnostic ID, observed evidence, expected condition,
  severity, and remediation.
- Run all, retry failed, copy safe command, and export redacted report.
- Long diagnostics expose real progress and cancellation.

### 9.13 Settings

Required panes:

- General
- Server
- Network policy
- Storage and retention
- Privacy and telemetry
- Updates
- Helper and ownership
- Advanced
- About

Only show controls supported by capabilities. Read version/build/channel from the
bundle. Show owner account, helper version, schema version, active generation,
storage paths, backup status, and repair/uninstall actions.

### 9.14 Onboarding

Steps are evidence-driven:

1. Welcome and safety model.
2. Install/verify helper.
3. Choose supported wired interface.
4. Confirm router DHCP/proxyDHCP conditions.
5. Choose storage and privacy policy.
6. Add/verify first image.
7. Create first boot profile.
8. Run diagnostics.
9. Start and show a real client boot checklist without converting the checklist
   into Qualified or Physical Boot Observed status.

The user can leave and resume. No step completes from a local boolean alone.

### 9.15 Required UI states

Every route, route subsection, inspector, operation surface, menu-bar popover,
Settings window, onboarding step, sheet, alert, and destructive confirmation must
have designed and tested:

- initial loading
- empty
- disconnected
- helper missing
- unauthorized
- stale
- partial data unavailable
- operation in progress
- recoverable error
- fatal/migration error
- unsupported capability
- large data
- narrow 900x620
- standard 1440x900
- full screen
- VoiceOver/keyboard
- increased contrast/reduced motion
- light/dark appearance and Reduce Transparency
- largest supported text accommodation
- long strings and pseudolocalization
- visible keyboard focus/order/restoration
- VoiceOver announcement behavior
- continuous live resizing through minimum, approximately 1180-wide, standard,
  ultrawide, and full-screen widths

Mixed-state and transition acceptance:

- Overview/Network: never checked, configured, preflight running, preflight passed,
  preflight expired after a configuration change, starting, serving, degraded,
  stopping, recovering, stopped, and disconnected.
- Library/Operations: truly empty versus filtered-no-results, source offline,
  permission loss, stale scan, partial bulk outcome, cancel requested, cancelled,
  committed but publication pending, and cleanup pending.
- Profiles: preview loading, stale, failed, revision conflict, and selection
  invalidated by a newer revision.
- Sessions/Activity: live feed disconnected while persisted history remains
  usable, paused, replaying, cursor gap, dropped-event recovery, and unavailable
  telemetry distinct from zero.
- Diagnostics: never run, running with real progress, zero applicable checks,
  interrupted, cancelled, stale after configuration change, and failed.
- Menu bar: live, stale, unavailable counts, active operation, error, command in
  flight, and capability-disabled command.

Screenshots validate pixels and layout but cannot establish VoiceOver,
authorization, or asynchronous behavior. Pair screenshot regression with
accessibility inspection, keyboard automation, and state-transition tests.

---

## 10. Testing and CI strategy

### 10.1 Test layers

PXECore:

- pure model invariants
- recipe/provider validation
- script renderers
- path/URL/input validation
- property and fuzz tests

PXEServiceKit:

- SQLite migrations and repositories
- operation journal and reconciliation
- source scanner leases
- publisher generations
- service supervision
- real loopback HTTP
- synthetic dnsmasq logs
- SMB lifecycle
- diagnostics
- authorization/audit

Daemon contract:

- temporary-root daemon runtime
- every XPC request round trip
- deadlines, correlation, cancellation
- connection loss and restart
- signed identity cases where the environment permits

App:

- production composition
- view-model state transitions
- formatter-only adapters
- command enablement
- no-fake-data archive inspection

UI automation:

- onboarding
- start/stop
- import/download/remove
- source reconnect
- profile CRUD/conflict
- session/event inspection
- diagnostics remediation
- Settings and lifecycle
- keyboard and accessibility
- screenshot regression for required states

Boot:

- QEMU/VM orchestration emits machine-readable evidence.
- Physical checklist captures hardware, firmware, image digest, network, result,
  logs, and operator.

### 10.2 CI lanes

For every pull request:

- formatting/lint
- diff check
- unit tests
- daemon contract tests
- app composition tests
- arm64 build
- x86_64 build
- universal app build
- test-fixture binary scan
- third-party manifest allowlist
- dependency/license/security checks

Nightly:

- UI automation
- migration matrix
- fault injection
- loopback concurrency
- VM boot matrix
- performance baselines

Release candidate:

- clean-machine signed/helper tests
- physical matrix
- 24-hour soak
- notarization and update feed
- SBOM/provenance

### 10.3 No-fake-data CI gate

Fail the build if:

- PXEStudioApp imports a test-support target.
- LocalStudioService or visualFixture appears in an archive symbol/string scan.
- known fixture hosts, IPs, MACs, clients, or sample image names appear in the
  application binary/resources.
- a production adapter creates values absent from its backend payload.
- UI screenshots expected to be disconnected contain Ready/live fixture state.

Tests may use realistic fixtures, but the fixture target must not link into the
shipping application.

---

## 11. Commit and implementation discipline

Each implementation slice must contain:

- one problem statement
- the backend/data contract
- migration if needed
- recovery/rollback behavior
- tests
- native UI if the contract is user-facing
- documentation update
- acceptance evidence

Recommended first commits:

1. test: reproduce production removal response mismatch
2. fix: type removal response and refresh snapshot explicitly
3. test: prove production composition never selects fixtures
4. refactor: move demo fixtures to test-support target
5. fix: make disconnected/empty state authoritative
6. fix: private readable ISO ledger and restore 82/82 tests
7. feat: per-service truth and availability-aware telemetry types
8. feat: durable operation phases and startup reconciliation
9. feat: generation-atomic boot publication

For each commit:

- run the narrow test first
- run the complete package suite
- run relevant Xcode build/UI tests
- inspect git diff and git diff --check
- record the acceptance evidence in this plan’s progress ledger
- do not combine unrelated formatting or old-worktree cleanup

---

## 12. Definition of done

PXE Studio 1.0 is finished only when every item below is true.

### Product truth

- [ ] Shipping app contains no fabricated operational data or demo service.
- [ ] All displayed health, rates, sessions, readiness, and compatibility have
      authoritative evidence and freshness.
- [ ] Unknown/unavailable/stale/unsupported states are explicit.
- [ ] No visible control is inert.

### Backend and data

- [ ] XPC v2 is typed, correlated, deadline-aware, cancellable, and tested.
- [ ] Catalog is normalized with canonical images and multiple locations.
- [ ] Migrations have validated backup/restore and rollback.
- [ ] Operations, audit outcomes, profiles, sessions, events, settings, and
      tombstones are durable.
- [ ] Publication is generation-atomic and restart-recoverable.
- [ ] Source scans are leased/versioned and stale commits are rejected.
- [ ] Stop/emergency stop cannot be starved.
- [ ] Dedicated service identity protects media from other local users.

### Boot capability

- [ ] ProxyDHCP coexistence passes supported router matrix.
- [ ] SeaBIOS and OVMF reach supported Linux installers.
- [ ] Windows VM and physical clients reach Setup and read installation media.
- [ ] Multiple clients boot concurrently within documented budgets.
- [ ] Secure Boot is either fully verified or honestly marked unsupported.
- [ ] Every Ready claim links to exact image/recipe/firmware test evidence.

### Native experience

- [ ] Control Room 2.0 design is implemented across all routes.
- [ ] 900x620, 1440x900, and full-screen layouts pass visual inspection.
- [ ] Empty, loading, stale, disconnected, error, permission, unsupported, busy,
      and large-data states are tested.
- [ ] Keyboard, VoiceOver, increased contrast, reduced motion, and no-color
      differentiation pass.
- [ ] Sidebar labels do not truncate and inspector does not crowd narrow content.
- [ ] Settings, onboarding, menu bar, and lifecycle are real and persistent.

### Quality and release

- [ ] All unit, contract, integration, UI, VM, and release tests pass.
- [ ] No unresolved high/critical security issue.
- [ ] Physical matrix and 24-hour soak pass.
- [ ] Universal app/helper are signed and notarized.
- [ ] Installer, repair, update, rollback, and uninstall pass on a clean machine.
- [ ] SBOM, licenses, source offer, hashes, provenance, privacy, recovery, and
      setup documentation ship.
- [ ] Current known limitations match the product UI and release notes.

No unchecked item may be replaced by marketing language or a fixture screenshot.

---

## 13. Progress ledger

Update this table in the same commit that closes a gate.

| Phase | State | Evidence |
| --- | --- | --- |
| Branch integration | Complete | one canonical `master`; prior worktrees preserved in recovery bundles before consolidation |
| Baseline package build | Pass | direct Xcode 27 beta Swift product build |
| Baseline tests | Pass | 139/139 via direct Xcode 27 beta Swift on 2026-07-28 |
| Full Xcode arm64 build | Pass | unsigned Debug build via direct Xcode 27 beta xcodebuild |
| Universal Xcode build | Environment blocked | beta toolchain has arm64-only compatibility archives; x86_64 link fails |
| Phase 0 truthful baseline | Complete | `5738369`, `0325f52`, `4909e0c` plus the preceding isolated P0 commits; 139/139 package tests and arm64 Debug build-for-testing pass |
| Phase 1 XPC v2 | Complete | `c84e54d`; typed envelopes, `_pxestudio` identity, stop/shutdown lane, lease reclaim, server-derived account identity, identity-aware publication; 151/151 package tests (33 core + 118 service) pass |
| Phase 2 catalog v3 | Not started | |
| Phase 3 events/telemetry | Not started | |
| Phase 4 transactional publication | Not started | |
| Phase 5 boot profiles | Not started | |
| Phase 6 source/library operations | Not started | |
| Phase 7 recipes/Linux | Not started | |
| Phase 8 downloads | Software complete; visual pending | `Docs/validation/S8_OFFICIAL_DOWNLOAD_PROVIDERS_2026-07-29.md`; 26 focused and 270 full-package tests pass; exact arm64 app passes production-content guard; live Downloads screenshot remains |
| Phase 9 Windows | Not started | |
| Phase 10 Secure Boot | Not started | |
| Phase 11 lifecycle contracts | Not started | |
| Phase 12 UI 2.0 | Audit complete; implementation not started | screenshots listed above |
| Phase 13 hardening | Not started | |
| Phase 14 qualification | Not started | |
| Phase 15 release | Not started | |
| Phase 16 competitive expansion | Deferred until 1.0 | |

---

## 14. Known external dependencies and blockers

The finishing chat may implement all repository work autonomously, but these gates
require real user/environment resources and must be reported honestly:

- a working stable Xcode installation and signing identity
- Apple Developer team/notarization credentials
- Sparkle signing key and hosted appcast, if Sparkle is retained
- representative Linux and Windows installation media with legal provenance
- dedicated wired test network/router DHCP access
- multiple USB/Thunderbolt Ethernet adapters
- physical Legacy/UEFI/Secure Boot clients
- permission to install and exercise the privileged helper
- optional test accounts for multi-user ownership cases

When an external gate is unavailable, finish the code, automation, fixtures,
documentation, and exact runbook; mark only that evidence gate blocked. Never
manufacture a pass.

---

## 15. Instructions for the finishing chat

Use Docs/FINISH_PROJECT_CHAT_PROMPT.md as the starting prompt.

The finishing chat must:

- read this file completely before editing
- inspect current status and every worktree without cleaning user work
- keep master at or descended from eff139c
- never merge codex/commit-a-detached-safety-20260726 at all
- never merge codex/commit-b-ui-20260726 wholesale or cherry-pick its remaining
  commits
- start with Phase 0 and keep the progress ledger current
- use parallel agents for bounded backend, UI, tests, and documentation work
- run tests after every slice
- keep fixture code outside the shipping application
- inspect the native app with real disconnected/live states
- stop making support claims until VM/physical evidence exists
- continue phase by phase while safe in-scope work remains

The project is complete when section 12 is checked with reproducible evidence—not
when the UI looks finished or the code merely compiles.
