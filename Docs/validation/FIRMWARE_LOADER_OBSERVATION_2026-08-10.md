# Firmware loader observation — 2026-08-10

PXEase now records a small, bounded observation when a mounted ISO contains a
standard BIOS or UEFI x86-64 loader path. The observation is kept separate from
validated `supportedFirmware`: loader presence alone does not prove a signed
chain, firmware compatibility, PXE entrypoint, or client-publication readiness.

The normalized catalog stores the observation in `image_observed_firmware`
(schema 15). Existing rows migrate additively; missing observations remain
unknown. The Image Library presents observed modes as “Observed … · Not
validated”, while publication and profile eligibility continue to use only
validated recipe firmware.

Focused coverage includes mounted BIOS+UEFI observation and normalized
round-trip preservation. This is metadata groundwork for future recipe and
firmware qualification; it does not close Q0/Q1/Q2, Secure Boot, driver/VMD,
custom signed adapters, or physical PXE gates.

The companion Windows driver inventory slice is documented in
`WINDOWS_DRIVER_INVENTORY_2026-08-10.md`. It safely inventories extracted INF
metadata and recognizes (but does not execute) user-supplied RST/VMD
executables. It does not inject drivers, modify an ISO, or enable unattended
installation.

Validation retained for this slice:

- Direct Xcode 27 arm64 Debug build-for-testing: `.build/xcode-observed-firmware-20260810`
  (`** TEST BUILD SUCCEEDED **`).
- `PXEServiceKitTests/ReadinessTests` selector: 19/19 passed in the matching
  arm64 test session.
- Full `PXEServiceKitTests`: 379/379 passed in
  `.build/validation/observed-firmware-service-tests-20260810.log` and
  `.build/xcode-observed-firmware-20260810/Logs/Test/Test-PXE Studio-2026.08.10_04-01-53-+0100.xcresult`.
- The new app presentation assertion for observed firmware/driver-adjacent
  metadata compiled in the direct arm64 test build. Its GUI-hosted test run was
  interrupted after the test host launched while an installed PXEase instance
  already owned the desktop; no pass is claimed for that host run.
- Canonical `ARCHS=arm64 ./Scripts/check.sh`: passed in
  `.build/validation/check-arm64-advisory-firmware-20260810.log`; this run
  retained Swift test summaries of 20 + 174 + 379 + 79 = 652 tests, followed by the
  arm64 Debug build, production fixture guard, and Q2 workflow smoke.
