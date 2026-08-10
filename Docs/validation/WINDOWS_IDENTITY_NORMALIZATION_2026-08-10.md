# Windows identity normalization — 2026-08-10

This checkpoint repairs stale display metadata in already-persisted catalog
rows without changing readiness or client-publication policy.

## Scope

When a catalog row already carries an explicit mounted-media Windows build
(from `windowsMedia.build` or a numeric Windows version token), catalog loading
normalizes the Windows 10/11 family and contradictory generic display token.
Provider filenames, preferred labels, and an unverified `unknown` version are
not used as evidence. The repair is applied while loading legacy JSON and
SQLite-backed rows, so existing users see the corrected identity immediately;
the next normal catalog mutation persists it. Windows remains Action Required
for client publication pending the retained Q2 evidence path.

## Evidence

- Direct Xcode 27 arm64 Debug `build-for-testing` passed:
  `.build/validation/windows-identity-normalization-build-20260810.log`
- Direct Xcode 27 arm64 focused `ReadinessTests` passed 15/15:
  `.build/validation/windows-identity-normalization-focused-20260810-pass2.log`
  and `.build/validation/windows-identity-normalization-focused-20260810-pass2.xcresult`
- Canonical arm64 `Scripts/check.sh` passed 20/168/372/79 SwiftPM products
  (639 tests), generated Debug build, production fixture guard, and Q2
  structural workflow smoke:
  `.build/validation/check-windows-identity-normalization-20260810.log`

The standalone SwiftPM runner was not used as pass evidence because this host's
Xcode 27 XCTest loader cannot execute those bundles outside the direct Xcode
runner. The direct Xcode results above are authoritative.

This is local correctness and presentation evidence only. It does not claim
Ubuntu/Windows Q0/Q1/Q2 qualification, physical PXE boot, unattended install,
Secure Boot, helper replacement/rollback, or signed distribution.
