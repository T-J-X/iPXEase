<p align="center">
  <img src="Resources/Design/PXEaseIconMaster.png" alt="PXEase app icon" width="128">
</p>

<h1 align="center">PXEase</h1>

<p align="center"><strong>A native macOS PXE deployment studio for booting and provisioning x86 PCs over a wired LAN.</strong></p>

<p align="center">
  <img alt="macOS 26+" src="https://img.shields.io/badge/macOS-26%2B-111111?logo=apple">
  <img alt="Swift 6.4" src="https://img.shields.io/badge/Swift-6.4-F05138?logo=swift&logoColor=white">
  <img alt="Xcode 27.0" src="https://img.shields.io/badge/Xcode-27.0-147EFB?logo=xcode&logoColor=white">
  <img alt="Status: R0 qualification" src="https://img.shields.io/badge/status-R0_qualification-E69F00">
</p>

<p align="center">
  <a href="#what-pxease-is-for">Overview</a> ·
  <a href="#how-the-pieces-fit-together">Architecture</a> ·
  <a href="#current-qualification-status">Qualification</a> ·
  <a href="#build-and-test">Build</a> ·
  <a href="#third-party-components-and-licensing">Licensing</a>
</p>

Instead of replacing your router or asking you to hand-maintain a collection of `dnsmasq`, TFTP, HTTP, iPXE, WinPE, mount and share scripts, PXEase brings those pieces behind a SwiftUI control plane with explicit safety boundaries, a managed image library, boot profiles, client/session visibility, diagnostics, and a privileged helper for the operations that macOS will not allow a sandboxed GUI to perform directly.

> **Project status:** PXEase is a working product under R0 qualification, not a finished public release. Q1 Linux and Q2 Windows protected-SMB attended and unattended routes have retained end-to-end PASS evidence. Build 116 is the accepted installed Pass 10 candidate: its fresh protected-SMB unattended replacement and full applicable S35 helper/app lifecycle matrix are PASS. Installed UI/accessibility, performance, physical/Secure Boot, soak, and final release remain independent. See [Current qualification status](#current-qualification-status).

> **Operator route:** Continue R0 with Pass 11 in the [V14 runbook](CODEX_LUNA_R0_RUNBOOK_V14/README_FIRST.md), using the exact [Build 116 handoff](Docs/PXEASE_R0_LIVE_PASS_11_BUILD_116_UI_ACCESSIBILITY_HANDOVER_2026-09-04.md). This repository root is the native macOS PXEase product; [PXEase-Website/](PXEase-Website/README.md) is a separate web product folder that shares the repository and has independent build and qualification evidence.

## Quick start for contributors

```sh
git clone https://github.com/T-J-X/PXE.git
cd PXE
swift package resolve
swift test
```

The product gate is broader than the fast SwiftPM loop. Before treating a change as releasable, run `make check` with the supported Xcode selected and retain any live-network evidence required by the affected qualification gate.

## What PXEase is for

PXEase is designed for a Mac that needs to serve operating-system installers or boot environments to PCs on the same wired layer-2 network.

The intended experience is:

1. Add or reference installation media.
2. Let PXEase inspect and classify it without writing into the original source.
3. Prepare eligible media into the managed PXE library when required.
4. Create or enable boot profiles.
5. Select the wired interface and verify diagnostics.
6. Start PXE explicitly.
7. Boot a BIOS or UEFI client from the network.
8. Follow the client/session and transfer state from the native app.
9. Stop the service and have PXEase reconcile listeners, mounts, child processes and temporary shares.

PXEase is **proxyDHCP-only**. Your existing router remains the DHCP address authority; PXEase advertises only the network-boot information needed by PXE clients.

## Product highlights

### Native macOS control plane

PXEase is built in Swift 6 / SwiftUI rather than as a browser wrapper. The application includes the main workspace, image/library workflows, boot profiles, devices/sessions, downloads, driver sources, network state, activity, diagnostics, settings, first-run handling and a menu-bar experience.

The shipping app always uses the production service path. Test fixtures are isolated to tests and cannot be selected through a hidden runtime mode.

### Controlled PXE data plane

The runtime combines:

- pinned `dnsmasq` for **proxyDHCP + read-only TFTP**;
- iPXE bootstrap assets for legacy BIOS and x86-64 UEFI;
- a SwiftNIO HTTP server for larger boot/install assets;
- generated iPXE menus and image-specific boot scripts;
- bounded service leases and child-process supervision;
- explicit Start/Stop lifecycle rather than starting PXE merely because the app launches.

PXEase does not implement full DHCP and is not intended to become the LAN's router.

### Image library and source safety

PXEase separates **user-owned source media** from **PXEase-managed boot material**.

A referenced ISO or source folder remains where the user put it. PXEase persists only the minimum authority and identity material needed to reopen and verify that source. Referenced-only media is visible to the catalog but cannot be advertised to clients until the required preparation and readiness gates pass.

When preparation is required, PXEase creates and verifies its own managed copy and derived boot assets. The original source is never a cleanup target.

The catalog is persisted in SQLite and tracks image identity, locations, observations, profiles, readiness and durable operation/receipt state across restarts.

### Linux and Windows workflows

The repository contains qualified routes and broader media-detection/boot-orchestration foundations for Linux and Windows, including:

- retained Ubuntu Q1 attended and unattended qualification paths;
- recipe/detection coverage for Debian, Fedora, Arch and selected derivatives;
- iPXE kernel/initrd delivery;
- Windows PE / `wimboot` preparation;
- attended and unattended Windows installation policy models;
- driver-source and driver-package selection foundations;
- one-time, signed/encrypted, read-only protected SMB source orchestration for
  the Windows path, with a local VirtDisk media-layout binding and remote UNC
  `install.wim`;
- generation-atomic publication so incomplete or blocked material is kept out of the client menu.

These are deliberately fail-closed. A recognized filename, locally valid ISO or passing unit test is not enough to claim that a PC can complete the corresponding network boot or installation.

### Security and privilege separation

The SwiftUI app is sandboxed. Privileged work is separated into an authenticated helper/daemon boundary.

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

PXE itself is a trusted-LAN bootstrap protocol, not an encrypted application protocol. PXEase therefore focuses on reducing privilege, reach, writable surface and service lifetime rather than pretending PXE traffic is private.

## How the pieces fit together

```text
┌──────────────────────────────────────────────────────────────┐
│                         PXEase.app                           │
│                SwiftUI / sandboxed control UI               │
│  Library · Profiles · Devices · Activity · Diagnostics      │
└──────────────────────────────┬───────────────────────────────┘
                               │ authenticated XPC
                               ▼
┌──────────────────────────────────────────────────────────────┐
│                    PXEStudioDaemon                           │
│ privileged lifecycle · catalog mutations · mounts · shares  │
│ process supervision · publication · recovery                │
└───────────────┬───────────────────────┬──────────────────────┘
                │                       │
                ▼                       ▼
      ┌──────────────────┐    ┌─────────────────────────┐
      │     dnsmasq      │    │     PXEHTTPServer       │
      │ proxyDHCP + TFTP │    │ SwiftNIO HTTP / ranges │
      └────────┬─────────┘    └────────────┬────────────┘
               │                           │
               └──────────────┬────────────┘
                              ▼
                     BIOS / UEFI PXE client
                              │
                              ▼
                    iPXE → installer/live OS
```

A normal boot flow is:

```text
PC firmware
   ↓ DHCP discovery
existing router ─────→ IP lease
PXEase proxyDHCP ────→ boot server + bootstrap filename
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

PXEase intentionally distinguishes **implemented**, **locally validated** and **end-to-end qualified**.

| Area | Current state |
| --- | --- |
| Native macOS application and production service composition | Implemented |
| Privileged helper / authenticated XPC architecture | Build 116 installed S35 lifecycle `PASS`, including authenticated readiness, repeat Start/Stop, Quit, reboot, cleanup and bounded exact-component destructive rows |
| Managed image catalog, safe-path handling and source observation | Implemented |
| proxyDHCP / TFTP / HTTP serving foundation | Implemented |
| Ubuntu 24.04.4 Desktop amd64 | Q1 attended and unattended QEMU UEFI routes qualified for the exact retained image/profile identities |
| Windows 11 IoT Enterprise LTSC 2024 x64 | Historical Q2 attended/unattended routes qualified; fresh Build 116 Pass 10 protected-SMB unattended replacement passed for the exact image/profile identities |
| Pass 10 / S35 | **PASS / CLOSED** for exact installed Build 116, including fresh unattended protected-SMB replacement |
| Debian / Fedora / Arch and selected derivatives | Detection/recipe foundation; not release-qualified |
| Legacy BIOS iPXE | Staged; full retained PXEase client sequence remains an R0 gate |
| x86-64 UEFI iPXE | Qualified as part of the exact retained Q1/Q2 routes; broader firmware and physical-client claims remain gated |
| Secure Boot | Staged but disabled / Action Required pending complete-chain qualification |
| Automated Linux / Windows profiles | Exact Ubuntu and Windows protected-SMB profiles qualified; no blanket profile/media claim |
| Native SwiftUI control room | Pass 09 applicable source/model/UI/layout/keyboard/accessibility and bounded performance interpretation passed; VoiceOver, Animation Hitches serialization, per-route attribution, and named Xcode AX/tooling lanes remain open |
| 24-hour soak, physical-client matrix and final release audit | Open R0 work |
| Developer ID / notarized public distribution | Optional later lane; not required for the personal R0 target |

The evidence boundary matters: PXEase does not turn a local parser, fixture or VM smoke test into a compatibility claim.

For the exact current records, see:

- [Q1/Q2 completion record](Docs/PXEASE_R0_Q1_Q2_COMPLETION_2026-08-29.md)
- [Supported-image matrix](Docs/SUPPORTED_IMAGE_MATRIX_2026-08-29.md)
- [Known limitations](Docs/KNOWN_LIMITATIONS_2026-08-29.md)
- [Canonical completion architecture and goal plan](Docs/PXEASE_CANONICAL_COMPLETION_ARCHITECTURE_AND_GOAL_PLAN_2026-08-11.md)
- [Current R0 execution scope](Docs/validation/R0_EXECUTION_SCOPE_2026-08-29-v5.md)
- [Current R0 gate audit](Docs/validation/R0-GATE-AUDIT-CURRENT-2026-08-29.md)
- [Current Swift/Xcode test inventory](Docs/validation/TEST_INVENTORY_CURRENT_2026-08-29.md)
- [Build 97 post-Q2 startup hardening](Docs/validation/BUILD97_POST_Q2_STARTUP_HARDENING_2026-08-29.md)
- [Pass 09 result](Docs/validation/PASS09_RESULT_2026-08-30.md)
- [Pass 10 Build 116 result](Docs/validation/PASS10_RESULT_2026-09-02.md)
- [Pass 10 final machine-readable identity](Docs/validation/PASS10_FINAL_IDENTITY.env)
- [Pass 10 / S35 final matrix](Docs/validation/PASS10_S35_FINAL_2026-09-04.md)
- [Current Pass 11 handover](Docs/PXEASE_R0_LIVE_PASS_11_BUILD_116_UI_ACCESSIBILITY_HANDOVER_2026-09-04.md)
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
- wired Ethernet for real PXE qualification;
- QEMU plus Homebrew `swtpm` 0.10.2 for the Windows TPM 2.0 VM qualification lane (`brew install swtpm`).

The current personal R0 lane uses a universal `arm64 x86_64` ad-hoc app/helper
package with an exact root-owned CDHash pairing manifest. Public
Developer-ID/notarized release claims remain separate qualification work and
must not be inferred from the private package.

`swtpm` is a qualification-host tool, not an application runtime dependency. It is neither bundled with PXEase nor required when booting a physical TPM-capable Windows client. Its pinned qualification manifest and notices are kept separately under `Resources/Qualification/ThirdParty/`.

## Build and test

For the full repository development gate:

```sh
make check
```

That gate validates repository/runtime metadata, pinned payloads, Swift packages/tests and the generated Xcode application rather than treating `swift test` alone as the product gate.

Fast SwiftPM development loop:

```sh
swift package resolve
swift build
swift test
```

Generate/open the Xcode project:

```sh
xcodegen generate --spec project.yml
open PXEStudio.xcodeproj
```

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
└── PXEHTTPServer/    standalone SwiftNIO HTTP child

Resources/App/ThirdParty/   pinned runtime payload and notices
Resources/Qualification/    host-only qualification manifests and notices
Scripts/                    build, packaging, qualification and release tooling
Tests/                      core, service, app and integration tests
Tools/WinPEBootstrap/       source for the credential bootstrap helper
Docs/                       architecture, security, plans and evidence ledgers
project.yml                 XcodeGen project source of truth
Package.swift               Swift package graph
```

The Swift package exposes `PXECore`, `PXEServiceKit`, `PXEStudio`, `PXEStudioDaemon` and `PXEHTTPServer`. Runtime dependencies include SwiftNIO and Sparkle.

## Network safety

Real PXE testing should be performed on a controlled wired network.

PXEase must not be switched into full-DHCP behavior on a normal LAN. Before a real test, verify that the existing router remains the sole address-lease authority, confirm the selected interface/IP, validate diagnostics, and retain packet/runtime evidence for the path being qualified.

Launching the application does **not** start PXE listeners. The data plane starts only through the explicit Start action.

## Third-party components and licensing

PXEase pins boot/runtime component provenance and hashes under `Resources/App/ThirdParty/manifest.json` and retains the corresponding notices/licenses in both the repository and application payload. The exact bundle includes GPL notices/source-offer tooling, Swift package licenses and NOTICE files, a generated inventory for every Rust crate linked into the WinPE helper, and the Gemma agreement, prohibited-use policy, distribution notice and modification disclosure whenever the local classifier is packaged.

Binary distribution of GPL components requires the corresponding source/build materials as well as notices. The repository includes tooling for producing that source offer.

See [Third-party notices](THIRD_PARTY_NOTICES.md), the [runtime license bundle](Resources/App/ThirdParty/licenses), the [host-only qualification notices](Resources/Qualification/ThirdParty/licenses), and [Corresponding Source](Docs/CorrespondingSource.md).

## Documentation

Start here for deeper technical detail:

- [Architecture](Docs/Architecture.md) — process boundaries, boot flow, storage model and lifecycle
- [Security](Docs/Security.md) — trust model, XPC, mounts, networking and release gates
- [Development](Docs/Development.md) — repository layout, build/test loop and controlled PXE testing
- [Supported-image matrix](Docs/SUPPORTED_IMAGE_MATRIX_2026-08-29.md) — what is detected, locally validated or qualified
- [Known limitations](Docs/KNOWN_LIMITATIONS_2026-08-29.md) — explicit current gaps and non-claims

## Naming

The user-facing product is **PXEase**. Some internal target names, bundle identifiers, scripts and historical artifacts still use **PXE Studio / PXEStudio**; those names are part of the existing implementation and migration history.

---

PXEase is intentionally evidence-driven: a feature is not called supported merely because code exists for it. R0 is complete only when the applicable boot, installation, lifecycle, UI, soak and release gates have retained proof.
