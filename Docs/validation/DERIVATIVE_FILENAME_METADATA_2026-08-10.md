# Derivative filename metadata validation — 2026-08-10

This slice improves the imported-image explanation without promoting an
unverified ISO. When mount inspection is unavailable, bounded filename hints
now identify CachyOS, Nobara, Bazzite, and Pop!_OS as custom derivatives and
record their likely base family for presentation. A catalog-load reconciliation
also repairs those hints for older normalized rows and changes only an
unverified `Unsupported` row to `Action Required`. The classification still has
no recipe ID, firmware modes, boot-critical paths, or client-publication
qualification. Mounted CachyOS receives the same Arch Linux relationship while
remaining detection-only.

## Evidence

- Direct Xcode 27 arm64 Debug build-for-testing: `** TEST BUILD SUCCEEDED **`
  in `.build/xcode-derivative-reconcile-20260810`.
- Focused `PXEServiceKitTests/ReadinessTests`: 18/18 passed in
  `.build/validation/derivative-reconcile-readiness-20260810.xcresult`.
- Canonical `ARCHS=arm64 ./Scripts/check.sh`: exit 0 in
  `.build/validation/check-arm64-derivative-reconcile-20260810.log`.
  The serial summaries were 20 + 173 + 376 + 79 = 648 tests; the arm64 Debug
  build, production fixture guard, and Q2 compatibility workflow smoke also
  passed.

## Truth boundary

These hints make derivative media explainable in the library (for example,
“CachyOS · Arch Linux base”), but they do not make the image Ready or publishable.
Firmware support, custom kernel/initramfs arguments, driver injection, and
client-boot qualification still require mounted layout inspection, a complete
trusted recipe, and the retained Q0/Q1/Q2 evidence gates. The current Ubuntu,
Windows, Arch, Fedora, Debian, and derivative qualification blockers therefore
remain unchanged.
