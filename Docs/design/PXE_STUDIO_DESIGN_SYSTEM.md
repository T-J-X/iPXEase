# PXE Studio design system

PXE Studio is a native Mac control room: compact, technical, calm, and explicit about safety. Graphite supplies the foundation, cyan denotes networking/live data, indigo denotes primary commands, and monospaced type is reserved for machine-readable values.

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

Liquid Glass is limited to toolbar, sidebar structure, inspector controls, and transient overlays on supported systems. Operational content is grouped, not individually glazed.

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

