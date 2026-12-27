---
name: ipxease-ui-polish
description: Pro-Utility macOS UI craft, anti-clipping layout architecture, 3-column maximum rule, and visual hierarchy for IPXease (Sources/PXEStudioApp). Use whenever refactoring or polishing IPXease SwiftUI views, toolbars, inspectors, or modal sheets.
---

# IPXease Pro-Utility UI Polish & Anti-Clipping Skill

Review `Sources/PXEStudioApp` as a professional native Mac utility. Preserve
the app's artwork, control identifiers and keyboard behavior. Check the
[available skills](../../../SKILLS.md) before relying on optional design or
SwiftUI references. Follow the [Mac acceptance checklist](../../../Docs/validation/CLOUD_NATIVE_HANDOFF_2026-12-26.md#mac-acceptance-checklist)
for installed evidence and authentic captures.

## 1. The 3-Column Maximum Rule (Eliminating 4-Column Squeeze)

`StudioRootView.swift` already provides a 3-column shell:
1. `StudioSidebar` (`230–300pt`)
2. `StudioDestinationHost` (center detail canvas)
3. `StudioStableInspectorColumn` (`310pt` right-hand inspector)

**CRITICAL RULE**: A destination view inside `StudioDestinationHost` MUST NEVER render its own persistent right-hand side column (`300–320pt`) simultaneously with `StudioStableInspectorColumn`.
- In `StudioBootProfilesView.swift`: Do not stack a `300pt` right column next to `profileList` while the workspace inspector is open. Consolidate `selectedProfileNextStep` and `bootMenuPreview` (`Preview` / `Published`) into `StudioStableInspectorColumn` (via segmented inspector tabs or contextual sections) or render `bootMenuPreview` in a collapsible bottom/popover drawer when the inspector is closed.
- In `StudioOverviewView.swift`: Use `ViewThatFits(in: .horizontal)` with realistic minimum widths (`>= 440pt` for setup guide, `>= 320pt` for boot menu summary) so they stack cleanly into a vertical flow whenever the Inspector reduces the available center canvas width.

## 2. Eliminating "Box-in-Box" `GroupBox` Clutter

- **Do not nest `GroupBox` inside `GroupBox`**.
- Reserve `StudioControlRoomGroupBoxStyle` (or subtle elevated cards) for top-level bounded modules only.
- Inside a module or inspector, separate logical groups with:
  - A `1pt` low-opacity hairline (`Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.06)`)
  - Tracked uppercase section headers (`11pt`, `.medium`, `.tracking(1.2)`, `.secondary`)
  - Consistent base-4/base-8 spacing (`StudioSpacing.xSmall = 4`, `small = 8`, `medium = 12`, `large = 16`, `xLarge = 20`, `page = 24`, `section = 32`).
- Replace stark white button slabs (`StudioPorcelainCommandButtonStyle`) on dark backgrounds with native `.glass` / `.glassProminent` or subtle semantic-tinted surfaces that respect Light, Dark, Increase Contrast, and Reduce Transparency.

## 3. Zero-Clipping & Fluid Responsive Rules

Every toolbar, command strip, row, and modal sheet must pass zero-clipping checks from `900×620` (minimum window) up to `1440×900+`:
1. **Command Strips & Filter Bars** (`StudioBootProfilesView`, `StudioImageLibraryView`, `StudioDevicesView`, `StudioDownloadsView`, `StudioDriverSourcesView`):
   - Wrap search fields + segmented filter pickers + action buttons in `ViewThatFits(in: .horizontal)` so narrow widths smoothly stack the search bar above or below the filter/action row instead of compressing or clipping button labels.
2. **Segmented Pickers & Status Pills**:
   - Keep segmented picker labels concise (1–2 words, e.g., `"Automatic"`, `"UEFI x64"`, `"BIOS"`, `"Preview"`, `"Published"`). Put verbose explanations in `.help(...)` or a secondary caption below the control.
   - Never apply a fixed `.frame(width:)` smaller than the intrinsic text width of a control. Use `.fixedSize(horizontal: true, vertical: false)` on compact status pills and `.fixedSize(horizontal: false, vertical: true)` on multi-line descriptions.
3. **Modal Sheets** (`StudioSetupAssistantView`, `StudioProfileEditor`, `StudioOverviewView.testBootSheet`, `StudioRecipeAuthoringView`, `StudioWindowsServicingView`, `StudioWindowsDriverArchiveExtractionView`):
   - Always provide explicit `.frame(minWidth: ..., idealWidth: ..., minHeight: ...)` with a scrollable content body and a pinned bottom action bar (`Cancel` on leading, primary action on trailing).
4. **Live Readiness vs. Historical Notes (`SW01`)**:
   - In `StudioBootProfilesView` and `StudioProfileEditor`, always compute readiness and blockers from the **current** `StudioOSImage.readiness` and live profile validation. Never display stale `customization.blockedReasons` captured before a same-ID image reinspection as an active blocker when the image is now `Ready`.

## 4. Accessibility & Contract Preservation

- Preserve all `StudioControlID` accessibility identifiers (`Tests/PXEStudioAppTests` and `Tests/PXEStudioUITests`).
- Keep `.accessibilityElement(children: .contain)` on container hosts (`workspace.detailHost`, compact details, Setup Assistant) so container IDs never overwrite child button or row identifiers.
- Retain editable `@State` and `@FocusState` across adaptive layout transitions by preferring a single view identity with adaptive layout containers over conditionally destroying/recreating editable text fields.
