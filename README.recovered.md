> **Recovered historical overview.** The maintained product overview is [README.md](README.md). Current qualification and unfinished native work are tracked in the [current native workboard](Docs/validation/SOFTWARE_COMPLETION_WORKBOARD_2026-10-10.md#current-native-queue) and [current qualification handoff](Docs/validation/CLOUD_NATIVE_HANDOFF_2026-12-26.md). The claims below describe the recovered campaign and are not a release attestation.

<p align="center">
  <img src="Resources/Design/PXEaseIconMaster.png" alt="IPXease app icon" width="128">
</p>

<h1 align="center">IPXease</h1>

<p align="center"><strong>A native macOS PXE deployment studio for booting and provisioning x86 PCs over a wired LAN.</strong></p>

<p align="center">
  <img alt="macOS 26+" src="https://img.shields.io/badge/macOS-26%2B-111111?logo=apple">
  <img alt="Swift 6.4" src="https://img.shields.io/badge/Swift-6.4-F05138?logo=swift&logoColor=white">
  <img alt="Xcode 27.0" src="https://img.shields.io/badge/Xcode-27.0-147EFB?logo=xcode&logoColor=white">
  <img alt="Status: R0 qualification" src="https://img.shields.io/badge/status-R0_qualification-E69F00">
</p>

<p align="center">
  <a href="#what-ipxease-is-for">Overview</a> ·
  <a href="#how-the-pieces-fit-together">Architecture</a> ·
  <a href="#current-qualification-status">Qualification</a> ·
  <a href="#build-and-test">Build</a> ·
  <a href="#third-party-components-and-licensing">Licensing</a>
</p>

IPXease combines a SwiftUI console, managed images, boot profiles, client sessions
and diagnostics. The app runs as the logged-in operator. A separate
authenticated helper performs the operations that require elevated privileges.
The existing router continues to assign addresses.

> **Project status** — The [completion runbook](Docs/validation/PROJECT_COMPLETION_RUNBOOK_2026-09-30.md) records an installed Build 123, Windows media preparation and an attended menu. Build 125 still needs a complete native run and paired installation. The [workboard](Docs/validation/SOFTWARE_COMPLETION_WORKBOARD_2026-10-10.md) records seven focused passes after an earlier full run stopped in service tests. Physical testing follows software completion.
>
> **Operator route** — Start with the [native handoff](Docs/validation/CLOUD_NATIVE_HANDOFF_2026-12-26.md) and [redesign validation](Docs/validation/UI_MODERNIZATION_2026-09-30.md). The [V14 runbook](CODEX_LUNA_R0_RUNBOOK_V14/README_FIRST.md) and [Build 116 handoff](Docs/PXEASE_R0_LIVE_PASS_11_BUILD_116_UI_ACCESSIBILITY_HANDOVER_2026-09-04.md) describe the earlier candidate. The standalone `PXEase-Website/` project has been retired. Native builds, tests and updates require no sibling checkout.

## Quick start for contributors

Use `make check-portable` for the domain and release-fixture checks on Linux
or macOS. See [prerequisites and scope](Docs/Development.md#portable-checks).
The complete app and installed helper still need macOS and Xcode.

Confirm the revision and local edits first. The earlier PXEase repository
contains a different app and catalog reader. The [cloud handoff](Docs/validation/CLOUD_NATIVE_HANDOFF_2026-12-26.md)
records the source comparison and remaining Mac gates.

```sh
# From the reconciled IPXease source tree
./Scripts/fetch-local-model.sh
swift package resolve
swift test
```

The October 10 follow-ons are integrated in source: optional Local Test Boot,
bounded protected-SMB readiness/recovery, reviewed Windows preparation and CAB/ZIP
extraction, explicit derived-candidate capture, worker export and local recipe
signing/trust. Combined validation and the Build 125 paired installation remain
pending, along with native Windows and physical results. The earlier Build 124
source checkpoint does not qualify these combined changes or the installed app.

The product gate is broader than the fast SwiftPM loop. Before treating a change as releasable, run `make check` with the supported Xcode selected and retain any live-network evidence required by the affected qualification gate.

## What IPXease is for

IPXease is designed for a Mac that needs to serve operating-system installers or boot environments to PCs on the same wired layer-2 network.

The intended experience is:

1. Add or reference installation media.
2. Let IPXease inspect and classify it without writing into the original source.
3. Prepare eligible media into the managed PXE library when required.
4. Create or enable boot profiles.
5. Select the wired interface and verify diagnostics.
6. Start PXE explicitly.
7. Boot a BIOS or UEFI client from the network.
8. Follow the client/session and transfer state from the native app.
9. Stop the service and have IPXease reconcile listeners, mounts, child processes and temporary shares.

IPXease is **proxyDHCP-only**. Your existing router remains the DHCP address authority; IPXease advertises only the network-boot information needed by PXE clients.

## Product highlights

### Native macOS control plane

IPXease is built in Swift 6 / SwiftUI rather than as a browser wrapper. The application includes the main workspace, image/library workflows, boot profiles, devices/sessions, downloads, driver sources, network state, activity, diagnostics, settings, first-run handling and a menu-bar experience.

The redesigned workspace uses native Liquid Glass commands, compact navigation,
adaptive image and profile workspaces, and a status-driven Overview. Press **⌘K**
to find a command, image, or saved profile. Details remain accessible in a sheet
at smaller window sizes.

**Setup Assistant** guides media, firmware and installation choices, then opens
an unsaved, disabled profile in the existing editor. Optional Apple on-device
advice is generated only on request, when available. Local ISO recognition is a
separate optional feature; status checks do not load its inference engine. The
current recognition source uses Qwen3-1.7B with an owned local inference child;
Gemma/Core ML remains historical source and test coverage. The current runbook
records default-provider and candidate validation status. See the
[native redesign and validation record](Docs/validation/UI_MODERNIZATION_2026-09-30.md)
for evidence and remaining qualification work.

The shipping app uses `InProcessStudioService` for its app-owned control plane and `ProductionStudioService` for the authenticated privileged runner. Catalog and profile work can remain available while the runner is unavailable; network Start retains its real prerequisites. Test fixtures are isolated to tests and cannot be selected through a hidden runtime mode.

### Controlled PXE data plane

The runtime combines:

- pinned `dnsmasq` for **proxyDHCP**, started by the helper and dropped to the authenticated operator's account;
- a separate helper-owned **read-only mini-TFTP** listener serving a verified, sealed bootstrap manifest on UDP 69;
- iPXE bootstrap assets for legacy BIOS and x86-64 UEFI;
- a SwiftNIO HTTP server for larger boot/install assets;
- generated iPXE menus and image-specific boot scripts;
- bounded service leases and child-process supervision;
- explicit Start/Stop lifecycle rather than starting PXE merely because the app launches.

IPXease does not implement full DHCP and is not intended to become the LAN's router.

### Image library and source safety

IPXease separates **user-owned source media** from **IPXease-managed boot material**.

A referenced ISO or source folder remains where the user put it. IPXease persists only the minimum authority and identity material needed to reopen and verify that source. Referenced-only media is visible to the catalog but cannot be advertised to clients until the required preparation and readiness gates pass.

When preparation is required, IPXease creates and verifies its own managed copy and derived boot assets. The original source is never a cleanup target.

The catalog is persisted in SQLite and tracks image identity, locations, observations, profiles, readiness and durable operation/receipt state across restarts.

The [operator guide](Docs/Using-IPXease.md) covers importing an ISO, refreshing
older Windows entries, attaching drivers and configuring a network-install profile.

In **Settings → Storage**, source folders can update automatically, with explicit
Apply/Cancel controls for scanning, subfolders, filename patterns and access.
Browse ISO files to search the recorded listing without importing or preparing
the media. File-system events trigger a bounded rescan; only a completed scan
replaces the previous listing. A discovered file still needs verification and
preparation before it can be offered to a boot client.

Current source adds **Settings → Storage** feedback for the actual boot-preparation
volume, available capacity, reserved space and disposable cache. Refresh Storage
uses the existing admission budget without preparing, publishing or deleting
media; the 10 GiB free-space reserve remains enforced. Recovery guidance points
to explicit cache pruning while preserving active payloads and original ISOs.
Mounted Linux identity metadata takes precedence over a renamed filename, and
conflicting or non-x64 declarations keep current x64 recipes out of readiness.
These changes do not establish new media or ARM boot support.

### Linux and Windows workflows

The repository contains qualified routes and broader media-detection/boot-orchestration foundations for Linux and Windows, including:

- retained Ubuntu Q1 attended and unattended qualification paths;
- recipe/detection coverage for Debian, Fedora, Arch and selected derivatives;
- iPXE kernel/initrd delivery;
- Windows PE / `wimboot` preparation;
- attended and unattended Windows installation policy models;
- selected complete x64 driver-package delivery into WinPE and Windows Setup, with sealed file identities;
- one-time, signed/encrypted, read-only protected SMB source orchestration for
  the Windows path, with a local VirtDisk media-layout binding and remote UNC
  `install.wim`;
- generation-atomic publication so incomplete or blocked material is kept out of the client menu.

For a managed Windows ISO that needs preparation, use **Recheck & Prepare Windows ISO** in Image Details. In the profile editor, select an extracted driver-package folder when needed. Save and enable the attended profile, then use **Try on a PC** for the explicit first-hardware-test route. Setup keeps edition and destination-disk selection interactive. Source media remains unchanged.

Driver-package delivery and runtime loading do not establish verified offline DISM servicing, driver signature acceptance, or hardware compatibility. A recognized filename, locally valid ISO or passing unit test is not enough to claim that a PC can complete the corresponding network boot or installation.

The Windows-worker source adds **Drivers → Open Windows Preparation…** for an
explicitly enrolled Windows host with reviewed SSH host keys, a public signing
key and an approved Windows/ADK/tool policy. Review the current image, profile,
selected driver closure and imported target inventory before starting DISM.
Signed results retain a separate, unqualified boot WIM; the original ISO and
saved profile stay unchanged. **Test Prepared Copy…** is a separate attended
qualification action, implemented in the combined source but pending runtime
verification. It does not grant ordinary menu eligibility or physical acceptance.

**Export Windows Worker…** in Windows Preparation copies the verified worker
source, guides and configuration example into a new folder. Review and provision
that kit on Windows separately; export neither installs nor runs it or creates
keys, tool approvals or SSH trust.

**Drivers → Extract Driver Archive…** reviews a ZIP or single-cabinet CAB for
bounded extraction on the enrolled worker. Review its signed inventory, then
separately **Add to Drivers Inventory…** or **Prepare Selected Package**. The
profile route uses **Open Profile for Package Review…** and **Review Prepared
Driver Package**; it changes an unsaved draft, with Save and Enable still explicit.
Unresolved or unsupported closures remain reviewable. Proprietary vendor EXE
installers require trusted external extraction first. Combined and native Windows
checks remain pending; extraction alone grants no driver trust or boot support.

**Settings → Recipe Packs → Open Recipe Editor** keeps local Linux drafts,
validation and an illustrative iPXE preview. The new signing workflow separates
review of the exact materialized draft, explicit Keychain signing, **Trust This
Exact Pack**, **Install Inactive** and **Activate**. Signed exports use
`.pxerecipepack`; saved drafts and unsigned reviews remain JSON. Revocation and
**Review for Trust Again** preserve the stored archive and require fresh review.
Custom recipes remain experimental: signing, trust or activation cannot make an
image Ready or replace boot/Secure Boot qualification. Combined verification and
live Keychain/UI checks remain pending for this source follow-on.

### Optional local test client

The new **Overview → Local test client → Set Up Provider…** route reviews an
operator-installed QEMU provider, its linked libraries and matching BIOS/UEFI
firmware before explicit registration. QEMU is optional, not bundled or
installed by launch/status checks. Source currently admits reviewed QEMU 11.1.2;
registration is tied to the exact files and is rechecked before launch.
**Configure Test Boot…** starts the client only after the existing server and
network prerequisites pass. The app owns the unprivileged client; Stop/Quit
retain cleanup until physical process exit. This route is separate from
Qualification Capture and does not establish physical or Secure Boot support.
Combined build, paired installation and live-provider verification remain pending.

### Security and privilege separation

The current SwiftUI app runs as the operator with App Sandbox disabled. Privileged work crosses an authenticated helper/daemon boundary; hardened-runtime signing and the narrow private-lane library-validation exception are separate from sandboxing.

Important controls include:

- versioned and size-bounded XPC messages;
- reciprocal app/helper identity validation;
- exact app/helper CDHash pairing for the private ad-hoc R0 lane;
- Developer-ID team validation for the signed distribution lane;
- read-only ISO attachment and hardened mount validation;
- safe-path enforcement beneath managed roots;
- pinned hashes for boot-critical third-party payloads;
- bounded/redacted diagnostics;
- owner/PID-bound service leases;
- explicit administrator-controlled helper installation;
- no automatic PXE data-plane start after app launch or reboot.

PXE itself is a trusted-LAN bootstrap protocol, not an encrypted application protocol. IPXease therefore focuses on reducing privilege, reach, writable surface and service lifetime rather than pretending PXE traffic is private.

## How the pieces fit together

```text
IPXease.app — unprivileged operator process (App Sandbox disabled)
  SwiftUI → InProcessStudioService → hosted DaemonServiceRuntime
    Catalog · profiles · imports · publication · diagnostics
    User-owned state: ~/Library/Application Support/PXEase
    │
    ├── supervises PXEHTTPServer child → HTTP assets / ranges
    │
    └── ProductionStudioService → authenticated XPC
          PXEStudioDaemon — restricted privileged runner
            ├── dnsmasq → proxyDHCP (drops to operator account)
            ├── sealed mini-TFTP → read-only bootstrap payload
            └── protected SMB admission / cleanup · legacy migration

Existing router → address lease
proxyDHCP → boot information → TFTP → iPXE → HTTP → installer/live OS
```

A normal boot flow is:

```text
PC firmware
   ↓ DHCP discovery
existing router ─────→ IP lease
IPXease proxyDHCP ────→ boot server + bootstrap filename
   ↓
TFTP bootstrap
   ↓
iPXE
   ↓
HTTP menu / boot script / kernel / initrd / WinPE assets
   ↓
installer, live environment or bounded terminal outcome
```

## Current qualification status

IPXease intentionally distinguishes **implemented**, **locally validated** and **end-to-end qualified**.

| Area | Current state |
| --- | --- |
| Native macOS application and production service composition | Implemented |
| Privileged helper / authenticated XPC architecture | Build 116 installed S35 lifecycle `PASS`, including authenticated readiness, repeat Start/Stop, Quit, reboot, cleanup and bounded exact-component destructive rows |
| Managed image catalog, safe-path handling and source observation | Implemented |
| proxyDHCP / TFTP / HTTP serving foundation | Implemented |
| Ubuntu 24.04.4 Desktop amd64 | Q1 attended and unattended QEMU UEFI routes qualified for the exact retained image/profile identities |
| Windows 11 IoT Enterprise LTSC 2024 x64 | Historical Q2 attended/unattended routes qualified; fresh Build 116 Pass 10 protected-SMB unattended replacement passed for the exact image/profile identities |
| Pass 10 / S35 | **PASS / CLOSED** for exact installed Build 116, including fresh unattended protected-SMB replacement |
| September 30 redesign / Build 117 | Installed identity and exact package bytes `PASS`; bounded GUI and idle Quit observations, plus three retained issues, are in the [installed record](Docs/validation/INSTALLED_BUILD117_2026-09-30.md). Subsequent source fixes have their own candidate evidence in the current runbook. |
| Retained Release 119 | Clean source `c75491f5` and paired package verification `PASS`; installation `NOT_STARTED_OBSERVED` after cancelled local macOS authentication. Installed Build 117 remains unchanged. |
| Retained source120 / Release120 / build tooling | Clean source `174f840` private Release120 and expanded exact app/pair/payload verification `PASS`; later build-only commit `feca9ac` full gate `PASS`: 1,758 Swift tests, nine added lifecycle fixtures and universal Debug, no input drift. Retained bounded Settings/storage GUI and idle Quit/state preservation `PASS`. Installation/migration/rollback `NOT_RUN`; gate v3 seal failure remains retained. |
| Retained source122 / private Release122 | Clean `78a5328` full gate PASS: 1,903 Swift tests, no drift; exact private package and expanded verification PASS. Debug source controls/editing/idle Quit pass within scope; AX return-code consistency OPEN and Button keyboard NOT_RUN. Authorization timed out; two separated observations confirm installation NOT_STARTED_OBSERVED, installed117 unchanged, state preservation PASS and no automatic retry. Earlier recipe/watcher GUI and model evidence retain their candidate identities. |
| Installed Release123 | Source `3f7d87c6` full native gate passed with 2,037 Swift tests; private paired install, catalog 25 → 26 preservation, same-ID Windows preparation, VMD attachment and attended test-menu publication passed within the October 3 recorded scope. Physical installation was not observed. |
| October 10 software completion | SW05–SW08, CAB/ZIP extraction, exact derived-candidate capture and worker export are integrated in source. Combined validation and Build 125 installed/live-workflow evidence remain pending; the earlier Build 124 checkpoint does not qualify these changes. Native Windows execution and deferred physical tests remain unproved. |
| Optional ISO recognition | Actual signed Release120 synthetic raw corpus `FAIL: 12/16`; grounding withheld all four wrong predictions (nine advisory-only/seven abstained). Three boundaries and all 19 physical child exits pass within their scope. Retained Release119 actual-media Ubuntu is advisory-only; Windows abstains on the ISO9660/UDF evidence gap. Fresh real-media/default-factory, installed, Intel and boot acceptance remains separate. |
| Debian / Fedora / Arch and selected derivatives | Detection/recipe foundation; not release-qualified |
| Legacy BIOS iPXE | Retained S20 Q0 bootstrap passed for its exact candidate; Linux BIOS attended/unattended terminal-installation evidence remains an R0 gate |
| x86-64 UEFI iPXE | Qualified as part of the exact retained Q1/Q2 routes; broader firmware and physical-client claims remain gated |
| Secure Boot | Staged but disabled / Action Required pending complete-chain qualification |
| Automated Linux / Windows profiles | Exact Ubuntu and Windows protected-SMB profiles qualified; no blanket profile/media claim |
| Native SwiftUI control room | Retained captures cover the tested 12 Settings pages at 720×520, expanded Storage and 900×620 Storage. The v4 control contract separately records AXPress, physical pointer and Refresh behavior. Complete installed keyboard/VoiceOver/appearance/performance acceptance remains open; earlier failures and historical Pass 09 retain their own scope. |
| 24-hour soak, physical-client matrix and final release audit | Open R0 work |
| Developer ID / notarized public distribution | Optional later lane; not required for the personal R0 target |

The evidence boundary matters: IPXease does not turn a local parser, fixture or VM smoke test into a compatibility claim.

Local operation remains available while the account service is disconnected.
Live sign-in and entitlement verification require an authenticated backend.
The optional Local Test Boot client also needs independent combined and
installed verification.

For the exact current records, see:

- [September 30 project completion runbook](Docs/validation/PROJECT_COMPLETION_RUNBOOK_2026-09-30.md)
- [September 30 native redesign and validation](Docs/validation/UI_MODERNIZATION_2026-09-30.md)
- [September 30 completion audit](Docs/validation/APP_COMPLETION_AUDIT_2026-09-30.md)
- [Q1/Q2 completion record](Docs/PXEASE_R0_Q1_Q2_COMPLETION_2026-08-29.md)
- [Supported-image matrix](Docs/SUPPORTED_IMAGE_MATRIX_2026-08-29.md)
- [Known limitations](Docs/KNOWN_LIMITATIONS_2026-08-29.md)
- [Canonical completion architecture and goal plan](Docs/PXEASE_CANONICAL_COMPLETION_ARCHITECTURE_AND_GOAL_PLAN_2026-08-11.md)
- [Current R0 execution scope](Docs/validation/R0_EXECUTION_SCOPE_2026-08-29-v5.md)
- [Historical August 29 R0 gate audit](Docs/validation/R0-GATE-AUDIT-CURRENT-2026-08-29.md)
- [Historical August 29 Swift/Xcode test inventory](Docs/validation/TEST_INVENTORY_CURRENT_2026-08-29.md)
- [Build 97 post-Q2 startup hardening](Docs/validation/BUILD97_POST_Q2_STARTUP_HARDENING_2026-08-29.md)
- [Pass 09 result](Docs/validation/PASS09_RESULT_2026-08-30.md)
- [Pass 10 Build 116 result](Docs/validation/PASS10_RESULT_2026-09-02.md)
- [Pass 10 final machine-readable identity](Docs/validation/PASS10_FINAL_IDENTITY.env)
- [Pass 10 / S35 final matrix](Docs/validation/PASS10_S35_FINAL_2026-09-04.md)
- [Historical Build 116 Pass 11 handover](Docs/PXEASE_R0_LIVE_PASS_11_BUILD_116_UI_ACCESSIBILITY_HANDOVER_2026-09-04.md)
- [Historical Pass 10 handover](Docs/PXEASE_R0_LIVE_PASS_10_BUILD_98_LIFECYCLE_AND_PROTECTED_SMB_HANDOVER_2026-08-30.md)

## Supported host / development environment

Current project baseline:

- macOS 26 or newer;
- Xcode 27.0, build `27A5252f`, for the primary active R0 build lane; retained
  UI evidence also records a bounded `27A5237l` lane and must not conflate the
  two toolchain identities;
- Apple Swift 6.4 (`swiftlang-6.4.0.33.1`, `clang-2100.3.33.1`);
- Swift tools version 6.4 with Swift language mode 6;
- XcodeGen for the generated application project;
- Rust/Cargo on the build host for the locked WinPE helper license audit;
- wired Ethernet for real PXE qualification;
- QEMU plus Homebrew `swtpm` 0.10.2 for the Windows TPM 2.0 VM qualification lane (`brew install swtpm`).

The current personal R0 lane uses a universal `arm64 x86_64` ad-hoc app/helper
package with an exact root-owned CDHash pairing manifest. Public
Developer-ID/notarized release claims remain separate qualification work and
must not be inferred from the private package.

`swtpm` is a qualification-host tool, not an application runtime dependency. It is neither bundled with IPXease nor required when booting a physical TPM-capable Windows client. Its pinned qualification manifest and notices are kept separately under `Resources/Qualification/ThirdParty/`.

## Build and test

For the full repository development gate:

```sh
./Scripts/fetch-local-model.sh
cargo fetch --locked --manifest-path Tools/WinPEBootstrap/Cargo.toml
make check
```

The full locked Cargo fetch prepares the offline license audit on a fresh clone
or after cache cleanup. A Windows-only `--target` fetch is insufficient; see
[cache preparation](Docs/Development.md#fast-development-loop).

That gate validates repository/runtime metadata, pinned payloads, Swift packages/tests and the generated Xcode application rather than treating `swift test` alone as the product gate.

Fast SwiftPM development loop:

```sh
./Scripts/fetch-local-model.sh
swift package resolve
swift build
swift test
```

Generate/open the Xcode project:

```sh
xcodegen generate --spec project.yml
open PXEStudio.xcodeproj
```

Launch the installed application:

```sh
./Scripts/run.sh
```

This reuses the installed app without reinstalling it. Network services start
only when you choose Start Server in IPXease.

Launch the current Debug application through the repository launcher:

```sh
./Scripts/launch-latest-debug.command
```

A Debug app is not automatically a valid peer for an installer-managed helper. The launcher detects that case instead of silently treating an unpaired build as installed-helper evidence.

For the private personal helper/install lane:

```sh
OUTPUT_ROOT="$PWD/dist/local-helper" \
DEVELOPER_DIR="$(xcode-select -p)" \
./Scripts/build-local-helper-installer.sh
```

See [Development](Docs/Development.md) for the complete build, archive, helper and controlled network-test workflow.

## Repository layout

```text
Sources/
├── PXECore/          domain models, recipes, renderers and lifecycle state
├── PXEServiceKit/    catalog, XPC, imports, networking and orchestration
├── PXEStudioApp/     native SwiftUI application
├── PXEStudioDaemon/  privileged helper / daemon entry point
├── PXEHTTPServer/    standalone SwiftNIO HTTP child
└── IPXeaseLocalTestSupervisor/ trusted native unprivileged test-client supervisor

Resources/App/ThirdParty/   pinned runtime payload and notices
Resources/Qualification/    host-only qualification manifests and notices
Scripts/                    build, packaging, qualification and release tooling
Tests/                      core, service, app and integration tests
Tools/WinPEBootstrap/       source for the credential bootstrap helper
Docs/                       architecture, security, plans and evidence ledgers
project.yml                 XcodeGen project source of truth
Package.swift               Swift package graph
```

The follow-on Swift package exposes `PXECore`, `PXEServiceKit`, `IPXease`, `PXEStudioDaemon`, `PXEHTTPServer`, `PXELocalModelRunner` and `IPXeaseLocalTestSupervisor`; `Scripts/PXEStudio` maps the previous developer command name to the canonical application product. Runtime dependencies include SwiftNIO and Sparkle.

## Network safety

Real PXE testing should be performed on a controlled wired network.

IPXease must not be switched into full-DHCP behavior on a normal LAN. Before a real test, verify that the existing router remains the sole address-lease authority, confirm the selected interface/IP, validate diagnostics, and retain packet/runtime evidence for the path being qualified.

Launching the application does **not** start PXE listeners. The data plane starts only through the explicit Start action.

## Third-party components and licensing

IPXease pins boot/runtime component provenance and hashes under `Resources/App/ThirdParty/manifest.json`. The separate `local-model/model-manifest.json` binds the recognition model and inference runtime. Prepare their ignored artifacts explicitly with `Scripts/fetch-local-model.sh` before resolving or building a fresh checkout; application launch and status never download them.

The application retains the relevant GPL notices/source-offer tooling, Swift package licenses and NOTICE files, the generated inventory for Rust crates linked into the WinPE helper, and the pinned Qwen/llama licenses and embedded vendor notices. The Gemma agreement, prohibited-use policy, distribution notice and modification disclosure remain applicable to historical builds containing Gemma; they do not select the current recognition candidate.

Binary distribution of GPL components requires the corresponding source/build materials as well as notices. The repository includes tooling for producing that source offer.

See [Third-party notices](THIRD_PARTY_NOTICES.md), the [runtime license bundle](Resources/App/ThirdParty/licenses), the [host-only qualification notices](Resources/Qualification/ThirdParty/licenses), and [Corresponding Source](Docs/CorrespondingSource.md).

## Documentation

Start here for deeper technical detail:

- [Architecture](Docs/Architecture.md) — process boundaries, boot flow, storage model and lifecycle
- [Security](Docs/Security.md) — trust model, XPC, mounts, networking and release gates
- [Development](Docs/Development.md) — repository layout, build/test loop and controlled PXE testing
- [September 30 completion runbook](Docs/validation/PROJECT_COMPLETION_RUNBOOK_2026-09-30.md) — current candidate, remaining work and evidence boundaries
- [Supported-image matrix](Docs/SUPPORTED_IMAGE_MATRIX_2026-08-29.md) — what is detected, locally validated or qualified
- [Known limitations](Docs/KNOWN_LIMITATIONS_2026-08-29.md) — explicit current gaps and non-claims

## Naming

The product and application executable are **IPXease**; the current application bundle is **IPXease.app**. Existing `dev.pxestudio.*` signing identities, service labels, data roots, preference keys remain compatible; `Scripts/PXEStudio` provides the previous developer command name. Historical **PXEase / PXE Studio** records retain their exact identities. The paired installer validates the replacement before retiring the old bundle into a protected journal; see [upgrade and rollback](Docs/Development.md#product-name-upgrade-and-rollback).

---

IPXease is intentionally evidence-driven: a feature is not called supported merely because code exists for it. R0 is complete only when the applicable boot, installation, lifecycle, UI, soak and release gates have retained proof.
