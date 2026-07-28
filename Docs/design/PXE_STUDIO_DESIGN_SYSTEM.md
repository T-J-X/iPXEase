# PXE Studio design system

PXE Studio is a native Mac control room: compact, technical, vibrant, and explicit about safety. The selected **Vibrant Cosmic Control Room** direction blends the strongest parts of visual concepts 3, 4, and 5: graphite and near-black navy provide the working canvas; dark indigo glass defines navigation and transient chrome; violet and cyan light live mainly at the perimeter; monospaced type is reserved for machine-readable values.

The centre of the workspace must remain visually calm. The product should feel luminous because surfaces have depth and edge light, not because the whole window is blue. A useful composition target is 65% neutral graphite/navy, 25% restrained peripheral cosmic colour, and 10% semantic or interactive accent.

## North-star composition

- Use a native labelled sidebar, a compact 52-point toolbar, a dense operational workspace, and a selection-driven inspector.
- Keep one global server action. Never repeat Start/Stop in the sidebar, page body, and inspector.
- Put the boot-readiness path and blocking evidence ahead of decorative metrics.
- Prefer native tables, lists, disclosure groups, separators, and aligned evidence rows over a grid of dashboard cards.
- Let violet/cyan ambient bloom sit behind chrome and at window edges. Keep tables and long-form evidence on stable, low-chroma surfaces.
- Use concentric continuous corners: 14 points for an outer elevated surface, 10 for nested groups, and 7–8 for controls.
- Hide the inspector before collapsing the labelled sidebar at the 900×620 supported minimum.

## Appearance contract

The app follows the current macOS appearance on first launch and whenever **Use System Appearance** is enabled. Settings exposes a native toggle for that behaviour. Light and Dark choices remain disabled while the toggle is on; turning it off enables an explicit Light/Dark choice. Re-enabling it clears the app-level override immediately.

Do not persist the launch-time system colour scheme as if it were a user preference. Persist only the user’s override policy. Every surface must also respond to Increase Contrast, Differentiate Without Color, Reduce Transparency, and Reduce Motion.

### Colour tokens

Dark mode is deliberately cosmic but not OLED-black. Values are starting tokens to be validated against system materials and accessibility settings, not permission to replace semantic system colours everywhere.

| Token | Dark reference | Intent |
|---|---:|---|
| `background.window` | `#090C14` | outer window and titlebar depth |
| `background.workspace` | `#11161F` | primary working canvas |
| `surface.panel` | `#181F2A` | stable content groups and tables |
| `surface.raised` | `#202936` | inspector, popover, selected elevated region |
| `surface.hover` | `#293647` | hover and keyboard-row emphasis |
| `text.primary` | `#F3F5F9` | primary labels and values |
| `text.secondary` | `#BDC5D2` | supporting content |
| `text.tertiary` | `#929CAD` | timestamps and low-priority metadata |
| `accent.label` | `#AA9CFF` | focus, selection label, small highlights |
| `accent.fill` | `#6553D6` | primary command and selected control |
| `network.cyan` | `#5AD5E7` | networking/live transport evidence |
| `status.success` | `#4DD488` | proved healthy/complete only |
| `status.warning` | `#FFB340` | degraded/action required |
| `status.error` | `#FF6B63` | failed/destructive impact |

Ambient dark-mode light is limited to a soft violet bloom around 14% opacity near the upper leading edge, cyan around 10% near the lower trailing edge, and optional rose around 5% in a small corner. These are background atmosphere, never content fills or borders.

Light mode uses the same hue relationships on warm-neutral system backgrounds. It must not become a pale-blue theme. Prefer system window/control backgrounds, graphite text, very low-opacity violet/cyan edge atmosphere, and opaque grouped content whenever transparency would reduce legibility.

## Semantic tokens

### Type roles

| Role | SwiftUI role | Use |
|---|---|---|
| Window title | `.title2.weight(.semibold)` | one screen heading |
| Section title | `.headline` | major grouped section |
| Group title | `.callout.weight(.semibold)` | row group/card title |
| Body | `.callout` | primary explanatory copy |
| Secondary body | `.callout` + secondary | supporting copy |
| Caption/status | `.caption` / `.caption2` | metadata and status |
| Button/command | native control font | commands |
| Network data | `.callout.monospaced()` | IP, MAC, ports, interfaces |
| Logs/scripts | `.caption.monospaced()` | logs, hashes, scripts |
| Metrics | `.title3.monospacedDigit()` | counts, rates, storage |

### Spacing, sizing, and radii

- Spacing scale: 4, 8, 12, 16, 20, 24, 32 points.
- Page inset: 20 standard; 16 compact.
- Row height: 36–48 depending on secondary detail.
- Control/icon tile: 28–36; empty-state symbol: at most 32.
- Corner radii: 8 control, 10 group, 12 elevated, capsule only for status/compact controls.
- Inspector: 260 minimum, 300 ideal, 420 maximum; user-resizable and hideable.

### Surfaces

| Surface | Intent |
|---|---|
| Window | system window background plus restrained graphite tint in dark mode |
| Sidebar | native sidebar material; labels visible by default |
| Primary content | mostly flat/clear, with bounded content width |
| Grouped | opaque `controlBackgroundColor` at reduced transparency; subtle material otherwise |
| Elevated | sheets, inspectors, transient overlays only |
| Selection | native selection plus indigo leading/accent treatment |
| Hover/pressed | native control state; no bespoke animation required |
| Disabled | native disabled opacity plus adjacent explanation when capability is absent |
| Warning/critical | amber/rose tint with symbol, label, impact, and remediation |

Liquid Glass is limited to toolbar controls, sidebar/navigation structure, inspector chrome, selection affordances, and transient overlays on supported systems. Operational content is grouped, not individually glazed.

On macOS 27 and later use native SwiftUI/AppKit Liquid Glass APIs and regular glass. Avoid clear glass over dense or moving content. Let the system provide optical response, refraction, hover, focus, and accessibility adaptation; do not imitate glass with stacked gradients. Use a restrained indigo tint only for an important selected or primary interactive surface. On earlier systems, or with Reduce Transparency, fall back to semantic opaque backgrounds, a one-pixel separator, and normal native pressed/hover states.

Never place independent glass on every row or card. Adjacent glass controls that belong together should share a native container so their shapes and transitions read as one control family. Content tables, logs, scripts, destructive confirmations, and long evidence panels remain stable and opaque enough for sustained reading.

## Status language

Every status uses a visible label, SF Symbol, accessible text, and allowed-action rule. Colour is supplementary.

| Status | Symbol | Colour | Allowed actions |
|---|---|---|---|
| Offline | `circle` | secondary | configure, diagnose, start |
| Starting | `ellipsis.circle` | cyan | inspect progress; stop only if supported |
| Ready | `checkmark.seal.fill` | mint | select, publish where supported |
| Active | `dot.radiowaves.left.and.right` | mint | inspect, stop with consequences |
| Paused | `pause.circle.fill` | amber | resume/copy |
| Downloading | `arrow.down.circle.fill` | cyan | inspect/cancel only if backed |
| Verifying | `checkmark.shield.fill` | cyan | inspect |
| Extracting | `archivebox.fill` | cyan | inspect |
| Action Required | `exclamationmark.triangle.fill` | amber | inspect remediation |
| Experimental | `flask.fill` | indigo | learn more; opt in only when supported |
| Unsupported | `nosign` | rose | inspect reason/remove |
| Degraded | `exclamationmark.octagon.fill` | amber | diagnose/retry/stop |
| Failed | `xmark.octagon.fill` | rose | inspect evidence/retry/copy |
| Stopping | `stop.circle` | cyan | wait/cancel only if supported |

## Components

- `StudioPageHeader`: compact screen title and one-line purpose.
- `StudioGroup`: quiet bounded surface for related controls or readouts.
- `StudioStatusPill`: compact symbol + label; never colour-only.
- `StudioNotice`: severity, title, detail, and optional supported action.
- `StudioPropertyRow`: aligned label/value with optional monospaced value and copy selection.
- `StudioEmptyState`: symbol, objective-specific title, practical next step, optional real action.
- `StudioServerToggle`: single shared command presentation driven by the model.

## Interaction states

Use native buttons, lists, tables, focus rings, context menus, progress views, and disabled states. Selection must include native semantics or an explicit symbol/leading indicator. Loading replaces the command label with a progress indicator; success, warning, and error must become persistent readable state rather than a brief colour flash.

## Motion and accessibility

- Hover/press: native response only.
- Selection/expansion/inspector: 0.16–0.22 second ease; opacity when Reduce Motion is enabled.
- Startup/progress/transfer: animate only while work is active.
- Completion/warning/failure: one transition; never pulse indefinitely.
- Reduce Transparency: opaque system backgrounds and borders.
- Increase Contrast: stronger separators/borders and native selection.
- VoiceOver: group row identity and status; expose technical visualizations as concise summaries.
- Keyboard: direct navigation commands, focusable search, native selection, context/menu commands, Escape to dismiss, Return for default actions.

## Responsive behavior

- Minimum window: 900×620; sidebar may collapse, inspector hides first, multi-column sections stack, tables scroll horizontally only as a last resort.
- Compact laptop: labelled sidebar, hidden inspector by default when it would leave less than 620 points for content.
- Standard desktop: labelled sidebar + content + optional inspector.
- Ultrawide/full screen: content remains bounded around 1,200 points; cards and paragraphs do not stretch indefinitely.
- Boot preview moves below the profile list when horizontal space is constrained.
- Grids change column count adaptively; filters wrap or move into a menu.

## Reference products and research guardrails

The interaction benchmark is the restraint and information density of polished native Mac utilities such as Little Snitch, Transmit, Tower, TablePlus, Nova, Xcode, Pixelmator Pro, Raycast, and iStat Menus. PXE Studio borrows principles rather than copying a product skin: native hierarchy, excellent keyboard behaviour, dense evidence, clear selection, and selective visual delight.

Implementation decisions must stay aligned with Apple’s current guidance for [materials](https://developer.apple.com/design/human-interface-guidelines/materials), [Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass), [colour](https://developer.apple.com/design/human-interface-guidelines/color), [dark mode](https://developer.apple.com/design/human-interface-guidelines/dark-mode), [toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars), [sidebars](https://developer.apple.com/design/human-interface-guidelines/sidebars), [motion](https://developer.apple.com/design/human-interface-guidelines/motion), and [accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility). New visual APIs are adopted behind availability checks and must preserve the same information architecture on the project’s minimum supported macOS release.

## Visual rejection criteria

- The workspace reads as blue before it reads as graphite.
- The centre is so dark that table boundaries, focus, or secondary text disappear.
- Every section is a floating rounded card or every card uses glass.
- Large empty hero areas displace blockers, operations, or evidence.
- Ambient colour competes with semantic warning/error/success colour.
- A custom effect replaces native selection, focus rings, resizing, toolbar behaviour, or accessibility adaptation.
- Light mode is merely the dark palette inverted or washed in cyan.
