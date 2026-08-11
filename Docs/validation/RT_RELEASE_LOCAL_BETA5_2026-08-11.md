# R/T local Release and helper-package evidence — 2026-08-11

## Scope

This record closes only the local/private Release artifact assembly lane. It
does not claim Developer ID, notarization, Gatekeeper acceptance on a clean
Mac, public distribution, update publication, or client PXE qualification.
Those claims remain out of scope or open under the frozen
`R0-ESR-2026-08-11-v2` record.

Repository commit when recorded: `04038e8b5353159325cdc8de4a7d25830ea4ece3`.
Toolchain: Xcode 27.0 beta 5 (`27A5237l`), macOS 27.0 beta 5 host,
arm64, deployment target macOS 26.0.

## Local unsigned Release archive

Command:

```text
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer
ARCHS=arm64 OUTPUT_ROOT=<evidence>/release-local-arm64-20260811
SIGN_IDENTITY= TEAM_ID= MARKETING_VERSION=0.1.0 BUILD_NUMBER=1
./Scripts/build-app.sh
```

Observed result: `PASS`, exit 0, `** ARCHIVE SUCCEEDED **`.

- Archive: `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/release-local-arm64-20260811/archives/PXEStudio-0.1.0-1-20260811T123427Z-61136.xcarchive`
- Staged app: `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/release-local-arm64-20260811/PXE Studio.app`
- Build transcript: `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/release-local-arm64-20260811/build-app.log`
- Production-content guard passed.
- Required app, framework, helper, HTTP server, dnsmasq, wimboot, iPXE,
  Sparkle, notices, and embedded-runtime hash checks passed.
- The resulting archive is deliberately unsigned because no Developer ID
  lane was authorized.
- App executable SHA-256:
  `e33f4a063c043c90beae1902128c3c0d4f363858a4f0d8341b7daa21381b1489`.

## Private local-helper package

Command:

```text
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer
ARCHS=arm64 OUTPUT_ROOT=<evidence>/release-local-helper-beta5-arm64-20260811
MARKETING_VERSION=0.1.0 BUILD_NUMBER=1
./Scripts/build-local-helper-installer.sh
```

Observed result: `PASS`, exit 0, `** ARCHIVE SUCCEEDED **`, production
fixture guard passed, private arm64 app/helper pair signed ad hoc, and an
unsigned admin-approved local package was assembled without installation.

- Transcript: `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/release-local-helper-beta5-arm64-20260811/build-local-helper.log`
- Package: `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/release-local-helper-beta5-arm64-20260811/PXEStudio-local-helper-0.1.0-1-20260811T123638Z.pkg`
- Package SHA-256:
  `f17a951772a3430e4b918307b8c5c718fd63119194e4ea90b8ccc143b1cb324b`.
- Peer manifest:
  `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/release-local-helper-beta5-arm64-20260811/peer-pair.plist`
- Peer manifest SHA-256:
  `42699dfbd182036622f61732281ae069bd7d1165daf51722f2316d815e6ea7dd`.
- Application CDHash: `b1ed9ed3bc7442e3e4c601a69cb7f32859e5e77f`.
- Helper CDHash: `166f6022e2ad238dfde9714833092e0ab2b67ce8`.
- `pkgutil --check-signature` correctly reports `Status: no signature` for
  this local-only package.

The local package is retained as evidence and was not installed. The
installed `/Applications/PXE Studio.app` and its existing helper were not
replaced or restarted by this run.

## Remaining release gates

The local assembly lane is proven. S42 remains open until the final exact-tip
package/content/cleanup audit is complete. Developer ID, notarization,
Gatekeeper clean-machine behavior, update feed, corresponding-source offer,
and any public artifact remain outside this amended local-only R0 lane.
