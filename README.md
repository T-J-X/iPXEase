# PXE Studio

PXE Studio is a native Swift 6 and SwiftUI macOS application for serving curated x86 PC boot environments on a wired LAN. It uses proxyDHCP: the existing router continues assigning addresses while PXE Studio advertises only network-boot information.

The canonical completion plan is [Docs/MASTER_PLAN_PXE_STUDIO_2026-07-29.md](Docs/MASTER_PLAN_PXE_STUDIO_2026-07-29.md). For a long-running completion task, begin with [Docs/GOAL_MODE_START_HERE_2026-07-29.md](Docs/GOAL_MODE_START_HERE_2026-07-29.md), then use the paste-ready [Docs/NEXT_CHAT_PROMPT_2026-07-29.md](Docs/NEXT_CHAT_PROMPT_2026-07-29.md).

## Implementation status

This repository now contains an executable product foundation rather than only a design document:

- Domain models, curated recipe matching, safe-path validation, iPXE scripts, and deterministic dnsmasq configuration rendering.
- A managed image library, SQLite catalog, diagnostics, service lease, child-process supervision, disk-image mounting, temporary SMB-share management, and a streaming SwiftNIO HTTP server.
- A versioned XPC transport that bounds messages and rejects clients that do not match the app's signed team and bundle identifier.
- A native SwiftUI dashboard, library, profiles, sessions, network, activity, diagnostics, settings, first-run flow, and menu-bar experience.
- Universal pinned dnsmasq, official iPXE Secure Boot artifacts, wimboot, verified hashes, license texts, Xcode archive packaging, and notarization tooling.

It is not yet a release-qualified PXE appliance. The ordinary app composition now always selects `ProductionStudioService`; production-composition tests and the built-app content guard protect that invariant. Test fixtures remain isolated to tests and must never be treated as runtime evidence. The production path connects the authenticated XPC listener to a stateful daemon runtime, but per-service health, telemetry, durable profiles/sessions, normalized persistence, and publication transaction boundaries still need completion. Linux recipes require the VM and physical-hardware acceptance matrix. Windows media remains **Action Required** because the end-to-end WinPE injection/session workflow is not enabled. No complete Windows installation or Secure Boot hardware run is claimed by this repository.

Before a public release, the project still needs normalized persistent data, real event/session history and transfer telemetry, persistent profiles, generation-atomic publication, the Windows orchestration gate, a production-contract-backed native UI polish pass, signed/notarized clean-machine validation, and the physical/VM/24-hour soak matrix. Missing telemetry and unverified compatibility must render as unavailable or unknown rather than fabricated zero, healthy, or Ready values.

## Requirements

- macOS 26 or newer
- Xcode 27 and Swift 6.4
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) 2.46 or newer
- A wired Ethernet interface for real PXE testing
- Developer ID Application credentials and an Apple Developer team for distribution

## Safe local development

Build and test both the package and the generated universal Xcode application:

```sh
make check
```

For a local UI run:

```sh
swift run PXEStudio
```

This uses the production service composition. Merely launching the app does not start PXE listeners, but use the normal Start controls only on the controlled test network described below. The distributable bundle must be produced by Xcode so the asset catalog, Sparkle, helper executables, launch-daemon property list, runtime components, and notices are embedded correctly.

## Application archives

Create an unsigned universal local archive:

```sh
make app
```

Create a Developer ID archive:

```sh
SIGN_IDENTITY='Developer ID Application: Example (TEAMID)' \
TEAM_ID='TEAMID' \
MARKETING_VERSION='0.1.0' \
BUILD_NUMBER='1' \
./Scripts/build-app.sh
```

The current app is published at `dist/PXE Studio.app`; every `.xcarchive` is retained under `dist/archives/`. An existing app is moved to `dist/backups/` instead of being deleted.

After creating a keychain profile with `xcrun notarytool store-credentials`, notarize a Developer ID build with:

```sh
NOTARY_PROFILE='pxe-studio-notary' make notarize
```

The notarization script rejects unsigned, ad-hoc, and Apple Development builds, then submits, staples, validates, and asks Gatekeeper to assess the app.

## Runtime component integrity

`Resources/App/ThirdParty/manifest.json` pins the source/release hashes and boot-critical artifact hashes. To reproduce or refresh the checked-in payload:

```sh
make dnsmasq
make boot-assets
```

Both scripts download from pinned upstream locations and stop on any unexpected bytes. Exact license texts are embedded beside the payload. A public binary release must also make the complete corresponding GPL source and build materials available; the notices alone are not a substitute.

Create that independently publishable artifact with:

```sh
MARKETING_VERSION='0.1.0' make source-offer
```

Developer ID builds run this gate automatically, and notarization refuses to proceed without a matching, structurally valid source-offer zip.

## Network safety

Development commands never start proxyDHCP, bind privileged ports, or create SMB shares. Before any real PXE run, use an isolated test network, validate the generated dnsmasq configuration, and capture DHCP/PXE traffic. PXE Studio must never be switched to full-DHCP mode on a normal LAN.

See [Architecture](Docs/Architecture.md), [Security](Docs/Security.md), and [Development](Docs/Development.md).
