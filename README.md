<picture>
  <source media="(max-width: 640px)" srcset="Docs/readme-assets/ipxease-narrow.svg">
  <img src="Docs/readme-assets/ipxease-wide.svg" width="100%" alt="">
</picture>

<h1 align="center">IPXEase</h1>
<p align="center">
  <strong>Manage network boot for wired x86 PCs from your Mac.</strong><br>
  macOS 26+ &nbsp;·&nbsp; SwiftUI &nbsp;·&nbsp; IPv4
</p>
<p align="center">
  <a href="#the-mac-app">The&nbsp;app</a> ·
  <a href="#tested-configurations">Guests</a> ·
  <a href="#build-and-install">Build</a> ·
  <a href="#next-steps">Roadmap</a>
</p>

Keep Windows and Linux installers on one Mac. Choose what each boot profile
offers and preview the menu a PC will see. Your router assigns IP addresses
through DHCP. When you start the server, the Mac supplies boot instructions
through **proxyDHCP**. Opening the app leaves the server off.

> **Qualification 40 is on `master`.** The [cloud run](Docs/validation/CLOUD_NATIVE_HANDOFF_2026-12-26.md#reconcile-sources-before-installation)
> recorded 745 passes and nine Mac-only skips. Installation, helper
> trust and cleanup still need verification on a Mac before release.
> [Current native queue](Docs/validation/SOFTWARE_COMPLETION_WORKBOARD_2026-10-10.md#current-native-queue)
> · [Mac acceptance checklist](Docs/validation/CLOUD_NATIVE_HANDOFF_2026-12-26.md#mac-acceptance-checklist)

<picture>
  <source media="(max-width: 740px)" srcset="Docs/readme-assets/ipxe-flow-narrow.svg">
  <img src="Docs/readme-assets/ipxe-flow-wide.svg" width="100%" alt="Inspect an ISO, review the boot profile, start the Mac host explicitly, then monitor the wired client and verify cleanup.">
</picture>

## The Mac app

**Image Library** inspects an ISO while preserving the original. In **Boot
Profiles**, choose the firmware and review any blockers. **Setup Assistant**
can open a disabled draft for review. Only eligible entries reach the
published menu.

**Network & Services** works through an authenticated helper. The app runs
as the signed-in user. Before Start, check the selected wired interface and
preflight results. Confirm a current **Online** status and the **Published**
menu before booting a PC. After Stop, wait for cleanup confirmation before
changing profiles.

<details>
<summary>Historical PXE Studio screenshots · 29 July 2026 · server offline</summary>

These two windows show **PXE Studio** on Apple silicon before the
[interface redesign](Docs/validation/UI_MODERNIZATION_2026-09-30.md).
Both show the server offline.

<p align="center">
  <a href="Docs/validation/evidence/S6_IMAGE_LIBRARY_EMPTY_2026-07-29.jpg">
    <img src="Docs/validation/evidence/S6_IMAGE_LIBRARY_EMPTY_2026-07-29.jpg" width="100%" alt="Historical Image Library window with the server offline, an empty library, Import ISO and the image inspector.">
  </a>
</p>

**Image Library** offers Import ISO beside the view controls and in the empty grid.

[![Boot Profiles with no enabled entries, an empty client menu preview and the server offline.](Docs/validation/evidence/S5_BOOT_PROFILES_EMPTY_2026-07-29.jpg)](Docs/validation/evidence/S5_BOOT_PROFILES_EMPTY_2026-07-29.jpg)

**Boot Profiles** shows an empty menu because no validated entries are available.

</details>

[Operator guide](Docs/Using-IPXease.md) ·
[Windows drivers](Docs/Using-IPXease.md#add-drivers-when-needed) ·
[Private support summary](Docs/Using-IPXease.md#prepare-a-support-request)

## Tested configurations

The [August qualification runs](Docs/PXEASE_R0_Q1_Q2_COMPLETION_2026-08-29.md)
completed attended and unattended installation through local-disk boot in
**QEMU with UEFI** for two specific guest images.

- **Ubuntu 24.04.4 Desktop amd64** used a NoCloud seed for unattended setup.
- **Windows 11 IoT Enterprise LTSC 2024 x64** used build 26100.1742, WIM
  index 2. Setup read `install.wim` over signed, encrypted, read-only SMB3.
  A separate read-only ISO supplied the media layout.

[Build 116](Docs/validation/PASS10_S35_FINAL_2026-09-04.md#protected-smb-result)
later repeated unattended Windows setup through first logon and cleanup.
The [image matrix](Docs/SUPPORTED_IMAGE_MATRIX_2026-08-29.md) records the
exact configurations. [Physical PCs and Secure Boot](Docs/KNOWN_LIMITATIONS_2026-08-29.md#compatibility-boundaries)
remain unqualified. The recovered candidate needs its own tests.

## Build and install

**Check the source on Linux or macOS.** Use a separate checkout of the revision
under review with Swift 6.4 and the [portable dependencies](Docs/Development.md#portable-checks).

```sh
git status --short --branch
git rev-parse HEAD
make check-portable-source
```

The source checks use inert boot fixtures. They exercise the domain model,
journal replay, update policy and packaging contracts without starting PXE.
The [workboard](Docs/validation/SOFTWARE_COMPLETION_WORKBOARD_2026-10-10.md#current-native-queue)
records the tests, Mac-only skips and catalog upgrade findings for each
reviewed source tree.

**Before building the Mac app**, resolve the [excluded WinPE executable](Docs/import/IMPORT_STATUS_2026-12-26.md)
through a [trusted rebuild and private scan](Docs/Development.md#review-the-winpe-bootstrap).
Keep `make check-portable` blocked until the real payloads match their pins.
The full `make check` requires macOS 26+, Xcode 27, Apple Swift 6.4, XcodeGen
and the verified model and runtime. Follow the
[Mac build checklist](Docs/validation/CLOUD_NATIVE_HANDOFF_2026-12-26.md#reproduce-software-checks).

**Keep the app, helper and catalog together.** The native bundle is named
`IPXease.app`. A Debug build may fail to authenticate with an installed helper.
Review [paired upgrades and rollback](Docs/Development.md#product-name-upgrade-and-rollback)
before replacing an existing installation.

## Next steps

1. Reconcile the latest Mac edits and finish the combined native gate for the
   Build 125 source. The last recorded installed pair was Build 123.
2. Verify the upgrade, [nine app destinations and accessibility](Docs/validation/CLOUD_NATIVE_HANDOFF_2026-12-26.md#mac-acceptance-checklist),
   update interruption and cleanup on the same installed candidate.
3. Measure performance and qualify wired clients, Secure Boot and a 24-hour
   soak before the final release review.

[Current workboard](Docs/validation/SOFTWARE_COMPLETION_WORKBOARD_2026-10-10.md#current-native-queue) ·
[Architecture](Docs/Architecture.md) · [Security](Docs/Security.md) ·
[Recovered handover](README.recovered.md) · [Third-party notices](THIRD_PARTY_NOTICES.md) ·
[Licence](LICENSE)

<p align="center">
  <img src="Resources/App/Assets.xcassets/PXEaseIconAurora.imageset/icon_512.png" width="36" alt="Aurora">
  <img src="Resources/App/Assets.xcassets/PXEaseIconGlacier.imageset/icon_512.png" width="36" alt="Glacier">
  <img src="Resources/App/Assets.xcassets/PXEaseIconPrism.imageset/icon_512.png" width="36" alt="Prism">
  <img src="Resources/App/Assets.xcassets/PXEaseIconMidnight.imageset/icon_512.png" width="36" alt="Midnight">
  <img src="Resources/App/Assets.xcassets/PXEaseIconPearl.imageset/icon_512.png" width="36" alt="Pearl">
  <img src="Resources/App/Assets.xcassets/PXEaseIconEmber.imageset/icon_512.png" width="36" alt="Ember">
  <br>
  <sub>Six Dock icons in <a href="Docs/Using-IPXease.md#settings-and-activity">Settings</a></sub>
</p>
