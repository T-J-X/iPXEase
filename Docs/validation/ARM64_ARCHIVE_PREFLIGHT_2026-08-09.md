# arm64 local archive preflight — 2026-08-09

This is a reproducible local packaging preflight, not signed distribution or
helper-install acceptance.

## Command and result

The repository builder was run with the pinned Xcode 27 beta and an explicit
Apple-silicon lane:

```text
DEVELOPER_DIR=/Applications/Xcode-27-beta-3.app/Contents/Developer
ARCHS=arm64
OUTPUT_ROOT=.build/validation/reproducible-arm64-package-20260809
CONFIGURATION=Release
./Scripts/build-app.sh
```

The archive completed with `** ARCHIVE SUCCEEDED **`, the production-content
guard passed, embedded runtime hashes passed, and the builder produced:

```text
.build/validation/reproducible-arm64-package-20260809/PXE Studio.app
.build/validation/reproducible-arm64-package-20260809/archives/PXEStudio-0.1.0-1-20260809T162316Z-65628.xcarchive
```

The complete builder log is
`.build/validation/reproducible-arm64-package-20260809.log`.

## Artifact inspection

| Payload | Architecture | Identifier | CDHash | Signing |
| --- | --- | --- | --- | --- |
| PXEase app executable | arm64 | linker-signed `PXE Studio` | `7d0b465e30244f970ff73f423eca6e5044db15ec` | ad-hoc, Team ID not set |
| Embedded daemon | arm64 | `dev.pxestudio.daemon` | `4e328d340b125dc5f69c414d186201958f9f03e5` | ad-hoc, Team ID not set |
| Embedded HTTP server | arm64 | `dev.pxestudio.http` | `8d1f2ae315719c7dc62704cb00cd404d8cccb8af` | ad-hoc, Team ID not set |
| Bundled dnsmasq | arm64 + x86_64 | manifest-bound | verified by builder | prebuilt third-party payload |

The app bundle identifier remains `dev.pxestudio.app` in `Info.plist`; the
outer unsigned linker signature does not provide a stable signed app identity.
The stable embedded helper identifiers and per-build CDHashes are useful
preflight evidence only. No SMAppService registration, administrator-approved
replacement/rollback, signed Developer-ID package, notarization, listener
acceptance, or PXE client boot is claimed here.

## Remaining boundary

The explicit arm64 archive lane is locally reproducible. The unqualified
universal Release lane remains a known Xcode 27 beta failure when it selects an
x86_64 link against arm64-only Swift compatibility libraries. The signed
helper/distribution lane and external Q0/Q1/Q2, physical, Secure Boot, and
unattended-install gates remain open.

## Current checkpoint rerun — `db0c559`

The current pushed checkpoint was rebuilt with the direct Xcode 27 binary using
the build settings (rather than shell-only environment) that select the
supported lane:

```text
XCODEBUILD=/Applications/Xcode-27-beta-3.app/Contents/Developer/usr/bin/xcodebuild
$XCODEBUILD -project PXEStudio.xcodeproj -scheme "PXE Studio" \
  -configuration Release -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath .build/xcode-release-arm64-final build \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=NO
```

It completed with `** BUILD SUCCEEDED **`; the production-content guard also
passed. The complete log is
`.build/validation/release-arm64-final-db0c559-rerun.log`. A direct invocation
that supplied `ARCHS=arm64` only as a shell environment still allowed the beta
to select x86_64 and failed at link time; this is the same universal-lane
limitation and is not treated as an application-source failure.

Fresh arm64 Swift regressions at the same checkpoint passed serially:

| Suite | Result | Log |
| --- | --- | --- |
| Atomic boot publication | 22/22 | `.build/validation/stage5-7-rerun-db0c559.log` |
| Library source discovery | 13/13 | `.build/validation/stage5-7-rerun-db0c559.log` |
| Bounded local XPC peer identity | 3/3 | `.build/validation/stage5-7-rerun-db0c559.log` |

These are local regression results only. They do not advance the retained
Q0/Q1/Q2, physical PXE, administrator-approved helper replacement/rollback, or
signed-distribution evidence.

## Current source checkpoint release build — `330c2e7`

After the verified older Ubuntu provider update, the direct Xcode 27 arm64
Release build was rerun with `ARCHS=arm64 ONLY_ACTIVE_ARCH=NO`. It completed
with `** BUILD SUCCEEDED **` and the production-content guard passed. The
complete log is
`.build/validation/release-arm64-330c2e7.log`; the product is under
`.build/xcode-release-arm64-330c2e7/Build/Products/Release/`.

This remains an unsigned local preflight. It does not alter the separate
Developer-ID, helper replacement, notarization, Q0/Q1/Q2, physical, or
unattended-install boundaries above.
