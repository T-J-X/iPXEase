# macOS 27 navigation stability validation — 2026-08-09

## Result

The production-composition Overview-to-Devices crash is
`REGRESSION_PASSED_LOCAL` on the Apple Silicon host. This record closes only the
observed navigation stability regression. It does not complete S12 visual
selection, accessibility, appearance, performance, or populated-state
acceptance.

## Environment and failure evidence

- Apple Silicon `Mac16,8`, running native ARM64;
- macOS 27.0 build `26A5388g`;
- Xcode 27 beta 3;
- production bundle identifier `dev.pxestudio.app`;
- production XPC composition, with no fixture service or visual harness in the
  application bundle.

Before the correction, selecting empty **Devices & Sessions** directly from
Overview repeatedly aborted the app. Seven retained reports between 00:59 and
01:20 record the same AppKit display-cycle family. The final pre-fix report is:

```text
~/Library/Logs/DiagnosticReports/PXE Studio-2026-08-09-012014.ips
```

It records `EXC_CRASH`/`SIGABRT` in
`-[NSWindow(NSDisplayCycle) _postWindowNeedsUpdateConstraints]`, with SwiftUI's
`SplitViewChildController` and `AppKitPlatformViewHost` in the constraint
invalidation path. The helper session list was empty, so the `Table` branch was
not active during this reproduction.

## Correction

- The empty Devices branch now has a native `ScrollView` boundary and a stable
  full-width intrinsic layout inside `NavigationSplitView`.
- A production accessibility identifier proves the regression test is using the
  empty branch rather than a retained-session `Table`.
- Root geometry publication ignores fractional noise but never drops an update
  that crosses either inspector threshold, including the currently hidden
  sidebar configuration.
- Main-window tabbing and identity configuration is idempotent, and the Settings
  route verifies that opening Downloads reuses the existing main window.

The correction preserves the native sidebar, toolbar, split-view, inspector,
search, and production-service architecture.

## Runtime evidence

The Xcode 27 beta 3 runner used an ARM64, ad-hoc-signed test build with Hardened
Runtime disabled only for local XCTest bundle loading. The shipping project
settings were not changed.

| Result bundle | Coverage | Result |
|---|---|---|
| `.build/ui-audit-20260809/DevicesStability-final3.xcresult` | 50 direct Overview ↔ empty-Devices transitions; empty branch and foreground process asserted every cycle | 1 test passed in 86.312 seconds |
| `.build/ui-audit-20260809/MainWindowIdentity-final2.xcresult` | Settings → Downloads reuses the existing main window | 1 test passed in 8.692 seconds |
| `.build/ui-audit-20260809/InspectorPresentation-final2.xcresult` | both active and hidden inspector thresholds, fractional crossings, preference preservation, and meaningful selection policy | 4 tests passed in 0.011 seconds |

No later `PXE Studio` diagnostic report appeared after the 01:20 pre-fix report
through completion of the final-source recorded runs at 02:05.

The finished source slice also passed `./Scripts/check.sh`: 565 Swift package
tests (18 integration, 127 app, 347 service, and 73 core), property-list and
runtime-manifest validation, generated-project production build, fixture-content
guard, and Q2 workflow smoke validation. The final clean invocation was
`ARCHS=arm64 ./Scripts/check.sh`. Reused derived data had first produced a
transient Xcode build-database I/O failure; all 565 tests passed immediately in
isolation, the inconsistent derived data was quarantined, and the full gate then
passed from fresh derived data. This record therefore makes no x86_64 validation
claim.

Two UI non-acceptance attempts are retained rather than hidden:

- `DevicesStability-reviewed.xcresult` was interrupted after an XCTest
  resize/screen-recording stall while the app remained alive;
- `DevicesStability-final.xcresult` failed only an over-specific default-width
  assertion when the production window restored at 1,161 points. The final test
  asserts the supported 900×620 minimum contract instead.

## Remaining S12 boundary

The populated/connected viewport matrix, exactly three grounded whole-screen
directions and Terry's selection, same-viewport visual comparison, full
accessibility/appearance/input matrix, large-data behavior, and Instruments
evidence remain open in
[`S12_NATIVE_CONTROL_ROOM_2026-07-29.md`](S12_NATIVE_CONTROL_ROOM_2026-07-29.md).
S12 must therefore remain
`RESPONSIVE_OPERATIONAL_UI_PASSED_VISUAL_SELECTION_BLOCKED`.
