# Local ad-hoc helper identity preflight — 2026-08-09

This is a packaging and identity record for Terry's private local lane. It is
not helper-capable production evidence, live PXE evidence, or
public-distribution trust.

## Archive and package result

The final arm64 Release archive was produced by
`Scripts/build-local-helper-installer.sh` with the direct Xcode 27 beta
toolchain, `CODE_SIGN_IDENTITY=-`, and no development team. The archive was
fixture-guarded, its embedded daemon was launched with `--help`, and the app,
daemon, and HTTP server were inspected after the final local signing pass:

| Artifact | Identifier | CDHash | Signature |
| --- | --- | --- | --- |
| PXEase app | `dev.pxestudio.app` | `628defcde90f190e67ef076112933430f700f5ed` | ad-hoc, runtime, TeamIdentifier not set |
| Embedded daemon | `dev.pxestudio.daemon` | `671a65da07e5b04a4c037519ca1e326ef9f1fcff` | ad-hoc, runtime, TeamIdentifier not set |
| Embedded HTTP server | `dev.pxestudio.http` | `bf4fbc3600b671bd728b68ea546a30e9d03d92f2` | ad-hoc, runtime, TeamIdentifier not set |

The exact pair manifest records the app and daemon CDHashes and validates as
schema 1. The local XPC contract rejects identifier, hash, Team-ID,
linker-only, missing-peer, malformed-manifest, and unprotected-manifest
states. The focused `XPCPeerIdentityTests` suite passed 3/3.

The corrected unsigned package is:

`/Users/terry/Documents/PXE/.build/validation/local-helper-identityfix3-20260809/PXEStudio-local-helper-0.1.0-4-20260809T115439Z.pkg`

SHA-256:

`735dcbc40cea6c76ec5a2df5f4c0f2d11f162d6d8673d9eee2a679abaa542308`

`pkgutil --check-signature` reports `Status: no signature`, as expected for
this private package. Its payload contains 481 entries, no `.DS_Store` entries,
and 240 AppleDouble metadata entries emitted by `pkgbuild` for macOS
provenance metadata; the staged app itself contains no literal `._` files.
The package was installed through Installer with administrator authorization.
The postinstall passed root ownership, exact pair, strict signatures, daemon
`--help`, and launch checks. The receipt is
`dev.pxestudio.local-helper.component` version `4`, and the protected pair is
`/Library/Application Support/PXEase/peer-pair.plist` (mode `0444`, owned by
`root:wheel`).

## Registration remains unproven

The installed app reports `SMAppService.daemon("dev.pxestudio.daemon.plist")`
as `.notFound` (“Privileged helper Missing” in the setup assistant), so there
was no Login Items approval control to accept and no launchd service was
registered. This ad-hoc artifact therefore remains a signed local package
preflight, not a helper-capable installed product. Installed-artifact
rejection, replacement, rollback, live protocol negotiation, uninstall
acceptance, Q0/Q1/Q2 client evidence, and physical PXE qualification remain
open. The Installer log retained the successful postinstall and also records a
non-fatal preinstall cleanup-trap warning from the older package script; the
source trap is now corrected to avoid the reserved `status` variable.

The current-tree registration projection now treats `.notFound` as a retryable
`.notRegistered` state only when the exact in-bundle launch-daemon plist,
Mach-service label, executable path, and executable file are present. This
keeps a structurally incomplete bundle unavailable while allowing a valid
bundle to surface the explicit registration action. It does not make the
private ad-hoc package helper-capable: the macOS 27 ServiceManagement SDK
states that apps containing LaunchDaemons must be notarized, so the subsequent
registration call is still expected to fail closed for this package. The
focused `HelperServiceRegistrationTests` coverage and the final arm64 gate
passed this projection.
