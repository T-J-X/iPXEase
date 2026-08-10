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

The current-source registration projection now treats `.notFound` as a retryable
`.notRegistered` state only when the exact in-bundle launch-daemon plist,
Mach-service label, executable path, and executable file are present. This
keeps a structurally incomplete bundle unavailable while allowing a valid
bundle to surface the explicit registration action. It does not make the
private ad-hoc package helper-capable: the macOS 27 ServiceManagement SDK
states that apps containing LaunchDaemons must be notarized, so the subsequent
registration call is still expected to fail closed for this package. The
focused `HelperServiceRegistrationTests` coverage and the final arm64 gate
passed this projection.

## Package-5 installation and live registration attempt

The pre-activation-hardening tree (`9b1a5f39f3f7882b959e8a8d592a528f04c333cf`)
produced a fresh arm64 Release package:

`/Users/terry/Documents/PXE/.build/validation/local-helper-registration-retry-20260809/PXEStudio-local-helper-0.1.0-5-20260809T121142Z.pkg`

Its SHA-256 is
`0bf18e7808b63fb34ece6e44aa9dfa1d977eda2310d4d1dd64977ae0a0aa01d3`.
The embedded app/helper identifiers are `dev.pxestudio.app` and
`dev.pxestudio.daemon`, with CDHashes `5cb8eb007ff5acd64c2c80f86adce9969e9e73c3`
and `87ca3a75e7ec8ac67fb59410e8324cfd262473f6`; both are ad-hoc runtime
signatures with no Team ID. `pkgutil --check-signature` reports no package
signature, as intended for this private lane. The package was installed with
administrator authorization; the live registration result and its failure
evidence are recorded below.

The matching canonical arm64 gate is retained at
`.build/validation/check-helper-registration-20260809.log`: SwiftPM summaries
are 19, 152, 358, and 75 tests; the arm64 Debug build, production fixture guard,
and structural Q2 workflow smoke all passed.

The package-5 Installer run completed successfully on the host. The installed
receipt is `dev.pxestudio.local-helper.component` version `5`; the protected
pair now matches the package-5 app/helper CDHashes above. After relaunch,
PXEase presented `Register Helper` with registration evidence `Not registered`,
proving that the exact embedded-layout projection reaches the real product UI.
The registration action was then explicitly invoked by the user. PXEase stayed
at `Register Helper` / `Not registered`; no approval sheet appeared and
`launchctl print system/dev.pxestudio.daemon` still reported that the service
could not be found. Unified log evidence at 13:23:49 records
`backgroundtaskmanagementd` attempting registration, `securityd` returning
UNIX error 2 / macOS security error `-67068`, and
`com.apple.libxpc.SMAppService` logging `Register ... error: 1` with an
`effectiveItemDisposition` record-not-found result for the app URL and daemon
label. This is a failed, non-activating registration—not Login Items approval,
launchd enablement, XPC negotiation, listener isolation, or helper lifecycle
acceptance.

The current source now throws
`HelperServiceRegistrationError.didNotActivate` when `SMAppService.register()`
returns without an `.enabled` or `.requiresApproval` status, so a future build
surfaces the failure instead of silently returning to `Not registered`. The
focused arm64 `HelperServiceRegistrationTests` suite passes 3/3 with this
projection. The installed package-5 binary predates this source change and is
not being used as source-level proof.

The current local-installer lane also contains a root-owned legacy
`/Library/LaunchDaemons/dev.pxestudio.daemon.plist` contract for administrator-
approved package installs. Its postinstall/uninstall paths validate the exact
identifier, executable, Mach service, ownership, and permissions before
bootstrapping or removing it. No such legacy plist was present during the
package-5 registration attempt, and no live launchd job or XPC listener was
accepted; the lane remains a local packaging preflight only.

## Package-6 legacy LaunchDaemon preflight

After the source-level lifecycle guard, the direct Xcode 27 beta arm64 builder
produced:

`/Users/terry/Documents/PXE/.build/validation/local-helper-legacy-20260809/PXEStudio-local-helper-0.1.0-6-20260809T123104Z.pkg`

SHA-256:

`aeda5fa2924c68200440065e521350dce64af0381c8f700d6a45d7ba9f0b74a7`

The package is unsigned by design (`pkgutil --check-signature` reports no
signature), contains the root-level
`Library/LaunchDaemons/dev.pxestudio.daemon.plist` payload, and its expanded
postinstall contains the escaped Mach-service lookup plus
`launchctl bootstrap system`. The arm64 app CDHash is
`a2e74ae1f2c0d07fd80782ce0c608559af42173b`; the helper CDHash remains
`28f2ceede71d4b94e5b505d0aca624bfba90ff4d`. This is a package/payload
preflight only: build 6 was not installed, so no live legacy launchd job, XPC
negotiation, replacement, rollback, or uninstall acceptance is claimed.

The matching canonical arm64 gate is retained at
`.build/validation/check-final-local-legacy-20260809.log`: SwiftPM summaries
are 19, 153, 359, and 75 tests; the arm64 Debug Xcode build, production fixture
guard, and structural Q2 workflow smoke all passed.

## Package-7 installed legacy LaunchDaemon result

With explicit user authorization, package version 7 was built from the current
source and installed through Installer:

`/Users/terry/Documents/PXE/.build/validation/local-helper-registration-owner-20260809/PXEStudio-local-helper-0.1.0-7-20260809T123847Z.pkg`

SHA-256:

`94e64cc0daa448be185eb870d05c354695d2e31b827bb8509bb8af4c53141ab9`

The installed receipt is `dev.pxestudio.local-helper.component` version `7`.
The installed app/helper pair is ad-hoc arm64 with no Team ID:

| Artifact | Identifier | CDHash |
| --- | --- | --- |
| Installed PXEase app | `dev.pxestudio.app` | `da8ae82fa06abca41771cd8d0308f276695c49e9` |
| Installed helper | `dev.pxestudio.daemon` | `87ca3a75e7ec8ac67fb59410e8324cfd262473f6` |

The protected pair manifest is root-owned `root:wheel`, mode `0444`, and
matches those exact identifiers and CDHashes. The exact
`/Library/LaunchDaemons/dev.pxestudio.daemon.plist` is root-owned `root:wheel`,
mode `0644`, and has the expected label, executable path, and Mach service.
`launchctl print system/dev.pxestudio.daemon` succeeds and reports `state =
running`, `type = LaunchDaemon`, and the expected program path. This proves
the administrator-approved local legacy LaunchDaemon lane is active on this
machine.

This is not SMAppService approval, notarized distribution, replacement or
rollback acceptance, XPC listener isolation, or physical PXE qualification.
The package remains a private ad-hoc/local-installer lane; the signed,
notarized helper lifecycle and external boot gates remain open.

The post-install source checkpoint was then validated with
`.build/validation/check-package7-final2-20260809.log`: the serial SwiftPM
summaries are 19, 153, 359, and 75 tests, the arm64 Debug Xcode build and
fixture guard passed, and the Q2 compatibility workflow completed its
structural smoke validation. The focused heartbeat suite also passed 7/7 after
isolating its timing fixture from the host's installed helper state.

## Package-9 XPC lifecycle fix preflight

The package-7 installed app exposed a launch-time `NSXPCConnection` lifecycle
defect during the live smoke check. Its crash report
`/Users/terry/Library/Logs/DiagnosticReports/PXE Studio-2026-08-09-135235.ips`
records `EXC_BREAKPOINT` / `SIGTRAP` in `_xpc_api_misuse` called from
`xpc_connection_resume`. The source path was repeated entry to
`ServiceXPCClient.resume()` while asynchronous initial operations were still
negotiating the helper version.

The fix adds a serialized, idempotent lifecycle state to
`Sources/PXEServiceKit/DaemonXPC.swift`: a client resumes its connection at
most once and invalidates it at most once. The focused arm64 XPC suite passed
all 35 tests, including the new repeated-resume/repeated-invalidate regression
test. The canonical arm64 gate then passed 19, 153, 360, and 75 tests, the
Debug build, production fixture guard, and Q2 structural smoke; its retained
log is `.build/validation/check-xpc-fix-local-legacy-20260809.log`.

The fixed private package was built successfully from that tree:

`/Users/terry/Documents/PXE/.build/validation/local-helper-xpc-fix-20260809/PXEStudio-local-helper-0.1.0-9-20260809T125710Z.pkg`

Its SHA-256 is
`8baa44e536aa68ac15b4a3c363d0c956636fa1fa052d4c786e32ca413c69d532`.
The arm64 ad-hoc app/helper CDHashes are
`f8bc19367db83145418ec78cf81263c81dc88915` and
`dabd116258e395f06b2f1b4506130098fb1a90b2`; the package is unsigned by
design and has no Developer ID or notarization claim. The freshly built app
was launched with Computer Use, dismissed its stale macOS recovery prompt,
reached onboarding, and reached the main window without a new crash report.
Because the package was not installed, this launch was a source-build smoke
check and did not prove live protocol negotiation against the installed
package-7 pair.

An administrator-authorized upgrade was attempted with the CLI Installer but
could not acquire credentials (`sudo: a password is required`), so package 9
was not installed. Receipt version 7, its root-owned pair manifest, and the
running legacy LaunchDaemon remain active. Installed-artifact upgrade,
downgrade, rollback, and uninstall acceptance therefore remain open.

## Package-1 local helper repair — 2026-08-10

The stale `/Applications/PXE Studio.app` copy was removed and replaced with the
fresh arm64 Release local-helper package produced by the current source:

`/Users/terry/Documents/PXE/.build/validation/local-helper-rebuild-20260810/PXEStudio-local-helper-0.1.0-1-20260810T013524Z.pkg`

SHA-256:

`8f796ab7e5730fb90a4a8c7071d547ae55a5bcd1b7e90228c1d9b9885e037244`

Installer completed with administrator authorization. Receipt
`dev.pxestudio.local-helper.component` version `1` is present. The installed
app and helper are root-owned, arm64, ad-hoc runtime signatures with no Team
ID, and the protected pair manifest matches the exact identifiers and
CDHashes:

| Artifact | Identifier | CDHash |
| --- | --- | --- |
| Installed PXEase app | `dev.pxestudio.app` | `5acdf1728510e8b1990cc62f4769557c893081f5` |
| Installed helper | `dev.pxestudio.daemon` | `e2c222b090f5067631fa27da59edf33912c8ca1f` |

`launchctl print system/dev.pxestudio.daemon` reports the expected
`/Applications/PXE Studio.app` executable and `state = running`. Launching
the installed app reaches the main window; it correctly remains Offline until
the user explicitly starts PXE. No TCP 8080 or UDP 67/69/4011 listeners were
observed during this check. This confirms the local package repair and exact
pairing on this machine, but does not claim SMAppService approval, notarized
distribution, physical PXE qualification, or Q0/Q1/Q2 client evidence.
