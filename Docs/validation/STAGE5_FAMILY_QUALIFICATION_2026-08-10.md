# Stage 5 family qualification policy checkpoint — 2026-08-10

This is a narrow fail-closed policy checkpoint, not client-boot
qualification.

`BootClientPublicationPolicy` now blocks every operating-system family that
does not have a retained client qualification record. Ubuntu and Windows keep
their specific Q0/Q1 and Q2 reasons; Debian, Fedora, Arch/derivatives,
custom, and unknown media receive a generic qualification-evidence block.
The same policy is consumed by the service publisher and the pure Studio
next-menu projection, so a stale or fixture snapshot marked `Ready` cannot
advertise an unqualified derivative family.

Focused direct Xcode 27 arm64 testing passed 8/8 selected tests:

- 4 Core automated-install/publication-policy tests;
- 4 Studio capability/menu-projection tests, including a Ready CachyOS
  derivative fixture that remains absent from the projected menu.

The retained result is
`/tmp/pxease-family-qualification-dd-20260810/Logs/Test/Test-PXE Studio-2026.08.10_02-11-52-+0100.xcresult`,
with `** TEST SUCCEEDED **`; the captured log is
`.build/validation/family-qualification-focused-20260810.log`.

The publisher regression was then rerun with the low-level publication
fixtures explicitly separated from the production family policy: the
`PXEServiceKitTests/BootPublicationTests` suite passed 22/22, including
demoted Windows/Ubuntu replacement with an empty generation and revoked old
routes. The retained log is
`.build/validation/family-qualification-publication-20260810-final.log` and
its result bundle is
`/tmp/pxease-family-qualification-publication-dd2-20260810/Logs/Test/Test-PXE Studio-2026.08.10_02-19-34-+0100.xcresult`.

The corrected canonical arm64 gate then passed with the direct Xcode 27
toolchain: SwiftPM/XCTest products 20 + 169 + 372 + 79 (640 tests total),
arm64 Debug build, fixture guard, and Q2 workflow smoke. The retained log is
`.build/validation/check-arm64-family-qualification-20260810-final2.log`.

This does not advance any family to qualified. Ubuntu, Windows, Fedora,
Debian, Arch derivatives, custom adapters, Q0/Q1/Q2, physical PXE, Secure
Boot, unattended delivery, and signed helper/distribution gates remain open.
