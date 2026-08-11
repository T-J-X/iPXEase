# ADR-0011: Sparkle updater trust boundary for PXEase R0

Date: 2026-08-11  
Status: Accepted for R0 dependency integration; final release identity and signed-feed enablement remain deferred to Slices E and R/T.

## Context

PXEase is sandboxed and intentionally has no
`com.apple.security.network.client` entitlement. R0 needs a pinned Sparkle
dependency and a documented updater boundary without silently expanding the
app's network authority or enabling an unsigned/public update channel.

The selected release is Sparkle 2.9.5, resolved from the official release
tag/revision [`79bc9e8`](https://github.com/sparkle-project/Sparkle/releases/tag/2.9.5),
with the Swift Package Manager artifact checksum
`34b9b2071f3de0012eca3faa3a9290bb94e62131e9a74f6dc91514a000097a6c`.

## Decision

Use the official prebuilt Swift Package Manager distribution at exact version
2.9.5. Preserve the current app sandbox posture and use Sparkle's separate
Downloader.xpc boundary for a future signed feed. The official sandboxing
guidance documents that Downloader.xpc is not sandboxed in the prebuilt/package
manager distribution; this is an explicit residual trust boundary, not an
unstated assumption. See [Sparkle's sandboxing guidance](https://sparkle-project.org/documentation/sandboxing/).

Installer.xpc is also retained as the required installation boundary for a
sandboxed app. Its final bundle-identifier-specific mach exceptions and
`SUEnableInstallerLauncherService` setting are deferred until Slice E freezes
the final product identity. No public feed, signing key, automatic update, or
delta update is enabled by this ADR.

## Rejected alternatives

* Granting the host app `com.apple.security.network.client` would broaden the
  app's direct network authority and change the current security posture.
* Building a custom sandboxed downloader would add identity, signing, review,
  and maintenance scope without being required for the local/personal R0 lane.

## Security invariants

* Any future feed is HTTPS and uses a 32-byte Ed25519 public key.
* Automatic checks and automatic updates remain false until the release gates
  explicitly enable them.
* Update offers require a strictly newer build and the authoritative idle/stop
  gate.
* Release archives are staged, verified, non-hardlinked files; symlink/delta
  and traversal cases are rejected before installation.
* Appcast signatures are verified before an offer is accepted.
* Full signed-update and rollback evidence remains a Slice R/T requirement.

## Evidence and follow-up

The 2.9.5 artifact was resolved by SwiftPM and its checksum was independently
verified. The extracted 2.9.5 framework contains Installer.xpc,
Downloader.xpc, Updater.app, and Autoupdate; the helper components are
ad-hoc-signed with empty entitlements in the distributed artifact. The current
PXEase app entitlement file has no network-client entitlement, and the default
Info.plist keeps feed/key substitutions empty and automatic checks/updates
disabled.

Slice E must freeze the final bundle identity and then add only the exact
Sparkle installer mach exceptions/keys required by that identity. Slices R/T
must prove signed installed updates, tamper/replay/downgrade rejection,
interruption recovery, offline behavior, and rollback before R0 can freeze.
