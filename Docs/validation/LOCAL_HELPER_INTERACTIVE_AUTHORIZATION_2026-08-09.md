# Local helper interactive authorization — 2026-08-09

This is private arm64 preflight evidence for the administrator-owned helper
lane. It is not signed-distribution, SMAppService, or PXE qualification.

## Reproduction

Package 10 was installed from the local Installer and its helper was running,
but Claim management owner returned “The management authorization proof is
invalid or expired.” The app was already running from an earlier binary, so it
was restarted from `/Applications/PXE Studio.app` before the retry. The first
source fix delegated the prompt to the daemon but serialized an Authorization
Services external form; that form was no longer valid when the policy verified
it.

## Source fix

The sandboxed GUI now sends a typed interactive claim with an empty proof. The
unsandboxed LaunchDaemon requests `system.privilege.admin` and establishes the
owner in the same call, without handing an expiring external form across the
policy boundary. Explicit non-sandboxed callers may still submit an opaque
external form. Malformed mixed envelopes remain rejected.

Focused source coverage:

- Direct Xcode 27 arm64 `build-for-testing`: `** TEST BUILD SUCCEEDED **` in
  `.build/validation/interactive-auth-build-20260809/build.log`.
- Direct Xcode 27 arm64 `test-without-building`, 57 tests passed in the
  `DaemonXPCV2Tests` and `ManagementAuthorizationTests` suites (35 XPC
  contract tests plus 22 management-owner tests), including the new
  same-call interactive-authorization policy test.
- Result bundle:
  `.build/validation/interactive-auth-build-20260809/Logs/Test/Test-PXE Studio-2026.08.09_15-06-19-+0100.xcresult`.

## Live package 11 result

The updated package had to use version 11 because macOS Installer does not
replace an installed package with the same receipt version. The package was
opened and installed with the user's authorization:

`PXEStudio-local-helper-0.1.0-11-20260809T140941Z.pkg`

SHA-256:

`8440cac4fcdb5b3e3f99275c80ed0bf0c869bef530064c79636300500348bebd`

The installed receipt is version 11. The root-owned, mode-0444 pair manifest
contains:

- app `dev.pxestudio.app`, CDHash `f5386e19fac9a4f5b27d96b90ecc225451d21059`
- helper `dev.pxestudio.daemon`, CDHash `c971434bfb835fa67bb3994fffe1e24c3847416f`

`launchctl print system/dev.pxestudio.daemon` reports the expected LaunchDaemon
running from `/Applications/PXE Studio.app`.

After restarting the installed app, the onboarding Helper step's Claim
Management Owner action completed without an error sheet. The following
Security settings view reported `Management owner — Status Established`.
This proves the live local owner-claim path on this machine. The main app still
reported Offline because the pinned `dnsmasq` component was not present; no
listener, client boot, Q0/Q1/Q2, physical ASUS boot, or signed/notarized
distribution claim is made.

## Live package 14 result

Package 14 superseded the package-11 receipt so macOS Installer performed a
real upgrade after the lease-file and TFTP-root fixes. The package was installed
with administrator authorization:

`PXEStudio-local-helper-0.1.0-14-20260809T144710Z.pkg`

SHA-256:

`371db13dec375ffe8f8d0614bb022e15df9ec0a0418facdfcf8e826c7b5f8833`

The installed receipt reports version 14. Its root-owned pair manifest and
codesign inspection agree on:

- app `dev.pxestudio.app`, CDHash
  `018477973b2da5fccb076337a7fc949db348a2a2`
- helper `dev.pxestudio.daemon`, CDHash
  `a2f292233c8d6e5743a9d0d32964d19a8c266652`

`launchctl print system/dev.pxestudio.daemon` reports the expected daemon
running. In the installed Debug product, Diagnostics reported 10/10 checks
passed; Start PXE server reached Online on `192.168.68.107 · en7`; and Stop
returned it to Offline with no listeners. This is local helper/TFTP preflight
evidence only. It does not prove a client boot, Q0/Q1/Q2, Secure Boot,
physical ASUS boot, SMAppService approval, or signed/notarized distribution.
