# Stage 5 client-menu qualification checkpoint — 2026-08-09

This is a narrow fail-closed Stage 5 checkpoint based on repository checkpoint
`b5f01287218fb97f96157e7f2b08b63a001ba3f9`. It is not client-boot
qualification and does not close Stage 5.

## Policy and implementation

- `BootClientPublicationPolicy` distinguishes local media readiness from
  product client qualification and blocks the Windows family pending retained
  Q2 evidence.
- Studio computes one pure next-publication projection per snapshot. It checks
  the image family itself before readiness, excludes Windows even when a stale
  or fixture snapshot incorrectly says Ready, and distinguishes the configured
  default from the next eligible preferred default.
- The helper applies the same policy before Windows session preparation,
  snapshot-capacity planning, and immutable generation construction. A blocked
  configured default promotes the first eligible entry. A Windows-only desired
  menu activates an empty generation rather than preserving a stale route.
- This Windows checkpoint introduced protocol v18 so its app could not negotiate
  with a protocol-v17 helper. The current protocol is v19, which additionally
  requires the Ubuntu Q0/Q1 policy.
- Lower-level Windows wimboot and generated-session asset sealing remains
  covered directly; there is no production publication bypass for tests.

## Focused evidence

Direct Xcode 27 beta 3 Swift tests ran on arm64 with serial execution. The
retained `.build/validation/stage5-client-menu-focused-final.log` records five
separately selected passing regressions:

- demoted Windows-only publication activates an empty replacement at zero
  snapshot capacity;
- the pure Studio projection excludes a backend-Ready Windows image and selects
  the eligible Linux default;
- Windows publication assets seal wimboot and session scripts directly;
- the Core policy distinguishes Windows local readiness from Q2
  qualification; and
- protocol-v17 requests failed that protocol-v18 XPC contract. Current protocol
  regression evidence is retained with the Ubuntu v19 checkpoint.

The direct arm64 Xcode `build-for-testing` retry exited 0, and
`.build/validation/stage5-client-menu-xcode-build-final.log` ends with
`** TEST BUILD SUCCEEDED **`.

The canonical
`DEVELOPER_DIR=/Applications/Xcode-27-beta-3.app/Contents/Developer ARCHS=arm64 ./Scripts/check.sh`
gate also exited 0. The retained
`.build/validation/check-arm64-stage5-client-menu.log` records passing serial
summaries of 18 tests in 3 suites, 151 in 26, 351 in 24, and 75 in 16. It then
regenerated the Xcode project, completed the arm64 Debug build, passed the
production-content guard, and passed the Q2 workflow smoke. That smoke is
structural workflow validation, not Q2 client-boot evidence.

## Explicit non-claims and remaining work

- No Q0, Q1, Q2, bridged VM, physical ASUS-client, Windows WinPE/Setup, or
  Secure Boot acceptance was performed.
- The policy has no retained-evidence input that can advance Windows from
  blocked to qualified. That transition requires a separately reviewed,
  evidence-bound design after Q2 exists.
- Ubuntu was locally Ready without an equivalent Q0/Q1-bound production policy
  in this historical slice. Protocol v19 now blocks it pending retained Q0/Q1;
  end-to-end qualification remains Action Required.
- Studio presents the next eligible plan rather than IDs from the currently
  Active immutable generation. A publication I/O failure after metadata commit
  can leave the prior Active generation authoritative until retry or stop.
- Grouped/searchable menus, firmware-specific visual preview, automation
  delivery, secrets, recovery, and physical client behavior remain open.
- The Stage 7 read-only identity audit did not produce a helper-capable local
  archive. True no-Team-ID ad-hoc peers have no stable signer identity; a safe
  literal design needs exact per-build CDHash pinning, a root-owned sealed path,
  administrator-approved replacement/rollback, and installed-XPC evidence.
