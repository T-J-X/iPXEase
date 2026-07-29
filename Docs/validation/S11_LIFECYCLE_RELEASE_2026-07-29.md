# S11 lifecycle and release plumbing — 2026-07-29

## Result

S11 is `IMPLEMENTED_LOCAL`. R0 release acceptance is `EXTERNAL_BLOCKED`.

PXE Studio now has versioned typed preferences, explicit privileged-helper
registration/repair/removal, manual signed Sparkle updates, authoritative
Stop/Quit behavior, a daemon-side maintenance reservation, and fail-closed
app/archive/installer/appcast/notarization/uninstall tooling. The local source,
test, project-generation, and unsigned-build gates pass.

This is not a signed or notarized release claim. This Mac has no valid
Developer ID Application or Installer identity, no production update
feed/key/artifact set, and no compatible clean-Mac acceptance host. The
installed, update, rollback, removal, interruption, and soak gates therefore
remain unpassed.

## Preferences and update policy

- Preferences use a versioned Codable document with explicit validation,
  frozen-v1 migration, corrupt/unknown-version recovery to safe defaults, and
  no secrets in `UserDefaults`.
- Sparkle is configured only when both an HTTPS feed and a valid 32-byte
  Ed25519 public key are present. Automatic checks and automatic installation
  remain disabled.
- Manual update checks require an authoritative Offline/zero-work snapshot and
  a strictly newer numeric build. The update session excludes new privileged
  mutations.
- Sparkle's final installation callback does not trust the earlier admission
  snapshot. It establishes the daemon maintenance reservation before allowing
  application replacement, and exposes a retry path when safe installation
  cannot be proven.
- An informational no-update result does not become a user-facing failure.

## Helper and application lifecycle

- Registration, repair, and removal are explicit user actions. Registration
  never starts the PXE data plane.
- Repair/removal first issue one authorized Stop request with
  `holdForMaintenance=true`. Protocol v10 establishes a bounded daemon-side
  reservation before checking the authoritative mutation queue and active-work
  count, preventing later privileged mutations from entering the
  ServiceManagement gap.
- The app disables privileged controls during update/helper maintenance and
  retains the lifecycle operation when a settings surface closes.
- Ordinary termination refreshes authoritative state even when the cached
  snapshot says Offline, stops the service when required, and cancels Quit when
  protected work cannot be made safe.

## Release pipeline

- Signed app packaging requires an exact 10-character team identifier, exact
  `dev.pxestudio.app` bundle identity and designated requirement, architecture
  checks, strict nested-signature verification, and Gatekeeper acceptance.
- Notarization revalidates those controls before submission and after
  stapling, retains Apple's result, and emits a digest-bound post-staple ZIP.
- Installer creation snapshots the app into a private work directory, packages
  only that verified copy, and pins product, component, payload build version,
  app, scripts, payload BOM, Developer ID Installer team, designated
  requirement, ticket, ownership, and mode. The root postinstall independently
  verifies the installed application.
- Appcast generation makes a private, digest-bound, non-hardlinked read-only
  copy of every ZIP, structurally validates and extracts that copy, checks the
  exact stapled app before private-key use, and requires one nonempty
  Sparkle-namespace Ed25519 signature for every enclosure.
- Uninstall performs its complete retain/purge preflight before mutation,
  refuses active helpers/processes/shares/mounts, nested mounts, unsafe links,
  hard links, unexpected ownership, or an altered service identity, and forgets
  the package receipt on both retain and purge paths. Purge also refuses to
  delete the service identity while any process still has its real or effective
  UID.

## Test evidence

The complete Swift package run passed:

| Test target | Passed |
|---|---:|
| `PXEStudioIntegrationTests` | 18 |
| `PXEStudioAppTests` | 50 |
| `PXEServiceKitTests` | 211 |
| `PXECoreTests` | 45 |
| **Total** | **324** |

Focused evidence includes 16 release-tooling tests, 20 app lifecycle tests, and
the daemon maintenance-barrier regression. The release tests exercise real
package expansion, exact lifecycle-script comparison, payload BOM rejection,
unsafe/case-colliding ZIP rejection, immutable archive staging, package/payload
version binding, positive-integer release version consistency, and
unsigned/wrong-namespace appcast rejection. Zsh syntax and `git diff --check`
also pass.

## Generated-project and unsigned-build evidence

XcodeGen was run twice without source changes. Both runs produced:

```text
PXEStudio.xcodeproj/project.pbxproj
SHA-256: 463018de0d9334ef5b6c05b8bc96bcf0b764a1c5a49730f42c3e62224770404a
```

Using the direct Xcode 27 beta 3 binaries and explicit SDK/DYLD paths, the
current project built successfully with:

```text
ARCHS=arm64
ONLY_ACTIVE_ARCH=YES
CODE_SIGNING_ALLOWED=NO
CODE_SIGNING_REQUIRED=NO
```

The build is retained at:

```text
.build/xcode-s11-final-arm64/Build/Products/Debug/PXE Studio.app
```

The production-fixture guard and plist validation passed. The app executable,
daemon, HTTP worker, `PXECore`, and `PXEServiceKit` are Mach-O arm64; bundled
dnsmasq and Sparkle retain both x86_64 and arm64 slices. Strict code-signature
verification does not pass for this intentionally unsigned Debug artifact and
is not counted as release evidence.

## External R0 blockers

The following acceptance gates remain external and unpassed:

1. Developer ID Application and Developer ID Installer signing with the
   production team;
2. notarization, stapling, and Gatekeeper acceptance of the final signed app,
   ZIP, and package;
3. clean-Mac install, helper approval, two-account authorization, repair,
   update, rollback, interruption, and removal;
4. production HTTPS feed/key/archive validation and a real update transition;
5. universal-archive validation on the signed release artifacts, or an
   explicitly narrowed supported-host declaration;
6. listener/share/process cleanup across crash, force-quit, reboot, sleep/wake,
   and IPv4 change;
7. the defined 24-hour soak and recovery matrix.

Local inspection confirms `/usr/bin/security find-identity -v -p codesigning`
returns zero valid identities. The selected Xcode 27 beta 3 `xcrun` also cannot
run on this arm64e host because its bundled `libxcrun.dylib` is arm64; direct
tool binaries work for local tests and unsigned builds but do not remove the
release-credential and clean-host blockers.
