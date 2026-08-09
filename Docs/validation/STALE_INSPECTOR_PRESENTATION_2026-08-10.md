# Freshness-aware inspector presentation — 2026-08-10

This is a source/build validation record for the main-window right inspector.
It does not claim a new UI-runner pass or any Q0/Q1/Q2 client qualification.

## Scope

An expired service snapshot could turn the shell status stale while the right
inspector still displayed raw process, client, throughput, and service-health
values. The inspector now uses the same freshness-aware presentation boundary
as the shell and overview. Stale observations are notice-only; they cannot be
rendered as current green evidence. The menu-bar summary now uses the same
freshness-aware client and active-work projections.

Changed files:

- `Sources/PXEStudioApp/StudioModels.swift`
- `Sources/PXEStudioApp/StudioRootView.swift`
- `Sources/PXEStudioApp/StudioMenuBarView.swift`
- `Sources/PXEStudioApp/StudioDesignSystem.swift`
- `Tests/PXEStudioAppTests/StudioShellStatusTests.swift`

The pure resolver regression asserts that stale health uses a clock warning and
notice text, while current process evidence retains its checkmark and detail.

## Evidence

- Direct Xcode 27 arm64 `build-for-testing` passed:
  `.build/validation/stale-inspector-build-20260810.log`
- The focused `test-without-building` invocation reached the macOS 27 launch
  session but produced no test execution before the known runner stall; it was
  stopped after 108 seconds. Its result is retained at
  `.build/validation/stale-inspector-build-20260810/Logs/Test/` and is not
  counted as a pass.
- Canonical `ARCHS=arm64 ./Scripts/check.sh` passed with SwiftPM summaries of
  20 + 168 + 369 + 79 = 636 tests, the arm64 Debug build, production fixture
  guard, and Q2 workflow structural smoke:
  `.build/validation/check-stale-inspector-20260810.log`.

The Q2 result is structural workflow smoke only. Physical PXE, guest
installation, signed distribution, helper replacement/rollback, and the
complete Stage 2 UI frame matrix remain open.
