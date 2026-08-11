# PXEase

PXEase is a native Swift 6 and SwiftUI macOS application for serving curated x86 PC boot environments on a wired LAN. It uses proxyDHCP: the existing router continues assigning addresses while PXEase advertises only network-boot information.

The authoritative continuation and evidence-based completion plan is
[Docs/PXEASE_CANONICAL_COMPLETION_ARCHITECTURE_AND_GOAL_PLAN_2026-08-11.md](Docs/PXEASE_CANONICAL_COMPLETION_ARCHITECTURE_AND_GOAL_PLAN_2026-08-11.md).
The [11 August handoff](Docs/PXEASE_COMPLETE_PROJECT_STATUS_AND_NEXT_CHAT_HANDOFF_2026-08-11.md)
and [9 August master handoff](Docs/PXEASE_MASTER_HANDOFF_2026-08-09.md) are
authority-set evidence and historical context; dated plans and prompts do not
override live source or retained evidence.

## Implementation status

This repository now contains an executable product foundation rather than only a design document:

- Domain models, curated recipe matching, safe-path validation, iPXE scripts, and deterministic dnsmasq configuration rendering.
- A managed image library, SQLite catalog, diagnostics, service lease, child-process supervision, disk-image mounting, temporary SMB-share management, and a streaming SwiftNIO HTTP server.
- A versioned XPC transport that bounds messages and rejects clients that do not match the app's signed team and bundle identifier.
- A native SwiftUI dashboard, library, profiles, sessions, network, activity, diagnostics, settings, first-run flow, and menu-bar experience.
- Universal pinned dnsmasq, official iPXE Secure Boot artifacts, wimboot, verified hashes, license texts, Xcode archive packaging, and notarization tooling.

It is not yet a release-qualified PXE appliance. The ordinary app composition always selects `ProductionStudioService`; production-composition tests and the built-app content guard protect that invariant. Test fixtures remain isolated to tests and must never be treated as runtime evidence. Normalized persistence, durable operations/events/sessions, observed telemetry, persistent profiles, generation-atomic publication, verified provider/recipe workflows, and local Windows orchestration now exist. Missing telemetry and unverified compatibility still render as unavailable or unknown rather than fabricated zero, healthy, or Ready values.

The remaining completion work is evidence- and workflow-heavy: finish the user-facing referenced/hybrid image-location control plane, close the native UI selection/accessibility/performance gates, prove the declared Linux and Windows entrypoints in VM and physical hardware, qualify the complete Secure Boot chain, run soak/recovery coverage, and complete the personal ad-hoc install/helper/replacement/rollback/removal lane. Developer ID and notarization are deferred optional public-distribution work. No complete Windows installation, physical PXE run, Secure Boot hardware run, or release qualification is claimed by this repository.

Current qualification records:

- [Supported-image matrix](Docs/SUPPORTED_IMAGE_MATRIX_2026-08-09.md)
- [Known limitations](Docs/KNOWN_LIMITATIONS_2026-08-09.md)
- [Release notes](Docs/RELEASE_NOTES_2026-08-09.md)
- [Frozen R0 execution scope](Docs/validation/R0_EXECUTION_SCOPE_2026-08-11.md)
- [R0 execution ledger](Docs/validation/R0_EXECUTION_LEDGER_2026-08-11.md)
- [Latest accepted validation ledger](Docs/validation/SETTINGS_SIDEBAR_TOGGLE_2026-08-09.md)

## Requirements

- macOS 26 or newer
- Xcode 27 and Swift 6.4
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) 2.46 or newer
- A wired Ethernet interface for real PXE testing
- No Apple Developer membership for Terry's current personal build; Developer ID Application credentials and an Apple Developer team are needed only for the optional notarized public-distribution lane

## Safe local development

Build and test the package and generated Xcode application. The gate requests
`arm64 x86_64` and reports the exact architecture set it validated; on the
current beta toolchain it may fall back explicitly to this Mac's `arm64` slice:

```sh
make check
```

For a local UI run that always rebuilds and opens the current arm64 Debug
product with the pinned Xcode 27 binary:

```sh
./Scripts/launch-latest-debug.command
```

The launcher uses a stable `.build/xcode-latest-debug` product path and writes
its latest build log under `.build/validation`. When an installer-managed local
helper is present, it stops first and asks whether to open the installed app or
continue with an unpaired Debug build, because the protected helper accepts only
its exact installed app/helper pair. For helper validation, use:

```sh
./Scripts/launch-installed-pxease.command
```

Merely launching either app does not start PXE listeners, but use the normal
Start controls only on the controlled test network described below. The
distributable bundle must be produced by Xcode so the asset catalog, Sparkle,
helper executables, launch-daemon property list, runtime components, and
notices are embedded correctly.

## Application archives

Create the currently proven unsigned Apple-silicon local archive:

```sh
ARCHS=arm64 make app
```

The archive script targets `arm64 x86_64` by default on a compatible toolchain,
but the current Xcode 27 beta selects arm64-only Swift compatibility libraries
for this project. Universal Release is therefore not claimed by this checkpoint.

This unsigned arm64 archive is useful for local UI/build validation only. For
the private no-team helper lane, use the separate exact-pair builder:

```sh
OUTPUT_ROOT="$PWD/dist/local-helper" \
DEVELOPER_DIR=/Applications/Xcode-27-beta-3.app/Contents/Developer \
./Scripts/build-local-helper-installer.sh
```

That path produces an arm64 ad-hoc app, a per-build root-owned pairing
manifest, and an unsigned local package. It does not provide Gatekeeper,
notarization, or public-distribution trust. The private package installs its
helper as the exact root-owned legacy LaunchDaemon
`/Library/LaunchDaemons/dev.pxestudio.daemon.plist` and bootstraps it during
administrator-approved installation; it does not use Login Items approval.
The app labels that lifecycle "Managed by local installer" and keeps
SMAppService repair/remove controls unavailable. The PXE data plane still
starts only from the Start action.

Create a Developer ID archive:

```sh
SIGN_IDENTITY='Developer ID Application: Example (ABCDE12345)' \
TEAM_ID='ABCDE12345' \
MARKETING_VERSION='0.1.0' \
BUILD_NUMBER='1' \
SPARKLE_FEED_URL='https://updates.example.com/pxe-studio/appcast.xml' \
SPARKLE_PUBLIC_ED_KEY='BASE64_ED25519_PUBLIC_KEY' \
./Scripts/build-app.sh
```

The current compatibility build is published at `dist/PXE Studio.app` while the visible product name is PXEase; every `.xcarchive` is retained under `dist/archives/`. An existing app is moved to `dist/backups/` instead of being deleted.
Signed builds fail closed unless the HTTPS appcast and 32-byte Base64 Sparkle
Ed25519 public key are both supplied. The release process must publish build
numbers monotonically; the app also rejects any update whose numeric build is
not strictly newer than the installed build.

After creating a keychain profile with `xcrun notarytool store-credentials`, notarize a Developer ID build with:

```sh
TEAM_ID='ABCDE12345' \
NOTARY_PROFILE='pxe-studio-notary' \
make notarize
```

The notarization script requires the exact Apple team, rejects unsigned, ad-hoc,
Apple Development, wrong-team, and wrong-bundle inputs, independently verifies
the pinned corresponding-source inputs, preserves Apple's JSON result, repeats
the exact designated-requirement check after stapling, asks Gatekeeper to assess
the app, and creates a post-staple ZIP plus SHA-256 and identity evidence under
`dist/releases/`.

Create the signed installer that provisions the locked `_pxestudio` service
identity on a clean Mac, then notarize it:

```sh
TEAM_ID='ABCDE12345' \
INSTALLER_SIGN_IDENTITY='Developer ID Installer: Example (ABCDE12345)' \
make installer
TEAM_ID='ABCDE12345' \
NOTARY_PROFILE='pxe-studio-notary' \
make notarize-installer
```

The installer refuses partial, colliding, non-unique, login-capable, or
supplementary-group service identities. Build and notarization verify the exact
package, component, lifecycle scripts, app bundle, payload/package build
version, designated requirement, and Developer team. The app is copied into a
private staging directory before versions are read or packaging begins. Root
postinstall independently verifies the installed app's path, ownership, mode,
bundle, team, designated requirement, and Gatekeeper acceptance. Helper
registration remains a separate explicit action in Settings, and registration
never starts the PXE data plane.

Generate a Sparkle appcast with Ed25519-signed archives only after the
post-staple release ZIP exists:

```sh
DOWNLOAD_URL_PREFIX='https://updates.example.com/pxe-studio/releases/' \
SPARKLE_PRIVATE_KEY_FILE='/secure/path/sparkle-private-key' \
TEAM_ID='ABCDE12345' \
make appcast
```

The appcast script never creates or exports a production private key. Before
that key is used, every retained archive is digest-bound into a private,
non-hard-linked staging file and must contain one stapled, Gatekeeper-accepted
PXEase app with the exact team/designated requirement and retained identity
evidence; afterward, every top-level enclosure must have one nonempty Ed25519
signature. Manual checks remain disabled in builds without a valid feed and
public key; automatic checks and automatic installation remain off.

For a private local-package removal, first Stop services, then remove the
explicitly package-managed helper job and run
`sudo ./Scripts/uninstall.sh` to retain the managed library for reinstall:

```sh
sudo /bin/launchctl bootout system /Library/LaunchDaemons/dev.pxestudio.daemon.plist
sudo ./Scripts/uninstall.sh
```

The uninstall script also removes that exact plist after validating its owner,
permissions, and contract. Use
`sudo ./Scripts/uninstall.sh --purge-managed-library` for a full purge. The
purge refuses active helpers, processes, mounts, shares, unsafe links, or an
identity that no longer matches the locked contract. A full purge also refuses
to delete the service identity while any process still has its real or
effective UID.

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

Development commands never start proxyDHCP, bind privileged ports, or create SMB shares. Before any real PXE run, use an isolated test network, validate the generated dnsmasq configuration, and capture DHCP/PXE traffic. PXEase must never be switched to full-DHCP mode on a normal LAN.

See [Architecture](Docs/Architecture.md), [Security](Docs/Security.md), and [Development](Docs/Development.md).
