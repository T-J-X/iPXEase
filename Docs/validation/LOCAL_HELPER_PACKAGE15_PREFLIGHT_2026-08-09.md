# Local helper package 15 preflight — 2026-08-09

The private local-helper builder was rerun from the current source with the
pinned Xcode 27 beta, `ARCHS=arm64`, and build number 15. This produced a
fresh exact-pair package without installing it or changing the running helper.

## Evidence

- Builder log: `.build/validation/local-helper-package-final-20260809.log`
- Archive: `** ARCHIVE SUCCEEDED **`
- Package:
  `.build/validation/local-helper-package-final-20260809/PXEStudio-local-helper-0.1.0-15-20260809T162617Z.pkg`
- Pair manifest:
  `.build/validation/local-helper-package-final-20260809/peer-pair.plist`
- App CDHash: `50923eb4be24a70fd16fec851e1aceb5d0af7ba9`
- Helper CDHash: `713f5e07cc01e178e03f651422559b730f33c6ce`
- Embedded HTTP identifier: `dev.pxestudio.http` (arm64)
- Embedded daemon identifier: `dev.pxestudio.daemon` (arm64)
- App identifier: `dev.pxestudio.app` (arm64)
- All three payloads are ad-hoc runtime signatures with no Team ID; the
  package itself is unsigned (`pkgutil --check-signature` reports no signature).

The package builder’s production-content, embedded-runtime hash, exact
identifier/CDHash, strict signature, helper `--help`, and arm64 checks passed.

The direct Xcode 27 Swift focused helper/lifecycle run also passed 38 tests in
6 suites (local packaging, operation journal, service identity/dnsmasq,
Windows session cleanup, and XPC peer identity). The retained log is
`.build/validation/stage7-helper-lifecycle-focused-20260809.log`.

## Boundary

This is stronger local packaging evidence than the previous archive-only probe,
but it is not administrator-approved installation, SMAppService registration,
replacement/rollback, uninstall acceptance, signed distribution, or PXE boot
evidence. The existing installed package and helper were left untouched.

## Current source rerun — managed lease and catalog-import fixes

The installed package-14 helper predates the source fix that passes dnsmasq an
explicit managed lease path and the catalog-mutation guard that prevents a
re-entrant snapshot from advancing an import revision during a long ISO
inspection. Its failure mode was the observed attempt to create the default
`/var/lib/misc/dnsmasq.leases` path, followed by the catalog revision conflict
shown by the single-ISO importer.

The current source was rebuilt as an arm64 Release package without installing
or replacing the running helper:

- Builder log: `.build/validation/local-helper-current-20260809.log`
- Package:
  `.build/validation/local-helper-current-20260809/PXEStudio-local-helper-0.1.0-15-20260809T191607Z.pkg`
- Pair manifest: `.build/validation/local-helper-current-20260809/peer-pair.plist`
- App CDHash: `5ecb9e3b9d18ef89ab88365121c9c2bfea2af01e`
- Helper CDHash: `e2c222b090f5067631fa27da59edf33912c8ca1f`
- App/helper identifiers: `dev.pxestudio.app` / `dev.pxestudio.daemon`
- All three executable payloads are arm64 ad-hoc runtime signatures with no
  Team ID; the package is unsigned and still requires administrator approval.

The direct pinned-Xcode test `supervisorUsesManagedLeasePath` passed 1/1 in
`.build/validation/dnsmasq-lease-focused-20260809.log`. This proves the source
contract and package preflight only; it is not evidence that the new package
has been installed, that dnsmasq has opened a listener, or that a PXE client
has booted.

## Installation follow-up

The package was subsequently opened in Installer and approved by the user.
The installed receipt reports version `15`; the root-owned pair manifest at
`/Library/Application Support/PXEase/peer-pair.plist` matches the installed
app/helper CDHashes and identifiers above, and
`launchctl print system/dev.pxestudio.daemon` reports the replacement daemon
running. This closes the package-14-to-15 local replacement on this machine
only. It does not prove SMAppService approval, signed distribution, rollback or
uninstall acceptance, listener startup, or client boot.
