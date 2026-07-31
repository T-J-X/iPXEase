# S12 native Control Room operational slice — 2026-07-29

## Result

S12 is `OPERATIONAL_UI_PASSED_VISUAL_SELECTION_BLOCKED`.

The production SwiftUI application now presents daemon, preflight, feature-load,
and mutation state without collapsing unrelated work into one global busy flag.
The local package, generated Xcode project, UI-test compilation, unsigned app
build, contrast checks, and production-fixture guard pass.

This is not the final visual-selection claim. The Mac desktop is locked, so live
production-composition capture, interactive accessibility checks, and same-state
visual comparison could not be performed. Product Design requires live source
capture, exactly three grounded whole-screen concepts, and Terry's selection
before changing the visual language. Those gates remain deliberately unclaimed.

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
- UI automation covers production-only launch, onboarding accessibility,
  onboarding resume, all primary routes, and the Operations surface. The tests
  compile in the Xcode test bundle but were not executed against the locked
  desktop.
- The unsigned production app passes
  `Scripts/verify-production-app-content.sh`; no visual-harness or fixture
  records are present in the built application.

## Test evidence

The complete Swift package run passed:

| Test target | Passed |
|---|---:|
| `PXEStudioIntegrationTests` | 18 |
| `PXEStudioAppTests` | 69 |
| `PXEServiceKitTests` | 211 |
| `PXECoreTests` | 45 |
| **Total** | **343** |

Focused regressions cover:

- daemon restart revision reset and late retired-epoch rejection;
- stale and out-of-order feature responses;
- same-target and aggregate-domain command admission;
- failed diagnostics, diagnostic/start overlap, and non-privileged composition;
- current-configuration preflight and helper-only false-positive prevention;
- semantic palette and prominent-action contrast.

`git diff --check` passes.

## Generated project and unsigned app evidence

The generated project hash is:

```text
PXEStudio.xcodeproj/project.pbxproj
SHA-256: eb7d021d1f117aa19b2ab6eb8d2cf726359b520907a07c9b44628e3b34e21c57
```

The Xcode 27 beta 3 `PXE Studio` scheme passed `build-for-testing` for
`platform=macOS,arch=arm64` with code signing disabled. The retained product is:

```text
.build/xcode-s12-ui/Build/Products/Debug/PXE Studio.app
```

`build-for-testing` evidence (including `PXEStudioUITests`) is retained at:

```text
/Users/terry/Documents/PXE-Evidence/2026-07-30/goalmode/pxe-ui-buildfortest-arm64-20260730T2345Z.log
/Users/terry/Documents/PXE-Evidence/2026-07-31/goalmode/pxe-ui-buildfortest-arm64-20260731T0005Z.log
```

## Remaining S12 acceptance

The following gates are still open:

1. unlock the Mac and capture every production-composition route in real
   disconnected/empty and available states at the required viewports;
2. audit those captures against the existing design system;
3. produce exactly three grounded whole-screen concepts and obtain Terry's
   selection;
4. implement only the selected visual language, then perform same-viewport
   side-by-side mismatch review;
5. run UI automation, keyboard traversal, VoiceOver, light/dark, Increase
   Contrast, Reduce Transparency, Reduce Motion, Differentiate Without Color,
   largest text, localization, resize, and large-data checks on the live app;
6. record SwiftUI, Time Profiler, and Hangs and Hitches evidence.

Until those steps pass, S12 must not be reported as complete.
