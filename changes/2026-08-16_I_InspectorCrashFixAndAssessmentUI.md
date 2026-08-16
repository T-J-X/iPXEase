# Change Phase I — Inspector layout-loop crash fix + on-device assessment surfacing

- Commits: `d67eca2` (crash fix), `d3cc7dd` (float16 universal-build fix),
  `7bd025e` (assessment persistence + UI), `c456531` (project regeneration, prior)
- Date: 2026-08-16
- Program: PXEase in-app architecture (design 13c/13d)
- Preceded by: phase H (Gemma seam + tokenizer conformance)

## The crash (operator report: "force closed when I clicked the ISO tab")

Crash report `PXE Studio-2026-08-16-195228.ips` (also 18:38/18:50, same
signature): `SIGABRT` with

```
NSGenericException: 'The window has been marked as needing another Update
Constraints in Window pass, but it has already had more Update Constraints
in Window passes than there are views in the window.'
```

Mechanism, confirmed from the code:

1. `StudioRootView` derived the `.inspector(isPresented:)` binding live from
   `model.isInspectorVisibleInWorkspace` (intent × fit × content availability),
   and `onGeometryChange`'s action wrote `model.inspectorFitsCurrentWindow`
   **synchronously during the layout pass**.
2. The Image Library page is the only destination whose layout reads that
   value back (grid column count 3↔4, header trailing reservation), so a tab
   click starts a feedback cycle: fit flips → reservation/columns change →
   geometry changes → fit re-evaluates…
3. Presenting the inspector steals ~310pt from the detail column. On a
   ~1280pt window (detail ≈ 1028) that drop crosses the fit threshold even
   with the 24pt hysteresis margin — the presentation flips present/dismiss
   across passes and AppKit aborts the constraint loop.

The previous mitigation (hysteresis in `StudioWorkspaceLayoutPolicy`) could
never cover a 310pt steal; it only handled the width-boundary case.

### Fix (`d67eca2`)

- The presentation binding now reads a **deferred mirror** (`@State
  inspectorPresentedInWorkspace`) that only ever changes on a coalesced
  MainActor tick — never inside a layout pass or the transaction that
  started with the tab click.
- All writes to `inspectorFitsCurrentWindow` also move into that deferred
  reconcile, so layout never re-enters itself through observable state.
- A forced dismissal (width no longer fits) **latches** by clearing the
  persisted `isInspectorPresented` intent — otherwise the freed width
  immediately re-presents and the two states oscillate forever.
- Reconcile triggers: geometry change, sidebar visibility, destination,
  `isInspectorPresented`, content availability, and on appear.

## Universal-build break (found by the audit build)

`GemmaEvidenceClassifier.argmax` used `Double(Float16(bitPattern:))`. The
beta toolchain has **no `Double(Float16)` initializer on the x86_64 slice**,
so any universal build failed. Only arm64 had ever been built
(`ARCHS=arm64` in the installer script; this Mac is Apple Silicon), so the
break was silent. Replaced with an arch-independent IEEE 754 half-precision
bit decoder (`halfPrecisionBitsToDouble`, ldexp-based). Verified: the app
now builds clean for arm64 **and** x86_64.

## On-device assessment now persists and surfaces (`7bd025e`)

The verdict was ephemeral: `enrichWithGemma` merged it at admission, then
the record was persisted without it — the app could never show where the
model had contributed.

- New `PXECore.GemmaAssessmentSummary` — bounded, presentation-only
  projection built exclusively by the host merge engine: suggested
  family/architecture (only when the model actually filled them),
  bootFramework, deploymentStyle, post-validation confidence, the
  host-computed `requiresUserReview`, the exact `filledFields` list, and a
  payload-identity prefix for traceability.
- `GemmaVerdictEnrichment.apply` now tracks which fields it filled and
  attaches the summary; `ManagedLibrary` passes the model identity through
  (fresh and cache-hit paths).
- `ISOClassification` (PXEServiceKit) and `BootImage` (PXECore snapshot
  DTO) carry it with decode tolerances — legacy catalog rows decode nil,
  no migration.
- The Image Library inspector renders an **"On-device assessment"** block
  with an explicit **AI-suggested** badge and a "needs review" notice when
  `requiresUserReview` is set. It never implies readiness or publication
  authority.

## Also

- Removed tracked `Sources/PXECore/DomainModels.swift.orig` (stale backup
  sitting in the sources; not in the build).
- Audit sweep: no force-unwraps in the app layer; all `[0]` indexing in
  PXEServiceKit is guard-bounded; the `try!` factories are deterministic
  constant initializers (noted, left as-is).

## Verification

- App builds Release for arm64 + x86_64 (previously arm64-only would mask
  the float16 break).
- Gemma suites: 35/35. Catalog/mounted-classification regression: 75/75.
- Full suite: only the documented pre-existing failures remain
  (ProductionComposition*, HelperLifecycleTests, MiniTFTP known issue,
  LocalHelperPackaging, QualificationCaptureLaunch).

## Human gate / follow-ups

1. Install the next build; clicking the Image Library tab must no longer
   abort, including on ~1280pt windows with the inspector previously
   toggled on (the persisted intent is now latched off when it cannot fit —
   widen the window and use the dock button to re-present).
2. The alert/sheet SIGSEGV family (crash reports 16:05/16:34, SwiftUI
   AppKitDialogBridge during NSAlert sheet close) is a separate pre-existing
   beta issue; not addressed here — reproduce and capture before chasing.
