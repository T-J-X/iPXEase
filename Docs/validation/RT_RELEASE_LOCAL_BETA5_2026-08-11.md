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

## Final exact-tip package audit

The exact-tip package was rebuilt from commit `6570c4a8bb21b57b4139d8ed313117222ca7db16`
with Xcode 27.0 beta 5 (`27A5237l`) and the same local/private arm64
configuration:

- Package:
  `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/release-final-exact-6570c4a-20260811/local-helper/PXEStudio-local-helper-0.1.0-1-20260811T125903Z.pkg`
- Package SHA-256: `62a9fa1de22388c3387cbcbae2d18df62a98d1eba39dbce47fd5058bbbc3f14b`.
- Package size: `20,535,828` bytes.
- Peer manifest SHA-256: `343cb37b429a69427be798fc5dea258c1d62e5ea8c7cee0457960691bb4c2618`.
- App/helper/HTTP CDHashes: `a20e0b15c111936dcf1666ccce77402d27b2c4c2`,
  `71c124d9498672d8c901f49487d2ea513e0bb91c`, and
  `fd539511903e081f4f1a4234c6c5cc70768da73d`.
- The staged app contains no literal `._*` or `.DS_Store` files. On this
  macOS/pkgbuild lane the expanded package BOM contains 485 entries, including
  242 AppleDouble provenance entries and no `.DS_Store` entries; those
  pkgbuild-generated entries are explicitly permitted by the local package
  verifier.
- `pkgutil --check-signature` reports `Status: no signature`, as expected for
  the explicitly selected local-only lane.

The administrator installation attempt reached macOS `SecurityAgent` but was
still waiting at the Human Gate when this record was written. Therefore this
audit proves package assembly/content only; it does not claim that the final
package replaced the installed pair.

## Current final-tip package

The install candidate was rebuilt from source tip
`dbbbe30` with the same explicit beta-5
toolchain, arm64 Release configuration, and local-only ad-hoc identity lane.

- Package:
  `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/release-final-exact-dbbbe30-20260811/local-helper/PXEStudio-local-helper-0.1.0-1-20260811T162032Z.pkg`
- Package SHA-256:
  `856219714a3f5360be93d6d83d9d1ea9b34fe7cec4f06adf42e023fd739f3f73`
- Peer manifest SHA-256:
  `7e58dc9f4b62f8afca7fe6e847082455648eb9506c5a664e77cccbdd79d79628`
- App/helper/HTTP CDHashes:
  `4b61ec6e018365a9d7c322aff0a0ac4d4552a12a`,
  `fd57a4ed2bf3695df5515b98c553181fa9b5687e`, and
  `fd539511903e081f4f1a4234c6c5cc70768da73d`.
- Deep strict code-signature verification, embedded daemon/HTTP `--help`,
  and the production fixture guard passed.
- `pkgutil --check-signature` reports `Status: no signature`, as required by
  the frozen private local-only lane.

## Final package installation

The named administrator Human Gate was completed after the exact action-time
authorization `confirm Install`. macOS Installer reported that the package was
installed successfully.

- Installation evidence:
  `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/installer-final-tip-20260811/installer-final-tip.md`
- Verification log:
  `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/installer-final-tip-20260811/install-verify-final.log`
- Verification log SHA-256:
  `13dac74ccbcc5bc21fca53d039b087d88a5661b0795e048c079dea277599446d`
- Installed app CDHash:
  `4b61ec6e018365a9d7c322aff0a0ac4d4552a12a`
- Installed daemon CDHash:
  `fd57a4ed2bf3695df5515b98c553181fa9b5687e`
- Installed HTTP CDHash:
  `fd539511903e081f4f1a4234c6c5cc70768da73d`
- `launchctl print system/dev.pxestudio.daemon` reported the installed daemon
  running with no recorded exit.

This proves the final local package installation and identity cross-check. The
repair, replacement, update, rollback, downgrade refusal, unregister,
uninstall, cleanup, and soak matrix remains open. The package is deliberately
ad hoc/local-only; this is not a Developer ID, notarization, Gatekeeper, or
public-distribution claim.

## Corresponding-source offer

The pinned corresponding-source offer was generated from the current local
source with Xcode 27.0 beta 5 selected explicitly:

```text
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer make source-offer
```

Observed result: `PASS`, exit 0. The ZIP passed `unzip -tq` and contains the
exact third-party source archives, license texts, runtime manifest,
`SOURCE_SHA256SUMS`, notices, and reproducible build scripts.

- Archive:
  `/Users/terry/Documents/PXE/dist/source-offer/PXEStudio-0.1.0-corresponding-source-20260811T141739Z-98337.zip`
- SHA-256:
  `ee96b596115698fc8682856768f558580fea0776dec880c5f44adf905bef8524`

This is local corresponding-source evidence; it is not public publication or
notarization evidence.

## Remaining release gates

The local assembly, corresponding-source, and final package-install lanes are
proven. S42 remains open until the final exact-tip lifecycle matrix and
installed-product/document crosswalk are complete. Developer ID, notarization,
Gatekeeper clean-machine behavior, update feed, and any public artifact
remain outside this amended local-only R0 lane.
