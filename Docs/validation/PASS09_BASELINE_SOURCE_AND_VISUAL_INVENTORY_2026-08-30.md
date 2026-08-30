# Pass 09 baseline source and visual inventory

Date: 2026-08-30  
Baseline: `2770a7b9df1a52014277ece2d34e6bfa9f1409ae`

## Working-tree protection

The baseline began detached at the exact requested commit. Two pre-existing user-owned paths are preserved and excluded from Pass 09 edits:

- modified `Docs/validation/PASS08_RESULT_2026-08-30.md`;
- untracked `Docs/PXEASE_R0_LIVE_PASS_09_NATIVE_SWIFTUI_UX_UI_REFACTOR_HANDOVER_2026-08-30.md`.

The two tracked Rust target outputs identified by the handover remain out of scope. Pass 09 must not stage, delete, revert, or reformat unrelated changes.

## Source inventory

The existing app is substantial rather than a prototype:

- 25,120 Swift lines in `Sources/PXEStudioApp` at baseline.
- 35 app-source files plus core/daemon/service modules.
- Existing destinations: Overview, Image Library, Drivers, Downloads, Boot Profiles, Devices & Sessions, Network & Services, Activity, Diagnostics.
- Existing auxiliary surfaces: Settings, menu-bar extra, onboarding, Operations, image-source/folder/location management, Windows SMB token flows, sheets, inspectors, alerts, and command menus.
- Existing test coverage includes package tests, Xcode app/integration tests, and a macOS XCUI resize/accessibility lane.

Largest UI/model files at baseline:

| File | Lines |
|---|---:|
| `StudioAppModel.swift` | 4,563 |
| `StudioBootProfilesView.swift` | 2,249 |
| `StudioService.swift` | 2,197 |
| `InProcessStudioService.swift` | 1,390 |
| `StudioImageLibraryView.swift` | 1,356 |
| `StudioModels.swift` | 1,154 |
| `StudioDesignSystem.swift` | 1,009 |
| `StudioNativeSettingsView.swift` | 942 |
| `StudioImageLocationsSheet.swift` | 898 |

The first lexical interaction census found roughly 390 occurrences of buttons, toggles, pickers, menus, links, text fields, disclosure groups, sheets, dialogs, shortcuts, and related interaction modifiers. This count is an inventory signal, not the final ledger: container modifiers and repeated dynamic controls require semantic review.

## Baseline contract gaps

1. `ClientSession` has no daemon service-instance/publication-generation run identity, so concurrent deployments cannot be grouped safely without a small versioned contract addition.
2. Two visible cancel buttons contain literal empty closures:
   - `StudioISOFoldersSheet.swift` — “Keep Editing”;
   - `StudioNativeSettingsView.swift` — helper-removal “Cancel”.
3. Appearance Settings describes the current system appearance but does not persist and apply System/Light/Dark policy across all scenes.
4. The main global command rail is a custom floating glass capsule over page content rather than native window toolbar chrome.
5. The sidebar labels the deployment destination “Devices & Sessions” and places Overview under Prepare; Pass 09 IA requires Home / Prepare / Deploy / Observe and “Deployments & Clients”.
6. Availability is often represented by a Boolean alone. Disabled controls do not consistently expose one typed reason to help text, accessibility, menus, and tests.
7. Dynamic controls have uneven stable accessibility identifiers; the final ledger cannot be proven until identity is centralized.

## Baseline build

Command class: native Xcode Debug build, macOS destination, isolated DerivedData, code-signing disabled for the build-only capture.

Result: **BUILD SUCCEEDED**.

App bundle:

`/Users/terry/Documents/PXE-Evidence/2026-08-30/pass09-native-ui-20260830T030718Z/baseline-derived/Build/Products/Debug/PXE Studio.app`

## Baseline visual captures

Evidence directory:

`/Users/terry/Documents/PXE-Evidence/2026-08-30/pass09-native-ui-20260830T030718Z/baseline/screenshots`

| Capture | Size/policy | Observation |
|---|---|---|
| `overview-1420x880-system.png` | default, system appearance | Oversized identity/hero, rounded metric-card dashboard, floating glass command capsule, excess dead space. |
| `overview-1420x880-light.png` | attempted process-level Light override | Window still rendered dark; this is not accepted Light evidence and motivates a real app appearance policy. |
| `overview-900x620-system.png` | supported minimum | Inspector stays hidden, but sidebar identity is oversized and the floating command capsule consumes/obscures scarce top workspace. |

The captures demonstrate the handover’s anti-slop failures. They do not prove controls, daemon operations, accessibility, or responsive state transitions.

## Baseline XCUI result

Result bundle:

`/Users/terry/Documents/PXE-Evidence/2026-08-30/pass09-native-ui-20260830T030718Z/baseline-minimum-window.xcresult`

Requested test:

`PXEStudioUITests/ProductionLaunchUITests/testMinimumWindowLayoutAcrossDestinations`

Outcome: **BLOCKED before test execution**. `PXEStudioUITests-Runner` timed out while enabling macOS automation mode. The XCResult is retained as exact evidence of the blocker; it is not a test failure in product behavior and is not a pass. The final qualification lane must retry after automation permission/tool state is available and report any remaining blocker exactly.

## Preserved protections

The baseline already contains defensive layout work that Pass 09 must preserve or replace only with proof:

- 900×620 minimum outer window;
- 1,020-point detail-column inspector breakpoint;
- 24-point hysteresis;
- deferred MainActor inspector reconciliation;
- stable/latched inspector content topology;
- fixed 310-point inspector width;
- top-control reservation;
- standalone image-location window workaround.

These mechanisms are product reliability constraints, not styling details.
