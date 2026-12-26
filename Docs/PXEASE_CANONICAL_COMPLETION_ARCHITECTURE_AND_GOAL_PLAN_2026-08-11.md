# PXEase canonical completion architecture and Goal Mode execution plan

> **Current reading note — 30 September 2026:** The complete original plan and
> companion handoff were reread for the current whole-project reconciliation.
> The August snapshots and prompts below remain historical. Use the
> [dated reconciliation in Section 23](#23-whole-project-reconciliation--30-september-2026),
> [v5 scope](validation/R0_EXECUTION_SCOPE_2026-08-29-v5.md), and
> [current completion runbook](validation/PROJECT_COMPLETION_RUNBOOK_2026-09-30.md)
> before acting. Section 15 and Section 19.1 remain the full completion criteria;
> the September UI campaign does not close them. **R0 remains OPEN.**

**Plan ID:** PXEASE-CAP-2026-08-11
**Prepared:** 11 August 2026, Europe/London
**Repository:** `/Users/terry/Documents/PXE`
**Starting branch and commit observed while planning:** `master` at `d3d2439a43d95b9f85643fead6d2cad982464eb0`
**Source-changing baseline:** `2fc95d2`
**Authority:** live repository and retained evidence, then `PXEASE_COMPLETE_PROJECT_STATUS_AND_NEXT_CHAT_HANDOFF_2026-08-11.md`
**Status:** execution architecture, not completion evidence
**Default execution target:** complete and freeze one evidence-qualified R0; X0 is a separate post-R0 goal

> This file is the single control document for the completion run. It does not claim that PXEase, any OS family, Secure Boot, unattended installation, a client boot, public distribution, or X0 is complete. A later implementation task must earn every claim through the gates below.

## 0. The one-line Goal Mode prompt

In Codex, select **Luna** with reasoning set to **High**, open `/Users/terry/Documents/PXE`, and paste this single line:

```text
/goal Complete and freeze PXEase R0 by reading and executing /Users/terry/Documents/PXE/Docs/PXEASE_CANONICAL_COMPLETION_ARCHITECTURE_AND_GOAL_PLAN_2026-08-11.md in dependency order; first freeze its default R0 ExecutionScopeRecord, continue every safe independent lane, and do not mark the goal complete until every MUST gate and Section 19.1 is proved, pausing only for a named Human Gate, an emergency safety stop, or the bounded-blocker rule.
```

Model and reasoning selection are UI choices; they are deliberately not encoded into the slash command. The official Goal Mode pattern is `/goal <objective>` with one durable objective and a verifiable stopping condition. See [OpenAI: Follow a goal](https://learn.chatgpt.com/use-cases/follow-goals).

R0 is the bounded “finish the product” objective. After R0 is frozen, X0 can be launched separately with the second one-line prompt in Slice U. Keeping them separate follows Goal Mode’s one-durable-objective guidance and prevents open-ended competitive expansion from delaying a usable release.

## 1. Goal contract

### 1.1 Objective

Finish PXEase from the clean 11 August 2026 baseline while preserving the completed native UI, media catalog, publication, helper identity, authorization, fail-closed, and boot-profile foundations. Deliver a usable installed PXEase application whose claims match real evidence across local operation, VM clients, the declared vendor-neutral IPv4 network-boot path, helper lifecycle, update/distribution, accessibility, performance, and soak testing.

### 1.2 Verifiable stopping condition

The goal is complete only when all of the following are true:

1. Every required R0 slice A–T has an accepted exit record.
2. The frozen `ExecutionScopeRecord` classifies and closes every R0 slice, smoke, and support-matrix row without silent de-scope.
3. Every supported OS/firmware/automation combination has exact artifact-, generation-, topology-, and result-bound qualification evidence.
4. Unsupported or unproved combinations remain visibly fail closed.
5. The final installed application—not a DerivedData copy—passes the complete in-scope smoke, UI, lifecycle, release, and 24-hour soak matrices.
6. A fresh clone at the final commit passes the canonical arm64 gate, explicit Release verification, production-content checks, package/signature checks, and documentation consistency audit.
7. The final branch is clean, all intended commits are retained, the agreed remote is synchronized through the authorized push/merge gates, and no user-owned change or media has been lost.

Tests alone, a generated menu, a running daemon, a successful package install, a workflow scaffold, a screenshot, or a VM reaching firmware is never the stopping condition.

### 1.3 Frozen R0 ExecutionScopeRecord

The current authority is `Docs/validation/R0_EXECUTION_SCOPE_2026-08-12-v4.md` (`R0-ESR-2026-08-12-v4`). The prior v3 record remains the historical source of its earlier evidence and is superseded for current bindings.

Before the first mutation, Slice A creates and freezes a tracked `ExecutionScopeRecord`. It classifies every A–T exit, every named smoke row in Section 15’s S00–S44 series, and every OS/firmware/manual/unattended/driver/Secure-Boot/distribution row as:

- `MUST`: required to close R0;
- `CONDITIONAL(<exact predicate>)`: the predicate is frozen before implementation and later resolves to `MUST` or `OUT_OF_SCOPE` with evidence;
- `OUT(<approval reference>)`: deliberately excluded by this plan invocation or a later explicit owner decision.

Invoking the default R0 prompt approves the defaults below. A later scope change requires a dated owner decision recorded in the scope file; the agent may never silently mark a difficult gate `OUT`.

| R0 surface | Default classification |
|---|---|
| Slice exits A–T | `MUST`; a conditional smoke below changes only the named capability, not the rest of its slice |
| S00–S23 series | `MUST`; S08 is deliberately split into S08P/S08A/S08B, S14 into S14A/S14B, and S19N is an additional named threat gate, so every one of those rows is individually required |
| S24 Windows BIOS Q2 | `OUT(default R0 has no Windows BIOS support claim)` |
| S25 Windows UEFI Q2 | `MUST` |
| S26 exact signed driver folder/Load Driver | `MUST` |
| S27 Windows ADK/DISM injection worker | `MUST` |
| S28 Windows unattended UEFI | `MUST` |
| S29 bounded custom recipe/boot | `MUST` |
| S30 Secure Boot OVMF | `CONDITIONAL(a legally distributable exact signed chain and matching firmware trust state can be qualified)`; prefer a 2023-signed chain, while any retained 2011 compatibility path is separate and exact; a false predicate requires an accepted fail-closed Unsupported decision |
| S31 representative physical x86_64 IPv4 non-destructive client path | `MUST` |
| S32 representative physical x86_64 IPv4 admission/resource-selection path | `MUST`; no vendor-specific storage-driver/RST/VMD proof is required |
| S33 representative physical unattended disk install | `CONDITIONAL(Terry approves the exact disposable/backed-up physical disk after the non-destructive gate)` |
| S34 representative physical Secure Boot | `CONDITIONAL(S30 passes and Terry approves the exact firmware change)`; otherwise an accepted fail-closed Unsupported decision closes only this row |
| S35 private/personal helper lifecycle | `MUST` |
| S36 public Developer ID distribution | `CONDITIONAL(Terry selects a public lane and supplies usable Developer ID/notary authority)`; otherwise R0 is explicitly personal/local |
| S37–S44 | `MUST`; S42 applies the exact selected personal or public distribution expectations |
| Linux client matrix | Ubuntu x86_64 BIOS and UEFI manual plus unattended are `MUST` |
| Windows client matrix | Windows 11 x86_64 UEFI manual, driver-folder, true injection, and unattended are `MUST`; Windows BIOS is `OUT` by default |
| Physical matrix | A representative supported x86_64 client may satisfy the non-destructive IPv4 network-boot and admission/resource-selection rows; BIOS/UEFI is capability-based, with no legacy-BIOS requirement on UEFI-only hardware; physical disk install and Secure Boot use S33/S34 predicates |
| macOS runtime matrix | exact declared minimum (currently 26.0), requested 26.5, and current 27 are `MUST` |
| Distribution matrix | personal/local lane is `MUST`; public lane uses the S36 predicate |

Executed smokes remain only `PASS`, `FAIL`, or `INCONCLUSIVE`. A predicate that resolves false or a planned exclusion is recorded as `OUT_OF_SCOPE` with its approval/evidence; it is never recorded as PASS. The scope record also freezes media/edition, firmware, architecture, terminal outcome, physical device, distribution lane, and what “Unsupported” is allowed to close.

### 1.3.1 Owner-approved ExecutionScopeRecord amendment — 2026-08-11T21:41:34Z

The owner removed ASUS-specific acceptance, RST/VMD behavior, exact ASUS
hardware, and ASUS-specific driver-material dependencies from R0. This dated
amendment supersedes those portions of the default table above without
rewriting historical evidence or ledger rows. Historical vendor-specific
records are informational/optional only and cannot satisfy a current gate.

The R0 product claim is vendor-neutral IPv4 PXE/network boot. The required
network/data-plane proof remains DHCP/ProxyDHCP on 67/68/4011, TFTP on 69,
configured HTTP boot resources on 8080, interface binding, no-listener-before-
Start, correct client admission and resource selection, cleanup, and the
declared Linux/Windows boot paths. Representative QEMU/VM evidence is valid;
where a physical-client increment remains useful, any representative supported
x86_64 client is valid. BIOS and UEFI are capability-based; a UEFI-only client
is not failed for lacking legacy BIOS capability.

S31 and S32 therefore cover representative physical IPv4 client admission,
resource selection, and non-destructive network-boot outcomes. S33 and S34
retain only their existing disposable-disk and Secure-Boot predicates. No
ASUS/RST/VMD gate, estimate, completion claim, or exact vendor hardware is a
remaining R0 dependency.

After this amendment the S00–S44 catalog still has 49 named rows: 2 are
explicitly `OUT_OF_SCOPE`, 9 have a PASS/subset status in the current audit,
and 38 are non-terminal (`OPEN`, `IN_PROGRESS`, `INCONCLUSIVE`, or
conditional/open). Five of the PASS/subset rows explicitly retain broader
open proof, so 43 rows still have closure work when those bounded subsets are
counted. No fixed clock ETA is claimed; the remaining completion boundary is
the execution of those rows and named Human Gates, without the removed ASUS
hardware dependency.

### 1.3.2 Owner-approved Windows driver-source amendment — 2026-08-11T22:10:08Z

Referenced driver sources are required for both attended and unattended
Windows 10/11 deployment and are inserted into the existing dependency order
after reference-in-place `SourceLease` and before DISM injection/unattended
Windows implementation. A single typed `DriverSource`/`DriverPackage` catalog
serves both modes. Sources are extracted-folder references in place; an
optional ZIP is inspected safely and extracted only to a bounded disposable
PXEase-derived/session cache. Neither the original folder/archive nor the
original ISO/WIM may be copied or mutated.

The catalog records provider, class, date/version, catalog and payload
closure, architecture/decorated OS constraints, exact PnP hardware IDs,
source identity/digest, signature/trust result, license and provenance.
Selection is by exact compatible hardware ID, architecture and OS—not
generation labels. Packages may be marked attended Setup, unattended Setup,
or both. Attended Setup exposes a clearly named per-session read-only SMB2/3
repository for Load driver with scoped one-time credentials and teardown;
HTTP alone is not a Setup browse mechanism. The NIC-missing case is explicitly
routed to derived `boot.wim` bootstrap servicing; a network share cannot solve
a missing WinPE NIC driver. Manual Load driver remains available as a
fail-closed recovery path even when unattended selection or DISM injection is
offered.

Unattended profiles bind a target hardware inventory to an explicit reviewed
set of signed INF/CAT/payload hashes and service only the required packages at
the correct WinPE, `windowsPE`, offlineServicing/PnP, or first-boot phase.
Automatic selection is previewed before Start. Missing, stale, unavailable,
wrong-HWID, wrong-architecture/OS, unsigned, tampered, or unverifiable
packages stop before disk mutation and offer attended recovery. No credentials
enter answer files, logs, command lines, evidence or packet captures; all
session mappings, answer files and caches are removed on success and failure.
Intel, AMD and other vendors use the same schema and fixture workflow.

The supplied external archive `/Volumes/Ventoy/Drivers/Archive.zip` is a
non-redistributable qualification fixture only, bound by SHA-256
`a674f5d89bcb16109eeb57e401c4f3f6ea598906672b6253d4c19d340ce2155a`; it is
not bundled content and does not prove Authenticode/catalog trust. The
attended/unattended acceptance matrix and required negative evidence are
retained in `Docs/validation/WINDOWS_DRIVER_ATTENDED_UNATTENDED_ACCEPTANCE_MATRIX_2026-08-11.md`.

### 1.4 Execution behavior

The implementation agent must:

- read this file completely before taking implementation action;
- read the authority set in Section 2 before changing source or schemas;
- inspect live Git, installed helper state, toolchains, dependencies, retained evidence, and selected skills rather than trusting stale prose;
- create and maintain the execution ledger in Section 12;
- complete one bounded slice at a time and never commit a half-migrated schema, identity, helper pair, or safety invariant;
- use focused tests first, then the canonical gate, then installed-product smoke where the slice affects runtime behavior;
- preserve unrelated user changes and stop if a required edit overlaps unknown work;
- use parallel agents for independent read-only research, review, test analysis, and evidence inspection, while keeping schema/identity writes single-owner;
- continue independent lanes while waiting for credentials, administrator approval, media, physical access, or a long soak;
- classify every executed result as `PASS`, `FAIL`, or `INCONCLUSIVE`, keep `OUT_OF_SCOPE` separate, and never convert `INCONCLUSIVE` into `PASS`;
- make commits small enough to revert by slice and record the rollback point before risky migrations;
- commit locally by bounded slice; push, merge, tag, or publish only after its exact Human Gate records the permitted target and scope; never overwrite remote history;
- never expose secrets, private signing material, product keys, Wi-Fi credentials, or raw unattended secrets in logs or commits.

### 1.5 Human Gates and emergency safety stops

Pause for Terry only when a named Human Gate is actually reached:

- accepting an Apple license or account agreement;
- replacing the existing user-owned Xcode coding-assistant skill export after a staged diff and recoverable backup;
- administrator authentication or approval for helper/package/network lifecycle;
- selecting Developer ID/notarization assets from Keychain or authorizing a notary submission;
- supplying licensed OS media or agreeing to its use;
- obtaining/using a macOS restore image, VM, or separate physical Mac for exact runtime testing;
- connecting, rebooting, or changing firmware settings on the representative physical client;
- confirming that a target disk contains no valuable data before any destructive unattended test;
- approving a materially different final visual direction;
- permitting privileged packet capture or a controlled network topology change;
- enabling any non-lab network exposure;
- the first remote fetch used to assert synchronization, recording the exact remote/ref and UTC time;
- the first remote push and any change to the approved remote/branch push scope;
- opening/merging a PR or integrating into master;
- creating a local or remote release tag, publishing an appcast/feed/release, or distributing a public artifact;
- resolving an implementation edit that overlaps unknown user changes;
- allowing the 24-hour soak to remain running;
- making a product-scope decision that changes the stopping condition.

An **emergency safety stop** is immediate containment followed by a pause; it does not wait for ordinary gate cadence. Trigger it for suspected user-media mutation, an unexpected DHCP lease service or wrong-interface exposure, an ambiguous destructive target, secret leakage, an ambiguous cleanup target, signing-key exposure, or overlapping unknown user work. Preserve evidence, stop only exact owned processes/sessions when safe, and ask for direction.

Do not pause merely because a task is difficult, a test is slow, a source is unfamiliar, or a separate safe lane remains available.

## 2. Authority, startup reading, and truth rules

### 2.1 Authority order

When sources disagree, use this order:

1. Live source, generated project, tests, Git state, installed artifacts, process/listener state, and retained raw evidence.
2. This plan, after recording any newly discovered drift.
3. `Docs/PXEASE_COMPLETE_PROJECT_STATUS_AND_NEXT_CHAT_HANDOFF_2026-08-11.md`.
4. Current committed validation ledgers and requirement registers.
5. Older plans, historical phase labels, screenshots, and chat prose.

Historical documents remain audit evidence. Correct their current-state summaries without rewriting history or relabeling old foundation work as client qualification.

### 2.2 Required startup reading

Read these files in full before the first implementation commit:

1. `Docs/PXEASE_CANONICAL_COMPLETION_ARCHITECTURE_AND_GOAL_PLAN_2026-08-11.md`
2. `Docs/PXEASE_COMPLETE_PROJECT_STATUS_AND_NEXT_CHAT_HANDOFF_2026-08-11.md`
3. `Docs/PXEASE_MASTER_HANDOFF_2026-08-09.md`
4. `Docs/product/IVENTOY_KILLER_IMPLEMENTATION_PLAN.md`
5. `Docs/MASTER_PLAN_PXE_STUDIO_2026-07-29.md`
6. `Docs/NEXT_CHAT_PROMPT_2026-07-29.md`
7. `Docs/KNOWN_LIMITATIONS_2026-08-09.md`
8. `Docs/SUPPORTED_IMAGE_MATRIX_2026-08-09.md`
9. `Docs/REQUIREMENTS_LEDGER.md`
10. `Docs/validation/USER_REQUEST_REGISTER_2026-08-09.md`
11. `README.md`
12. `Docs/Architecture.md`
13. `Docs/Security.md`
14. `Docs/Development.md`
15. The physical-test plan and current Q0/Q2 validation documents referenced by the handoff.

Then inspect `Package.swift`, `Package.resolved`, `project.yml`, the generated project lock, entitlements, Info plists, third-party manifest, release scripts, QEMU/evidence scripts, schema/version declarations, and every test suite that guards a changed contract.

### 2.3 Evidence vocabulary

- **Implemented:** source and focused automated tests exist.
- **Integrated:** the behavior is connected through the real app/helper/data plane.
- **Smoke-tested:** a bounded runtime check exercised the declared path.
- **Qualified:** the declared Q0/Q1/Q2/physical/Secure-Boot gate produced retained accepted evidence.
- **Released:** the installed, signed/notarized lane passed final release gates on supported runtime versions.

Never use these terms interchangeably.

## 3. Baseline snapshot to revalidate at goal start

This is the observed planning snapshot, not an instruction to assume it remains true.

| Surface | Observed 11 August 2026 state | Required first action |
|---|---|---|
| Git | `master` clean and synchronized at `d3d2439`; source-changing tip `2fc95d2` | Re-run status, HEAD, origin, worktree, and diff checks |
| Repository | 387 tracked files by `git ls-files`; 94 production Swift files and 78 test Swift files; 69 committed validation Markdown files | Record a fresh inventory without treating counts as product proof |
| Canonical source gate | 667 tests: 21 integration + 178 app + 389 service + 79 core; arm64 Debug; production-content guard; structural Q2 workflow smoke | Re-run unchanged baseline on the qualified toolchain; Q2 smoke remains non-qualification |
| Host | M4 Pro/arm64, 24 GB; macOS 27.0 beta 5, build `26A5406e` | Record build/model/memory/architecture and retain host update state |
| Selected Xcode | `/Applications/Xcode-27-beta-3.app`, Xcode build `27A5218g`; host/tool `libxcrun` architecture mismatch | Do not trust default `xcrun`; install and qualify beta 5 task-locally |
| Other Xcode | `/Applications/Xcode.app`, Xcode 26.6 build `17F113`; license not accepted and not a supported primary host lane on macOS 27 | Keep as a fallback artifact; license acceptance is a human/legal gate |
| Required Xcode | Xcode 27 beta 5 build `27A5237l`, released 10 August 2026 | Install side-by-side at a versioned path and prove it before selection |
| Mac runtime testing | Native macOS app uses `My Mac`; no macOS CoreSimulator runtime exists | Use macOS 27 host plus a clean VM/physical Mac at the exact declared minimum (currently 26.0), with 26.5 as an additional requested lane |
| Installed app | `/Applications/PXE Studio.app`, visible PXEase, version 0.1.0 build 1, bundle `dev.pxestudio.app`, thin arm64 ad hoc/hardened, root-owned, CDHash `5acdf1728510e8b1990cc62f4769557c893081f5`; feed/key empty | Preserve until compatibility-safe brand/helper migration is qualified |
| Installed helper | receipt `dev.pxestudio.local-helper.component` version 1; embedded `dev.pxestudio.daemon`, thin arm64 ad hoc, CDHash `e2c222b090f5067631fa27da59edf33912c8ca1f`; launchd service running | Capture receipt, plist, pair manifest, CDHashes, process, ports, and ownership anew |
| Installed listeners | No PXE data-plane listener was visible to the unprivileged audit on UDP 67/69/4011 or TCP 8080 while idle | Make a privileged inert-launch/listener check a permanent smoke gate |
| Pair/state | root:wheel schema-1 pair manifest under `/Library/Application Support/PXEase` matched the exact hashes/IDs; older `/Library/Application Support/PXE Studio` data root was permission-denied to the audit user | Back up and run redacted schema/`quick_check` inspection with administrator approval before migration |
| Project target | macOS 26, Swift 6.4 toolchain, language mode 6, complete strict concurrency; package tools 6.4 | Preserve deployment and language mode until an ADR proves a change |
| Direct packages | SwiftNIO 2.101.3; Sparkle 2.9.4 | Keep NIO; upgrade Sparkle to 2.9.5 in a dedicated security slice |
| Transitive packages | swift-atomics 1.3.1; swift-collections 1.6.0; swift-system 1.7.5 | Permit a tested resolver refresh to swift-system 1.8.0; do not add an artificial direct pin |
| Boot components | dnsmasq 2.93; iPXE 2.0.0; wimboot 2.9.0 | Current stable; retain exact pins and re-audit provenance/qualification |
| Build/VM tools | XcodeGen 2.46.0; QEMU 11.0.3 stable; Homebrew available; UTM absent | Record exact provenance/hashes; do not move to QEMU RC |
| OS qualification | No production-unlocked family; Q0/Q1/Q2 not accepted; current Q2 script is scaffold/workflow only | Build evidence authority before any unlock |
| Secure Boot | Negative/action-required evidence; bundled trust/certificate dates require requalification | Remain visibly Unsupported until exact signed chain passes |
| Public distribution | Private ad-hoc local lane works on this Mac; Developer ID/notarized lane open | Separate functional private lane from credentialed public release proof |

The user’s reported “macOS 26.5 simulator” is not a macOS Simulator destination. The local inventory found MacOSX 26.5 and iPhoneSimulator 26.5 SDK support, but no macOS CoreSimulator runtime; an SDK is not a runtime. Apple documents simulated destinations for iOS, iPadOS, tvOS, watchOS, and visionOS; native macOS apps run on My Mac. Runtime compatibility with macOS 26.5 therefore requires a real Mac or an Apple-supported macOS VM, not an iOS Simulator and not merely compiling against a 26.5 SDK. See [Apple: running on simulated or physical devices](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices) and [Apple: virtualize macOS on a Mac](https://developer.apple.com/documentation/virtualization/virtualize-macos-on-a-mac).

## 4. Product invariants that no slice may weaken

1. **Router DHCP authority remains untouched.** PXEase supplies ProxyDHCP/boot services only; it must not become the LAN’s address-lease DHCP server.
2. **Launch is inert.** Opening the GUI, installing/registering the helper, opening Settings, scanning media, or checking for updates must not start UDP 67/69/4011 or TCP 8080 listeners.
3. **Start and Stop are explicit.** Services begin only after an authorized Start using a validated interface and publication; Stop/Quit/reboot/crash recovery must converge to truthful state.
4. **Fail closed.** OS families, firmware modes, unattended paths, custom recipes, Secure Boot, drivers, and client publication remain unavailable until their exact evidence is accepted.
5. **Desired and active state are distinct.** Editing the Next plan cannot silently rewrite the immutable Active menu served to clients.
6. **The helper is authoritative for privileged runtime truth.** The GUI projects helper state and never fabricates readiness from local UI state.
7. **Exact local peer identity is enforced.** Code-signing requirements plus defense-in-depth SecCode/PID checks reject mixed, stale, or tampered app/helper pairs.
8. **User media is never deleted by discovery or reconciliation.** PXEase may remove only content it owns, through a recorded operation with a reversible or clearly confirmed policy.
9. **Referenced media is leased, not trusted forever.** Every use re-resolves the bookmark, verifies identity/digest, bounds access, and revokes changed or missing sources.
10. **All served artifacts are generation-bound.** Menu, script, kernel, initrd, WinPE, SMB session, driver set, unattended bundle, and evidence hashes bind to one immutable generation.
11. **Secrets remain handles wherever possible.** Keychain-backed handles cross control contracts. If an installation protocol must materialize a value, use a one-time or hashed form where supported, minimize lifetime and routes, clean it from the guest/session, and keep raw payload captures encrypted/restricted; only redacted derivatives enter normal evidence or Git.
12. **Installed-product truth wins.** Dock launchers and final tests target the exact validated app under `/Applications`, never an old DerivedData/source copy.
13. **No silent architecture fallback.** An arm64-only fallback cannot be presented as a universal release; architecture is a declared, tested release property.
14. **No unsupported API churn.** Working dnsmasq broadcast handling, hardened POSIX filesystem checks, and current Apple APIs are replaced only when a supported API offers capability parity and evidence.
15. **Historical evidence is immutable.** New conclusions append/correct current ledgers; they do not rewrite old outcomes.

## 5. Target architecture

### 5.1 Component and trust-boundary view

```mermaid
flowchart LR
    U["Operator"] --> UI["PXEase SwiftUI/AppKit app"]
    UI --> DM["Domain model and catalog"]
    UI -->|"versioned XPC + code requirement"| H["Privileged helper"]
    DM --> C["Catalog / recipes / drafts"]
    DM --> L["Source leases + owned cache"]
    DM --> Q["Qualification evidence index"]
    H --> P["Immutable publication generation"]
    P --> D["dnsmasq ProxyDHCP + TFTP"]
    P --> W["SwiftNIO HTTP server"]
    P --> S["Session-scoped SMB / WinPE assets"]
    D --> N["Controlled LAN / VM client"]
    W --> N
    S --> N
    N --> E["PCAP + serial + markers + terminal results"]
    E --> Q
    Q -->|"accepted exact path only"| P
    K["Keychain"] --> UI
    K --> H
    J["Durable journals"] --> DM
    J --> H
```

Trust boundaries are the app sandbox, the XPC peer boundary, root/helper execution, user-selected security-scoped sources, owned cache/publication roots, LAN clients, Windows servicing worker, signing/notarization services, and external media/provider endpoints. Every boundary needs an allowlist, size/time bounds, identity proof, cancellation, redaction, and cleanup story.

### 5.2 State model

An image moves through distinct states; one state must never imply the next:

```text
Observed -> Identified -> Locally Ready -> Drafted -> Published in Next
         -> Activated generation -> Served -> Client outcome observed
         -> Qualification accepted -> Exact path support unlocked
```

`Action Required`, `Unsupported`, `Unavailable`, `Revoked`, and `Failed` are first-class terminal or recoverable states. A stale accepted record becomes `Revoked`, not silently reusable.

### 5.3 Runtime ownership

| Concern | Authority | Durable record |
|---|---|---|
| User intent and drafts | App/domain layer | preferences, catalog, draft/version records |
| Privileged service lifecycle | Helper | service snapshot and event journal |
| Active boot generation | Helper/publication store | immutable boot generation manifest |
| Media operations | Domain operation coordinator | operation journal |
| Source access | Source lease manager | lease/cache records with bookmark and content identity |
| OS-path support | Qualification authority | accepted evidence records and revocations |
| Update/release identity | Signed distribution coordinator | signed identity, appcast, notarization, receipt, rollback records |
| Secrets | Keychain | opaque handles only elsewhere |
| Evidence | External retained root + redacted committed index | hashes, result summaries, topology, commands, timestamps |

### 5.4 R0 and X0 release trains

**R0** is the first honest, usable product. It includes all required Slices A–T: current tooling/APIs, truth-preserving UI, PXEase rebrand and compatibility migration, safe source-in-place media, evidence authority, Linux and Windows paths, drivers, unattended flows, custom recipes, Secure Boot as supported only where proved, vendor-neutral IPv4 network-boot evidence, helper lifecycle, signed distribution where credentials exist, accessibility/performance, soak, and final release audit.

**X0** is a separately frozen post-R0 competitive expansion. It may add IA32/ARM64 UEFI, additional protocols, fleet/group policy, broader unattended adapters, client upload/remote administration, and themes. X0 must not destabilize or retroactively redefine R0 evidence. If credentials or hardware prevent one R0 capability, the product may ship only if that capability is explicitly removed from claims and the owner approves the resulting scope; the underlying false-green gate is never waived.

### 5.5 Completed foundation to preserve, not rebuild

The implementation run starts from a substantial integrated foundation. Rework it only for a proven gate, migration, security issue, or measured UX/performance defect:

- Native SwiftUI/AppKit macOS application with menu-bar/status surfaces, major navigation integration, Settings sidebar toggle, responsive layouts, helper/network/diagnostics/activity surfaces, and truth-oriented status presentation.
- Image Library grid/table, filters, multiselect, imports, referenced/managed/hybrid identities, watched folders, metadata display, preparation state, and operation/concurrency foundations.
- Safe macOS 27 ISO inspection/mounting, multiple library sources, cancellation/rebase behavior, deterministic metadata extraction, and official download/provider framework.
- Declarative recipe packs/profiles, boot-profile generation, immutable publication generation manifest v3, desired Next versus Active state, and current fail-closed family policy.
- Exact local app/helper CDHash pairing, management-owner authorization, event/operation journals, legacy local installer lane, diagnostics that distinguish the product’s own listeners, dnsmasq lease-state correction, and production-content guard.
- Windows-family detection, WIM/WinPE/wimboot/session scaffolding, read-only driver-source inventory and records, and Q2 workflow structure.
- Current schema/protocol migrations through the verified ledger in Section 8 and the current 681-test source gate.

These are foundations, not client qualification. The current referenced-media path still prepares a full managed copy for trusted publication; the Windows path has no accepted WinPE/Setup/source outcome; the current Q0 work is firmware/user-net progress; no OS family is production-unlocked.

## 6. API, dependency, provider, and toolchain currency policy

“Update all APIs” means prove that every supported interface is current, compatible, and safely exercised. It does **not** mean replacing stable code or incrementing every version. The completion run must create an `APICurrencyRecord` (or equivalent redacted evidence manifest) covering:

1. Apple SDK/compiler APIs and behavior-linked changes.
2. SwiftPM direct and transitive dependencies.
3. XcodeGen, QEMU, firmware, wimlib, Homebrew formula/bottle provenance, and release tools.
4. Bundled runtime components, licenses, source offer, hashes, signatures, and advisories.
5. Sparkle appcast, sandbox, downloader/installer XPC, archive signing, and update contracts.
6. Internal XPC/domain protocols and storage/document schemas.
7. Provider catalogs, redirects, checksum/signature formats, key fingerprints, and recipe inputs.
8. System executable/plist/output contracts: `dnsmasq`, `sharing`, `diskutil`, `hdiutil`, mount tools, `launchctl`, `pkgutil`, `tcpdump`, `codesign`, `spctl`, `notarytool`, `stapler`, and QEMU.
9. Microsoft WinPE, Setup, unattended, ADK/DISM, driver-signature, and servicing contracts.
10. Supported runtime OS versions, architecture, and availability guards.

Every item ends in one of: `updated`, `already-current`, `retained-with-rationale`, `blocked-and-fail-closed`, or `removed`. Record upstream version/source, local version/hash, compatibility decision, tests, owner, and next review trigger.

### 6.1 Exact dependency decisions as of 11 August 2026

| Surface | Current local state | Current upstream/SDK state | Required decision |
|---|---:|---:|---|
| Swift tools manifest | 6.4 | Xcode 27 beta 5 includes Swift 6.4 | Required project toolchain; the manifest parser must remain 6.4-compatible |
| Swift language mode | 6 / `SWIFT_VERSION=6.0` | Swift 6.4 compiler | Keep; compiler version and language mode are different contracts |
| macOS deployment | 26.0 | Build with macOS 27 SDK; Xcode 27 supports macOS 12–27 deployment | Keep 26.0 and test real/virtual macOS 26.0, requested 26.5, and current 27 runtimes; if a lawful compatible 26.0 runtime cannot be obtained, raise the minimum only through an owner-approved ADR and requalify every support claim |
| SwiftNIO | 2.101.3 exact | 2.101.3 | Already current; no artificial bump |
| Sparkle | 2.9.4 exact | 2.9.5 | Mandatory security-priority update and sandbox integration |
| swift-atomics | 1.3.1 resolved | 1.3.1 | Already current |
| swift-collections | 1.6.0 resolved | 1.6.0 | Already current |
| swift-system | 1.7.5 resolved | 1.8.0 | Allow tested transitive refresh under NIO’s range; do not add a needless direct dependency |
| dnsmasq | 2.93 | 2.93 | Keep exact pin; re-prove provenance and PXE behavior |
| iPXE | 2.0.0 | 2.0.0 | Keep exact pin; inventory every shipped artifact |
| wimboot | 2.9.0 | 2.9.0 | Keep exact pin; qualify exact Windows path |
| QEMU | 11.0.3 | 11.0.3 stable; 11.1 is not stable | Keep stable; record machine type and firmware hashes |
| XcodeGen | 2.46.0 installed | 2.46.0 | Record/pin tool provenance and require deterministic generation |

Any package update is atomic across `Package.swift`, `project.yml`, the root `Package.resolved`, `PXEStudio.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`, the generated project, copied licenses and hashes, notices/readme, archive/framework checks, SBOM, and focused tests. Package, provider, protocol, and toolchain changes are separate commits so a failure can be attributed and reverted.

Primary version sources include [SwiftNIO 2.101.3](https://github.com/apple/swift-nio/releases/tag/2.101.3), [Sparkle 2.9.5](https://github.com/sparkle-project/Sparkle/releases/tag/2.9.5), [Swift System 1.8.0](https://github.com/apple/swift-system/releases/tag/1.8.0), [dnsmasq](https://thekelleys.org.uk/dnsmasq/), [iPXE 2.0.0](https://github.com/ipxe/ipxe/releases/tag/v2.0.0), [wimboot 2.9.0](https://github.com/ipxe/wimboot/releases/tag/v2.9.0), [QEMU downloads](https://www.qemu.org/download/), and [XcodeGen releases](https://github.com/yonaskolb/XcodeGen/releases).

### 6.2 Sparkle is a security architecture slice

Sparkle 2.9.5 includes further hardening against destination symlinks during delta patching. The current sandboxed app has feed/public-key keys but lacks the documented Installer/Downloader XPC sandbox configuration, and the observed installed build has empty feed/key values. Merely changing the version is insufficient.

The updater work is split between B’s urgent version/fixture slice and the final post-identity configuration in E/R. It must:

- move both direct declarations and both locks to Sparkle 2.9.5;
- update the copied Sparkle license/hash, third-party notices, SBOM, and archived-framework assertions;
- write an ADR comparing (a) giving the sandboxed app `com.apple.security.network.client`, (b) using Sparkle’s prebuilt/SPM `Downloader.xpc`, which preserves the host app’s no-network entitlement but is not sandboxed and cannot be sandboxed in the package-manager distribution, and (c) a separately maintained source-built/custom service only if its identity, sandbox, update and maintenance costs are justified;
- after E freezes the final bundle identifier, set and test `SUEnableInstallerLauncherService=YES`, the selected `SUEnableDownloaderService` value, and the final `$(PRODUCT_BUNDLE_IDENTIFIER)-spks`/`-spki` mach-lookup entries exactly as Sparkle documents;
- record the residual trust boundary of the chosen downloader design rather than describing the overall updater as sandboxed;
- verify every embedded updater XPC’s identifier, signature, entitlements, nesting, and designated requirement;
- preserve Ed25519 archive signing, HTTPS, Developer ID, hardened runtime, notarization, and fail-closed update verification;
- define feed-key custody, rotation, loss recovery, replay/downgrade rules, and release rollback before enabling a production feed;
- run B fixture tests for corrupt archive, delta/symlink attack, wrong key/bundle ID, replay, downgrade, interruption and offline behavior; then run R/T signed installed full/delta, helper-running update, clean-machine failure and rollback;
- prohibit publishing delta updates until a 2.9.5-installed source build completes the entire updater matrix.

Use [Sparkle sandboxing](https://sparkle-project.org/documentation/sandboxing/), [security/setup](https://sparkle-project.org/documentation/), and [publishing](https://sparkle-project.org/documentation/publishing/) as primary references.

### 6.3 Apple SDK/API sweep

First compile and test the unchanged dependency baseline under beta 5. Capture beta-3 and beta-5 diagnostics separately, then classify each item as mandatory source break, deprecated replacement, SDK-linked behavior change, optional modernization, upstream/toolchain issue, or false positive. The beta-5 supported lane exits with no unresolved product-owned compiler warning, deprecation, or strict-concurrency diagnostic. Any unavoidable upstream warning needs an owner and expiry trigger.

Audit at least:

- SwiftUI `@State` initialization changes under the macOS 27 SDK;
- menu/context-menu icon visibility and deliberate `.labelStyle(.titleAndIcon)` use;
- bordered text-field style changes and `@Entry` default-value warnings;
- MainActor, Sendable, task cancellation, async sequence, and observation isolation;
- all availability guards against the macOS 26 deployment target;
- Swift System `stat` additions and any unqualified collision with Darwin/POSIX calls;
- AppKit/SwiftUI bridges, Settings/menu bar behavior, window close/Quit ownership, and search/inspector presentation;
- the internal compatibility shims `DaemonXPCResponse.errorMessage` and `HDIUtilDiskImageMounter`, migrating callers before later removal;
- local-network privacy declarations if the GUI makes any direct LAN call.

Do not mechanically rewrite the project’s symlink-, descriptor-, ownership-, or race-resistant POSIX filesystem code to Swift System. Any change requires parity tests for symlink attack, descriptor identity, ownership, permissions, rename races, cancellation, and cleanup. Likewise, do not replace dnsmasq’s PXE broadcast path with Network.framework: Apple documents that Network.framework UDP connection groups do not support UDP broadcast. Network.framework is optional for capability-aligned path monitoring or future non-broadcast connections only.

Use [Apple’s Xcode 27 release notes](https://developer.apple.com/documentation/xcode-release-notes/xcode-27-release-notes), [macOS 27 release notes](https://developer.apple.com/documentation/macos-release-notes/macos-27-release-notes), [Swift 6 adoption](https://developer.apple.com/documentation/swift/adoptingswift6), [availability guidance](https://developer.apple.com/documentation/xcode/running-code-on-a-specific-version), and [TN3151](https://developer.apple.com/documentation/technotes/tn3151-choosing-the-right-networking-api).

### 6.4 Provider/catalog API refresh

Provider metadata is an external API, not copy text. Recheck it on the day of implementation and bind every change to primary publisher evidence.

Observed planning state:

- Ubuntu Noble 24.04.4 matches the current official directory.
- Debian AMD64 netinst 13.6.0 matches the official current image; current redirect behavior must remain allowlisted and tested.
- Arch is stale at 2026.07.01. The official 2026.08.01 AMD64 ISO is 1,597,014,016 bytes with SHA-256 `4e82dced1c4fd3e498b22a853f8db2a4d262d32b97e7e07d97390d9e425ffe5e` at the planning timestamp.
- PXEase currently expects `sha256sums.txt.sig`, while Arch publishes a detached ISO `.sig`; repair the verification contract and frozen fixtures before refreshing the entry.

The refresh records canonical URL, redirect chain, size, hash, detached signature format, pinned publisher-key fingerprint, verification tool/version, recipe compatibility, retrieval timestamp, and source evidence. Select and pin a production-grade OpenPGP verifier/library through an ADR; record its version, license, SBOM entry, key import/update/revocation policy, and deterministic fixtures. Until that verifier passes real publisher signatures plus tamper, unknown-key, expired/revoked-key, and malformed-signature tests, PXEase may claim checksum verification only and the signed-provider path remains `Action Required`. Test 200/range, redirect, 404, signature mismatch, unknown key, changed size/hash, offline cache, and mirror failover. A refreshed catalog entry remains `Action Required` until its recipe and boot path are qualified; freshness never unlocks publication.

Primary provider sources: [Ubuntu Noble](https://releases.ubuntu.com/noble/), [Debian current AMD64](https://cdimage.debian.org/debian-cd/current/amd64/iso-cd/), and [Arch 2026.08.01](https://geo.mirror.pkgbuild.com/iso/2026.08.01/).

### 6.5 Supply-chain and executable contracts

Create an SPDX or CycloneDX SBOM covering Swift packages, Sparkle frameworks/XPCs, vendored binaries, all bytes in the shipped iPXE archive, firmware used for qualification, system-tool assumptions, and build tools. Record source URL/tag/commit, artifact and source checksums, upstream signature/signer fingerprint, license, source-offer status, build invocation, architecture, and where the byte is used.

The runtime manifest currently hashes the six x86 boot-critical artifacts while the application carries a broader iPXE archive. Either prune unused artifacts through a proven packaging change or include every shipped byte in a closed-world inventory. Keep Secure Boot `Action Required`: certificate expiry is not revocation, and a CA-2011-signed binary may remain trusted on firmware whose `db` still contains that CA, but date metadata alone cannot establish support. Prefer and qualify a current 2023-signed chain where available; treat any retained 2011-signed compatibility path as a separate exact firmware-`db`/`dbx`/SBAT qualification, never as the default inferred from expiry dates.

Treat command output and flags as APIs. Add capability probes and fixtures for the exact supported OS versions. In particular:

- repair the capture invocation so it removes the no-argument `-f` misuse and `-c 0`, supplies one final positional BPF expression, and explicitly covers DHCP UDP 67/68, TFTP UDP 69, ProxyDHCP UDP 4011, HTTP TCP 8080, plus SMB TCP 445 for Windows gates; prove the compiled filter with `tcpdump -d`/`-ddd` fixtures and a bounded live capture before accepting PCAP evidence;
- parameterize hard-coded interfaces and ISO paths;
- pin the qualified QEMU machine/CPU/firmware combination instead of floating `q35` silently;
- fail a qualification preflight on relevant QEMU deprecation warnings;
- use explicit direct `NOTARYTOOL_BIN`/`STAPLER_BIN` until the selected `xcrun` path is proven;
- never accept a universal-to-arm64 automatic fallback as a universal release result.

## 7. Xcode 27 beta 5 and runtime qualification architecture

Apple’s current release is Xcode 27 beta 5 build `27A5237l`, dated 10 August 2026; it requires macOS 26.4 or later, is Apple-silicon-only, includes Swift 6.4 and the macOS 27 SDK, and supports macOS deployment targets 12–27. The host’s macOS 27 beta 5 build is `26A5406e`. See [Apple releases](https://developer.apple.com/news/releases/) and [Xcode SDK/system requirements](https://developer.apple.com/xcode/system-requirements).

### 7.1 Side-by-side installation and legal gate

1. Terry obtains beta 5 through Apple’s official distribution path.
2. Install it side-by-side as `/Applications/Xcode-27-beta-5.app`; do not delete or rename beta 3.
3. Verify the application’s source, bundle identity, code signature, build number, and architectures before use.
4. Launch Xcode with computer use if helpful, then pause for Terry to accept Apple’s license/account prompts. Never automate legal acceptance.
5. Run first-launch setup and install only components required by named tests. The macOS SDK ships with Xcode; do not download every mobile simulator platform.
6. Retain Xcode 26.6 only as an artifact/fallback; it is not the primary lane on the current macOS 27 host.

Use a task-local variable and `DEVELOPER_DIR` until beta 5 is fully accepted:

```sh
PXEASE_DEVELOPER_DIR=/Applications/Xcode-27-beta-5.app/Contents/Developer
DEVELOPER_DIR="$PXEASE_DEVELOPER_DIR" /usr/bin/xcodebuild -version
DEVELOPER_DIR="$PXEASE_DEVELOPER_DIR" /usr/bin/xcodebuild -runFirstLaunch
DEVELOPER_DIR="$PXEASE_DEVELOPER_DIR" /usr/bin/xcrun --find clang
DEVELOPER_DIR="$PXEASE_DEVELOPER_DIR" /usr/bin/xcrun swift --version
DEVELOPER_DIR="$PXEASE_DEVELOPER_DIR" /usr/bin/xcrun --show-sdk-version --sdk macosx
```

For first launch, use the selected Xcode through `DEVELOPER_DIR` and let any privilege/license request become the Human Gate. Do not assume `/Applications/Xcode-27-beta-5.app/Contents/Developer/usr/bin/xcrun` exists: Xcode bundles do not ship that path. Correct pinning is `DEVELOPER_DIR=… /usr/bin/xcrun`, or direct versioned tool binaries where appropriate.

After beta 5’s `xcrun` architecture compatibility is proven, inventory and hash the existing coding-assistant skill destination (or record its absence), make a recoverable backup in the evidence root, and first export beta 5’s skills into a fresh versioned staging destination for inspection/diff. Replacing an existing user-owned `__xcode` directory is a named Human Gate. Only after approval use Apple’s replacement form against the exact destination, re-inventory it, rediscover skills, and retain the backup/rollback instructions:

```sh
DEVELOPER_DIR="$PXEASE_DEVELOPER_DIR" /usr/bin/xcrun agent skills export --replace-existing "$HOME/Library/Developer/Xcode/CodingAssistant/codex/skills/__xcode"
```

The command above is therefore the post-approval final step, not the initial staging command. Never overwrite the directory without its recorded backup and diff. Rediscover skills and read every selected `SKILL.md` before using it. Computer use may drive Xcode’s first-launch, Components, scheme, XCResult, Accessibility, and Instruments UI, but terminal commands, result bundles, and retained manifests remain authoritative.

### 7.2 Toolchain acceptance ladder

The ladder is deliberately split so Slice B can establish a development toolchain without depending on later helper, signing, VM, or clean-machine work.

| Gate | Phase | Proof |
|---|---|---|
| B-T0 Identity | B | Host build/arch, Xcode bundle/build/signature/arch, `DEVELOPER_DIR`, Swift/Clang, SDK list, XcodeGen, QEMU, firmware hashes |
| B-T1 Unchanged baseline | B | Generate/resolve twice; no unexplained tracked diff; record both locks and dependency graph |
| B-T2 Compile/static | B | SwiftPM and every Xcode target in Debug and Release; beta3/beta5 diagnostic diff; zero unresolved product-owned warnings/deprecations/concurrency issues |
| B-T3 Tests | B | `build-for-testing` then `test-without-building`, explicit scheme/test selection/destination, every current test with 681 non-UI declarations (21 integration, 181 app, 394 service, 85 core) and 14 ProductionLaunch UI methods as floors, structured XCResult summaries |
| B-T4a Current-host inert UI | B | My Mac launches unchanged build; critical menu/Settings behavior is present; launch/quit remains inert; no privileged lifecycle or other-OS claim |
| RT-T4 Installed UI | R/T | Installed selected-lane app/helper passes menu/Settings/status/advanced/boot-resources, stop/quit/relaunch, and no-idle-listener matrix |
| RT-T5 Helper/network | R/T | install/deny/approve/retry/start/stop/crash/reboot/rollback/uninstall, exact XPC pair, owned ports, controlled client transaction |
| RT-T6 Archive/release | R/T | explicit architecture Release archive, content seal, entitlements/requirements, nested signatures, package, updater, and lane-specific notarization |
| RT-T7 Runtime matrix | R/T | macOS 27 beta 5 host plus a clean VM/real Mac at the exact declared minimum (currently 26.0), requested 26.5, and any other claimed version; reset first-run snapshots |

Xcode 27 beta 5 may delay stdout/stderr from parallel test processes. Determine completion and health from process exit state and the `.xcresult`, not from temporary console silence. Use public `xcresulttool` summaries rather than scraping private bundle structure. Beta 5 becomes task-local canonical after B-T0–B-T4a. Keep beta 3 installed as rollback until RT-T4–RT-T7 finish; any global `xcode-select` change remains a Human Gate, and removal is a separate destructive cleanup decision.

The 26.0 deployment minimum is a runtime claim, not merely a compiler setting. If a compatible macOS 26.0 restore image/VM or real Mac cannot be lawfully obtained and executed, RT-T7 fails; the only closure is an owner-approved ADR that raises the deployment/support floor followed by a full build, migration, documentation and runtime requalification. It is never silently waived or substituted with the 26.5 SDK.

### 7.3 Minimal dependency installation matrix

Inventory before installing. Install only a missing or explicitly upgraded item, from its authoritative source, and record version/signature/formula/bottle/hash. Do not run an unbounded `brew upgrade` or download every Xcode platform.

| Dependency | Source and installation policy | Planning state | Acceptance |
|---|---|---|---|
| Xcode 27 beta 5 | Apple Developer download; side-by-side versioned app; human license/first launch | missing | Section 7.1, B-T0–B-T4a, then RT-T4–RT-T7 |
| XcodeGen | Homebrew/upstream release; install `xcodegen` only if absent, then pin its provenance in the toolchain record | 2.46.0 installed/current | deterministic double generation |
| QEMU + SeaBIOS/OVMF | Homebrew stable QEMU; no RC; record formula/bottle, machine type and every firmware hash | 11.0.3 installed/current stable | Q0 preflight and BIOS/UEFI negative/positive runs |
| Swift packages | SwiftPM through the selected Xcode; exact direct versions and both committed locks | installed/resolved baseline | deterministic resolution, licenses/SBOM, B1/B3 gates |
| Vendored dnsmasq/iPXE/wimboot | repository manifest plus verified upstream artifacts/source/signatures; never replace with mutable PATH binaries at runtime | current pinned versions present | hash/signature/license/source-offer/content and real boot gates |
| Packet/system tools | macOS-shipped `tcpdump`, `diskutil`, `hdiutil`, mount tools, `sharing`, `launchctl`, `pkgutil`, `codesign`, `spctl`; selected-Xcode `notarytool`/`stapler` | present, but selected xcrun is broken | capability probes and supported-OS contract smokes |
| macOS 26.x runtimes | Apple-supported restore images and Virtualization.framework VMs, or physical Macs; include exact declared minimum (currently 26.0) and requested 26.5; snapshot before first-run tests | not yet qualified | installed app/helper/update/Gatekeeper runtime lanes |
| Windows servicing worker | licensed, Microsoft-supported Windows/WinPE worker matched to the target WIM architecture/build; for retained Windows 11 24H2/25H2 x64 use ADK `10.1.26100.2454` plus its matching WinPE add-on and servicing patch KB5079391 or newer; ADK `10.1.28000.1` is for Windows 11 26H1 Arm64 and needs KB5079489 or newer | not present/qualified | record host architecture, target WIM architecture/build/edition, ADK/WinPE/DISM versions and CVE-2026-25166 servicing level; a Windows-on-Arm VM is not an AMD64 servicing worker without Microsoft-supported-platform proof, so use an x86_64 Windows worker through QEMU TCG, physical hardware, or an authorized remote worker when required |
| Detached-signature verifier | ADR-selected, pinned OpenPGP implementation from an authoritative source; no shell interpolation of untrusted fields and no ambient mutable keyring | not selected | license/SBOM/key policy plus publisher positive and tamper/unknown/expired/revoked/malformed fixtures; until accepted, advertise checksum-only verification |
| Driver/archive extractor | native bounded parser only for explicitly safe formats; target-matched isolated Windows worker for vendor EXE/MSI/CAB when required; any additional 7-Zip-like tool must be pinned, licensed, SBOM-listed and sandboxed/bounded | not selected/qualified | traversal/symlink/device/decompression-bomb corpus, size/count/time limits, exact extracted closure, no execution on macOS host |
| Test OS media/drivers | official/licensed Ubuntu, Windows and exact vendor driver sources; record hashes/signatures/licenses | partially available, re-inventory | provider/media/driver gate before use |
| Developer ID/notary assets | Apple Developer account and certificates in Keychain; notary profile; never export secrets | external Human Gate | S36 only |

UTM is not required. Use it only after an ADR shows a concrete capability or operator benefit that QEMU/Virtualization.framework cannot provide, and then record it like any other tool. Host `wimlib` may support bounded inspection experiments but is not a substitute for the Windows ADK/DISM injection worker and is not a mandatory production dependency.

For Homebrew-managed prerequisites, first record the live formula state; install a formula only when its command is absent. The implementation agent may use `/opt/homebrew/bin/brew install xcodegen` and `/opt/homebrew/bin/brew install qemu` as the bounded missing-tool actions after verifying the current stable versions. It must not upgrade unrelated formulae. Swift package installation occurs through deterministic package resolution, not a separate global install.

## 8. Protocol and schema governance

### 8.1 Verified current ledger

| Contract | Current version |
|---|---:|
| XPC app/helper control protocol | 19 |
| Core service DTO protocol | 2.0 |
| Catalog SQLite schema | 16 |
| Catalog document / ImageCatalog | 1 |
| Boot generation manifest | 3, with explicit legacy v2 read behavior |
| ServiceSnapshot | 3 |
| Management authorization database | 2 |
| XPC peer-pair manifest | 1 |
| Operation record/journal | 1 |
| Service-event journal | 1 |
| Recipe pack/archive/manifest/API | 1 |
| Download provider/archive | 1 |
| App preferences | 1 |
| Telemetry | 1 |
| Third-party runtime manifest | 2 |

Do not bump any entry because Xcode, a package, a brand string, or documentation changed. Bump only when its serialized or behavioral contract changes. Do not pre-assign v20: use it only if ProductBrandMigration or another app/helper semantic genuinely changes protocol 19.

### 8.2 Migration standard

Every real version change requires:

- an ADR stating why an additive field/capability negotiation is insufficient;
- frozen previous-version fixtures and exact current-version assertions;
- explicit unknown-field, missing-field, future-version, and corruption behavior;
- old-app/new-helper and new-app/old-helper rejection or compatibility tests;
- idempotent migration, pre-migration backup, fsync/atomic replacement, interruption recovery, and quick/integrity checks;
- downgrade refusal or an explicit reverse migration with data-loss analysis;
- rollback to the recorded prior app/helper/data state;
- documentation and installed-package migration evidence;
- no commit in which only one member of an exact peer or schema pair has migrated.

Large source-file decomposition is not mixed with a version migration. `CatalogStore.swift`, `ManagedLibrary.swift`, `DaemonServiceRuntime.swift`, and `StudioAppModel.swift` are refactored only after behavior and performance evidence gives a bounded reason, with a no-semantic-change commit before subsequent features.

### 8.3 Contracts that still need design

The implementing run must formalize, test, and document these concepts before their dependent feature is enabled:

| Contract | Minimum required semantics |
|---|---|
| `QualificationEvidenceRecord` | exact artifact/generation/topology/toolchain/gate/result; retained evidence hashes; signer/authority; expiry/revocation; no partial unlock |
| `SourceLease` | bookmark plus a short-lived capability/descriptor handoff: GUI resolves security scope, opens read-only with `O_NOFOLLOW`, records `fstat` volume/resource identity and digest, then passes a `FileHandle`/descriptor over XPC or uses an owned bounded staging fallback; helper duplicates and revalidates it, uses descriptor-relative `openat`/`O_NOFOLLOW` for descendants, never trusts a display path, holds scope through helper acknowledgement, and enforces expiry/revocation/read-only mount/allowed-asset digests |
| `OnDemandMediaCache` | owned reservation, generation routes, bounded extraction/ranges, quota/LRU, journal/replay, session pin, safe cleanup |
| `FolderReconcilerLifecycle` | watched-source identity, durable events, scan generation, sleep/wake, rename/move, cancellation/progress, missing/offline state, no-delete rule |
| `MetadataSuggestion` | deterministic facts, suggestion source/version/confidence, user decision, provenance; no automatic support unlock |
| `ProductBrandMigration` | old/new roots and IDs, dual read/one-time write, exact pair rules, receipts/keychain/Bonjour/SMB/service-account/recipe aliases, rollback |
| `BootEvidenceManifest` | menu/client/generation/artifact/topology hashes, PCAP/serial/marker/result links, capture filter, raw-versus-redacted classification, redaction and retention |
| `UIAcceptanceManifest` | build/install identity, viewport/state/appearance/accessibility/localization variants, screenshots/AX output, pass/fail |
| `ToolchainCompatibilityRecord` | host/Xcode/Swift/SDK/build tools/dependencies/firmware, commands/results/diagnostics and canonical selection |
| `APICurrencyRecord` | every Section 6 surface, decision, version/source, test, owner, review trigger |
| `TestInventoryRecord` | source- and runtime-discovered test bundles/cases/methods, selected test plan, enabled/skipped/quarantined/missing disposition, starting floors of 681 non-UI declarations (21 integration, 181 app, 394 service, 85 core) plus 14 ProductionLaunch UI methods, and commit/XCResult binding; every current test must be selected unless a committed deletion/replacement rationale exists |
| `WindowsSessionQualification` | WinPE/Setup/source session admission, expiry, concurrency, share identity, cleanup, terminal outcome |
| `WindowsDriverExtraction` | source authority, bounded safe extraction, exact INF/CAT/SYS inventory, signature/HWID/architecture matching |
| `ClientHardwareInventory` / `TargetHardwareProfile` | authenticated WinPE/physical inventory upload or audited manual import; client/session identity, vendor/device/subsystem/revision/class HWIDs, storage/network controllers, firmware/network-boot capability state, provenance and expiry; driver selection binds to this profile and its evidence |
| `WindowsDriverInjection` | worker OS/architecture and support proof, target WIM architecture/build/edition/index, matched ADK/WinPE/DISM version and servicing patch, immutable inputs/outputs, selected driver/profile binding, signature policy, commit/rollback |
| `UnattendedInstallBundle` | typed options, Keychain handles, version-bound bypass flags, disk intent, immutable asset digests, marker/reboot/timeout/rollback |
| `CustomRecipeDraft` / `LocalRecipeTrust` | bounded schema/editor, lint/preview, local signing identity, immutable activation, fixture/evidence binding, rollback |
| `SecureBootQualification` | full firmware-to-loader chain, signer/certificate/provenance/expiry/revocation, OVMF and physical outcomes |
| `SignedDistributionIdentity` / `HelperUpgrade` | Team ID, designated requirements, nested code, service status, old/new pair matrix, receipt/update/rollback/uninstall |
| `ReleaseIdentity` | `CFBundleShortVersionString`, monotonic `CFBundleVersion`, package receipt ID/version, appcast version/channel, Git commit/tag, final bundle/Mach/launchd IDs, artifact/SBOM hashes, upgrade/downgrade rules, and selected personal/public distribution expectations; baseline is 0.1.0 build 1 until R freezes a successor |
| `ImportProgressSnapshot` | only if cross-process durable progress/cancel requires a new contract; monotonic state and reconnect semantics |

## 9. Evidence architecture

### 9.1 Storage and retention

Create a new append-only run root such as:

```text
/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-<UTC timestamp>/
```

Each slice gets a directory containing `manifest.json`, command transcript, environment identity, logs, test/XCResult summaries, raw result bundles where useful, screenshots/AX output, hashes, and a redaction report. The run root remains appendable throughout execution; each individual gate directory becomes immutable when its closing manifest/hash is accepted. Large media, VMs, PCAPs, videos, notarization logs, and XCResults stay outside Git; Git receives a redacted evidence index with absolute or relocatable artifact references, SHA-256, size, timestamp, source commit, toolchain, outcome, and retention policy. Never cite `/tmp`, a mutable “latest app” path, or an ignored `.build` file as final acceptance.

The retained source baseline log is `.build/validation/check-arm64-launcher-2fc95d2-20260810.log`, SHA-256 `faaf156080f1e3b11d5ce0bcce157a119c0d03233e0de8a51abec4a1ceb0a807`. It proves its own source-tip gate only. It does not prove the final tip, UI tests, Release, installed lifecycle, VM/physical client boot, signing, or soak.

### 9.2 Required evidence manifest fields

- plan/slice/gate ID and schema version;
- UTC start/end and host timezone;
- repository root, branch, commit, dirty-state hash, origin relation;
- host model/architecture/OS build;
- Xcode build, SDK, Swift/Clang, build tools, dependency locks, QEMU/firmware;
- exact command and sanitized environment;
- input media/provider hashes and license/source authority;
- app/helper IDs, versions, Team ID or ad-hoc status, CDHashes/designated requirements;
- publication generation, menu/artifact hashes, interface/MAC/IP topology;
- expected result and observed result;
- `PASS`, `FAIL`, or `INCONCLUSIVE` plus reason;
- raw artifact list with size/hash and redaction status;
- acceptance authority, expiry, revocation reason, and superseding record;
- rollback point and post-test cleanup result.

### 9.3 Evidence ladder

Evidence strength increases in this order and cannot be skipped by claiming a lower rung:

```text
static/hash -> unit/integration -> Debug/Release/content -> local package
-> installed helper/no-listener/lifecycle -> Q0/Q1/Q2 VM terminal outcome
-> Secure Boot -> representative physical IPv4 client -> Developer ID/notarized clean Mac
-> accessibility/performance -> 24-hour soak -> final clean-clone release
```

The current canonical 681 count covers Swift Testing/XCTest non-UI declarations: 21 integration, 181 app, 394 service, and 85 core. The 14 methods in `ProductionLaunchUITests.swift` are a separate required lane and both counts are starting floors, not a frozen future selection. Slice A must locate durable evidence for, or reproduce, the planning audit’s reported ReleaseTooling container/temp-fixture failures; repair every reproducible failure before release, but do not turn an anecdotal count without a retained log into either a pass or a fixed assertion. Every final tip emits a `TestInventoryRecord` from source discovery, test-plan selection and XCResult discovery, with every new test selected and every skip/quarantine/deletion explained.

## 10. Requirement and slice traceability

The canonical `Docs/REQUIREMENTS_LEDGER.md` uses category prefixes; the user-request register provides current narrative status. Preserve every exact requirement ID and add implementation/evidence links rather than replacing it. The minimum crosswalk is:

| Requirement family | Architectural owner | Principal slices | Completion evidence |
|---|---|---|---|
| PB — product boundary | local-only default, management-owner and support-claim architecture | A, I, R, T, U | deployment/threat-model record, owner/lifecycle proof, support and exposure audit |
| CO — core iVentoy-killer outcome | immutable publication plus exact client qualification | I, J, K, L, M, N, P, Q | generation manifest, data-plane PCAP/serial, installer/live outcome, cleanup |
| EV — evidence/truth | evidence authority | A, I, J–T | evidence manifests, durable artifact hashes, PASS/FAIL/INCONCLUSIVE ledgers |
| IL — Image Library/media | catalog, source lease, operation journal | F, G, H, S | no-delete, re-resolution/revocation, cache/replay, large-library/UI evidence |
| RP — recipes/profiles | typed recipe and local trust | H, O, U | schema/lint/preview, signed activation, rollback, exact boot evidence |
| DL — downloads/providers | provider registry and verification | B, H, T | official metadata/signature fixtures, redirect/failure tests, supported matrix |
| NW — Wi-Fi/IPv6 research boundary | post-R0 research with explicit non-support defaults | U | firmware/router/client research, packets and full acceptance before any future support claim |
| UI — product UI/accessibility | Studio UI and installed-app acceptance | C, D, G, H, S, T | UI test XCResults, screenshot/AX manifest, localization, performance |
| SR — service/release | helper, signing, updater, packaging | B, E, R, T | install/upgrade/rollback/uninstall, Sparkle, signing/notary/Gatekeeper, clean machine |

At the end of every slice, update the exact register entries affected, the supported-image matrix, known limitations, architecture/security docs, and evidence index. A requirement is complete only when its acceptance evidence is linked and its product claim matches.

## 11. Skills, tools, and parallel-work policy

At each slice start, rediscover the available skills and read every selected `SKILL.md` in full. Prefer the beta-5 exported Apple/Xcode skills for Xcode-specific build, test, Instruments, and XCResult work. The currently relevant skill families are:

- Swift concurrency review for actors, Sendable, cancellation, and XPC boundaries;
- SwiftUI UI patterns, view refactoring, Liquid Glass/macOS 27 behavior, and performance audit;
- Xcode/debugger automation and computer use for first launch, schemes, UI runs, Accessibility Inspector, Instruments, and result inspection;
- security threat modelling before SourceLease/cache, driver ingestion, custom recipes, unattended assets, updater, Secure Boot, and helper migration;
- security diff scanning after each security-sensitive implementation slice, then finding validation/remediation;
- review swarms for read-only independent correctness, UX, migration, and evidence reviews;
- project-local skill creation only when a repeated PXEase workflow needs a stable playbook, such as `pxease-canonical-gate`, `pxease-protocol-migration`, `pxease-vm-evidence`, or `pxease-release-proof`.

Do not install unrelated business/web plugins. Do not add a formatter, linter, package, MCP, or application simply because it is available. Every new tool needs a capability gap, provenance/version record, maintenance owner, and removal path. CLI evidence is canonical; GUI automation supplements it where an interaction cannot be truthfully exercised otherwise.

Parallel work is encouraged for read-only research, UI review, test-log analysis, documentation cross-checking, provider verification, and separate OS-path experiments. Serialize all writes that touch protocol versions, schema migrations, helper identity, package receipts, publication state, signing configuration, and supported-claim ledgers. One agent owns the integration branch at a time.

## 12. Execution control, branch strategy, and checkpoint ledger

### 12.1 First-session preflight

Before editing:

1. While beta 3 remains selected, use the verified direct `/Library/Developer/CommandLineTools/usr/bin/git -C /Users/terry/Documents/PXE` rather than plain `git`; record its path/version/hash, status, branch, HEAD, origin URL/ref, ahead/behind, tags, worktrees, and submodules.
2. Record the local-tracking relation without calling it current remote truth. After the remote/fetch Human Gate, fetch the exact `origin master` ref with a UTC timestamp and then verify synchronization or explain drift.
3. Do not merge the old clean worktrees/branches: the planning audit found them hundreds of commits behind with no unique commits. Pruning them requires separate cleanup authority.
4. Capture a privileged, redacted installed-state snapshot only after administrator approval: app/helper signatures, receipt, launchd plist/state, pair manifest, listener/process state, data-root schemas and `quick_check`, ownership and permissions.
5. Hash and index the existing source-tip evidence without moving it or treating it as final-tip proof.
6. Create the new external evidence root.
7. Create and freeze the default R0 `ExecutionScopeRecord` from Section 1.3.
8. Create a protected local integration branch such as `codex/pxease-completion-20260811` unless Terry explicitly directs work on master.
9. Record the immutable starting commit as the rollback point. Creating or publishing a release tag waits for its Human Gate.
10. Populate the first checkpoint row below.

### 12.2 Per-slice commit gate

No slice commit is accepted until:

- focused tests pass;
- the applicable smoke IDs in Section 15 pass;
- migrations and rollback/recovery tests pass;
- `ARCHS=arm64` canonical check passes under the selected beta-5 environment, subject to the transition rule below;
- the generated project and both package locks have no unexplained drift;
- production-content guard passes when packaging inputs changed;
- an evidence manifest and redacted index exist;
- docs/requirements/known-limitations/supported-matrix state agree;
- `git diff --check` and a final review pass;
- the worktree contains only intentional changes.

Slice A uses the observed starting toolchain only for read-only/documentation evidence. B0 proves beta-5 identity and first launch; B1 establishes the beta-5 canonical development gate. The beta-5 per-slice requirement applies from B2 onward. Release/installed/runtime requirements remain in R/T as defined by Section 7.2.

Commit the bounded slice locally. Push only after the first-push Human Gate records the exact remote, branch, and permitted push scope; subsequent pushes stay inside that approval. PR/merge, master integration, tagging, appcast/feed/release publication, and public artifacts each use their own named gate. Never amend shared history. A failed later slice reverts its own commit or restores through its explicit migration rollback; it does not erase accepted evidence.

### 12.3 Bounded failure loop

On `FAIL` or `INCONCLUSIVE`, preserve evidence, isolate the smallest failing boundary, make one bounded remediation, rerun focused proof, and then rerun the slice gate. After three materially distinct failed remedies—or the same blocker across three goal continuations—with every safe independent lane exhausted, record `BLOCKED` and request direction. Never loop indefinitely, silently de-scope, weaken a test, or mark completion.

### 12.4 Checkpoint ledger and user-facing cadence

The implementation run must maintain this table in a tracked execution ledger, not overwrite this planning template:

| UTC | Slice/gate | Commit before | Commit after | Result | Evidence manifest | Open risk/blocker | Rollback ref | Next action |
|---|---|---|---|---|---|---|---|---|
| `<time>` | `A/P0` | `d3d2439...` | `<hash>` | PASS/FAIL/INCONCLUSIVE/BLOCKED | `<path + sha256>` | `<none or exact>` | `<ref>` | `<bounded next step>` |

At every sub-slice start/end, after each failed verification loop, before compaction, and at every Human Gate, report to the user: current checkpoint, exact proof passed, exact proof failed or inconclusive, remaining in-scope work, blocker, rollback point, and next bounded action. Updates stay concise but never hide a changed risk or scope.

After each automatic continuation or context compaction, re-read the objective, frozen scope, last two ledger rows, active user messages, dirty Git state, and current slice. Never restart from an old summary or redo an accepted slice without evidence of regression.

## 13. Delivery waves and dependency graph

```mermaid
flowchart TD
    A["A Baseline and truth"] --> B["B Toolchain, APIs, dependencies, providers"]
    B --> C["C Immediate UI truth"]
    C --> D["D Visible PXEase brand"]
    D --> E["E Compatibility-safe brand migration"]
    E --> F["F Source leases and on-demand cache"]
    F --> G["G Folder/import lifecycle"]
    G --> H["H Metadata and Action Required editor"]
    H --> I["I Qualification evidence authority"]
    I --> J["J Linux manual Q0/Q1"]
    J --> K["K Linux unattended"]
    I --> L["L Windows session Q2"]
    L --> M["M Windows drivers"]
    M --> N["N Windows unattended"]
    I --> O["O Custom recipe and boot"]
    J --> P["P Secure Boot"]
    L --> P
    P --> Q["Q Representative physical IPv4 client"]
    K --> Q
    M --> Q
    N --> Q
    E --> R["R Helper, updater, public distribution"]
    B --> R
    K --> S["S Final UI, accessibility, performance"]
    N --> S
    O --> S
    Q --> S
    R --> S
    S --> T["T Soak, clean clone, R0 freeze"]
    T --> U["U Post-R0 X0 expansion"]
```

Independent branches shown by the graph may run in parallel after their prerequisites are frozen, but their writes merge through one integration owner. In particular, Linux and Windows qualification can progress independently after I; R helper/signing work can progress while VM work runs; documentation/evidence and UI reviews can proceed alongside long tests.

## 14. Detailed delivery slices

### Slice A — freeze the baseline and reconcile truth

**Purpose:** establish one current, recoverable starting point before toolchain, identity, schema, or runtime changes.

**Entry:** live workspace inspected; no unknown dirty changes; starting branch/origin relation recorded.

**Deliverables:**

- Bootstrap Git through the verified direct binary `/Library/Developer/CommandLineTools/usr/bin/git` while beta 3 remains selected, record its version/hash/path, and use `-C /Users/terry/Documents/PXE` for all Slice A probes. Do not rely on plain `/usr/bin/git`/`git` until B proves the beta-5 `xcrun` path; after B, record the canonical Git path in `ToolchainCompatibilityRecord`.
- Capture the complete source/tool/dependency/installed/evidence snapshot in a new evidence manifest.
- Reconcile `d3d2439` as current doc-only tip, `abe3c5a` as the handoff’s pre-commit snapshot, and `2fc95d2` as latest source-changing tip.
- Update only current-state documentation that still says catalog schema 12, 583/584 tests, package 16, old helper hashes, old authority date, or wholly uninstalled helper state. Preserve historical per-commit claims.
- Record 681 non-UI declarations (21 integration, 181 app, 394 service, 85 core) and 14 separate ProductionLaunch UI test methods; document exactly what `Scripts/check.sh` does and does not cover.
- Capture the current receipt, root-owned installed app/helper, pair manifest, CDHashes, launchd state, processes/listeners, data-root schemas/`quick_check`, and permissions. Privileged reads require the administrator Human Gate and must be redacted.
- Index the retained source-tip gate log and all durable external evidence; replace acceptance references to `/tmp` or mutable “latest” paths.
- Record that the old worktrees contain no unique commits and are not merge sources.
- Repair the current documentation authority links so this plan and the 11-August handoff are discoverable from README/development docs.
- Define the integration branch, rollback point, evidence root, checkpoint ledger, and exact frozen R0 scope. X0 remains unselected until the post-R0 goal.

**Verification and smoke:** S00 repository identity, S01 evidence-integrity, S02 idle installed-state observation, documentation link/claim scan, `git diff --check`.

**Evidence:** baseline `manifest.json`, Git/worktree report, installed-state report, schema/receipt/listener snapshots, old-evidence hash index, drift report.

**Rollback:** documentation-only revert; no schema/app/helper mutation is allowed in A.

**Exit:** current docs agree with live truth, baseline is clean and recoverable, and no final-tip gate is falsely claimed.

### Slice B — Xcode beta 5, API currency, dependency security, and provider currency

This slice has separately revertible sub-slices; do not combine them into one diagnostic blur.

#### B0 — install and identify Xcode 27 beta 5

- Reach the Xcode installation/license Human Gate.
- Install official build `27A5237l` side-by-side at the versioned path.
- Prove signature, build, architecture, first-launch status, Swift/Clang, macOS SDK, `xcrun` architecture, and direct tool paths.
- Record beta 3 and Xcode 26.6 as rollback/fallback artifacts; do not delete or globally select anything yet.
- Export Apple Xcode skills with `DEVELOPER_DIR=… /usr/bin/xcrun`; rediscover and read them.

#### B1 — unchanged baseline parity

- Build the pre-update dependency locks unchanged under beta 5.
- Generate the Xcode project twice and require a deterministic tracked result.
- Resolve both SwiftPM contexts and record the graph/locks.
- Run direct SwiftPM build/tests, canonical arm64 check, Xcode Debug, build-for-testing/test-without-building, every current UI method, explicit arm64 Release, archive, production-content verification, and focused media/helper/owner/publication/driver suites. The current floor is 681 non-UI declarations (21 integration, 181 app, 394 service, and 85 core) plus 14 ProductionLaunch UI methods; these are minimum floors, not a frozen future selection.
- Extract structured XCResult summaries. Do not treat delayed parallel-test console output as a hang without checking process/result state.
- Compare beta 3 and beta 5 warnings, deprecations, behavior, app contents, and performance. Beta 3’s broken default `xcrun` is environment evidence, not a project regression.

#### B2 — Apple SDK/API migration

- Execute Section 6.3’s per-target sweep against unchanged behavior.
- Fix only proven compiler/SDK/API issues, one category per commit where practical.
- Run dedicated macOS 27 SDK visual checks for Settings/menu/context-menu symbols, text fields, state lifetime, menu bar, close/Quit, and inspector/search.
- Preserve macOS 26 deployment, Swift 6 language mode under the Swift 6.4 compiler, and complete strict concurrency unless an approved ADR changes them.
- Centralize toolchain discovery only after parity; remove hard-coded beta-3 defaults from scripts/launchers through a manifest-driven preflight with an explicit override.
- Change global `xcode-select` only after B-T0–B-T4a pass and the owner wants beta 5 as the machine default; keep beta 3 installed until R/T finishes.

#### B3 — Sparkle 2.9.5 and lock refresh

- Implement the urgent version/provenance portion of Section 6.2 atomically and write the downloader/installer architecture ADR. Do not freeze bundle-ID-derived mach names before E decides every persistent identifier.
- Refresh transitive resolution; accept swift-system 1.8.0 only if both locks resolve the same package identity/version/revision pin set and the full filesystem/network/helper tests pass. Their format-specific `originHash` values need not be byte-identical.
- Keep SwiftNIO, atomics, and collections at their already-current versions.
- Repair and retain license/notices/hash/SBOM provenance.
- Run S08P fixture-based updater threat, interruption, and rollback tests under the current identity before any feed/delta is enabled. E/R must apply the selected exact Info keys/entitlements to the final identity and rerun S08A; signed installed feed/key/notary/Gatekeeper proof is S08B in R/T.

#### B4 — provider and executable-contract refresh

- Select and pin the OpenPGP verifier from Sections 6.4/7.3, or explicitly retain checksum-only product wording and leave signature-backed provider claims blocked. Correct Arch’s detached-signature model, refresh to the then-current official ISO metadata, and verify Ubuntu/Debian again.
- Freeze provider/signature/redirect fixtures and keep every unqualified family `Action Required`.
- Repair bounded PCAP invocation before later gates trust it: remove `-f`/`-c 0`, pass one final positional BPF expression covering UDP 67/68/69/4011 and TCP 8080, add TCP 445 for Windows, compile it with `tcpdump -d`/`-ddd`, and prove a bounded live fixture.
- Pin/record QEMU machine and firmware identities; parameterize interfaces/media and reject relevant deprecation warnings.
- Inventory every shipped iPXE byte or prune unused content through a separate proven packaging decision.

**Verification and smoke:** S03 toolchain, S04 deterministic generation, S05 compile/diagnostics, S06 automated tests/XCResults, S07 Release/content, S08P Sparkle 2.9.5/ADR/fixture matrix, S09 provider signatures, S10 system-tool contracts. S08A, S08B, and S11 are E/R/T gates, not B blockers.

**Evidence:** development `ToolchainCompatibilityRecord`, `APICurrencyRecord`, dependency/license/SBOM diff, beta3/beta5 comparison, XCResults, updater fixture threat matrix, provider provenance, QEMU/firmware manifest.

**Rollback:** select the frozen pre-B locks and beta-3 direct build path without changing global selection; revert each B sub-slice independently; never downgrade an installed updater without its tested rollback path.

**Exit:** beta 5 is canonical task-locally for development; no product-owned SDK/compiler diagnostic is unresolved; Sparkle 2.9.5, its ADR, and current-identity fixtures pass; all other versions have a recorded current/retained decision; provider and executable contracts are current and fail closed. Final-identity XPC configuration, installed signed updater, and cross-runtime release proof remain explicitly open for E/R/T.

### Slice C — immediate UI truth and control defects

**Purpose:** remove misleading or broken interaction before adding more capability.

**Deliverables:**

- Replace literal `• (limitation)` and placeholder/technical text with truthful product copy.
- Hide raw `org.pxestudio.*`/internal identifiers from normal UI; expose them only in a deliberate Technical Details disclosure with copy support.
- Explain helper disconnected/not installed/requires approval/version mismatch/repair states distinctly; never show generic readiness.
- Make watched-folder editing truly transactional: changes remain draft until **Apply**, **Cancel** discards them, and side effects/scans begin only after Apply. If technical constraints disprove this design, pause for an explicit ADR rather than falling back to an ambiguous “OK”.
- Fix search/inspector viewport regression and Settings sidebar-toggle behavior in the installed product.
- Settle close/Quit semantics: closing the window may leave explicitly started services running only if the UI has already made that ownership clear; Quit must offer/execute the declared stop policy and report failure truthfully.
- Preserve keyboard focus, accessibility identifiers, undo where applicable, and all empty/loading/error/offline states.

**Verification and smoke:** focused state/model tests, all ProductionLaunch UI tests, S12 inert launch/close/Quit, S13 Settings/folder transaction, viewport matrix at 900×620 and 1420×880, installed-app regression.

**Evidence:** UIAcceptanceManifest subset, before/after screenshots, AX tree/output, copy inventory, transaction/event trace.

**Rollback:** UI/model commit reverts without changing persistent schema; any folder draft state is discarded safely.

**Exit:** every visible control describes its real side effect and current authority; no normal UI leaks legacy technical IDs or false readiness.

### Slice D — visible PXEase brand

**Purpose:** complete user-facing branding in build artifacts while holding persistent compatibility identities and the authoritative installed pair stable for the next slice.

**Deliverables:**

- Produce `PXEase.app`, `PXEase` executable/product, PXEase package/disk image/archive/appcast names, launchers, Dock guidance, release notes, menus, About, errors, logs, normal user paths, and documentation.
- Translate raw helper/domain errors into PXEase-facing messages while preserving a technical details payload.
- Update build/archive/content tests so old visible names fail except in historical/migration fixtures.
- Keep bundle IDs, Mach services, receipts, legacy state roots, UserDefaults suites, service accounts, and protocol numbers unchanged in D.
- Retain old application output only as a migration input/rollback artifact. Do not replace the authoritative installed app/helper in D: any rebuilt executable changes the exact CDHash pair even when bundle IDs stay fixed.

**Verification and smoke:** product-name scan with historical allowlist, archive/package names, candidate launcher target, About/menu/errors, production-content guard, S14A visible-brand build/UI smoke. Authoritative installed S14B waits for E’s atomic re-pair/package migration.

**Evidence:** visible-brand inventory and allowlist, candidate build/package contents, screenshots, expected installed-path/launcher migration plan.

**Rollback:** revert the candidate visual/output-name commit and continue using the frozen installed old pair; do not co-run helpers.

**Exit:** the candidate build presents PXEase everywhere, while the observed installed exact pair remains unchanged and no compatibility identity is partially migrated.

### Slice E — ProductBrandMigration and exact app/helper compatibility

**Purpose:** migrate externally persistent PXE Studio/pxestudio identities without losing data, accepting mixed peers, or stranding rollback.

**Architecture decision:** brand and compatibility identity are different concerns. The R0 default is to retain stable bundle IDs, Mach services, package receipt IDs, Keychain access identities, TCC/container identity, and hidden service-account identifiers unless a per-identifier ADR proves a concrete need to change one. Classify every identifier as `rename`, `retain-hidden`, `dual-read-migrate`, or `historical-only`. A cosmetic desire is not sufficient reason to break update, TCC, Keychain, launchd, or rollback continuity. Internal Swift module/target names may remain under the same rule and must never leak into normal UI.

**Deliverables:**

- Freeze a complete inventory: `dev.*`/`org.*` bundle IDs, Mach services, launchd plists, package receipts, peer manifest, app groups/Keychain access, UserDefaults, state roots, `/Library/Application Support` paths, `_pxestudio` account, Bonjour/SMB names, recipe/provider aliases, appcast identity, launchers, docs, tests, and evidence references.
- Define `ProductBrandMigration` with the per-identifier decision table, dual-read/one-time-write where needed, idempotency, backups, interruption recovery, old/new app/state-root resolution, ownership/permissions, tombstone/version record, and rollback.
- Stop/boot out the old helper before registering the new one; prohibit simultaneous old/new helpers and listeners.
- Atomically install the new `PXEase.app`/helper under the final retained-or-changed IDs, regenerate the exact CDHash pair manifest, update the launchd/SMAppService embedded path, and preserve a complete prior-pair rollback. A D candidate is never copied over the installed app outside this lifecycle.
- Reject old-app/new-helper and new-app/old-helper with actionable repair UI even when stable identifiers are retained and only CDHashes differ. Bump XPC 19 only if the behavioral contract actually changes, with a full v19/vNext matrix.
- Migrate or deliberately retain receipt/state/Keychain aliases/recipes/provider records and service discovery according to the table. Retain historical evidence paths without rewriting their identity.
- Decide each risky hidden identity explicitly. Retain `_pxestudio` or another hidden account if OS-safe rename/migration cannot be proven; document it as an internal compatibility identifier, not incomplete visible branding.
- Apply Section 6.2’s exact final-bundle Sparkle Info keys, mach entries, identities and entitlements, then rerun S08A; B3 evidence is invalidated for final identity purposes.
- Provide repair, rollback, downgrade-refusal, uninstall-old, uninstall-new, and cleanup flows.

**Verification and smoke:** S14B installed brand, S08A final updater identity, fresh install, upgrade from observed package build 1, interrupted migration at each durable boundary, repeated migration, corrupt/permission-denied roots, old/new CDHash and v19/vNext pair matrix, reboot, both-app launch attempts, rollback, uninstall, no duplicate service/listener, S15 brand migration.

**Evidence:** ADR, migration inventory, pre/post filesystem/receipt/launchd/Keychain-handle snapshots, XPC matrix, rollback transcript, installed screenshots.

**Human Gate:** administrator approval for helper/receipt/state migration; Keychain prompts if required.

**Exit:** one authoritative installed PXEase pair owns the state and service; every persistent identifier has a tested rename/retention decision; old installations upgrade or fail with a safe repair path; no active mixed pair or path remains.

### Slice F — source-in-place media leases and bounded cache

**Purpose:** deliver the promised space-saving referenced/hybrid model without granting arbitrary path access or losing user media.

**Deliverables:**

- Threat-model user-selected folders/ISOs, bookmarks, mounts, file identity changes, symlinks, malicious media, cache exhaustion, concurrent clients, revocation, and crash cleanup.
- Implement `SourceLease` and `OnDemandMediaCache` from Section 8 before any direct serving.
- Cross the sandbox/root boundary with a descriptor-bound capability, not a pathname: the GUI resolves the security scope, opens the selected source `O_RDONLY|O_NOFOLLOW`, validates `fstat` volume/resource identity/size and digest, then transfers a `FileHandle`/descriptor over the authenticated XPC connection. The helper duplicates and revalidates it, traverses only allowlisted descendants with descriptor-relative `openat` plus `O_NOFOLLOW`, and mounts/reads from the validated descriptor. If a platform API cannot consume that descriptor, stage only the bounded required bytes into a PXEase-owned immutable object and pass that object’s descriptor/hash. Never ask the root helper to reopen an arbitrary display path.
- Hold security scope until the helper acknowledges its duplicate or owned staging result; bind the capability to lease/session/generation, enforce expiry and revocation, and close both sides deterministically on cancel, crash, Stop and reboot. Re-resolve and compare volume/resource identity, size/mtime and strong content digest for allowed assets; revoke on mismatch/offline/missing/permission change.
- Mount read-only, allowlist bounded paths/assets, prevent traversal/symlink/device/FIFO abuse, and never treat a path string as authority.
- Extract/cache only bounded boot-critical assets for normal publication. Pin full-session media only when the exact OS path requires it; enforce reservation/quota/LRU and concurrent-session policy.
- Bind cached routes and digests to one publication/session generation. Journal creation/use/cleanup; replay after app/helper crash, reboot, source removal, and disk-full conditions.
- Clear only PXEase-owned cache objects; never delete, move, rename, or alter source media.
- Expose Managed, Referenced, and Hybrid storage truth, a per-source **Ask Every Time** access policy, expected temporary space and cache consequence, source health, current leases, eject/release, revoke/relink, explicit prune-missing, and safe clear-cache controls. Removing a catalog source, pruning missing entries, releasing a lease, and clearing owned cache are distinct confirmations with distinct consequences.

**Verification and smoke:** missing/offline/renamed/replaced source, same-name different-content, symlink swap, mount race, read-only violation, revoked bookmark, disk-full/quota, concurrent generations, crash/reboot replay, clear cache, large ISO disk-delta measurement, owner/no-delete invariant, S16 source lease/cache.

**Evidence:** threat model, lease/cache manifests, filesystem/mount/route traces, before/after disk usage, adversarial test output, crash/replay proof.

**Rollback:** revoke all new leases, stop services, replay/clear only owned cache, retain catalog/user source, restore previous managed-publication path.

**Exit:** a large referenced ISO passes the bounded lease/cache test harness without an unconditional full copy, and every missing/changed source fails closed without user-data loss. Production publication and support remain locked until Slice I and the exact later OS qualification gate accept the path.

### Slice G — folder reconciler and import lifecycle

**Purpose:** turn multi-folder discovery/import into a durable, understandable lifecycle.

**Deliverables:**

- Formalize `FolderReconcilerLifecycle`: source identity/order, scan generation, durable event cursor, file identity, sleep/wake, volume mount/unmount, move/rename, cancellation, retry/backoff, progress, and terminal state.
- Make the Slice C Apply/Cancel transaction atomic: validate all staged folders, commit order/bookmarks once, then begin a reconciler generation.
- Preserve user-owned media on remove-folder, offline, permission loss, rename, duplicate, and reconciliation failure.
- Resume or safely restart after app/helper crash and reconnect. Add `ImportProgressSnapshot` only if the actual XPC/reconnect semantics require it.
- Bound CPU/I/O/memory and event coalescing for large trees; make scans cancelable and progress monotonic.
- Prove managed/reference/hybrid imports, concurrent edits, duplicates, rebase/conflict, and operation-journal recovery.

**Verification and smoke:** populated/empty/offline/network/removable folders, 10k+ synthetic entries, rapid rename/move/delete events without deleting source, sleep/wake, permission revoke/restore, apply/cancel, concurrent import, cancel/relaunch, S17 folder/import lifecycle.

**Evidence:** lifecycle event trace, operation journal/replay, performance profile, source integrity hashes, UI progress/transaction screenshots.

**Rollback:** stop reconcilers, preserve committed folder list/catalog, discard only uncommitted draft, replay journal to a stable generation.

**Exit:** folder state converges after change/sleep/crash, progress is truthful, and no discovery action owns or deletes user media.

### Slice H — deterministic metadata and Action Required editor

**Purpose:** make unknown/custom media safely understandable without turning guesses into support.

**Deliverables:**

- Keep deterministic file, partition, loader, manifest, Windows WIM/driver, Linux distro, architecture, and firmware parsers primary.
- Record parser/source/version/provenance for every fact and `MetadataSuggestion`.
- Build a complete Action Required editor for display name and notes; family, derivative/base family, release/edition and language; architecture and observed partition facts; BIOS/UEFI and Secure Boot tri-state; source mode; detected/selected kernel, initrd, `boot.wim`, `install.wim`, EFI and other boot assets; boot arguments and firmware branches; driver-source association; manual versus unattended intent; recipe draft; exact blocked reasons, warnings, and validation. User choices create a draft, never support evidence.
- Separate observed fact, suggested value, user override, recipe validity, local readiness, publication eligibility, and qualification.
- Refresh official download/provider metadata only through B4’s signed provenance pipeline.
- Keep an optional local model behind an offline experiment flag after deterministic acceptance; it may suggest labels only, has no network/secrets, records model/hash/prompt, and cannot unlock, publish, or write a trusted recipe.

**Verification and smoke:** known fixtures, malformed/truncated/malicious media, ambiguous hybrid firmware, conflicting override, parser upgrade/reparse, provenance display, draft validation, local-model absent/error/nondeterminism, no unlock, S18 metadata/editor.

**Evidence:** parser fixture matrix, provenance records, editor UI/AX evidence, unsupported/no-unlock assertions.

**Rollback:** preserve raw observed facts and user media; revert parser/suggestion version; invalidate derived suggestions/drafts without deleting imports.

**Exit:** every image has explainable facts or Action Required state, and no suggestion/override is confused with a qualified boot path.

### Slice I — qualification evidence as the only unlock authority

**Purpose:** create the safety boundary that all Linux, Windows, custom, unattended, driver, and Secure Boot claims depend on.

**Deliverables:**

- Implement `QualificationEvidenceRecord` and `BootEvidenceManifest` with Section 9 fields.
- Put acceptance/revocation authority in the helper/domain boundary, not a local UI boolean.
- Bind evidence to exact input media hash, provider/recipe, app/helper/build/toolchain, publication generation, firmware/machine, topology, client architecture, mode, driver/unattended/custom/Secure Boot options, commands, result, and retained artifacts.
- Define gate taxonomy: Q0 data-plane infrastructure, Q1 Linux terminal outcome, Q2 Windows WinPE/Setup/source terminal outcome, Q2-SB Secure Boot variant, and physical variants.
- Require all dimensions of the requested path to match an accepted record; broader or changed paths remain locked.
- Revoke on artifact/recipe/generation/toolchain/boot-component/signing/firmware policy changes and expose the reason.
- Import historical evidence only as historical/negative/scaffold unless it satisfies the full new schema; never grandfather the current user-net or Q2 workflow smoke.
- Project exact status in the UI: Not Tested, In Progress, PASS, FAIL, INCONCLUSIVE, Revoked, Unsupported.
- Before any J/L data-plane acceptance, threat-model and test the LAN boundary: malformed, truncated, duplicated and spoofed DHCP/ProxyDHCP/PXE options; TFTP and HTTP traversal, unsupported methods, range/header/body limits, timeouts and request/resource exhaustion; wrong-interface traffic; MAC spoofing and the explicit fact that a MAC allowlist is admission metadata, not authentication; bounded concurrency/rate limits and cleanup. For Windows SMB require SMB1 and guest access disabled, a session-scoped ACL, one-time credentials, signing and encryption where the selected clients support them, wrong-client denial, expiry and teardown. This closes S19N independently of evidence-schema S19.

**Verification and smoke:** forged/missing artifact, changed hash, stale generation, wrong firmware, wrong OS edition, unattended/driver mismatch, expired evidence, revoked signer, corrupted evidence DB, UI/helper disagreement, concurrent qualification, rollback, S19 evidence authority; malformed/spoofed PXE traffic, traversal/method/range/header/resource limits, wrong interface/client and SMB hardening/teardown, S19N LAN/data-plane threat gate.

**Evidence:** contract ADR/schema/migrations, frozen fixtures, adversarial matrix, UI projection, historical-import decision ledger.

**Rollback:** restore evidence DB backup, revoke records created by the failed build, and leave all dependent paths locked.

**Exit:** there is no code path from catalog readiness, UI editing, menu generation, test success, or workflow smoke to OS-family unlock without an exact accepted record.

### Slice J — real PXEase Q0 and manual Ubuntu Q1

**Purpose:** replace firmware/user-net progress with a complete, observable PXEase data-plane client outcome.

**Entry:** I and S19N accepted; exact Ubuntu media/recipe hash recorded; B’s QEMU/PCAP contract qualified; no Linux support unlocked.

**Deliverables:**

- Build a controlled same-L2 VM topology with one explicit DHCP lease authority and PXEase ProxyDHCP only. QEMU user networking is not accepted for the product data-plane gate.
- Provide a terminal-visible operator launcher showing VM serial/monitor output, helper state, publication generation, capture path, timeouts, and cleanup so Terry can watch the connection and boot.
- Parameterize interface, bridge/vmnet topology, client MAC, firmware, disk, memory, media, and evidence root; never assume `en7` or a mutable Homebrew firmware path.
- Q0 proves, in both declared SeaBIOS and x86_64 UEFI modes: router/test DHCP lease authority, ProxyDHCP reply, TFTP first stage, iPXE option-175 loop prevention, HTTP menu/script and exact kernel/initrd/source requests, helper port ownership, timeouts, and Stop cleanup.
- Q1 proves the exact manual Ubuntu path separately in both required x86_64 SeaBIOS and UEFI modes, reaching the declared terminal outcome—live environment or installer entry/completion as claimed—with serial/video/marker evidence. A shell/login screen counts only if it is the declared outcome; one firmware record never substitutes for the other.
- Bind the accepted record to exact media/recipe/generation/firmware/topology/toolchain. Unlock only that exact manual path.
- Exercise loss/retry: HTTP range/interruption, client abort, helper crash, Stop during transfer, source revoke, and relaunch cleanup.

**Verification and smoke:** S20 Q0 BIOS, S21 Q0 UEFI, S22 Ubuntu manual Q1, wrong-DHCP/duplicate-server negative, loop prevention, port ownership, PCAP boundedness, cleanup/retry.

**Evidence:** QEMU command/machine/firmware hashes, terminal/serial, PCAP with decoded DHCP/TFTP/HTTP sequence, publication/artifact hashes, screenshots/video if useful, accepted evidence record.

**Human Gate:** administrator approval for bridge/vmnet/BPF capture if needed; licensed media if absent.

**Rollback:** Stop helper, terminate exact VM processes, release only owned tap/bridge/session/cache state, preserve VM disk/evidence, revoke failed records.

**Exit:** Q0 and exact manual Ubuntu Q1 paths in both required x86_64 BIOS and UEFI modes are accepted; all untested firmware/media/recipe variants remain locked.

### Slice K — Ubuntu unattended installation

**Purpose:** deliver a typed, recoverable unattended Linux path rather than a generated seed that merely boots.

**Deliverables:**

- Define the Linux/Ubuntu portion of `UnattendedInstallBundle`: autoinstall/NoCloud schema, locale/keyboard/timezone, storage intent, user/SSH policy, package/network choices, Keychain secret handles, generated-asset hashes, expiry, and recovery.
- Serve seed/config only to the admitted generation/session. Use one-time or hashed credentials where the guest flow permits; prefer encrypted delivery and never place a secret in a URL query. Because NoCloud content may necessarily materialize in guest memory/disk and traverse the lab network, use header/metadata-only capture for secret routes or place any required raw payload capture in access-restricted encrypted evidence storage; publish only a hashed/redacted derivative. Redact UI/logs, revoke secrets after expiry, and remove guest-side seed/answer material after successful consumption where the installer permits.
- Distinguish manual and unattended menus and status. An unattended claim requires installer start, storage application on an explicitly disposable VM disk, installation completion marker, reboot, first-boot success marker, and cleanup.
- Add deterministic timeout/retry/cancel and a recovery path that does not publish stale seeds.
- Run and pass both default-R0 x86_64 BIOS and UEFI unattended paths after their matching manual prerequisite; bind each accepted result separately. A later owner-approved scope change may remove a firmware claim but may not reuse the other firmware’s evidence.

**Verification and smoke:** schema/lint, missing/expired secret, invalid disk policy, seed unavailable, interrupted install, reboot/marker, cancel/retry, log redaction, disposable-disk path guard, S23 Ubuntu unattended Q1.

**Evidence:** redacted immutable bundle manifest, disposable-disk provenance, serial plus restricted-raw-or-header-only PCAP and redacted derivative, markers, terminal result, guest cleanup proof, accepted qualification record.

**Rollback:** revoke session/secrets, stop service, retain or delete only the explicitly owned disposable VM disk under the cleanup policy, restore manual path.

**Exit:** the exact unattended Ubuntu path completes through first boot; partial NoCloud fetch or live/login reach does not pass.

### Slice L — Windows WinPE, Setup, and source session Q2

**Purpose:** turn the current Windows scaffold into a complete session-scoped Windows deployment path.

**Entry:** I and S19N accepted; exact licensed Windows ISO and wimboot hash available; no Windows path unlocked.

**Deliverables:**

- Publish the exact wimboot/BCD/boot manager/boot WIM/startup assets required for the declared firmware path over TFTP/HTTP as designed.
- Use wimboot flat-file injection only for suitable WinPE startup/session assets such as `winpeshl.ini`, scripts, or unattend bootstrap. Do not present it as offline DriverStore servicing.
- Create `WindowsSessionQualification`: admitted client/generation, one session ID, exact install source, SMB identity/share, ephemeral one-time credentials/Keychain handles, concurrency, expiry/renewal, byte/range limits, and cleanup. Disable SMB1 and guest access, scope filesystem ACLs to the session, require signing and encryption where the selected WinPE/Setup client supports them, and document any version-bound inability rather than silently weakening the claim.
- Start SMB/source exposure only for the admitted session, on the bound interface, after explicit Start; prove it is absent before and after.
- Reach WinPE, initialize networking, map/access the exact source, launch Windows Setup, and reach the declared non-destructive Setup entry/selection outcome before any disk mutation.
- Exercise wrong client including MAC spoof/admission bypass attempts, expired/replayed credentials, concurrent clients, source loss, SMB failure, boot WIM mismatch, helper crash, Stop/Quit, and reboot cleanup. Teardown revokes credentials, share, ACL and listener together.
- Accept Q2 only with PCAP/serial/Setup/SMB/session evidence; the existing workflow script remains scaffold evidence.

**Verification and smoke:** S24 Windows BIOS Q2 where supported, S25 Windows UEFI Q2, WinPE network/source/Setup, admission/expiry/concurrency, wrong-client denial, SMB absence/cleanup, artifact mismatch, crash recovery.

**Evidence:** boot and session manifests, wimboot/Windows asset hashes, header-only or access-restricted encrypted raw PCAP plus a hashed/redacted derivative, serial/screenshots, SMB protocol/ACL/signing/encryption audit, Setup outcome, credential/share cleanup and accepted Q2 record.

**Human Gate:** licensed Windows media; administrator approval if the session share or capture requires it.

**Rollback:** expire credentials/session, remove only owned share/staging, stop listeners, retain original ISO and evidence, revoke Q2 record if cleanup or identity fails.

**Exit:** an exact Windows client reaches WinPE, the scoped source, and Setup through PXEase, and the share/session is removed cleanly.

### Slice M — Windows driver availability and real injection

**Purpose:** provide exact signed drivers safely, while respecting Microsoft’s servicing boundary.

**Architecture correction:** Microsoft documents offline driver injection through DISM on a technician computer running Windows 10 or later, Windows Server 2016 or later, or WinPE; signature verification may fail from other operating systems. Native macOS file copying or wimlib manipulation is not equivalent. “Latest ADK” is not a valid compatibility policy: at the planning date Microsoft maps x64 Windows 11 24H2/25H2 to ADK `10.1.26100.2454` plus its matching WinPE add-on, whereas ADK `10.1.28000.1` supports Windows 11 26H1 Arm64. Apply the matching current servicing update for CVE-2026-25166—at least KB5079391 for 26100 or KB5079489 for 28000, or a documented superseding patch—and recheck the matrix on execution day. See [Microsoft: download and install the ADK](https://learn.microsoft.com/en-us/windows-hardware/get-started/adk-install), [add/remove drivers to an offline image](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/add-and-remove-drivers-to-an-offline-windows-image?view=windows-11), [WinPE network drivers](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/winpe-network-drivers-initializing-and-adding-drivers?view=windows-11), and [iPXE wimboot](https://ipxe.org/wimboot).

**Deliverables:**

- Threat-model and implement `WindowsDriverExtraction`: authoritative vendor package/source URL and hash, a selected/pinned extractor from Section 7.3, bounded safe EXE/archive extraction, no traversal/symlink/device files or unbounded decompression, exact INF/CAT/SYS/co-installer closure, architecture, OS/version, class, HWIDs, signer/chain/status, and user selection. Do not execute a vendor EXE on the macOS host; use an isolated target-compatible Windows worker for formats that require Windows installer semantics.
- Define `ClientHardwareInventory` and `TargetHardwareProfile`. Obtain HWIDs and storage/network capability state through an authenticated generation/session-bound WinPE or physical-client upload, or an audited manual import with source evidence. Bind the selected driver closure to the exact target profile, Windows image index/build/edition, client/session and qualification record; a vendor model name alone is not a HWID match.
- R0 first provides a session-scoped Setup/WinPE driver folder with exact selected drivers, audit manifest, and documented `drvload`/Load Driver workflow. Never copy “all drivers” recursively.
- Prove the exact selected signed driver is visible and loads for the target hardware/OS path; failures remain Action Required. No vendor-specific RST/VMD behavior is required by R0.
- For true offline injection, create an isolated licensed Windows servicing worker whose host and target architecture combination Microsoft supports. Record worker OS/build/architecture, target WIM architecture/build/edition/index, ADK/WinPE/DISM versions and servicing patch. Do not assume a Windows-on-Arm VM on this M4 Mac can service an AMD64 target; absent explicit Microsoft support proof, use an x86_64 Windows worker through QEMU TCG, physical hardware, or an owner-authorized remote worker. Transfer immutable input image and selected driver/profile manifest, run DISM, verify `Get-Drivers`, commit to a new immutable output, return hashes/logs, and never overwrite the original.
- Authenticate/authorize the worker, bound all transfers/resources/time, redact paths/secrets, and provide cancel/crash/rollback/retry.
- Reject unsigned, wrong-architecture, wrong-HWID, wrong-OS, missing-payload, duplicate/conflicting, expired/revoked, and modified packages. There is no production `/ForceUnsigned` path.
- Requalify every injected output hash through Q2 and later physical evidence.

**Verification and smoke:** malicious extraction corpus and resource bounds, inventory upload/manual-import authenticity, signature/HWID/target-profile/architecture selection, exact-folder/`drvload`, required device visibility, worker/target/ADK/WinPE/DISM/patch compatibility, DISM input/output immutability, interrupted servicing/rollback, wrong worker/output/profile, original hash unchanged, S26 driver folder, S27 Windows DISM injection.

**Evidence:** vendor/source/signature/extractor manifest, extracted closure, authenticated `ClientHardwareInventory`/`TargetHardwareProfile`, selected driver decision, WinPE/Setup proof, worker OS/architecture/support proof, target WIM identity, ADK/WinPE/DISM/patch identity, commands/logs, original/output hashes, Q2 binding.

**Human Gate:** licensed matching driver and Windows/ADK media; administrator/VM approval; any representative physical-client access occurs only through Q.

**Rollback:** discard only the new failed output/worker snapshot and session folder, retain pristine input/vendor package, revoke dependent evidence.

**Exit:** exact signed drivers are available in Setup/WinPE, and default-R0 S27 true injection has been performed by the target-compatible supported Windows servicing worker, verified against the bound hardware profile, and requalified end to end. A later owner-approved scope change may remove the injection capability, but may not record it as PASS.

### Slice N — Windows unattended installation

**Purpose:** offer explicit Rufus-like policy choices without hiding bypasses, secrets, or disk destruction.

**Deliverables:**

- Implement the Windows portion of `UnattendedInstallBundle`: edition/image index, locale/keyboard/timezone, product-key policy, account/domain/local-account choices, privacy/OOBE options, network policy, driver set, disk intent, firmware/partition mode, and first-boot marker.
- Store product keys/passwords at rest only as Keychain handles and use one-time credentials where the guest flow permits. Generate immutable session assets without secrets in URLs or command lines; prefer encrypted transport, and for routes that must carry answer-file secrets use header/metadata-only packet capture or access-restricted encrypted raw PCAP with only a hashed/redacted derivative in ordinary evidence. Expire access, remove the share/session, and delete or neutralize guest-side unattend/answer-file material after Setup consumes it where Windows permits.
- Model TPM/Secure Boot/RAM/account or other requirement bypasses as explicit version-bound policy flags with warnings, source documentation, applicability checks, and a default of off. Never silently patch an unknown Windows build.
- Present an exact disk preview and require a destructive confirmation for physical hardware. Disposable VM disks must have explicit canonical paths, ownership, size, snapshot/rollback, and guards against host/user volumes.
- Require Setup start, disk application, install completion, reboot, first-boot marker, expected account/OOBE state, no leaked answer file/secrets, and session cleanup.

**Verification and smoke:** unattend schema/validation, wrong edition/index, bypass applicable/inapplicable, product-key modes, secret redaction, driver binding, disposable-disk guard, interrupted install/reboot/retry, marker and cleanup, S28 Windows unattended Q2.

**Evidence:** typed redacted policy, generated-asset digests, disk provenance, restricted-raw-or-header-only PCAP plus redacted derivative, serial/video/markers, guest answer-file cleanup, Setup/result, accepted evidence record.

**Human Gate:** explicit confirmation before any physical disk mutation; required licensed keys/media.

**Rollback:** expire session/secrets, restore VM snapshot or discard only the owned disposable disk, preserve original ISO and driver inputs, revoke result.

**Exit:** the exact unattended Windows path reaches the declared first-boot outcome with no secret leakage or ambiguous disk action.

### Slice O — bounded custom recipes and custom boot

**Purpose:** support local customization without turning arbitrary scripts into trusted root/network execution.

**Deliverables:**

- Define `CustomRecipeDraft` and `LocalRecipeTrust`: typed family/firmware/menu/assets/arguments, variable allowlist, size/count limits, URL/path policy, lint, deterministic preview, immutable digest, local signing identity, activation record, version, and rollback.
- Separate draft editing from local trust approval and publication. No arbitrary shell by default; any custom script capability is explicit, sandboxed/bounded where possible, and never executed by the GUI as root.
- Validate every referenced asset through source leases/cache and bind it to a generation.
- Provide fixtures/examples, import/export with signature verification, conflict/version handling, and explainable errors.
- Require exact Q0/Q1/Q2/custom evidence before a custom path is advertised; trust approval alone does not unlock.

**Verification and smoke:** malformed/oversized/cyclic recipe, traversal/URL abuse, unknown variable, signature tamper/wrong signer, asset change/revoke, activation/rollback, concurrent edit, exact custom client outcome, S29 custom recipe/boot.

**Evidence:** threat model, schema/fixtures, signed draft/activation manifests, lint/preview, adversarial tests, exact boot evidence.

**Rollback:** deactivate immutable generation, restore previous recipe version, retain drafts and user assets, revoke dependent qualification.

**Exit:** an operator can author, inspect, trust, activate, qualify, and roll back a bounded local recipe without bypassing normal safety/evidence gates.

### Slice P — Secure Boot qualification

**Purpose:** support only a traceable signed boot chain accepted by the exact virtual and physical firmware trust state.

**Deliverables:**

- Inventory the entire chain: firmware trust store/db/dbx, shim or first stage, iPXE, wimboot/Windows boot managers or Linux loaders, kernels/modules as relevant, signers, certificate fingerprints, validity, revocation, source/build provenance, and exact hashes.
- Prefer or add a supportable 2023-signed chain when available. Do not equate certificate expiry with revocation: an existing CA-2011-signed EFI binary may remain accepted where that CA remains in firmware `db`. If a 2011-signed compatibility artifact is retained, qualify it separately against exact `db`, `dbx`, SBAT and firmware versions, explain its compatibility purpose, and never infer support from a date or from the current `Action Required` bundle.
- Define `SecureBootQualification`, expiry/revocation triggers, signing-key custody, renewal, compromised-key response, and what happens to existing evidence after a component/dbx/firmware update.
- First pass OVMF with Secure Boot actually enabled and the declared trust store. Prove unsigned, tampered, wrong-key, signer-absent-from-`db`, `dbx`-revoked and SBAT-revoked negatives fail; an expired-but-still-trusted fixture must follow the exact firmware policy rather than being forced to fail.
- Then pass the exact representative physical-client firmware chain in Q when that physical increment is selected. Q2-SB and Linux-SB are separate records; BIOS success or non-SB UEFI never implies them.
- Keep Secure Boot visibly Unsupported if no current distributable chain can be legally and technically qualified.

**Verification and smoke:** signature/certificate inspection, OVMF positive plus tamper/unsigned/wrong-key/`db`-absence/`dbx`/SBAT negatives, explicit expired-but-not-revoked policy fixture, chain update/revocation, exact OS path, cleanup, S30 Secure Boot OVMF.

**Evidence:** chain/SBOM, fingerprints/validity/revocation sources, OVMF vars/firmware hashes, serial/video/PCAP, accepted or explicit unsupported decision.

**Human Gate:** signing keys/certificates and later physical firmware access; never export private keys into evidence.

**Rollback:** revoke the failed generation, restore prior non-SB supported state where truthful, retain Secure Boot Unsupported, rotate/disable compromised material.

**Exit:** only exact OVMF-qualified chain/trust-store variants are eligible for the later physical SB gate; a 2023 path and any 2011 compatibility path have separate records. Otherwise the product remains honestly Unsupported.

### Slice Q — controlled representative physical IPv4 qualification

**Purpose:** prove a representative physical IPv4 client without risking the home LAN or a valuable disk.

**Preflight:** one controlled wired same-L2 network; one router DHCP authority; PXEase interface dynamically identified; representative supported x86_64 client capability and configuration recorded; UEFI IPv4 selected where available; Secure Boot off for the first run; target disk protected; PCAP starts before services; operator and stop controls visible.

**Deliverables:**

- Record router/DHCP, Mac interface/MAC/IP, client model/firmware/MAC, cables/switch, boot order, Secure Boot and network-boot capability settings, media/generation, expected sequence, abort and cleanup plan.
- First execute both required non-destructive client paths: Linux live/installer entry and Windows Setup entry without disk mutation. For each, prove router DHCP lease, PXEase ProxyDHCP only, TFTP stage, iPXE loop prevention, HTTP menu/assets, terminal outcome, Stop and cleanup; neither substitutes for the other.
- Repeat the declared BIOS/UEFI paths supported by the representative client; a UEFI-only client is not failed for lacking legacy BIOS.
- Prove client admission, correct resource selection, and the declared terminal network-boot outcome through the selected IPv4 path. Storage-driver behavior is outside this R0 scope.
- Run physical unattended/disk installation only after a new Human Gate confirming the exact disk is disposable/backed up and the on-screen policy matches.
- Run Secure Boot only after P’s OVMF gate, with exact physical firmware/trust state and negative evidence.
- Record video/PCAP/terminal/client outcome and inspect LAN/client/helper cleanup before restoring normal firmware/network state.

**Verification and smoke:** S31 representative physical non-destructive Linux/Windows entry, S32 representative physical IPv4 admission/resource selection, S33 physical unattended if in scope, S34 physical Secure Boot, duplicate-DHCP/no-listener/Stop cleanup negatives.

**Evidence:** signed topology checklist, photos/video, PCAP, router/client/helper logs, firmware screens, disk confirmation, exact evidence records and restoration checklist.

**Human Gates:** physical connection/firmware, BPF capture, disk confirmation, Secure Boot changes.

**Rollback:** emergency Stop, disconnect Ethernet, restore the representative client firmware/boot order, remove only PXEase-owned sessions/cache, preserve disk unless separately authorized, revoke incomplete records.

**Exit:** each physical claim has a PASS record; every omitted or inconclusive hardware/SB/destructive variant remains out of the supported matrix.

### Slice R — helper lifecycle, updater, Developer ID, notarization, and clean-machine distribution

**Purpose:** turn the useful ad-hoc local pair into a repeatable private lane and, where credentials allow, a trustworthy public lane.

**Deliverables:**

- Write an ADR comparing the current package-installed legacy LaunchDaemon and bundled `SMAppService.daemon(plistName:)` for the macOS 26+ product. Choose one authoritative lifecycle per distribution lane; never register both on one install.
- Preserve exact NSXPC listener/connection code-signing requirements as the primary peer gate and SecCode/PID checks as defense in depth.
- Implement first install, denial, requires approval, retry, already registered, app moved, missing/damaged helper, repair/replace while running, upgrade, rollback, downgrade refusal, reboot/autostart policy, stop, unregister, uninstall, receipt/state cleanup, and tamper/mixed-pair handling.
- Integrate E’s final identity and B3’s Sparkle updater, including update while services run and rollback after failed app/helper pairing.
- Freeze one `ReleaseIdentity` before packaging: successor version/build, final retained-or-migrated bundle/Mach/launchd/package IDs, package receipt version, appcast version/channel, Git commit and intended tag, artifact/SBOM hashes, monotonic-upgrade and downgrade/refusal rules. The observed baseline is 0.1.0 build 1; do not let app, package and appcast versions drift independently.
- Keep the private ad-hoc lane explicitly local and Gatekeeper-rejected as expected; do not call it public distribution.
- For public distribution, sign all code inside-out with Developer ID Application, enable hardened runtime and secure timestamp, use correct entitlements without `get-task-allow`, sign installer packages with Developer ID Installer where used, and never use `codesign --deep` to create signatures.
- Submit through `notarytool` using a Keychain profile, retain submission status/log, staple/validate, assess with Gatekeeper, verify package BOM/scripts/receipt and the exact `ReleaseIdentity`, and install/update/uninstall on clean exact-minimum, macOS 26.5, and macOS 27 snapshots.
- Decide architecture explicitly. An arm64 R0 is valid if declared; a universal claim requires real Intel-on-macOS-26 build/runtime/lifecycle evidence and must not arise from script fallback.
- Decide Homebrew distribution only after the signed artifact/update model is stable; it is not required merely because Homebrew is installed.

Apple primary references: [Service Management](https://developer.apple.com/documentation/servicemanagement), [SMAppService](https://developer.apple.com/documentation/servicemanagement/smappservice), [notarization](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution), [hardened runtime](https://developer.apple.com/documentation/security/hardened-runtime), and [TN2206](https://developer.apple.com/library/archive/technotes/tn2206/).

**Verification and smoke:** full old/new identity and lifecycle matrix, approval denial/retry, restart/reboot, service running update, S08B signed installed Sparkle full/delta/failure/rollback, tamper, package scripts/BOM/receipt, clean exact-minimum/26.5/27 runtimes, codesign entitlements/requirements, lane-appropriate notary/staple/Gatekeeper, uninstall leftovers, S35 private lifecycle and conditional S36 public distribution.

**Evidence:** ADR, immutable `ReleaseIdentity`, lifecycle matrix, receipts/launchd/SMAppService status, individual nested-code signatures/requirements/entitlements, notarization ID/status/log hash, Gatekeeper result, updater traces, clean-machine snapshots.

**Human Gates:** administrator approval; Developer ID certificates/account/notary authorization. Credentials stay in Keychain and out of logs.

**Rollback:** reinstall last accepted exact app/helper pair and receipt, restore pair manifest/state backup, remove failed registration/package through supported lifecycle, revoke failed update/release.

**Exit:** the selected private lane passes all lifecycle operations; public distribution is claimed only if Developer ID/notary/Gatekeeper/clean-machine gates pass. Without credentials, R0 may only be declared a personal/local distribution under an explicit scope record.

### Slice S — final product UI, accessibility, localization, and performance

**Purpose:** finish the installed experience after functional states and claims are stable.

**Deliverables:**

- Redesign cramped Image Library cards/table/filter/multiselect/import/reference/preparation states with consistent hierarchy, density, selection, and Action Required affordances.
- Redesign Recipe Packs search/filters/hierarchy, source/trust/qualification state, drafts, and inspector behavior.
- Exercise every destination, Settings pane, library state, helper/network state, validation state, empty/loading/error/offline state, and service transition at 900×620 and 1420×880 plus meaningful intermediate/full-screen sizes.
- Pass light/dark, increased contrast, reduce transparency, reduce motion, large text, Full Keyboard Access, VoiceOver, Accessibility Inspector, localization/pseudolocalization, long strings, and keyboard-only flows.
- Ensure destructive/privileged/unsupported/unattended actions have unambiguous labels, focus order, confirmations, recovery, and no color-only meaning.
- Profile cold launch, menu open, navigation, large library/search/filter, folder scan/import, publication, event streaming, memory, CPU, energy, hangs, and animation with Instruments and SwiftUI tools.
- Optimize only measured bottlenecks. Split the identified large files after a no-semantic-change boundary and focused regression evidence, not as aesthetic churn.
- Establish explicit performance budgets from a clean baseline, then record achieved p50/p95/peak values and machine/input size.

Use [Apple: understanding and improving SwiftUI performance](https://developer.apple.com/documentation/xcode/understanding-and-improving-swiftui-performance).

**Verification and smoke:** all UI tests, complete UIAcceptanceManifest, screenshot/AX/localization matrices, leak/hang checks, large-library/folder performance, stop/Quit/helper error paths, S37 UI/AX and S38 performance.

**Evidence:** final screenshots, AX audits, keyboard/VoiceOver recordings, localization report, Instruments traces, budgets/results, refactor equivalence tests.

**Human Gate:** only if the final visual direction materially diverges from the accepted language.

**Rollback:** revert isolated visual/performance/refactor commit; preserve data/contracts and last accepted UI screenshots.

**Exit:** the installed PXEase UI is truthful, accessible, localized for declared locales, responsive at declared scale, and visually consistent.

### Slice T — 24-hour soak, final clean clone, release audit, and R0 freeze

**Purpose:** prove the integrated system stays truthful over time and produce one releaseable, auditable tip.

**Pre-soak:** every A–S slice exit is accepted, and every named conditional or OUT smoke is closed exactly as the frozen `ExecutionScopeRecord` allows; no dirty state; release candidate installed; evidence storage has space; secrets redacted; abort/cleanup plan recorded. No whole required slice may be owner-de-scoped through this sentence.

Freeze the exact commit, installed app/helper hashes, schema versions, dependency locks, toolchain, host OS build, network topology, scenarios, media, and configuration before S39 starts. Any relevant change invalidates the interval and restarts the full 24 hours. Monitor through recorded heartbeats and bounded alerts rather than busy waiting. During the interval, perform only read-only review/evidence work or isolated post-R0 planning that cannot affect the soak host, repository tip, services, media, or network.

**Soak scenarios:** repeated Start/Stop; idle no-listener periods; client boots/transfers; source online/offline/relink; cache pressure; import/reconcile; helper/app crash and relaunch; UI close/Quit; sleep/wake; interface/IP change; router/client absence; session expiry; reboot; updater check without unauthorized installation; event/log rotation; memory/CPU/disk growth; evidence/journal recovery.

**Final audit:**

- Run the entire named smoke catalog and applicable Q/physical/SB gates from the installed release candidate.
- Confirm no orphan listeners/processes/mounts/shares/temp users/credentials/cache locks or stale active generation after Stop/Quit/reboot/uninstall.
- Clone the final remote commit into a new path, with empty build state; install the pinned tools/dependencies through documented preflight; generate/resolve deterministically; run focused suites, canonical arm64 check, all UI tests, explicit Release/archive/content/SBOM/license/source-offer verification.
- Run private/public package/signature/notary/Gatekeeper/update/lifecycle gates appropriate to the declared lane.
- Reconcile every app/package/appcast/tag/artifact field against the immutable `ReleaseIdentity`; prove monotonic upgrade and declared downgrade refusal/rollback behavior.
- Repair all remaining ReleaseTooling harness failures; zero-test filters never pass a gate.
- Update README, Architecture, Security, Development, requirements, supported-image matrix, known limitations, evidence index, threat models, migration/rollback docs, user guide, release notes, and third-party notices at the final hash.
- Run claim scans for false `Ready`, `Supported`, `Secure Boot`, `unattended`, `client boot`, package version, schema, product name, and obsolete evidence references.
- Review every `APICurrencyRecord` item and upstream security advisory again on release day.
- Require a timestamped owner-authorized fetch before judging remote synchronization, then a clean integration branch and fast-forward/approved merge into master; tag/freeze R0 only after the separate tag Human Gate, remote synchronization, and post-merge `ReleaseIdentity` check.

**Verification and smoke:** S39 24-hour soak, S40 final installed matrix, S41 fresh clone, S42 release/package/update, S43 docs/claims, S44 cleanup/uninstall.

**Evidence:** time-series soak log/metrics, scenario markers, final smoke manifest, fresh-clone transcripts/XCResults, release artifact hashes/signatures/notary, documentation crosswalk, final Git/remote report.

**Human Gates:** permission to keep soak running; credentials/admin approvals; final R0 release decision.

**Rollback:** keep the prior accepted installer/app/helper and data backup; revoke the candidate; restore services/data only through tested lifecycle; do not move the R0 tag onto a different commit.

**Exit:** R0 is frozen at one immutable commit/artifact/evidence set and the product’s support matrix contains no claim stronger than its evidence.

### Slice U — post-R0 X0 competitive expansion

**Purpose:** expand beyond the first honest release without making R0 a perpetual moving target.

**Entry:** immutable R0 tag/artifacts/evidence; clean post-R0 branch; new X0 requirements and threat-model delta; R0 regression lane running unchanged.

First create an owner-approved X0 `ExecutionScopeRecord` selecting exact U capabilities, architectures, protocols, client outcomes, smokes, physical gates, distribution lane, and stopping condition. Then launch this separate one-line goal:

```text
/goal Complete the owner-approved PXEase X0 ExecutionScopeRecord in /Users/terry/Documents/PXE/Docs/PXEASE_CANONICAL_COMPLETION_ARCHITECTURE_AND_GOAL_PLAN_2026-08-11.md from the immutable R0 release without weakening R0 evidence, stopping only when every selected X0 capability has exact acceptance, rollback, R0 regression, soak, fresh-clone, and release proof, while pausing only for a named Human Gate, an emergency safety stop, or the bounded-blocker rule.
```

Execute these as independent, ordered, evidence-gated sub-slices:

1. **U1 IA32 and ARM64 UEFI:** acquire/build legal artifacts, extend architecture contracts, qualify Q0/Q1/Q2 per firmware/architecture, and never infer from x86_64 UEFI.
2. **U2 direct ISO HTTP/range/cache:** only for formats/clients that technically support it; enforce SourceLease/range/cache integrity and measure space/performance.
3. **U3 NFS/iSCSI:** separate privileged service/session protocols, least privilege, admission/expiry, target ownership, client evidence, and clean uninstall.
4. **U4 inventory/groups/policy:** stable client identity, privacy/retention, conflict precedence, offline behavior, authorization, audit, and no silent remote control.
5. **U5 menu passwords/access policy:** Keychain secrets, one-time/hashed credentials where supported, rate limiting, no secret-bearing URLs or ordinary plaintext evidence, restricted/encrypted raw captures when payload proof is unavoidable, recovery/rotation, firmware/client compatibility.
6. **U6 broader unattended adapters:** typed per-OS/version schemas and terminal outcomes; no generic script claim.
7. **U7 signed injection/adaptation:** use platform-supported servicing/signing workers, immutable artifacts, signer custody, revocation, rollback, and requalification.
8. **U8 client log upload:** authenticated generation/session binding, strict size/type/redaction/retention, denial-of-service bounds, consent and cleanup.
9. **U9 remote administration:** separate opt-in threat model, mutual authentication, authorization/audit, revocation, network exposure, update policy, and local safe mode.
10. **U10 themes/advanced UX:** signed/bounded assets, accessibility, localization, preview/rollback, no executable content.
11. **U11 Wi-Fi/IPv6 research boundary:** default to explicitly Unsupported. Research preboot-firmware Wi-Fi capability, iPXE wireless support, DHCPv6/IPv6 HTTP Boot, router advertisements, DNS/discovery, privacy and client/firmware matrices as separate protocols. No Wi-Fi or IPv6 support claim is enabled without exact packet evidence, threat model, Q0/Q1/Q2 terminal outcomes, cleanup, physical-client proof and R0 regression; wired IPv4 success never substitutes.

Every U sub-slice repeats focused tests, the full R0 regression gate, migration/rollback, VM/physical evidence where applicable, security review, docs, and a clean commit. An X0 capability is complete only at a frozen X0 release whose installed product passes T-equivalent soak/fresh-clone/release gates.

**Rollback:** disable/revoke the exact X0 capability and restore the frozen R0 artifact/data compatibility; never rewrite R0 evidence.

**Exit:** all owner-declared X0 capabilities have exact accepted evidence and the R0 matrix remains regression-clean.

## 15. Canonical smoke and acceptance catalog

### 15.1 How to use this catalog

A smoke proves only its stated boundary. VM and physical qualification smokes additionally require an accepted Section 8 evidence record. Each run records the exact command/UI path, commit, toolchain, inputs, expected result, exit status, artifacts, duration, and cleanup. Any timeout, missing artifact, zero-test selection, unsupported fallback, or ambiguous client outcome is `INCONCLUSIVE` or `FAIL`, never `PASS`. A gate excluded or whose frozen predicate resolves false is `OUT_OF_SCOPE` with its approval/evidence and is never executed or counted as PASS.

The series intentionally has no aggregate S08 or S14 row: S08P/S08A/S08B and S14A/S14B replace them so Goal Mode cannot hide an unfinished phase behind one umbrella result. S19N is an additional mandatory threat-boundary row. Every named row below is independently closed according to the frozen scope.

| ID | Smoke | Minimum PASS condition |
|---|---|---|
| S00 | Repository identity | intended root/branch/commit/origin/worktrees recorded; no unknown dirty change |
| S01 | Evidence integrity | every retained artifact exists, hashes match, manifest schema/commit/toolchain/result is complete, no secret detected |
| S02 | Idle installed state | exact app/helper/receipt/pair recorded; GUI closed/open does not expose PXE ports; state is truthful |
| S03 | Beta-5 toolchain | official build 27A5237l, working task-local xcrun/direct tools, first launch complete, SDK/Swift/arch recorded |
| S04 | Deterministic generation | two XcodeGen/resolution passes produce identical expected tracked state and coherent locks |
| S05 | Compile/diagnostics | every SwiftPM/Xcode target builds Debug+Release; no unresolved product-owned warning/deprecation/concurrency issue |
| S06 | Automated tests/XCResult | every current test is dynamically enumerated, selected and passes; 681 non-UI declarations (21 integration, 181 app, 394 service, 85 core) and 14 ProductionLaunch UI methods are minimum floors unless a committed deletion rationale and replacement coverage exist; structured result retained; no unexplained skip/zero-test filter |
| S07 | Release/content | explicit declared architecture Release/archive succeeds; app contents, linkage, licenses, manifest, production guard and SBOM match |
| S08P | Sparkle pre-identity security | 2.9.5 dependency/provenance, updater architecture ADR, and current-identity fixture-based corrupt/delta-symlink/tamper/replay/downgrade/interruption/offline/rollback tests pass without enabling a feed |
| S08A | Sparkle final-identity integration | after E, selected downloader trust boundary, exact `SUEnable*` keys, bundle-derived mach names, identifiers/entitlements/signatures and fixture matrix pass under final identity |
| S08B | Sparkle installed release | selected-lane signed installed full/delta update, feed/key custody, helper-running update, notary/Gatekeeper where public, clean-machine failure and rollback pass |
| S09 | Providers | official URL/redirect/size/hash checks pass; selected OpenPGP verifier and signature/key fixtures pass before any signed-provider claim, otherwise wording stays checksum-only; no catalog freshness unlock |
| S10 | System tools | supported-version capability/fixture/live smokes pass for mount, share, launchd/package, codesign/notary and QEMU; tcpdump uses one compiled positional filter for UDP 67/68/69/4011, TCP 8080 and applicable TCP 445, with no `-f`/`-c 0` misuse |
| S11 | macOS runtime | installed app/helper smoke passes on the exact declared minimum (currently 26.0), requested 26.5, and current macOS 27; SDK-only build is insufficient |
| S12 | Launch/close/Quit | launch inert; window/menu state correct; declared Quit/Stop policy works or reports failure; no orphan listener |
| S13 | Settings/folder transaction | staged changes have no side effect; Apply commits once; Cancel discards; validation/focus/undo/reconnect behave |
| S14A | Visible-brand candidate | build/archive/UI/errors/docs show PXEase under unchanged compatibility IDs; old visible strings occur only in historical/migration fixtures; installed exact pair is untouched |
| S14B | Installed visible brand | E’s atomically re-paired installed output/path/launcher presents PXEase and preserves or migrates every persistent identity per ADR |
| S15 | Brand migration | observed old package upgrades once; old/new pairs reject; state/receipt/helper migrate; retry/rollback/uninstall and no-dual-helper pass |
| S16 | Source lease/cache | authenticated descriptor/capability handoff, re-resolve/digest/revoke, descriptor-relative read-only bounds, Ask Every Time/eject/prune/cache controls, cache quota/journal/replay/cleanup and no-delete pass; large ISO avoids unconditional full copy |
| S17 | Folder/import | apply/cancel, large tree, move/rename, offline, permission loss, sleep/wake, cancel/relaunch, conflict/replay converge without deleting source |
| S18 | Metadata/editor | deterministic facts/provenance and Action Required draft pass malformed/ambiguous fixtures; suggestion/override never unlocks |
| S19 | Evidence authority | forged/stale/wrong-dimension/corrupt/expired evidence cannot unlock; exact accepted and revocation paths project truthfully |
| S19N | LAN/data-plane threat gate | malformed/spoofed PXE traffic, traversal/method/range/header/resource limits, wrong interface/client, rate limits and cleanup pass; Windows also proves no SMB1/guest, scoped ACL, one-time credentials, applicable signing/encryption and teardown |
| S20 | Q0 BIOS | controlled client gets router DHCP + PXEase ProxyDHCP/TFTP/iPXE/HTTP generation in SeaBIOS; loop/ports/cleanup proved |
| S21 | Q0 UEFI x86_64 | same complete sequence under exact UEFI firmware; BIOS evidence is not reused |
| S22 | Ubuntu manual Q1 | separate BIOS and UEFI instances each reach the declared live/installer terminal outcome with exact PCAP/serial/generation/cleanup evidence; both are required by default R0 |
| S23 | Ubuntu unattended Q1 | separate BIOS and UEFI instances each drive a disposable-disk install through completion, reboot and first-boot marker; one-time/session secrets, restricted-raw-or-header-only capture and guest cleanup are proved |
| S24 | Windows BIOS Q2 | if claimed, exact BIOS path reaches WinPE, scoped source, Setup entry, and clean session teardown |
| S25 | Windows UEFI Q2 | exact UEFI path reaches WinPE, scoped source, Setup entry, and clean session teardown |
| S26 | Driver folder/Load Driver | only exact signed matching closure is session-visible and loads; wrong/unsigned/missing drivers fail closed |
| S27 | Windows DISM injection | default R0 `MUST`: authenticated Microsoft-supported worker architecture and target WIM/build/edition/index use a compatible recorded ADK/WinPE/DISM/CVE patch set and bound hardware profile; immutable input unchanged, new output verified/requalified, rollback passes |
| S28 | Windows unattended | exact policy completes disposable install/reboot/first boot with disk guard, version-bound bypasses, restricted-raw-or-header-only capture, guest answer-file cleanup and credential/share teardown |
| S29 | Custom recipe/boot | bounded locally trusted recipe activates immutably, exact client path passes, tamper/asset change fails, rollback restores prior generation |
| S30 | Secure Boot OVMF | when its frozen predicate is true, each exact signed chain/trust-store variant passes OVMF and tamper/unsigned/wrong-key/`db`-absence/`dbx`/SBAT negatives; expiry alone is not treated as revocation; when false, only an accepted fail-closed Unsupported record can close the conditional row |
| S31 | Representative physical IPv4 non-destructive | Linux live/installer entry and Windows Setup entry, where retained in R0, pass their router DHCP/PXE sequences without disk mutation; network/firmware restored after each |
| S32 | Representative physical IPv4 admission/resource selection | client admission, correct resource selection, capability-based firmware path, and cleanup pass; no vendor-specific storage-driver/RST/VMD proof is required |
| S33 | Representative physical unattended | conditional on a separate exact physical-disk approval; if executed, install reaches terminal outcome and restores network/session state |
| S34 | Representative physical Secure Boot | conditional on S30 plus firmware approval; if executed, exact physical chain/path passes; otherwise only the scoped Unsupported decision closes the row |
| S35 | Private helper lifecycle | local lane install/deny/retry/start/stop/repair/replace/update/rollback/reboot/uninstall/cleanup and mixed-pair/tamper tests pass |
| S36 | Public distribution | conditional on selected public scope and credentials; Developer ID nested signing, hardened runtime, package, notary/staple/Gatekeeper, updater and clean-machine lifecycle pass |
| S37 | UI/accessibility/localization | complete viewport/state/appearance/AX/keyboard/VoiceOver/localization manifest passes on installed candidate |
| S38 | Performance | Instruments evidence meets declared budgets for launch, navigation, large library/import/publication/events, memory/CPU/energy/hangs |
| S39 | 24-hour soak | all scheduled scenarios run for 24 hours with bounded resources, truthful state, recovery, no leak/orphan, and accepted metrics |
| S40 | Final installed matrix | installed candidate repeats every applicable R0 smoke and exact qualified paths without DerivedData substitution |
| S41 | Fresh clone | final remote commit clones cleanly, deterministic setup/build/test/UI/Release/content checks pass from empty build state |
| S42 | Release/package/update | final artifacts/hashes/SBOM/licenses/source offer/receipts/update/rollback match one release identity; personal lane proves expected ad-hoc/Gatekeeper behavior, public lane additionally proves Developer ID/notary/staple/Gatekeeper |
| S43 | Docs/claims | requirements, architecture, security, support matrix, limitations, release notes and evidence agree; false-claim scan is clean |
| S44 | Stop/uninstall cleanup | no PXEase listener/process/share/mount/temp user/credential/cache lock/stale active generation or unexpected owned state remains |

### 15.2 Proof-command skeleton

Resolve paths and scheme/product names from the live generated project after the brand slices. Record commands exactly in evidence; do not copy this skeleton blindly after names change.

```sh
cd /Users/terry/Documents/PXE

PXEASE_GIT_BIN=/Library/Developer/CommandLineTools/usr/bin/git
"$PXEASE_GIT_BIN" -C /Users/terry/Documents/PXE status --short --branch
"$PXEASE_GIT_BIN" -C /Users/terry/Documents/PXE rev-parse HEAD
# Run only after the remote/fetch Human Gate and record its UTC timestamp.
"$PXEASE_GIT_BIN" -C /Users/terry/Documents/PXE fetch --no-tags origin master
"$PXEASE_GIT_BIN" -C /Users/terry/Documents/PXE rev-list --left-right --count HEAD...origin/master
"$PXEASE_GIT_BIN" -C /Users/terry/Documents/PXE worktree list --porcelain

PXEASE_DEVELOPER_DIR=/Applications/Xcode-27-beta-5.app/Contents/Developer
DEVELOPER_DIR="$PXEASE_DEVELOPER_DIR" /usr/bin/xcodebuild -version
DEVELOPER_DIR="$PXEASE_DEVELOPER_DIR" /usr/bin/xcrun swift --version
DEVELOPER_DIR="$PXEASE_DEVELOPER_DIR" /usr/bin/xcodebuild -showsdks

DEVELOPER_DIR="$PXEASE_DEVELOPER_DIR" ARCHS=arm64 ./Scripts/check.sh
./Scripts/verify-production-app-content.sh "/absolute/path/to/PXEase.app"
```

Until Slice D changes names, the generated project and scheme are `PXEStudio.xcodeproj` and `PXE Studio`. A beta-5 test lane should use an explicit destination, DerivedData path, and unique result bundles:

```sh
DEVELOPER_DIR="$PXEASE_DEVELOPER_DIR" /usr/bin/xcodebuild \
  -project PXEStudio.xcodeproj \
  -scheme "PXE Studio" \
  -configuration Debug \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath .build/xcode-beta5-testing \
  build-for-testing

DEVELOPER_DIR="$PXEASE_DEVELOPER_DIR" /usr/bin/xcodebuild \
  -project PXEStudio.xcodeproj \
  -scheme "PXE Studio" \
  -configuration Debug \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath .build/xcode-beta5-testing \
  -resultBundlePath "/absolute/evidence/path/PXEStudio-tests.xcresult" \
  test-without-building
```

The execution slice should add and select an explicit test plan or otherwise retain proof that all intended test bundles/methods were selected. The repository currently has no `.xctestplan`; `Scripts/check.sh` runs SwiftPM tests and a Debug build but not the 14 UI methods.

Installed/lifecycle evidence uses the exact identifiers selected by `ProductBrandMigration` and requires administrator approval where needed. Typical read-only probes include:

```sh
/usr/sbin/pkgutil --pkgs
PXEASE_LAUNCHD_LABEL='value-resolved-after-E'
/bin/launchctl print "system/$PXEASE_LAUNCHD_LABEL"
/usr/bin/codesign --verify --deep --strict --verbose=2 "/Applications/PXEase.app"
/usr/bin/codesign -d --verbose=4 --entitlements :- "/Applications/PXEase.app"
/usr/sbin/spctl --assess --type execute --verbose=4 "/Applications/PXEase.app"
/usr/bin/sudo /usr/sbin/lsof -nP -iUDP:67 -iUDP:68 -iUDP:69 -iUDP:4011 -iTCP:8080 -iTCP:445
```

Resolve the exact package receipt ID and every nested executable/XPC/helper from the accepted `ProductBrandMigration` and `ReleaseIdentity`; verify each nested item individually, inspect its entitlements/designated requirement, and map every listener PID back to an expected signed code identity. `codesign --deep` above is supplementary verification only and is never used to create a signature. Retained `dev.pxestudio.*` identifiers are valid when their per-identifier ADR deliberately preserves compatibility; changed IDs are valid only when their migration proof passes. Never put credentials or raw unattended values on the command line. For notarization, use a Keychain profile and retain the submission ID/status/log after redaction.

### 15.3 Gate timeouts and cleanup

Every VM, capture, transfer, install, updater, and lifecycle test declares a maximum time, heartbeat source, cancellation path, and cleanup verification before launch. A timeout terminates only explicitly resolved owned PIDs/sessions/VM disks/mounts; never use broad process globs or recursive deletion. Retain the failure evidence before cleanup. Xcode test silence is not a heartbeat failure while the process and XCResult show progress.

## 16. Architectural decision register

These are the default decisions. Change one only through a committed ADR that updates dependent slices/tests/claims.

| ADR | Decision | Rationale / consequence |
|---|---|---|
| A01 | Freeze R0 before X0 | Produces a usable product and prevents competitive expansion from moving the release target indefinitely |
| A02 | Keep macOS deployment 26.0 and Swift 6 language mode under the required Swift 6.4 compiler | Xcode 27/Swift 6.4 is a compiler+SDK upgrade, not a reason to discard compatibility |
| A03 | Qualify Xcode 27 beta 5 task-locally, retain beta 3 until parity | Current host/beta3 xcrun mismatch requires a supported current tool; side-by-side rollback limits risk |
| A04 | Use My Mac plus real/virtual exact-minimum and 26.5 macOS lanes; never count iOS Simulator | CoreSimulator does not provide a native macOS runtime and cannot test the helper/data plane |
| A05 | Keep dnsmasq for ProxyDHCP/TFTP broadcast and SwiftNIO for HTTP | They match required capability; Network.framework does not support UDP broadcast |
| A06 | Qualification evidence is the only support unlock authority | Prevents UI/test/menu/scaffold false greens |
| A07 | Driver folder first; true injection through Windows ADK/DISM worker | Microsoft’s supported offline servicing boundary is Windows/WinPE, not native macOS copying |
| A08 | Visible PXEase first, then external persistent identity migration | Separates presentation from risky app/helper/state compatibility changes |
| A09 | One helper lifecycle per installed distribution lane | Legacy LaunchDaemon and SMAppService must never both be authoritative on one installation |
| A10 | Declare architecture explicitly | Arm64 is acceptable for the personal lane; universal requires real Intel proof and no silent fallback |
| A11 | Sparkle 2.9.5 with an explicit downloader/installer trust-boundary design | Version-only update would leave the integration incomplete; the prebuilt/SPM Downloader XPC is not sandboxed and must not be described as such |
| A12 | Transactional folder editing uses Apply/Cancel | Watched-source changes have durable side effects and must not commit under ambiguous OK/Cancel behavior |
| A13 | Deterministic metadata precedes optional local ML | Suggestions cannot become trust, publication, or qualification authority |
| A14 | Source-in-place uses revalidated leases and owned bounded cache | Direct arbitrary paths and permanent bookmarks are unsafe; user media remains non-owned |
| A15 | Secure Boot remains Unsupported until an exact full chain and trust-store state passes | Prefer 2023-signed artifacts; certificate expiry alone is not revocation, and any CA-2011 compatibility path needs separate `db`/`dbx`/SBAT/firmware proof |
| A16 | Public release is separate from private ad-hoc function | Developer ID, notarization, Gatekeeper and clean-machine proof require credentials and different evidence |

## 17. Risk register

| Risk | Early signal | Mandatory control | Release effect |
|---|---|---|---|
| Xcode/macOS beta incompatibility | xcrun architecture/load failure, new crash/diagnostic, changing SDK behavior | task-local beta5, unchanged parity, direct tools, retained beta3, release-day recheck | block canonical toolchain selection |
| Upstream beta changes after this plan | Apple releases beta6/RC or component/security note | re-run official version/advisory audit and APICurrencyRecord before release | requalify affected toolchain/runtime paths |
| Sparkle update exploit/misconfiguration | missing XPC, entitlement/signature mismatch, delta path anomaly, misunderstood unsandboxed downloader | 2.9.5, explicit network-client versus prebuilt-unsandboxed-XPC versus custom-service ADR, exact Info/mach/signature checks, adversarial update matrix, no deltas before proof | block update/public release |
| Brand migration strands helper/data | mixed IDs, duplicate daemons, unreadable root/receipt | backups, one-time migration, old/new matrix, repair/rollback, no simultaneous helpers | block E and all installed release work |
| User media loss | reconciler/cache attempts source mutation | read-only lease, no-delete tests, ownership manifests, exact cleanup roots | severity-critical; stop/recover immediately |
| LAN DHCP disruption | PXEase offers lease/address or binds wrong interface | one DHCP authority, ProxyDHCP config assertions, PCAP, explicit Start/Stop | block all Q/physical claims |
| False qualification | evidence not bound to exact generation/path | helper-side authority, exact dimension matching, revocation/adversarial tests | block all OS-family publication |
| Windows servicing outside supported boundary | macOS tool reports “injected” without DISM | Windows worker/ADK/DISM, immutable inputs/outputs, signature verification | driver injection remains Unsupported |
| Physical disk destruction | ambiguous target, bypass/default unattended action | non-destructive first, exact disk preview/guards, explicit Human Gate, backup | block destructive physical test |
| Secure Boot trust/revocation drift | signer absent from `db`, `dbx`/SBAT revocation, firmware change, or OVMF-only proof | exact provenance/trust-state records, 2023 chain preferred, separate 2011 compatibility proof, policy-correct negatives, OVMF then exact physical | remain Unsupported |
| Signing/notary credential absence | no Developer ID/notary authorization | local lane separated; Human Gate; no secrets in evidence | personal R0 only unless scope says public |
| Evidence leaks secrets or becomes non-durable | raw answer file/key/log, `/tmp`/ignored-only artifact | redaction scanner, Keychain handles, external immutable root + tracked hash index | invalidate/re-run affected gate |
| QEMU/firmware drift | non-versioned `q35`, Homebrew path update/deprecation | machine/firmware pin+hash, capability probe, update-triggered requalification | invalidate affected Q records |
| Local-network privacy surprises | GUI prompt/denial or unowned LAN action | truthful usage description only if needed, helper/root policy, clean snapshot tests | block installed network smoke |
| Large-file refactor regression | schema/behavior changes mixed with decomposition | no-semantic-change commit, focused equivalence, Instruments reason | revert refactor; feature slice waits |
| UI polish hides truth | attractive Ready/Supported state without authority | UI status derives from helper/evidence, claim scan, accessibility/state matrix | block S/T |
| X0 scope prevents shipping | R0 never freezes while new features accumulate | A01 release-train boundary and immutable R0 tag | freeze R0 before U |

## 18. Human-gate runbook

When a Human Gate is reached, the agent must present:

1. The exact requested action and why automation cannot or must not perform it.
2. The exact target—application, certificate profile, network interface, VM, representative client capability setting, or disk.
3. Current state and read-only evidence.
4. Expected effect, worst plausible risk, rollback/abort method, and what will remain unchanged.
5. A short confirmation request with no bundled unrelated authority.

While waiting, continue every independent lane permitted by the dependency graph. Do not repeatedly ask for the same approval. After the user acts, re-read the live state rather than assuming success.

## 19. Evidence-based Definition of Done

### 19.1 R0 product completion

Do not say “PXEase is complete” until all applicable statements are true:

- The owner-approved R0 scope and distribution architecture are explicit.
- A–T have accepted exit records and no unresolved critical/high security finding.
- Xcode 27 beta 5, Swift/macOS SDK APIs, packages, providers, system tools, runtime components, and advisories have complete current `APICurrencyRecord` decisions.
- Sparkle 2.9.5 and the selected updater trust-boundary architecture pass the production-style failure/update/rollback matrix; no prebuilt Downloader XPC is misrepresented as sandboxed.
- Visible PXEase branding and compatibility-safe persistent identity migration pass installed upgrade/rollback/uninstall.
- Source-in-place/reference behavior is lease-bound, space-measured, crash-safe, no-delete, and documented.
- Folder/import lifecycle and Action Required editing are transactional, deterministic, recoverable, and accessible.
- Qualification evidence is authoritative, exact, revocable, durable, and adversarially tested.
- Every supported image family/firmware/manual/unattended/driver/custom/Secure-Boot dimension has an exact accepted record.
- Q0/Q1/Q2 outcomes are real client outcomes; workflow structure and unit tests are labelled as such.
- Ubuntu manual/unattended reaches each declared terminal outcome.
- Windows reaches WinPE, its scoped source and Setup; the required driver-folder and true-injection paths meet Microsoft’s supported servicing boundary; unattended reaches first boot.
- The representative physical IPv4 client claims pass controlled PCAP/video/terminal/cleanup gates, or are visibly absent from the supported matrix; no vendor-specific hardware claim is implied.
- Secure Boot passes the current exact OVMF and physical chain or remains visibly Unsupported.
- Helper lifecycle passes install, deny/approve/retry, repair, replace, start, stop, crash/reboot, update, rollback, downgrade refusal, unregister, uninstall, and cleanup.
- Public distribution is claimed only after Developer ID, hardened runtime, nested signing, notarization, stapling, Gatekeeper, updater, installer, and clean-machine proof. Otherwise the release is explicitly personal/local.
- The installed UI passes all viewport/state/appearance/accessibility/keyboard/VoiceOver/localization tests.
- Instruments evidence meets declared performance/resource budgets at declared library/media scale.
- The 24-hour soak passes without leaked resources, stale truth, orphan services, or unrecovered journal/session state.
- A fresh clone of the final synchronized commit passes deterministic generation, both lockfiles, all intended tests including UI, arm64 Debug/Release/archive, production-content, SBOM/license/source-offer, package/signature, and claim/document audits.
- README, architecture, security, development, requirements, supported-image matrix, limitations, release notes, evidence index, and installed product all describe the same final commit and capabilities.
- Git is clean, intended commits are pushed without history rewrite, R0 is frozen immutably, and no user-owned change/media is lost.

### 19.2 X0 completion

The separate Slice U goal is complete only when every capability selected in its frozen X0 `ExecutionScopeRecord` passes its own threat model, contracts/migrations, rollback, exact VM/physical evidence where relevant, installed R0-regression matrix, T-equivalent soak/fresh-clone/release audit, and frozen X0 artifact set. R0 must remain installable and its evidence reproducible.

### 19.3 Explicit non-proofs

None of the following may close the goal by itself:

- 681 tests or any larger test count;
- 14 UI methods passing;
- a Debug/Release build;
- a generated iPXE menu;
- a running/registered helper;
- a bound port without a client outcome;
- firmware/iPXE/GRUB appearing;
- a NoCloud seed fetch or live/login reach when installation completion was claimed;
- the Q2 compatibility completion manifest;
- a source-visible driver folder when DriverStore injection was claimed;
- OVMF without physical Secure Boot when the physical claim is made;
- an ad-hoc signature or successful `codesign --verify` without Developer ID/notary/Gatekeeper;
- a screenshot without state, build, accessibility, and evidence identity;
- a clean working tree without final-tip fresh-clone proof.

## 20. Exact first action inside the Goal run

No second user prompt is required after the one-line `/goal`. The agent’s first bounded action is:

```text
Read this plan and the Section 2 authority set completely; perform Slice A read-only preflight; create and freeze the default R0 ExecutionScopeRecord, append-only evidence root, and checkpoint ledger; reconcile live Git, toolchain, dependency, non-privileged installed app/helper, listener, and retained-evidence truth; complete every non-privileged Slice A action first; when only the privileged installed-state/schema snapshot remains, present its exact Human Gate and pause; after approval, re-read live state, complete A, and continue by dependency.
```

If Goal Mode needs control, the user can inspect the current goal with `/goal`, and use `/goal pause`, `/goal resume`, or `/goal clear`. A pause does not waive a gate or change scope.

## 21. Primary-source register

Re-open these sources on the implementation/release day because versions, beta notes, certificates, providers, and security guidance can change:

### Goal Mode

- [OpenAI: Follow a goal](https://learn.chatgpt.com/use-cases/follow-goals)

### Apple/Xcode/macOS

- [Apple developer releases](https://developer.apple.com/news/releases/)
- [Xcode SDK and system requirements](https://developer.apple.com/xcode/system-requirements)
- [Xcode 27 release notes](https://developer.apple.com/documentation/xcode-release-notes/xcode-27-release-notes)
- [Downloading additional Xcode components](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components)
- [Running apps on simulated or physical devices](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices)
- [Virtualize macOS on a Mac](https://developer.apple.com/documentation/virtualization/virtualize-macos-on-a-mac)
- [Swift 6 adoption](https://developer.apple.com/documentation/swift/adoptingswift6)
- [Service Management](https://developer.apple.com/documentation/servicemanagement)
- [SMAppService](https://developer.apple.com/documentation/servicemanagement/smappservice)
- [Notarizing macOS software](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)
- [Hardened runtime](https://developer.apple.com/documentation/security/hardened-runtime)
- [TN2206 code signing](https://developer.apple.com/library/archive/technotes/tn2206/)
- [SwiftUI performance](https://developer.apple.com/documentation/xcode/understanding-and-improving-swiftui-performance)
- [TN3151 networking API selection](https://developer.apple.com/documentation/technotes/tn3151-choosing-the-right-networking-api)

### Windows deployment

- [Microsoft: download and install the Windows ADK](https://learn.microsoft.com/en-us/windows-hardware/get-started/adk-install)
- [Microsoft: add/remove drivers to an offline Windows image](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/add-and-remove-drivers-to-an-offline-windows-image?view=windows-11)
- [Microsoft: Windows Setup automation overview](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/windows-setup-automation-overview?view=windows-11)
- [Microsoft: WinPE network drivers](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/winpe-network-drivers-initializing-and-adding-drivers?view=windows-11)
- [Microsoft: 2026 Secure Boot certificate transition guidance](https://support.microsoft.com/en-US/servicing/os/secure-boot/2026/02/when-secure-boot-certificates-expire-on-windows-devices)
- [iPXE wimboot](https://ipxe.org/wimboot)

### Dependencies/runtime/providers

- [SwiftNIO releases](https://github.com/apple/swift-nio/releases)
- [Sparkle releases and documentation](https://github.com/sparkle-project/Sparkle/releases)
- [Sparkle sandboxing and XPC services](https://sparkle-project.org/documentation/sandboxing/)
- [Swift System releases](https://github.com/apple/swift-system/releases)
- [dnsmasq](https://thekelleys.org.uk/dnsmasq/)
- [iPXE releases](https://github.com/ipxe/ipxe/releases)
- [wimboot releases](https://github.com/ipxe/wimboot/releases)
- [QEMU downloads](https://www.qemu.org/download/)
- [QEMU deprecated features](https://www.qemu.org/docs/master/about/deprecated.html)
- [XcodeGen releases](https://github.com/yonaskolb/XcodeGen/releases)
- [Ubuntu releases](https://releases.ubuntu.com/)
- [Debian current images](https://cdimage.debian.org/debian-cd/current/)
- [Arch Linux ISO mirror](https://geo.mirror.pkgbuild.com/iso/)

## 22. Final handoff sentence

PXEase begins this execution plan with a strong native control plane, catalog, UI, publication, and local-helper foundation, but no production-unlocked OS family; the only honest path to “finished” is to preserve those foundations while earning exact source, API, VM, physical, security, lifecycle, UI, performance, distribution, and soak evidence in the order above.

## 23. Whole-project reconciliation — 30 September 2026

### 23.1 Full reading, authority and historical boundaries

This addendum follows a complete reading of the original 1,639-line plan and
2,232-line [whole-project handoff](PXEASE_COMPLETE_PROJECT_STATUS_AND_NEXT_CHAT_HANDOFF_2026-08-11.md),
plus the current README, Development guide, AGENTS/SKILLS, v4/v5 scope records,
current gate audit, retained Pass 10/11 handovers, and both September 30 audit
and modernization records. It is a documentation/source reconciliation, not a
new build, installed-app test, client boot or qualification result.

The [v5 scope](validation/R0_EXECUTION_SCOPE_2026-08-29-v5.md) supersedes v1–v4
for current status and routing. Section 1.3's v4 pointer describes its earlier
checkpoint. The [current operational runbook](validation/PROJECT_COMPLETION_RUNBOOK_2026-09-30.md)
applies the later accepted V14 route, including physical qualification in
Pass 14 and unattended-first protected-SMB replacement. The finalized V14
packet remains unchanged; this addendum does not alter its hashes or attestation.
The current user authorization permits new redesign and implementation work;
historical instructions to confirm a frozen design do not prohibit that work.

The August statements that no VM route had been accepted are historical.
Exact Ubuntu Q1 attended/unattended and Windows Q2 protected-SMB
attended/unattended results were subsequently retained in the
[Q1/Q2 completion record](PXEASE_R0_Q1_Q2_COMPLETION_2026-08-29.md).
[Build 116's final identity](validation/PASS10_FINAL_IDENTITY.env) binds its
fresh protected-SMB replacement and accepted Pass 10/S35 lifecycle. These
results establish their exact candidate/media/profile/firmware/topology paths,
not blanket Linux, Windows, BIOS, driver, physical or Secure Boot support.
Changed product bytes require affected qualification to be evaluated separately;
historical passes are neither erased nor silently assigned to the new candidate.

The [entry completion audit](validation/APP_COMPLETION_AUDIT_2026-09-30.md)
describes opening source `39e5497a`; the
[modernization record](validation/UI_MODERNIZATION_2026-09-30.md) describes
the subsequent source and GUI checks. Neither replaces this plan's entire
completion boundary. [AGENTS.md](../AGENTS.md) governs current ownership and
implementation invariants; [SKILLS.md](../SKILLS.md) routes applicable skills.

### 23.2 Current source, package and installed checkpoints

- Corrected Build 117 product source:
  `76e52ec4fdc5a9aaaa3bd7cd1213dc3287ffa72f`, tree
  `325e8caf78f0a63516005ac4c2b3732f401d77d0`.
- Corrected private universal Release package:
  `dist/app-completion-build117-20260930-final/PXEStudio-local-helper-0.1.0-117-20260930T085111Z.pkg`,
  81,263,530 bytes, SHA-256
  `f97a7994ba73215eb5c2c0af7c23874c89ad06a7de4909f18b048afc0314d6ce`.
  Package/content/license/signature/exact-pair checks passed. Later
  documentation commits do not change this product-byte identity.
- The earlier Build 117 package from `0f3c2d8` is
  **SUPERSEDED_UNINSTALLED**, not the corrected candidate.
- At this reconciliation checkpoint, the last verified installed receipt was
  116. The first authorized 117 install failed before installation with an
  invalid Documents package-path error. A same-hash staged retry is **OPEN**;
  protected-folder access is a possible cause, not an established diagnosis.
  Inspect the current runbook and exact installer/readback evidence before
  asserting which candidate is installed.
- v8's repository gate passed 1,447 Swift Testing tests plus one XCTest and
  universal `arm64 x86_64` compilation. The subsequent label-only correction
  passed ten assistant tests and signed v5 GUI checks. Signed v3/v4/v5 manual
  evidence is bounded to its recorded routes and actions. The first nine-test
  GUI campaign remains **3 PASS / 6 FAIL**; later fixes and manual checks do not
  relabel it or close complete installed CP11 acceptance.

The retained evidence root is
`/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-01`.
New installed UI/lifecycle/SMB acceptance, physical qualification, soak and
final audit are independent results. Packaging and preview GUI checks do not
establish them.

### 23.3 Whole-project work remaining

The following reconciles actual current implementation with the full plan.
“Open” means acceptance is not established by this campaign; it does not mean
all underlying code is absent. No requirement is silently removed because the
UI now looks finished.

| Plan boundary | Current implementation and remaining work | Acceptance / dependency |
| --- | --- | --- |
| A/B — baseline, currency and evidence; S00–S10, S19/S19N | Current build/payload/license/project checks exist and passed their recorded snapshots. Reconcile all current API/advisory/provider/verifier/update decisions, production security findings, actual test selection and exact final evidence identities. August versions/counts/tool paths are not current defaults. | Current-tip Debug/Release and applicable Xcode/security/runtime gates; deterministic locks/project; exact SBOM/source-offer, fixtures and retained evidence. A scaffold, hash validator or test count alone is insufficient. |
| C/D/E/R — installed identity and lifecycle; S02/S12–S15/S35/S44 | Native shell, stable compatibility identifiers, explicit Start/Stop, exact private pairing and lifecycle infrastructure exist. Build 116's applicable lifecycle is accepted. Corrected 117 still needs installed-byte verification and affected launch/readiness/close/Quit/repair/replace/rollback/reboot/uninstall/cleanup acceptance. | One exact installed app/helper/receipt/pair, no automatic Start, truthful readiness and cleanup. Retained internal `PXEStudio` identifiers are deliberate compatibility identities, not automatic rebrand defects. |
| F — source lease/cache; S16 | Descriptor-bound source handling and `OnDemandMediaCache` are implemented: quota/free-space reservations, generation keys, pins, persisted recovery, LRU and revoke/prune. Sources expose Ask Every Time, one-use authorization, Release Access and Prune Derived Cache. The full operator lease/quota/expected-space view, explicit prune-missing and separate eject/lease-release affordances are not established. | Reconcile those operator requirements; measure large-media storage consequences and full crash/revoke/quota/concurrency/no-delete behavior on the final candidate. Do not rebuild the existing cache or claim its controls are absent. |
| G — source/import lifecycle; S13/S17 | Multi-source observation, revalidation, transactional mutations, durable receipts, cancellation, wake refresh and import selection exist. The revamp repaired authority renewal and selection/history behavior. A filesystem watcher/durable event cursor was not found; scans are bounded to 32,768 entries and 2,048 ISO candidates, not demonstrated unlimited discovery. | Complete the intended durable event/reconciliation path and installed Apply/Cancel semantics, large-tree/large-selection convergence, sleep/wake, move/rename/offline/reconnect and durable progress/recovery matrix, preserving original media. |
| H — metadata/customization; S18 | The Action Required profile customization editor already exposes facts/provenance, metadata intent, firmware arguments, relative assets and driver-source association; the inspector opens a disabled draft. Setup Assistant adds deterministic review and optional bounded advice. | Reconcile the complete requested image/editor field and validation matrix; distinguish facts, overrides, local readiness and exact publication evidence. Advice and a disabled draft do not qualify boot support or replace the editor. |
| I/J/K/L/N — exact publication and install outcomes; S19–S25/S28 | Exact Q1/Q2 VM and unattended routes have accepted predecessor evidence. Current publication/automation guards remain. Broader media, firmware, editions, recipes and automated variants are not covered by those exact results. | Adjudicate required BIOS/UEFI and other selected dimensions against current scope; rerun affected current-candidate data-plane and terminal install/first-boot/secret-cleanup paths. Keep unproved paths out of client menus. |
| M — Windows drivers; S26/S27 | Bounded advisory INF/PE inventory, HWID/architecture facts, package/trust types and selection guards exist. The engineering DISM qualification script already derives and verifies a selected-driver output without changing the original. Product extraction/trust verification, authenticated target inventory, reviewed compatible-worker orchestration and session delivery are incomplete. | Exact signed INF/CAT/payload closure, HWID/architecture/OS match, supported Windows/ADK/WinPE/DISM worker, immutable output, positive storage/NIC/bootstrap and negative matrix, target boot/install, rollback and cleanup. Existing advisory inventory or a script is not integrated injection acceptance. |
| O — custom recipes; S29 | Signed declarative pack verification, trust store, install/activate/rollback and bounded assets are implemented. Metadata recipe notes are not full executable local recipe authoring. | Complete bounded local authoring/trust/signing/lint/preview/export/activation/rollback where required, followed by exact custom client outcome. Signed-pack controls are preserved rather than rebuilt. |
| P/Q — physical and Secure Boot; S30–S34 | Representative physical IPv4 and positive complete-chain Secure Boot results are not established by this revamp. ASUS/RST/VMD-specific hardware is not a mandatory R0 dependency. | Exact wired device/NIC/firmware/topology/media/profile evidence and restoration. S30/S33/S34 use their explicit predicates and target approval; an accepted Unsupported disposition may close only the applicable conditional row. VM success and rejection evidence never prove positive physical/Secure Boot support. |
| S — installed UI/accessibility/performance; S37/S38 and CP11/CP12 | Professional nine-route redesign, command palette, assistant, adaptive details and actionable local configuration exist. Bounded Dark/Light/AX/advice/startup checks passed. Protected Windows still has the fixed stabilization hold; complete keyboard/typed input was obstructed by an unrelated SecurityAgent prompt. | Full installed route/control/state/appearance/accessibility/localization/VoiceOver matrix, actual preference restoration and focus/keyboard flows; measured large-library/import/transfer/Gemma and Start/Stop resource budgets. Condition-based startup changes must preserve authorization, SMB readiness, ordering and rollback, with fresh affected qualification. |
| B/R — runtimes and distribution; S08P/S08A/S08B/S11/S36/S42 | Private universal package compilation is proven for its artifact. It is not Intel runtime, minimum-version runtime, public signing/notary, deployed appcast or successful update evidence. | Record selected-host applicability and any broader claimed macOS/architecture matrix explicitly; qualify actual supported runtimes and chosen updater/full-delta/interruption/rollback lane. Public Developer ID distribution is declared OUT for personal R0, not PASS; a later public release requires its separate credentials and acceptance. |
| T — frozen soak/final audit; S39–S44 and CP13–CP16 | No final 117 freeze, uninterrupted 24-hour acceptance or final fresh-clone/release audit is established. Current doc/source improvements do not supply elapsed time or final installed outcomes. | Complete applicable prior gates, freeze exact source/package/installed/config/media identities, run 24 accountable hours unchanged, then fresh-clone/full final matrix, licenses/security/claims/cleanup and authorized remote/release identity reconciliation. A candidate-affecting fix requires requalification and a new freeze/soak. |

Two additional current product gaps require explicit treatment in a whole-app
completion claim:

- **Native account/licensing integration:** sign-in, purchase recognition,
  activation and entitlement refresh are unavailable. This needs both client
  implementation and an actual reviewed service/origin/redirect/verification-key
  contract, plus offline/cancel/error/expiry/revocation behavior. Website work
  is a separate product and does not validate these native workflows. Missing
  external services must be identified, not replaced by simulated success.
- **Generic client-only Test Boot:** both the app capability and privileged
  runner currently report unavailable. A façade does not provide a launcher.
  Implement and review bounded owner/PID handling against the already-running
  immutable generation, actual BIOS/UEFI network boot and exact client cleanup;
  never make the command start/reconfigure the server or inject a host kernel.

### 23.4 Stopping rule and next handoff

The catalogue still has **49 named gates**, including S08P/S08A/S08B,
S14A/S14B and S19N. Current personal R0 declares Windows BIOS and public
Developer ID distribution out of scope. This does not remove other applicable
rows, driver servicing or any Section 19.1 statement. Record each requirement's
current authority, applicability, implemented/integrated/qualified distinction,
exact candidate and direct evidence rather than assigning one aggregate “done”.

Continue using the [current runbook](validation/PROJECT_COMPLETION_RUNBOOK_2026-09-30.md)
for CP11–CP16 and affected earlier qualification. Source work can proceed in
owned parallel lanes; shared builds, installer/helper changes and foreground
GUI interaction retain one owner. External service/signing/physical dependencies
and real elapsed soak time remain distinct from work that can be completed in
source. Neither R0 nor the separately scoped post-R0 X0 expansion is closed by
this addendum.


### 23.5 September 30, 22:21 UTC — IPXease naming and compatibility decision

The owner has chosen **IPXease** as the sole current product brand and expressly
required preserving relationships with older versions. Current visible copy,
application entry type, product/executable and primary scheme use IPXease.
Existing authenticated bundle/helper identifiers, private peer pairing, durable
preferences keys, media roots, protocol values and historical qualification
identities retain their compatibility roles. Historical document and packet
filenames are not rewritten as if the earlier candidates had different identities.

The current Build 119 source writes backward-readable schema-3 preferences with
an optional icon field and keeps catalog schema 24. The frozen Build 117 reader
can read the shared preferences; a later old-app save drops the unfamiliar icon
choice, so IPXease then uses Aurora. This is not an unrestricted data downgrade
guarantee. Source-watch schema-25 work remains an external draft; it is not
integrated into 119, and its later compatibility/rollback impact needs a separate
review before publication.

Fresh `build119-make-check-v5` passed 1,713 Swift tests and the native repository
gate without source drift. Real GUI work found and repaired native icon-button
actions, factually incorrect optional advice, a Settings resize lock and ISO
evidence limits. Six requested icon choices and actual Dock changes have bounded
manual proof. Optional identification does not change readiness or boot profiles;
Setup Assistant remains available when identification cannot help. Installed 117,
current Debug builds, future Release 119 packaging and independent R0 acceptance
remain separate. Exact current artifacts and still-open outcomes are in the
[current runbook](validation/PROJECT_COMPLETION_RUNBOOK_2026-09-30.md).

Sections 23.3–23.4 and the Section 19.1 stopping rule remain applicable. This
compatibility/refactor milestone does not silently close account/driver/Test Boot,
physical/Secure Boot, performance, clean-tip, fresh-clone, immutable soak or
final-release gates.

### 23.6 October 1 — retained Release 119 and continuing source 120

The current campaign has a clean attributable Release 119 checkpoint at
`c75491f5c119945345d3b3c49d672df664bdd9e6`, on local `master`. Its
[Release build](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/release119-build-v1.json)
and [expanded paired-package verification](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/release119-expanded-private-verification-v4.json)
passed without input drift. The package is
`IPXease-local-helper-0.1.0-119-20260930T223728Z.pkg`, SHA-256
`ed929c1c4d1f498b3e9f3419dbc0804fe5597209034e7018a6aa1b23673cfa71`.
Exact origin/copy equivalence permits qualification of the retained bytes on
internal storage; it is not a rebuild, public distribution or installed result.

Optional recognition has actual bounded Release evidence, with a significant
limit: **raw Qwen corpus FAIL, 12/16**. Release grounding withheld every one of
the four wrong positive answers, giving nine advisory acceptances and seven
abstentions across the retained corpus. Actual Ubuntu evidence supports an
advisory; actual Windows ISO9660 evidence lacks setup-family facts and abstains.
The [corpus result](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/corpus-grounding-release119-v1.json)
and [actual-media provenance](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/production-media-grounding-release119-correlation-v1.json)
preserve these distinctions. This is not unrestricted useful recognition,
readiness, model-generated correction, profile publication or boot acceptance.

The native 119 installation is **BLOCKED by cancelled local administrator
authentication**. [Read-only reconciliation](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/install119-auth-cancel-reconciliation-v1.json)
records `NOT_STARTED_OBSERVED`: the protected stage and modern app are absent,
and the receipt/app remain 117. The original controller UNKNOWN record is not
rewritten. No retry or installed upgrade/rollback qualification occurred.

Source 120 is a dirty successor based on c754, with
[attributed integration](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/source-integration-v1.json)
of boot-storage visibility/recovery guidance, mounted Linux identity precedence,
negative architecture readiness vetoes and internal package assembly/exclusive
publication. These changes preserve the admission reserve, user media, catalog
schema 24 and compatibility identities. The separate website configuration
patch does not implement native accounts. Validation is **OPEN/in progress**;
the [first focused native compile](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/source120-focused-native-v1.json)
failed on an SDK property, with no test-run PASS. Earlier 119 results cannot
qualify changed 120 bytes or prove improved packaging performance.

Sections 23.3–23.4, the 49 named gates and every Section 19.1 condition remain
applicable. CP11–CP16, installed lifecycle/upgrade/rollback, measured runtime,
account/driver/Test Boot and recipe integration, supported boot/runtime claims,
physical/Secure Boot, clean-tip/fresh-clone, immutable soak and final release
remain independently **OPEN**. Continue through the
[current runbook](validation/PROJECT_COMPLETION_RUNBOOK_2026-09-30.md);
historical accepted routes and V14 packet attestation remain unchanged.

### 23.7 October 1 — source 120 native gate milestone

The [full source-120 gate](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/source120-make-check-v1.json)
passed 1,758 Swift cases, production resources/signatures and universal
`arm64 x86_64` Debug validation without input drift. [Focused v4](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/source120-focused-native-v4.json)
passed 121 cases; earlier v1/v2 compilation failures and v3's one fixture failure
remain part of the record. Source is still c754 plus attributed dirty changes.
The [signed120 Debug manifest](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/build120-debug-candidate-v1.json)
binds the current preview; GUI acceptance is OPEN/in progress. A read-only
[pre-GUI user-state comparison](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/pre-GUI120-user-state-v1.json)
preserves all 34 catalog tables/seven profiles, schema 24 and canonical preferences.

Storage/admission visibility, mounted identity precedence and negative
architecture vetoes have source regression evidence. Three helper-dependent
help messages for saved image locations, source-folder Retry and empty recipe
packs now reflect the app-owned control plane without weakening protected
runner requirements. Internal package publication passes
[19 bounded synthetic cases](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/remaining-work/installer-publication-runtime-v1/RESULT_VALIDATION.json);
actual Release120 packaging and measured performance remain NOT_RUN.

The separate [website configuration lane](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/website-validation-v1/validation-summary-v3.json)
passes 31 tests/typecheck, not live billing or native account acceptance. Larger
watcher, client Test Boot and account proposals remain NOT_APPLIED. Installed117
and the cancelled119 attempt are unchanged, with no retry. Source tests and
Debug signing do not close installed lifecycle, current-model/boot/runtime,
physical/Secure Boot, clean-tip/fresh-clone, immutable soak, final release or
any other applicable Section 19.1 gate. Use the
[current runbook](validation/PROJECT_COMPLETION_RUNBOOK_2026-09-30.md) for the next boundary.

### 23.8 October 1 — final source 120 gate and bounded GUI milestone

[Full gate v2](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/source120-make-check-v2.json)
passes 1,758 Swift cases, universal Debug and production resource/signature/
tooling checks without input drift. It validates the final source changes;
earlier v1 gate and failed disclosure prototypes keep their original scope.
[Signed Debug v4](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/build120-debug-candidate-v4.json)
has bounded [native storage-action](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/gui120-v4/storage-control-contract-v2.json)
and [16-capture visible-layout PASS](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/remaining-work/gui120-v4-visual-review-v1/VISUAL_REVIEW-v2.json),
including all 12 minimum-size Settings pages and wider Storage. Normal Quit
and [post-GUI state](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/post-GUI120-v4-user-state.json)
preserve the 34-table/seven-profile schema-24 catalog and canonical preferences.
Independent native review has zero material findings within its stated scope.

This is source and bounded Debug UI acceptance. Complete installed interaction,
keyboard/VoiceOver/appearance, active lifecycle, measured performance and the
other applicable Section 19.1 gates remain OPEN. Private Release120 packaging
is planned after a clean attributable local commit, not yet run; installed117
and the cancelled119 request are unchanged. No new current-model, boot, physical/
Secure Boot, immutable-soak or final-release qualification is supplied here.
Follow the [current runbook](validation/PROJECT_COMPLETION_RUNBOOK_2026-09-30.md)
without changing historical attestation or treating external feature drafts as applied.


### 23.9 October 1 — accepted Release120 and final tooling gate

The actual [Release120 expanded package](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/remaining-work/release120-verification-v1/expanded-package-verification-v2.json)
is PASS, bound to clean `174f840249abf4d4db1f733527bb452260262acc`.
Later build-only commit `feca9ac01291fbcea03759d21ecc82242e43c259` passes
[full gate v4](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/source120-make-check-v4.json): all 1,758 Swift/nine added
lifecycle fixtures, metadata/signatures/universal Debug/Q2 scaffold, 629 unchanged
inputs. Actual commit-boundary signing proof passes; v3 seal FAIL and the
owner-cancelled USB package attempt stay retained. The slow USB Q2 scaffold
ultimately passes; it is not live-client/installation acceptance. No app/domain/
service/resource source or installer-payload change is included in the later
five-file tooling commit; accepted package/model remain source 174f.

Current signed raw classifier is FAIL 12/16; all four wrong answers are withheld
by grounded mapping (nine advisory-only/seven abstained). Three boundaries,
identity and all 19 worker exits pass, within synthetic scope. Fresh state
preservation passes; installed 117/cancelled 119 remain unchanged, no retry.

**BUILT_NOT_QUALIFIED** includes installed pairing/migration/rollback, complete
UI/lifecycle, whole-app performance and Intel/minimum-OS execution. Useful model
recognition remains FAIL/OPEN; bounded Windows UDF/setup facts remain missing.
**NOT_APPLIED / NOT_BUILT** product additions remain source-watch/schema 25,
account foundation, client Test Boot and executable recipe-authoring external
drafts. Their syntax/source reviews do not establish product implementation.
Backend/OAuth, complete driver worker/servicing/distribution/hardware, boot and
physical/Secure Boot/soak/fresh-clone/final release remain independent applicable
Section 19.1/CP11–CP16 gates. Follow the [current runbook](validation/PROJECT_COMPLETION_RUNBOOK_2026-09-30.md)
and [exact external report](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/RELEASE120_QUALIFICATION_2026-10-01.md), preserving historical authority.


### 23.10 October 1 — continuation121 integrated source and GUI boundary

The [current runbook](validation/PROJECT_COMPLETION_RUNBOOK_2026-09-30.md#october-1--continuation121-integration-and-exact-debug-gui-findings)
now records source-watch/schema 25, native account foundation and local recipe
authoring integrated on `cef840ac9d6f7e94446f8a1b5665af1a1e2f345a` plus
retained dirty inputs. This explicitly supersedes their earlier current-queue
NOT_APPLIED/NOT_BUILT labels; client Test Boot/XPC23 remains NOT_APPLIED.
[Focused339](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation121-focused-v8.json) and
[full-gate1902](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation121-make-check-v1.json)
pass, with only expected generated-project drift; native fixtures are
41 PASS / one root-only skip. The [exact Debug 121 GUI report](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/gui121/GUI121-REPORT-v1.md)
records recipe keyboard/resize/validation/Save/Open/Export, real folder automatic
update/Apply/Cancel and normal idle Quit/state-preservation PASS. Folder settings
accessibility remains FAIL; its later correction and catalog-lifetime changes
need fresh regression/full-gate/GUI evidence and are not yet accepted.

Actual frozen 24 refusal preserves main database bytes and typed schema 25 rows,
but strict directory equality remains FAIL due to empty Apple persistent-WAL
auxiliaries; the read-only installer guard now handles the verified safe shape.
Separate website 289/four-skip source evidence does not deploy or enable native
accounts/licensing. Unsigned recipe review does not establish signing or boot
qualification. Installed 117, cancelled 119/no retry and retained Release 120
remain unchanged; raw model 12/16 FAIL and grounded withholding retain their
scope. Real backend, signed recipes, Windows servicing, installed UI/lifecycle,
performance, required boot/runtime/physical/Secure Boot, immutable soak,
fresh-clone/clean-tip and applicable Section 19.1/CP11–CP16 release gates remain
OPEN. No historical attestation, R0 stopping condition or X0 scope is changed.


### 23.11 October 1 — clean Build122 successor and bounded retest

The [current runbook](validation/PROJECT_COMPLETION_RUNBOOK_2026-09-30.md#october-1--clean-source122-and-bounded-gui-retest)
now records clean native `78a5328de2d26caab1940b1a8a94807265623ae6`, following
separate website `3671a941b315120bad68078e51e554914466ece1`. Full gate 122
passes 1,903 Swift tests with no drift; the catalog-statement rejection regression
has genuine SQLITE_BUSY red→focused 42/full-gate green proof. Earlier 121
source/GUI and Apple persistent-WAL findings retain their original scope.

[Exact GUI122](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/gui122/GUI122-REPORT-v1.md)
passes advertised native Button action/state transitions, physical label click,
real typing/resize/Cancel, bounded layout, persisted source reload and idle
Quit/state preservation. AX expansion return-code inconsistency stays OPEN;
Button keyboard activation was NOT_RUN. This is not complete installed UI/AX
or active lifecycle acceptance.

Actual private Release 122 build, coordinator acceptance and expanded package
verification PASS for exact package `36be3aa4…b2ee42`. Fresh protected backup
and idle installed 117 observations PASS. Installation 122 remains NOT_RUN;
one-attempt controller review and later actual disposition are separate.
Installed 117, cancelled 119/no retry and retained Release 120 keep their identities. Live account/licence endpoints, signed recipes,
client Test Boot/XPC23 NOT_APPLIED, driver/boot/runtime, physical/Secure Boot,
measured performance, immutable soak, fresh clone and applicable Section 19.1
remain open. No historical attestation or stopping condition is changed.


### 23.12 October 1 — Release 122 attempt stopped before installation

The [current runbook](validation/PROJECT_COMPLETION_RUNBOOK_2026-09-30.md#october-1--release122-authorization-timeout-installation-not-started)
records the fresh 122 180-second authorization timeout and two separated
NOT_STARTED_OBSERVED observations 74.31 seconds apart, preserving original
UNKNOWN. The second confirms absent stages/app/journal and no SecurityAgent. Installed
app/pair/receipt 117 and helper PID 521 remain; no automatic retry. Post-timeout
state comparison passes all 34 schema 24 tables/seven profiles and preferences.
Accepted Release 122 and its verified removable package archive remain prepared
artifacts; installed 122, real-catalog migration and installed GUI remain NOT_RUN.

Existing installation authorization persists. The accepted artifact remains
source `78a5328de2d26caab1940b1a8a94807265623ae6`; a documentation-only
checkout successor requires reviewed binding, not a reset to that commit.
A new attended macOS authentication request needs fresh baseline/reconciliation
and a new spent-attempt namespace; never repeat v1. Installed GUI/v2 input and
state-comparison harnesses are prepared, live runtime NOT_RUN.
All broader plan gates retain their recorded scope; no release or R0 completion
is asserted.
