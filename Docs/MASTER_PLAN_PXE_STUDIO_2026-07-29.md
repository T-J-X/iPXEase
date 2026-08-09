# PXE Studio — canonical recovery and completion plan

**Status:** canonical execution plan

**Plan date:** 2026-07-29

**Product scope:** personal, native macOS PXE appliance for Terry's own controlled LAN

**Canonical branch at handoff:** `master`, after fast-forwarding `codex/master-plan-2026-07-29`

**Recovery baseline before this document:** `c56944e`

**Last proven-good implementation tree:** `05d5b1c` plus the deterministic XcodeGen repair in `e16e562`

**Release principle:** no claim without retained evidence; no fabricated production state

This document replaces
[`MASTER_PLAN_IVENTOY_KILLER_2026-07-28.md`](MASTER_PLAN_IVENTOY_KILLER_2026-07-28.md)
as the source of truth for future implementation work. The paste-ready continuation
prompt is [`NEXT_CHAT_PROMPT_2026-07-29.md`](NEXT_CHAT_PROMPT_2026-07-29.md).
Earlier audits, handoffs, reports, and plans remain historical evidence only.

---

## 1. Executive decision

The user's belief is substantially correct only when the two different meanings of
"Phase 0" are separated:

- **S0 — truthful software baseline:** passed locally.
- **S1 — authenticated XPC v2 and service identity:** passed locally.
- **Q1 — physical IPv4 feasibility test:** not executed. It has no packet capture,
  run record, screenshot set, or cleanup evidence.

Anti Gravity work after S1 was not safe to build upon. Three commits mixed useful
intent with generated logs, one-off rewrite/key scripts, placeholder signing
material, weakened assertions, stale APIs, compile failures, and unsupported
Ready/telemetry claims. They are preserved in Git history but reverted in reverse
order:

| Suspect commit | Recovery commit | Decision |
|---|---|---|
| `3d5ef30` | `8e6a18c` | Reverted mixed protocol/catalog/service hardening and debris |
| `6356cc7` | `ca41d70` | Reverted incomplete Phase 3 journal migration |
| `127942f` | `c56944e` | Reverted incomplete Phase 2 catalog migration |

Do not merge or cherry-pick those suspect commits wholesale. Rebuild their desired
features from the requirements, tests, and current source in small semantic slices.

The recovered committed tree at `c56944e` is byte-for-byte equal to `05d5b1c`.
Commit `e16e562` then regenerates the Xcode project from `project.yml`, adding the
Phase 1 identity source and tests that the checked-in project had omitted.

---

## 2. Evidence snapshot on 2026-07-29

### 2.1 Proven now

- Swift package tests: **282/282 passed** at the S10 checkpoint.
  - `PXECoreTests`: 45
  - `PXEServiceKitTests`: 210
  - `PXEStudioAppTests`: 25
  - `PXEStudioIntegrationTests`: 2
- Xcode Debug application: **arm64 build succeeded** with code signing disabled.
- Production content guard: **passed** against the built app executable.
- XcodeGen repeatability: a second generation produced the same project hash.
- Full command/result detail is retained in
  [`validation/RECOVERY_BASELINE_2026-07-29.md`](validation/RECOVERY_BASELINE_2026-07-29.md).
- Application composition: `StudioServiceEnvironment.makeDefault(...)` always
  selects `ProductionStudioService`, including when obsolete demo environment
  variables are supplied.
- Repository does not currently earn VM, physical-client, Secure Boot,
  Developer ID, notarization, universal-build, completed Windows-installation,
  Nobara, or soak-test claims. Developer ID and notarization are no longer
  prerequisites for Terry's personal R0 lane; they remain optional future
  public-distribution evidence. The exact retained LTSC ISO now passes the local
  import/extraction/publication software gate only.

### 2.2 Toolchain caveat

The host is an Apple M4 Pro Mac with 24 GB memory running macOS 27 beta 4. The
selected `/Applications/Xcode-27-beta-3.app` has an `xcrun` architecture mismatch
on this host. Direct Swift and Xcode binaries work when their SDK and runtime
paths are supplied, which is how this recovery was validated. Before sustained UI
or release work, install and select Apple's
[Xcode 27 beta 4 (27A5228h)](https://developer.apple.com/news/releases/?id=04082026b),
released alongside macOS 27 beta 4 on 2026-07-20.

### 2.3 Reproduction commands for the recovered environment

Swift tests:

```sh
SDKROOT=/Applications/Xcode-27-beta-3.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk \
DYLD_FRAMEWORK_PATH="$PWD/.build/out/Products/Debug:/Applications/Xcode-27-beta-3.app/Contents/Developer/Platforms/MacOSX.platform/Developer/Library/Frameworks" \
DYLD_LIBRARY_PATH="/Applications/Xcode-27-beta-3.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib:/Applications/Xcode-27-beta-3.app/Contents/Developer/usr/lib" \
/Applications/Xcode-27-beta-3.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --parallel
```

Xcode Debug arm64 build:

```sh
SDKROOT=/Applications/Xcode-27-beta-3.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk \
DYLD_FRAMEWORK_PATH=/Applications/Xcode-27-beta-3.app/Contents/Developer/Platforms/MacOSX.platform/Developer/Library/Frameworks \
DYLD_LIBRARY_PATH=/Applications/Xcode-27-beta-3.app/Contents/Developer/usr/lib \
/Applications/Xcode-27-beta-3.app/Contents/Developer/usr/bin/xcodebuild \
  -project PXEStudio.xcodeproj \
  -scheme "PXE Studio" \
  -configuration Debug \
  -derivedDataPath .build/xcode-rebaseline-arm64 \
  build ARCHS=arm64 ONLY_ACTIVE_ARCH=YES \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
```

Production composition:

```sh
Scripts/verify-production-app-content.sh \
  "$PWD/.build/xcode-rebaseline-arm64/Build/Products/Debug/PXE Studio.app"
```

These are recovery commands, not the desired permanent toolchain. Once Xcode is
aligned with the host, `make check` is again the preferred complete local gate.

---

## 3. Evidence language

Every phase, recipe, UI badge, and handoff must use one of these states:

| State | Meaning |
|---|---|
| `FOUNDATION_PRESENT` | Useful precursor code exists, but the phase contract is incomplete. |
| `IMPLEMENTED_LOCAL` | Required code exists and relevant deterministic local tests pass. |
| `GATE_SOFTWARE_PASSED_VISUAL_PENDING` | The complete deterministic software/build gate passed, but required populated-state visual, accessibility, or performance evidence remains open. |
| `GATE_PASSED_LOCAL` | The complete local phase gate, including build and negative cases, passed. |
| `VM_VERIFIED` | The declared VM, firmware, media digest, topology, and entrypoint passed with retained evidence. |
| `PHYSICAL_VERIFIED` | The declared physical client path passed with retained PCAP/runtime/cleanup evidence. |
| `EXTERNAL_BLOCKED` | A named external prerequisite is unavailable; independent repository work may continue. |
| `FAILED` | Evidence shows the declared gate failed. |

Do not collapse these levels. In particular:

- local tests are not a VM boot;
- a VM boot is not a physical ASUS boot;
- one verified distribution/release is not support for its derivatives;
- a signed first-stage binary is not Secure Boot chain proof;
- an ISO filename or digest is not compatibility evidence.

---

## 4. Production truth and no-dummy-data contract

The shipping application may display only:

1. real state observed through the production daemon/service contracts;
2. deterministic state derived from real user-owned media and configuration;
3. honest empty, unavailable, stale, unsupported, disconnected, or action-required
   states.

It must never invent images, clients, IP addresses, sessions, transfer speeds,
health, checksums, firmware, compatibility, Secure Boot, success, or Ready state.

Test fixtures remain allowed and necessary only when all of these are true:

- they live in test support or a separately compiled, visibly labelled visual
  harness;
- the release application cannot link them;
- archive scanning rejects known fixture symbols and values;
- final product screenshots use the production composition with real state or
  honest empty/disconnected state.

No ISO bytes, publisher keys created for convenience, private signing keys,
generated evidence, VM disks, packet captures containing secrets, or user media
belong in Git.

---

## 5. Host, network, emulation, and media baseline

### 5.1 Host and network

- Apple Silicon host: M4 Pro, 24 GB.
- Current physical Ethernet candidate: `en7`, USB 2.5 GbE.
- Physical acceptance topology: one controlled layer-2 LAN/VLAN and exactly one
  existing router DHCP authority.
- PXE Studio stays ProxyDHCP-only. Never enable a competing full DHCP service.

### 5.2 Emulator decision

Use:

- [UTM](https://mac.getutm.app/) for interactive x86-64 emulation and inspectable
  QEMU configuration;
- stable [QEMU 11.0.3](https://www.qemu.org/download/) for reproducible CLI/QMP
  runs; do not use the 11.1.0 release candidate for acceptance;
- SeaBIOS and OVMF paths separately;
- `e1000` or `e1000e`, a fixed unique MAC, network boot first, and no user disk;
- bridged networking to `en7` only on the controlled test LAN.

Do not use QEMU user/shared/NAT networking for an acceptance result. It supplies
its own DHCP/TFTP-capable network and can bypass or compete with the product path.
See the official [UTM network modes](https://docs.getutm.app/settings-qemu/devices/network/network/)
and [QEMU networking documentation](https://www.qemu.org/docs/master/system/devices/net.html).

VMware Fusion cannot run x86 guests on Apple Silicon, and VirtualBox on Arm hosts
requires Arm guests, so neither is suitable for this x86 ISO corpus.

The user authorizes downloading and testing emulator software and official test
media. Downloads must use official sources, be hash/signature verified where the
publisher supports it, and remain outside Git.

### 5.3 Existing ISO inventory

Read-only inventory on 2026-07-29:

| File | Bytes | SHA-256 | Current eligibility |
|---|---:|---|---|
| `ubuntu-24.04.4-desktop-amd64.iso` | 6,655,619,072 | `3a4c9877b483ab46d7c3fbe165a0db275e1ae3cfe56a5657e5a47c2f99a99d1e` | Canonical signed checksum verified; exact S7 Ubuntu Ready media; Q0/Q1 entrypoint proof pending |
| `en-us_windows_11_iot_enterprise_ltsc_2024_x64_dvd_f6b14814.iso` | 5,144,817,664 | `4f59662a96fc1da48c1b415d6c369d08af55ddd64e8f1c84e0166d9e50405d7a` | Exact S9 local qualification candidate; build 26100.1742/en-US/WIM metadata and boot assets verified; publisher provenance and VM/physical Setup evidence pending |
| `en-us_windows_11_consumer_editions_version_26h1_x64_dvd_5208fe5b.iso` | 6,706,413,568 | `eb248ee4681c83bb382066fac0ba5eeb876cc292c673d34add88cf15c2aca691` | Real x64 ISO; provenance unverified; Windows E2E disabled |
| `Nobara-43-Official-2026-04-19.iso` | 7,125,409,792 | `806fc42e5247f828ad07571507564f476f375e4dcc75c7d69c7cead816b24f25` | Real x86-64 ISO; Nobara recipe/support absent |
| `en-us_windows_11_iot_enterprise_version_25h2_x64_dvd_67098cd6.iso` | 7,318,016,000 | `2717211095e362c8005ae1ed36be771f27f2031545b065be1718b6fe717b6b12` | Real x64 ISO; provenance unverified; Windows E2E disabled |
| `en-us_windows_11_business_editions_version_25h2_updated_july_2026_x64_dvd_7af2de2f.iso` | 8,725,317,632 | `340003e37027e373915b521de464f9bab579a341d7eeb058d41dab4390fe3716` | Real x64 ISO; provenance unverified; Windows E2E disabled |
| `en-us_windows_11_consumer_editions_version_25h2_updated_july_2026_x64_dvd_ef10fcb2.iso` | 8,846,768,128 | `e24c57d27f3983910e367a3558f1b7165e3d3d61a8cdba44ec6d8f78822b84f3` | Real x64 ISO; provenance unverified; Windows E2E disabled |

Ubuntu 24.04.4 Desktop AMD64, `SHA256SUMS`, and `SHA256SUMS.gpg` are now
verified and retained as S7 evidence without committing the ISO. The next media
step is the Q0 SeaBIOS/OVMF entrypoint run using this exact digest.

---

## 6. Rebaselined phase matrix

| ID | Phase | State on 2026-07-29 | Gate required to advance |
|---|---|---|---|
| S0 | Truthful software baseline | `GATE_PASSED_LOCAL` | Preserve production-only composition and honest unavailable states |
| S1 | XPC v2 and service identity | `GATE_PASSED_LOCAL` | Preserve typed negotiation, bounds, identity rejection, and app/daemon agreement |
| S2 | Catalog v3 and authoritative persistence | `GATE_PASSED_LOCAL` | Preserve normalized single truth, bounded v4 paging, migrations, authorization freshness, and app/daemon round trips; see `Docs/validation/S2_CATALOG_V3_2026-07-29.md` |
| S3 | Durable operations, events, sessions, telemetry | `GATE_PASSED_LOCAL` | Preserve durable replay, observed sessions/throughput, explicit gaps/staleness, owner-bound sensitive reads, and bounded projections; see `Docs/validation/S3_OPERATIONS_EVENTS_TELEMETRY_2026-07-29.md` |
| S4 | Import, validation, and atomic publication | `GATE_PASSED_LOCAL` | Preserve pre-commit cancellation rollback, exact read-only hybrid ISO mounting and cleanup, capacity admission, restart recovery, backward-decodable journal records, and generation-atomic publication; see `Docs/validation/S4_IMPORT_ATOMIC_PUBLICATION_2026-07-29.md` and `Docs/validation/MACOS_27_HYBRID_ISO_MOUNTING_2026-08-09.md` |
| S5 | Persistent boot profiles | `GATE_PASSED_LOCAL` | Preserve revision-bound CRUD/reordering, exactly one durable default, typed firmware/arguments, profile-authored atomic publication, and app/daemon round trips; see `Docs/validation/S5_PERSISTENT_BOOT_PROFILES_2026-07-29.md` |
| S6 | Sources, discovery, categories, tags, bulk actions | `GATE_PASSED_LOCAL` | Preserve revision-bound recursive reconciliation, explicit discovery states, durable taxonomy, and per-target bulk outcomes; see `Docs/validation/S6_LIBRARY_CONTROL_PLANE_2026-07-29.md` |
| S7 | Trusted recipes and Linux workflows | `GATE_PASSED_LOCAL` | Preserve declarative exact-byte trust, immutable versions, durable provenance, rollback/removal safety, honest Linux tiers, and official Ubuntu evidence; see `Docs/validation/S7_TRUSTED_RECIPE_PACKS_LINUX_2026-07-29.md` |
| S8 | Official and explicit user-trusted download providers | `GATE_SOFTWARE_PASSED_VISUAL_PENDING` | Preserve exact provider/job provenance, bounded resumable transport, verification-before-import, owner-gated XPC v11, safe configured-source lifecycle, and managed history; live screenshot inspection remains; see `Docs/validation/S8_OFFICIAL_DOWNLOAD_PROVIDERS_2026-07-29.md` |
| S9 | Windows orchestration | `IMPLEMENTED_LOCAL` | Preserve exact media qualification, durable metadata, deterministic wimboot/WinPE staging, session-scoped read-only SMB ownership, share-before-unmount cleanup, and app-level Action Required truth; VM/physical Setup evidence remains under Q2; see `Docs/validation/S9_WINDOWS_ORCHESTRATION_2026-07-29.md` |
| S10 | Secure Boot chain | `EXTERNAL_BLOCKED` | Preserve exact iPXE/Ubuntu chain provenance and fail-closed activation; a CA-2011-compatible or newer trusted first stage plus complete Q2-SB evidence is external; see `Docs/validation/S10_SECURE_BOOT_CHAIN_2026-07-29.md` |
| S11 | Settings, helper lifecycle, update, release plumbing | `IMPLEMENTED_LOCAL` | Typed settings, daemon-reserved helper repair/removal, manual signed-update policy, and exact public-release tooling exist; the personal ad-hoc identity/install lane and clean-Mac acceptance remain R0; see `Docs/validation/S11_LIFECYCLE_RELEASE_2026-07-29.md` |
| S12 | Native Control Room UI | `OPERATIONAL_UI_PASSED_VISUAL_SELECTION_BLOCKED` | Truthful feature/preflight state, scoped operations, resumable onboarding, durable Operations center, semantic contrast tests, UI-test compilation, and the focused macOS 27 empty-Devices navigation regression pass; complete live capture, three grounded concepts, Terry selection, runtime accessibility, and performance evidence remain; see `Docs/validation/S12_NATIVE_CONTROL_ROOM_2026-07-29.md` and `Docs/validation/MACOS_27_NAVIGATION_STABILITY_2026-08-09.md` |
| S13 | Security/reliability hardening | `FOUNDATION_PRESENT` | Targeted threat models, bounds, authorization policy, clean negative tests; see `Docs/validation/S13_SECURITY_RELIABILITY_HARDENING_2026-07-30.md` |
| Q0 | VM IPv4 feasibility | `EMULATOR_PRECHECK_DONE` | SeaBIOS and OVMF emulator launch precheck completed; full PCAP-entrypoint gate requires privileged vmnet bridge support and physical-path evidence |
| Q1 | Physical IPv4 feasibility | not executed | ASUS path in the existing physical test plan, including cleanup |
| Q2 | Compatibility qualification | not started | Evidence matrix per exact OS/release/firmware/recipe/build |
| R0 | Personal alpha and release candidate | `IN_PROGRESS` | Build a locally reproducible ad-hoc-signed personal app/helper set, explicit administrator-approved helper install/repair/removal, exact-hash GitHub/manual/Homebrew delivery and rollback, compatible-host build, soak, and recovery evidence. Developer ID/notarization is deferred to an optional public lane |
| X0 | Competitive expansion | required after R0 for the all-phases Goal Mode run | Close every scoped track under the repeated capability/evidence contract |

“Started” means precursor code exists. It does not mean a phase gate passed.

### Image Library V2 location and source-identity status — 2026-08-02

The historical S2 and S6 local gates remain valid for their bounded schema,
migration, source-observation, taxonomy, and bulk-metadata criteria. They did
not prove the complete storage and deletion contract in IL-11–IL-15 and
IL-29–IL-32.

The 2026-08-01/02 semantic and control-plane slices make every persisted
image-location row inspectable through a bounded, revision-bound, redacted XPC
contract. The helper never returns reusable security-scoped bookmark authority.
The native Image Library now shows managed, referenced, or hybrid storage and
every independently recorded availability state. An authorized owner can attach
a reference only after a read-only descriptor proves the exact canonical size
and SHA-256, safely detach that reference without deleting user bytes, and select
another persisted managed primary while PXE services are offline. The same
foundation preserves multiple managed locations and resolves aggregate
managed-copy removal to exact location IDs. Confirmed managed deletion seals
every selected path's file identity during preflight, stages every copy, restores
it on a pre-commit failure, and records the deleted location as Missing after
commit. A disclosed available non-primary managed location can now be deleted
independently through a protocol-v13 exact-target preflight. The helper verifies
the retained primary's canonical bytes, returns the complete redacted
remaining-location consequence, preserves canonical readiness and referenced
user files, and proves crash recovery/replay from the exact location's durable
Missing state.

The descriptor-verification foundation added protocol v14 and catalog schema 11.
The helper independently binds the saved
source-folder bookmark, validated relative path, per-file bookmark, and read-only
XPC descriptor to one file, then hashes it outside the runtime and catalog
mutation lanes. The short commit rechecks the source revision and complete
observation fingerprint. An exact digest-and-size match creates or reuses an
available referenced, non-primary location on an existing canonical image; an
unmatched observation records verification evidence but remains non-canonical
and non-bootable. Later scans propagate missing, offline, permission-blocked,
changed, and restored availability to linked locations, and the ISO Folders
sheet exposes an explicit Verify Identity action. The implementation boundary is
recorded in
[`validation/SOURCE_OBSERVATION_RECONCILIATION_2026-08-02.md`](validation/SOURCE_OBSERVATION_RECONCILIATION_2026-08-02.md);
its complete local gate passes.

That schema-11 commit is protected by a post-hash descriptor/bookmark authority
recheck and a final cancellation/deadline gate. Its bounded command receipt is
written atomically with the source, identity, location, and catalog revisions,
survives daemon restart and mutable source deletion, rejects command collisions,
and replays the exact committed response without rehashing. Late XPC cancellation
cannot replace a terminal committed result, and client retry is limited to
transport interruption or an indeterminate local deadline.

The referenced-admission extension advanced the control plane to protocol v15
and catalog schema 12. After Verify Identity produces `verifiedUnmatched`, the ISO Folders
sheet offers a separate **Add to Library as Reference** action. Admission carries
the exact prior observation fingerprint, SHA-256, and byte count, then repeats
the descriptor/bookmark/path seal and byte verification. The atomic transaction
either attaches the reference to a concurrently existing exact canonical digest
or creates a referenced-only canonical image with that location as its primary.
Schema-12 receipts bind the command intent and admission evidence; migrated
schema-11 receipts remain verify-only.

The new canonical record is deliberately unknown and `Action Required`, with no
managed ISO filename, recipe, boot profile, extracted assets, integrity/readiness
claims, or boot publication. Its user-owned file is neither copied nor deleted.
Readiness, publisher, Windows-session, and runtime consumers continue to require
a managed ISO path. Its complete repository software gate, universal unsigned
build, production-content checks, Q2 workflow smoke, and repeatable XcodeGen
output pass, with exact evidence retained in the linked validation record. The
built app's real empty/disconnected states were inspected
without visible overlap; populated ISO/reference rows and runtime accessibility
evidence remain, so the slice is `GATE_SOFTWARE_PASSED_VISUAL_PENDING`; see
[`validation/REFERENCED_IMAGE_ADMISSION_2026-08-02.md`](validation/REFERENCED_IMAGE_ADMISSION_2026-08-02.md).

Protocol v16 adds the separate **Prepare for PXE** path without changing catalog
schema 12. It is offered only when an available attached source observation
still identifies the exact Action Required referenced primary. The daemon
rechecks that complete authority, copies and hashes the ISO into journaled
managed staging, classifies the managed copy, extracts bounded recipe assets,
evaluates readiness, and commits a new managed primary while retaining the
original user-owned reference as secondary. A requested initial manual profile
is created only for a genuinely Ready result. The original ISO is never mutated
or included in cleanup targets.

The preparation journal stores a pathless request/result receipt and requires
the exact managed-location identity for commit visibility; the pre-existing
canonical row alone can never satisfy replay. Pre-commit cancellation/deadline
failure rolls back metadata and attempts exact managed-file cleanup; any cleanup
failure stays durably pending for startup retry. A committed preparation remains
authoritative while publication or working-path cleanup retries. The native
Image Locations flow exposes confirmation, real cancellation, inline retry
while exact authority remains eligible, authoritative Ready, and
completed-but-blocked states without inventing progress or bootability. The
implementation and focused tests are recorded in
[`validation/REFERENCED_IMAGE_PREPARATION_2026-08-02.md`](validation/REFERENCED_IMAGE_PREPARATION_2026-08-02.md).

This is now a real user-facing managed/referenced/hybrid catalog and preparation
workflow, but not complete Image Library V2 or iVentoy-class qualification. A
complete cache-class deletion model, separately authorized user-owned file
deletion, populated visual/accessibility evidence, retained publication proof,
and the Q0/Q1/Q2 hardware entrypoint matrix remain open or fail closed.
Accordingly IL-11–IL-15 and IL-29–IL-32 are not collectively closed, although
IL-12 and IL-30 have complete local admission evidence. These slices must not be
cited as closing Image Library V2, Q0/Q1/Q2, or iVentoy parity.

---

## 7. Phase contracts

### S0 — truthful software baseline

Keep closed. Required invariant:

- production composition under every ordinary environment;
- fixture symbols absent from the application archive;
- removal/state/health contracts remain typed;
- missing telemetry remains unavailable;
- failed or interrupted publication cannot expose a false Ready generation.

### S1 — XPC v2 and identity

Keep closed. Required invariant:

- explicit version negotiation and bounded request/response/event messages;
- reciprocal app/helper identity checks;
- unknown/newer/oversized/malformed messages fail closed;
- app DTOs and daemon protocol evolve in the same commit;
- generated Xcode project includes all S1 sources and tests.

### S2 — catalog v3

Rebuild first. Do not recover the old rewrite script or generated database.

Deliver:

- normalized schema for canonical images, observations, sources, operations,
  profiles, sessions, recipes, providers, evidence, categories, and tags;
- explicit versioned migrations with pre-migration backup and transactional
  rollback;
- rejection of unsupported future schemas;
- byte-preserving upgrade fixtures from every supported schema;
- daemon-authoritative CRUD and app integration;
- no dual JSON/SQLite sources of truth.

Close only when migration interruption, reopen, downgrade/rollback policy,
duplicate reconciliation, and production app round trips pass.

### S3 — operations, events, sessions, telemetry

Build on S2, not beside it.

- durable operation phases and recovery;
- monotonic event cursor/replay with bounded retention;
- real session lifecycle from observed boot/client events;
- service-specific health from supervisors/listeners;
- throughput only from measured transferred bytes over elapsed monotonic time;
- unavailable/stale states when observation is absent;
- app Activity, Sessions, menu bar, and diagnostics derived from the same stream.

### S4–S6 — library control plane

Finish safe import, source reconciliation, persistent profiles, taxonomy, and bulk
operations as one authoritative model, but ship them in small commits:

1. import and media validation;
2. generation-atomic publication and rollback;
3. profile persistence and typed arguments;
4. source recursion/reconciliation and offline/missing semantics;
5. categories/tags;
6. bulk mutations with per-target results and selection preservation.

No source disappearance or scan error may silently delete user records.

### S7–S10 — boot capability

Recipes are declarative data, never executable plugins. Each recipe declares:

- exact distribution/release/architecture/firmware scope;
- required layout and assets;
- typed kernel arguments and source strategy;
- bounded extraction/capacity/ownership/rollback;
- provenance/signature/hash policy;
- regression fixtures and retained boot-evidence references;
- pack version, activation, rollback, and compatibility rules.

Qualify Ubuntu first. Treat Nobara as its own unsupported derivative until its own
recipe and evidence exist. Exact LTSC media now has local WinPE preparation, SMB
lifetime, boot entry, cleanup, and real-media import evidence. Windows stays
Action Required in the app until VM and physical Setup entrypoint evidence pass;
all other Windows digests remain unqualified. Secure Boot requires the entire
loaded chain, not merely a signed shim. S10 now pins the exact iPXE 2.0.0
first-stage, signed SNP child, wimboot, Ubuntu distribution shim, kernel, and
unsigned-initrd integrity facts. An isolated `SecureBoot=01` OVMF run rejected
the current CA-2011-signed first stage, so activation stays Action Required until
a compatible first stage and complete Q2-SB network/entrypoint evidence exist.

### S11 and R0 — lifecycle and release

S11's existing local implementation includes versioned preferences, manual
Ed25519-authenticated Sparkle updates, authoritative termination, an atomic
daemon maintenance reservation for helper replacement, and exact
Developer-ID archive/package/appcast identity tooling. See
`Docs/validation/S11_LIFECYCLE_RELEASE_2026-07-29.md`.

Terry's current R0 is a personal, self-hosted product lane and does not require
an Apple Developer membership, the App Store, or notarization. It remains
`IN_PROGRESS`, not externally blocked. Before calling that lane usable:

- add and test a bounded ad-hoc app/helper peer-identity policy instead of
  assuming an Apple team identifier;
- produce a reproducible ad-hoc-signed application and helper set;
- install/approve/repair/remove the helper through an explicit administrator
  action on the target compatible Mac;
- prove no privileged listener before Start and complete cleanup after Stop/Quit;
- finalize owner/admin authorization;
- publish exact hashes and rollback instructions through Terry's GitHub, with a
  manual package and/or personal Homebrew cask/formula;
- validate the target host architecture or explicitly narrow the supported host
  scope;
- test replacement/update, rollback, interrupted replacement, and removal;
- run the defined soak and recovery matrix.

Developer ID signing, notarization, stapling, public Gatekeeper acceptance, and
a production Sparkle feed remain an optional later public-distribution gate.
They must not be claimed by the personal artifact and do not block R0.

### S12 — native 2026 Control Room

Keep SwiftUI/AppKit. Do not replace the application with React, Electron, a web
view, or a generic dashboard template.

The no-regret operational UI slice is implemented locally: daemon-epoch
arbitration, typed feature state, revision-safe command domains, current
preflight truth, resumable onboarding, durable Operations presentation,
semantic contrast checks, and production UI-test compilation pass with 565
package tests. Focused production-composition UI automation now also proves the
macOS 27 empty-Devices navigation correction and main-window reuse. The visual
phase is not complete: the complete production-state capture and runtime
accessibility/performance matrix remain open, and the required three grounded
concepts plus Terry selection have not occurred. See
`Docs/validation/S12_NATIVE_CONTROL_ROOM_2026-07-29.md` and
`Docs/validation/MACOS_27_NAVIGATION_STABILITY_2026-08-09.md`.

The visual north star remains
[`design/PXE_STUDIO_DESIGN_SYSTEM.md`](design/PXE_STUDIO_DESIGN_SYSTEM.md):

- 65% quiet graphite/near-black navy working surface;
- 25% peripheral cosmic violet/cyan atmosphere;
- 10% semantic and primary-action color;
- system Liquid Glass on navigation, toolbar, inspector chrome, grouped primary
  controls, selection, and transient overlays;
- stable low-chroma tables, logs, evidence, warnings, and destructive flows.

Avoid particles, glowing card soup, full-window blue wash, decorative live
metrics, fake topology, idle pulsing, and glass behind every block.

The UI sequence is:

1. Capture every current native screen in real empty/disconnected and available
   states.
2. Run `product-design:audit` against the existing design system and code.
3. Produce exactly **three** grounded whole-screen directions with Product Design
   ideation and ImageGen; do not invent data.
4. Have Terry select one direction before changing the visual language.
5. Lock one token set after side-by-side screenshot comparison; resolve the
   current documentation/code color drift instead of adding more effects.
6. Implement with native SwiftUI and the current Xcode SwiftUI skills.
7. Compare reference and implementation at the same viewport/state; maintain a
   visible mismatch ledger until resolved.

Current design-token candidates must be reconciled rather than blended:

| Role | Design document | Current code example |
|---|---|---|
| canvas | `#090C14` | `#0E1017` |
| surface | `#11161F` | existing derived surfaces |
| raised surface | `#181F2A` | existing derived surfaces |
| indigo action | `#6553D6` | `#615CFA` |
| cyan status | `#5AD5E7` | `#1CC7EB` |
| mint success | `#4DD488` | `#33D6A8` |
| destructive/error | `#FF6B63` | `#FA5C85` |

Use Apple's current native guidance:

- [Materials HIG](https://developer.apple.com/design/human-interface-guidelines/materials)
- [SwiftUI and Liquid Glass at WWDC26](https://developer.apple.com/videos/play/wwdc2026/269/)
- [`GlassEffectContainer`](https://developer.apple.com/documentation/swiftui/glasseffectcontainer)
- [Accessibility HIG](https://developer.apple.com/design/human-interface-guidelines/accessibility/)
- [SwiftUI performance](https://developer.apple.com/videos/play/wwdc2025/306/)

Add a native non-interactive macOS 26 glass/material path and use macOS 27
interactive glass where appropriate. Group adjacent glass effects for rendering
efficiency. Remove custom backgrounds that fight system toolbar/sidebar material.

UI acceptance:

- Dark and Light appearances;
- Increase Contrast and Reduce Transparency combinations;
- Reduce Motion and Differentiate Without Color;
- text contrast at least 4.5:1, non-text controls/focus at least 3:1;
- full keyboard traversal, visible focus, menu shortcuts, VoiceOver grouping;
- no hover-only action and no color-only status;
- XCUI accessibility audits;
- Instruments checks with SwiftUI, Time Profiler, and Hangs and Hitches;
- production composition screenshots only.

Web frontend, shadcn, React, Sites, and web-browser build skills are intentionally
out of scope because this is a native macOS application. Figma-to-SwiftUI becomes
relevant only if a Figma source is deliberately introduced.

### S13 — security/reliability hardening

S13 now has explicit startup recovery tests for SMB ownership recovery:

- valid persisted shares are reclaimed on cold start by `cleanUpOrphans()`;
- malformed ledger names are rejected before mutation;
- out-of-scope paths are rejected before recovery executes.
- SMB share crash/restart behavior now accepts snapshots with reset revisions.
- heartbeat continuity and degradation pressure now round-trip through offline/online transitions
  (`HeartbeatMonitoringTests`, `SnapshotArbitrationTests`).
- system-sleep/wake transitions detach helper observations and reconcile via refresh.
- interface churn and force-quit paths preserve honest state and explicit recovery markers.
- library-source and image-removal transport-response boundaries are now explicitly validated
  (`DaemonXPCV2Tests`), including command binding, source-metadata consistency, and request limits.

Remaining S13 work is now primarily host/toolchain parity and environment-independent
verification around the completed authorization/transport hardening surface.

This lane now also includes library-source list request/response boundary validation, and that
check is now represented in `Docs/validation/S13_SECURITY_RELIABILITY_HARDENING_2026-07-30.md`.
See `Docs/validation/S13_SECURITY_RELIABILITY_HARDENING_2026-07-30.md`.

### X0 — competitive expansion after the working R0 product

R0 is the working personal-product milestone. Because Terry has explicitly asked
Goal Mode to complete all phases, the goal remains active after R0 and continues
through these X0 tracks:

- IA32 UEFI and ARM64 UEFI client boot chains;
- direct read-only ISO-internal HTTP service with bounded cache and strict paths;
- NFS and/or iSCSI transports, each with a separate capability/security review;
- privacy-preserving client inventory and vendor attribution;
- client groups, MAC filters, schedules, per-device defaults, and matrix boot;
- system/profile passwords with modern password hashing and no plaintext menus;
- Linux cloud-init/autoinstall, Kickstart, Preseed, Ignition, and Windows unattend;
- signed, previewable script/config/driver injection bundles;
- consented, bounded, redacted boot-log upload;
- optional authenticated remote administration, disabled by default;
- custom boot-menu themes with signed assets and accessible fallbacks.

Each track closes only after all of these exist:

- backend capability and a durable model;
- threat model and security-diff validation;
- cancellation, rollback, cleanup, and recovery;
- native UI with honest unavailable/unsupported states;
- automated positive and negative tests;
- VM proof and physical proof wherever the capability reaches a preboot client;
- accurate documentation and capability evidence.

An X0 track may be explicitly declared infeasible only with retained research and
Terry's written de-scope decision. Silent omission does not complete the phase.

---

## 8. VM and physical qualification matrix

Every run records Git commit, app build identity, emulator version, complete QEMU
arguments, firmware, NIC model/MAC, bridge/interface, media filename/bytes/digest,
timestamps, console, PCAP, screenshots, outcome, and cleanup.

| Gate | Firmware/NIC | Media | Terminal success |
|---|---|---|---|
| Q0-A | SeaBIOS + `e1000` | no installer required | DHCP lease remains router-owned; ProxyDHCP → `undionly.kpxe` → real menu |
| Q0-B | OVMF + `e1000e`, Secure Boot off | no installer required | ProxyDHCP → EFI bootstrap/fallback → real menu |
| Q0-C | OVMF + `e1000e`, Secure Boot off | verified Ubuntu 24.04.4 | kernel/initrd/source path reaches installer/live welcome |
| Q1 | ASUS physical firmware path + `en7` | same verified Ubuntu digest | complete physical plan terminal success and cleanup |
| Q2-Linux | declared firmware matrix | exact supported Linux recipe/release | intended installer/live entrypoint |
| Q2-Windows | declared firmware matrix | exact qualified Windows media | intended WinPE/setup entrypoint with SMB cleanup |
| Q2-SB | Secure Boot on | exact signed chain and recipe | intended entrypoint with full chain evidence |

Use no writable VM disk, or only a disposable snapshot. Never install to or mutate
a user disk. Stop services, unmount media, remove temporary shares, close captures,
and preserve the required evidence after every run.

The physical Q1 gate remains governed by
[`PHASE0_PHYSICAL_IPV4_TEST_PLAN.md`](PHASE0_PHYSICAL_IPV4_TEST_PLAN.md).

---

## 9. Ordered execution

Run work in these lanes, but merge only when dependencies are satisfied:

```mermaid
flowchart LR
  S0["S0 truth ✓"] --> S1["S1 XPC v2 ✓"]
  S1 --> S2["S2 catalog v3"]
  S2 --> S3["S3 operations/events"]
  S2 --> L["S4-S6 library/profile control plane"]
  S3 --> B["S7-S10 boot capability"]
  L --> B
  B --> Q0["Q0 VM proof"]
  Q0 --> Q1["Q1 physical proof"]
  Q1 --> Q2["Q2 compatibility"]
  Q2 --> R0["R0 personal release"]
  S1 --> UI["S12 design concepts"]
  S3 --> UI2["S12 production implementation"]
  L --> UI2
  UI --> UI2
  UI2 --> R0
```

Immediate order:

1. align Xcode 27 with macOS 27 and export Apple's current Xcode coding skills;
2. re-run the full clean local gate;
3. install UTM/QEMU from official sources and record exact versions/hashes;
4. download and verify Ubuntu 24.04.4 without adding media to Git;
5. implement S2 catalog v3 in small migrations/tests;
6. in parallel, capture the current native UI and create exactly three real-state
   whole-screen directions;
7. close S2 before building S3 on its schema;
8. exercise Q0 when the truthful Ubuntu recipe path is ready;
9. run Q1 only on the controlled physical topology;
10. continue through qualification and the working R0 personal release;
11. continue through every X0 track before completing the all-phases Goal Mode
    objective.

---

## 10. Commit, review, and closure discipline

Each implementation slice must:

- begin from a clean, named branch;
- inspect all worktrees before mutation;
- use small semantic commits with tests;
- update this plan's phase/evidence record in the same commit that closes a gate;
- preserve unrelated user files, archives, media, and worktrees;
- never clean/reset/delete another worktree;
- never push unless Terry explicitly asks;
- never make a support or completion claim from code presence alone.

Every phase closure record contains:

```text
Phase:
State:
Commit(s):
Exact tests/builds:
Evidence directory:
Observed terminal result:
Negative cases:
Rollback/recovery result:
Unmet criteria:
External blocker:
Next executable action:
```

Recommended evidence location, outside the source tree when it contains large or
sensitive artifacts:

```text
/Users/terry/Documents/PXE-Evidence/<date>/<gate>-<run-id>/
```

Commit only a small redacted manifest/reference when repository traceability is
needed.

---

## 11. Definition of done for Terry's personal 1.0

PXE Studio 1.0 is done only when:

- all shipping state is real, derived, or honestly unavailable;
- S0–S13 required contracts and tests pass;
- a clean generated project and release archive build reproducibly;
- the helper lifecycle and the declared personal distribution path pass on a
  compatible clean Mac: reproducible ad-hoc signing, administrator-approved
  install, peer rejection, replacement/update, rollback, and uninstall;
- Q0 and Q1 pass with verified Ubuntu media and retained evidence;
- each advertised OS/release/firmware combination has its own Q2 evidence;
- Windows and Secure Boot are either proven at their declared scope or clearly
  labelled Action Required/unsupported;
- the selected native UI is polished, accessible, performant, and fully backed by
  production contracts;
- a 24-hour bounded soak and crash/restart/recovery matrix passes;
- documentation, in-app claims, recipe capability records, and retained evidence
  agree.

Developer ID, notarization, stapling, public Gatekeeper acceptance, and App
Store distribution are required only if a later public release advertises them;
they are not part of Terry's current personal 1.0 definition.

Competitive expansion can follow. It must not delay an honest, beautiful,
reliable personal build.

### Definition of done for the all-phases Goal Mode objective

The overall all-phases goal is complete only after the personal 1.0 definition
above passes and every X0 track is implemented and accepted under its repeated
contract, or Terry explicitly de-scopes an infeasible track after reviewing its
evidence. A progress report, plan update, code-only implementation, unit-test-only
result, UI concept, or external blocker is not completion.

---

## 12. Document authority

Use documents in this order:

1. [`GOAL_MODE_START_HERE_2026-07-29.md`](GOAL_MODE_START_HERE_2026-07-29.md) when
   creating the long-running task;
2. this plan;
3. [`REQUIREMENTS_LEDGER.md`](REQUIREMENTS_LEDGER.md) for product requirements;
4. [`design/PXE_STUDIO_DESIGN_SYSTEM.md`](design/PXE_STUDIO_DESIGN_SYSTEM.md) for
   the existing visual system;
5. [`PHASE0_PHYSICAL_IPV4_TEST_PLAN.md`](PHASE0_PHYSICAL_IPV4_TEST_PLAN.md) for Q1;
6. current source, tests, Git history, and newly retained evidence.

These are historical and must not override current status:

- `MASTER_PLAN_IVENTOY_KILLER_2026-07-28.md`;
- `FINISH_PROJECT_CHAT_PROMPT.md`;
- `MASTER_HANDOFF_PXE_STUDIO_V2.md`;
- `PXE_STUDIO_V2_INTEGRATION_CHAT_PROMPT.md`;
- `PXE_STUDIO_IMPLEMENTATION_AUDIT.md`;
- `INTEGRATION_REPORT_2026-07-26.md`.
