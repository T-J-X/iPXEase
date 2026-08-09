# S12 native Control Room operational slice — 2026-07-29

## Result

S12 is `RESPONSIVE_OPERATIONAL_UI_PASSED_VISUAL_SELECTION_BLOCKED`.

The production SwiftUI application now presents daemon, preflight, feature-load,
and mutation state without collapsing unrelated work into one global busy flag.
The local package, generated Xcode project, UI-test compilation, unsigned app
build, contrast checks, and production-fixture guard pass.

This is not the final visual-selection claim. A live production-composition audit
has now exercised the disconnected/empty workspace, onboarding, Image Library,
and ISO-folder management at wide and half-width window sizes. The responsive
continuation stays within the established design system rather than selecting a
new visual language. Exactly three grounded whole-screen concepts and Terry's
selection remain required before a future visual-language replacement.

In this continuation slice, the dark-mode workspace background now uses explicit
`#090C14`/`#11161F` canvas values in the shared design system, bringing the
documented S12 palette baseline closer to current production composition.

## Truthful state and command handling

- Every daemon process publishes an instance identifier. The app accepts a
  revision reset only from a genuinely new instance and retains a bounded set of
  retired identifiers so a late snapshot from an old process cannot overwrite
  current truth.
- Feature listings use typed loading, success, stale, empty, and failed states.
  Lower revisions and older same-revision observations cannot roll visible state
  back.
- Operations use feature domains and per-target keys. Operations in unrelated
  domains remain interactive; aggregate revision domains serialize commands that
  would otherwise race one optimistic revision.
- The Operations center separates durable daemon catalog operations, import jobs,
  background downloads, and launch-scoped app requests. Retryability,
  correlation identifiers, progress, retained failures, and launch-only history
  are labeled explicitly.

## Preflight, onboarding, and recovery

- Server Start requires a connected current daemon snapshot, enabled helper,
  complete wiring, and passed diagnostics for the exact current configuration.
  Start remains blocked while diagnostics are running, stale, failed, or warning.
- Diagnostic request failures leave Running, retain a visible failed result, and
  require attention. Refreshing a non-privileged composition no longer marks the
  daemon disconnected merely because no helper is present.
- Router safety uses a stable diagnostic identifier rather than presentation
  text.
- Onboarding is a resumable nine-step workflow. Postponing retains the current
  step, profile creation is single-flight across the profile revision domain, and
  the storage step requires current library diagnostic evidence rather than a
  hard-coded path.
- Cached download, recipe-pack, source, and taxonomy listings expose stale and
  failure states while retaining last-known data.

## Accessibility and production composition

- Semantic status and action colors replace raw system status colors in the
  changed surfaces.
- Automated color checks cover light, dark, and Increase Contrast variants.
  Body text meets 4.5:1, symbols/control boundaries meet 3:1, and the prominent
  primary-action fill supports a white label at 4.5:1.
- UI automation covers production-only launch, onboarding accessibility and
  resume, all primary routes, the Operations surface, one-scroller onboarding,
  minimum-window inspector suppression, and ISO-folder management. The complete
  UI-test target compiles. macOS Automation Mode is now authorized on the local
  host, and the focused production-composition navigation, empty-Devices, main
  window reuse, and inspector-policy regressions pass at runtime. The complete
  runtime UI matrix remains open.
- The unsigned production app passes
  `Scripts/verify-production-app-content.sh`; no visual-harness or fixture
  records are present in the built application.

## Test evidence

The complete Swift package run passed on 2026-08-09:

| Test target | Passed |
|---|---:|
| `PXEStudioIntegrationTests` | 18 |
| `PXEStudioAppTests` | 127 |
| `PXEServiceKitTests` | 347 |
| `PXECoreTests` | 73 |
| **Total** | **565** |

Focused regressions cover:

- daemon restart revision reset and late retired-epoch rejection;
- stale and out-of-order feature responses;
- same-target and aggregate-domain command admission;
- failed diagnostics, diagnostic/start overlap, and non-privileged composition;
- current-configuration preflight and helper-only false-positive prevention;
- semantic palette and prominent-action contrast.

`git diff --check` passes.

The 2026-08-09 macOS 27 crash reproduction, correction, truthful failed-attempt
ledger, and focused runtime evidence are recorded in
[`MACOS_27_NAVIGATION_STABILITY_2026-08-09.md`](MACOS_27_NAVIGATION_STABILITY_2026-08-09.md).

## Generated project and unsigned app evidence

The generated project hash is:

```text
PXEStudio.xcodeproj/project.pbxproj
SHA-256: 9739c4bcd31a42be4ca09d44d9fc1b7c6f532f49f812cb4cdc72be868c7c8a7e
```

The Xcode 27 beta 3 `PXE Studio` scheme passed `build-for-testing` for
`platform=macOS,arch=arm64` with code signing disabled. The retained product is:

```text
.build/xcode-check/Build/Products/Debug/PXE Studio.app
```

`build-for-testing` evidence (including `PXEStudioUITests`) is retained at:

```text
/Users/terry/Documents/PXE-Evidence/2026-07-30/goalmode/pxe-ui-buildfortest-arm64-20260730T2345Z.log
/Users/terry/Documents/PXE-Evidence/2026-07-31/goalmode/pxe-ui-buildfortest-arm64-20260731T0005Z.log
```

## Remaining S12 acceptance

The 2026-08-02 responsive continuation also records these local live captures:

- `.build/ui-audit-20260802/14-onboarding-storage-final.png`;
- `.build/ui-audit-20260802/15-image-library-final.png`;
- `.build/ui-audit-20260802/16-iso-folders-sheet-final.png`;
- `.build/ui-audit-20260802/18-image-library-half-width-final.png`;
- `.build/ui-audit-20260802/19-overview-half-width-final.png`.

They verify fixed onboarding chrome around one scroll viewport, dedicated ISO
folder management, selection-aware inspector removal, and a non-overlapping
half-width Overview. They are local audit evidence under the ignored `.build`
tree, not a claim that the remaining accessibility/performance matrix passed.

The following gates are still open:

1. capture populated/connected production states at 900×620, 1440×900, and full
   screen, supplementing the current disconnected/empty wide and half-width set;
2. finish same-viewport comparison across every primary route;
3. before changing the visual language, produce exactly three grounded
   whole-screen concepts and obtain Terry's
   selection;
4. implement only the selected visual language, then perform same-viewport
   side-by-side mismatch review;
5. run UI automation, keyboard traversal, VoiceOver, light/dark, Increase
   Contrast, Reduce Transparency, Reduce Motion, Differentiate Without Color,
   largest text, localization, resize, and large-data checks on the live app;
6. record SwiftUI, Time Profiler, and Hangs and Hitches evidence.

Until those steps pass, S12 must not be reported as complete.
