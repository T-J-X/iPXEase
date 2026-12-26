<p align="center">
  <img src="Resources/Design/AppIconVariants/PXEaseIconAurora.png" alt="iPXEase Aurora app icon" width="132">
</p>

<h1 align="center">iPXEase</h1>
<p align="center"><strong>Network booting, with a native macOS control plane.</strong></p>
<p align="center">Apple Silicon · Swift / SwiftUI · Wired PXE · R0 qualification</p>
<p align="center"><a href="#overview">Overview</a> · <a href="#how-it-works">Workflow</a> · <a href="#build--test">Build</a> · <a href="#verification--release-status">Status</a></p>

> **Source recovery — December 26, 2026.** This review branch reconciles the saved October Build 125 application and subsequent working-copy edits with the verified cloud patch. It is not an installed release or a physical network-boot qualification. The Drive provider refused one WinPE bootstrap executable; it is intentionally excluded. Source is retained, but the binary must be independently reviewed and reproducibly rebuilt before a complete build or release. The original GitHub history remains intact.

## Overview

iPXEase is a native Apple Silicon Mac application for preparing operating-system images and provisioning compatible PCs over your wired LAN. Its SwiftUI workspace owns images, boot profiles, client sessions, diagnostics and help—without turning your Mac into a replacement DHCP router.

| Capability | Purpose |
| --- | --- |
| Managed image library | Inspect original media and prepare eligible image candidates without overwriting the input. |
| Boot profiles | Configure reviewed firmware and operating-system paths; keep new profiles disabled until explicitly enabled. |
| Network control | Use proxyDHCP only; authorized helper operations are separate from the GUI process. |
| Session visibility | Follow client and transfer observations, then reconcile temporary shares, listeners and mounts. |
| Native interface | Liquid Glass commands, adaptable workspace, command search, diagnostics and accessibility controls. |

## How it works

<picture>
  <source media="(max-width: 600px)" srcset="Docs/readme-assets/ipxe-flow-narrow.svg">
  <img width="820" alt="Conceptual iPXEase workflow: media library, boot profile, Mac host and network client" src="Docs/readme-assets/ipxe-flow-wide.svg">
</picture>

This is a conceptual workflow, not a screenshot of a released build.

```mermaid
flowchart LR
    Media[Original media] --> Library[Managed image library]
    Library --> Profile[Reviewed boot profile]
    Profile --> Control[SwiftUI control plane]
    Control --> Helper[Authorized helper]
    Helper --> Network[ProxyDHCP + boot payloads]
    Network --> Client[Wired client]
    Client --> Sessions[Session evidence]
```

## Build & test

Use an isolated checkout with the supported Mac developer tools. Never install an older app/helper pair over a later catalog.

```sh
git clone https://github.com/T-J-X/iPXEase.git
cd iPXEase
# Select the verified recovered review branch.
make check-portable
```

The validated portable gate exercises domain and release-fixture logic on Linux/macOS; the full native app, privileged helper, catalog migrations and network lifecycle require a supported macOS/Xcode environment. Read [Development](Docs/Development.md) before fetching pinned dependencies or invoking installed workflows.

## Verification & release status

| Evidence | Result |
| --- | --- |
| Earlier GitHub-based cloud review | 223 portable tests passed. It is a separate earlier source baseline. |
| Recovered October cloud review | 480 portable tests passed, with 2 macOS-only skips; the complete installed workflow was not demonstrated. |
| Current Mac | Latest worktree, exact S3 fix, Xcode qualification, signed installer and installed lifecycle remain unconfirmed. |
| Real network boot | Live hardware, Secure Boot, protected SMB, physical client, performance and soak qualification remain open. |

Source tests and historical records are not proof of installed behavior. The retired standalone website is not a dependency of this native review branch.

## Under the hood

- [Architecture](Docs/Architecture.md) explains the app-owned control plane and production service.
- [Security](Docs/Security.md) describes trust boundaries and privileged operations.
- [Import status and missing runtime gate](Docs/import/IMPORT_STATUS_2026-12-26.md) records the exact source recovery exception.
- [Current cloud handoff](Docs/validation/CLOUD_NATIVE_HANDOFF_2026-12-26.md) records exact evidence and native next steps.
- [Recovered project handover](README.recovered.md) retains the original detailed contributor guide and historical references.
- [Third-party notices](THIRD_PARTY_NOTICES.md) and [Licence](LICENSE) remain separate from signing and redistribution qualification.

The Aurora image above is a recovered genuine native icon variant, not a newly fabricated UI or replacement brand.
