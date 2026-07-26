# PXE Studio visual and interaction audit

Date: 2026-07-26  
Scope: the shipping SwiftUI shell in `Sources/PXEStudioApp`, its local/production service facades, onboarding, Settings, menu-bar extra, and the eight supplied baseline screens.

## Evidence and limits

The supplied eight-screen baseline is the visual reference. A fresh inert Debug capture was accepted at `/Users/terry/Documents/PXE-ui-artifacts-20260726/before/01-overview-offline-current.png`; the remaining supplied screen captures are at `/Users/terry/Documents/PXE-shared-context-20260726/visual-baseline`. Pointer automation was not available for the running native app, so source inspection—not screenshots alone—was used to verify selection, commands, disabled states, VoiceOver metadata, and responsive code paths. Final captures are stored outside the repository under `/Users/terry/Documents/PXE-ui-artifacts-20260726/after`.

This audit does not claim WCAG conformance, VoiceOver certification, real network behavior, or end-to-end PXE success. It evaluates the native application UI and uses the local adapter only; no helper was installed and no listener was started.

## Implementation truth map

| Surface | Production data/action | Local Debug behavior | Honest limitation |
|---|---|---|---|
| Server lifecycle | Authenticated helper snapshots and explicit start/stop | Delayed in-memory state transitions; never binds a port | Debug is labelled Local Preview |
| Images | Helper-owned catalog, import, remove | Three fixtures plus filename-based import simulation | Download, folder, category, and bulk mutation contracts do not exist |
| Profiles | Helper snapshot | In-memory reorder/default/enable | Production editing is disabled and explained |
| Sessions | Helper session snapshot and events | Two deterministic completed/active fixtures | Per-device rate can be unavailable |
| Services | Phase/configuration adapted from the helper | Derived service states | Fine-grained binding/traffic/last-check evidence is not in the current DTO |
| Activity | App-local lifecycle/import/diagnostic events | Fixture and simulated events | Persistent, streaming, export-file, service/session taxonomy is not available |
| Diagnostics | Helper diagnostic reports | Deterministic safe checks | Only remediation exposed by the helper is actionable |
| Settings | Interface/configuration, helper registration, menu extra | Local app settings | Updates, downloads, recipes, telemetry, and verbose logging are future contracts |

`StudioSnapshot.demo` is production-compiled presentation fixture data but is selected only by the local Debug facade. `ProductionStudioService` adapts `PXECore.ServiceSnapshot`; it does not fabricate downloads, transfer rate, profile persistence, or recipe management.

## Cross-product findings

### Strengths

- The information architecture matches an operator’s mental model: prepare images and profiles, observe clients and services, then diagnose.
- Graphite, cyan, indigo, and monospaced technical values create a recognizable control-room identity.
- Safety language accurately explains proxyDHCP and explicit helper/service activation.
- Native SwiftUI controls, system symbols, confirmation dialogs, file import, drag and drop, Settings, menu commands, and a menu-bar extra are already present.

### Structural risks

- The always-visible third column consumes roughly a quarter of the window even when no selection needs inspection.
- Most content is placed on large translucent rounded cards, reducing hierarchy and making the app read like a dashboard rather than a Mac utility.
- Large headers, icon tiles, padding, radii, and empty card heights reduce useful information density.
- Hand-built row layouts behave like tables visually but do not provide native sorting, selection, keyboard navigation, or column semantics.
- Narrow-window behavior relies primarily on the split view; several internal horizontal layouts have fixed widths and can clip before columns collapse.

### Accessibility risks

- Many controls have labels and combined accessibility elements, but disabled controls often lack an accessible explanation.
- Continuous live-dot animation is decorative and unnecessary; it already respects Reduce Motion but should not animate indefinitely at idle.
- Selection relies on a tinted fill or border in several places; stronger non-colour treatment and native selection semantics are needed.
- Increase Contrast and Reduce Transparency are partially handled in card backgrounds, not consistently across selection, overlays, or all structural surfaces.
- Full Keyboard Access cannot be inferred from screenshots; it needs keyboard walkthroughs after native tables/lists and commands are in place.

## Screen review

### 1. Overview — needs structural polish

- User objective: determine whether the server is safe to start and whether clients/transfers need attention.
- Primary action: Start or Stop Server after preflight.
- Strengths: phase, ready images, active clients, throughput, storage, sessions, activity, and a clear safety message are visible.
- Hierarchy/density: the decorative hero and topology dominate while blockers and preflight are secondary; four metric cards and two large cards consume excessive height.
- Interaction/native fidelity: Start is duplicated in hero, toolbar, and inspector. Recent activity links correctly, but the offline topology implies more information than it contains.
- Accessibility/responsive: chart and constellation have accessible summaries; fixed 390/340-point regions are fragile near minimum width.
- Missing states: explicit preflight blocker, starting progress, degraded impact, empty activity, and recovery affordances.
- Correction/risk: replace the hero with a compact operational status group, surface the highest-priority diagnostic, collapse topology when idle/narrow, and use adaptive content. Low UI-only risk.

### 2. Image Library — strong base, weak native selection

- User objective: find, inspect, import, and safely remove boot media.
- Primary action: Import ISO.
- Strengths: grid/list modes, search, drag-and-drop, status, firmware, checksum, inspector, context menu, and destructive confirmation exist.
- Hierarchy/density: cards use a large decorative artwork band; list mode is a manually aligned row stack.
- Interaction/native fidelity: only single selection is modeled; Command/Shift semantics, sorting, filters, and bulk-action presentation are absent.
- Accessibility/responsive: cards expose selection but the list lacks native table semantics; fixed columns can clip.
- Missing states: multiple selection, empty filtered scopes, failed operation detail, integrity/provenance explanation, and disabled future-action reasons.
- Correction/risk: add a native Table with a `Set<UUID>` selection, search/filter/sort shell, responsive grid, bulk summary, and selection-driven inspector. Medium risk because backend remove remains single-item.

### 3. Boot Profiles — useful preview, ambiguous controls

- User objective: understand the client menu order/default and confirm compatible ready images.
- Primary action: choose/default/enable a profile where persistence is supported.
- Strengths: client preview is distinctive and updates from model state; production limitations are disclosed.
- Hierarchy/density: each row is a large card; separate chevrons, toggle, and overflow create a dense control cluster.
- Interaction/native fidelity: no row selection or inspector; drag reorder is absent; Create Profile from ISO implies creation when it only opens import.
- Accessibility/responsive: labels exist, but icon-only reorder controls depend on help text; fixed preview width crowds compact layouts.
- Missing states: no profiles, invalid/not-ready image, firmware mismatch, selected-profile detail.
- Correction/risk: use a compact selectable list with drag affordance only in editable preview mode, context menu commands, explicit validation, and adaptive preview placement. Medium risk; production edits remain disabled.

### 4. Devices & Sessions — table-shaped but not a Table

- User objective: identify a client’s current stage, result, and evidence.
- Primary action: select a session to inspect its timeline.
- Strengths: search/filter, stages, progress, rates, selection, and a session inspector exist.
- Hierarchy/density: layout is already compact, but the row omits several model fields requested by operators.
- Interaction/native fidelity: a button-based row stack lacks native column sorting and keyboard table behavior.
- Accessibility/responsive: combined row labels help VoiceOver; fixed column widths clip at narrow sizes.
- Missing states: explicit offline versus empty distinction, failed-boot recovery, elapsed/last-seen/result columns, copyable evidence.
- Correction/risk: adopt native Table selection, add context copy actions and a useful offline/empty state, keep timeline in the inspector. Low-to-medium risk.

### 5. Network & Services — clear safety copy, incomplete dependency chain

- User objective: verify the correct interface and see which dependency blocks a client boot.
- Primary action: configure while offline, run preflight, then Start.
- Strengths: interface, address, HTTP port, proxy-only safety, service endpoints, and preflight are visible.
- Hierarchy/density: top cards and service cards distribute related information too widely.
- Interaction/native fidelity: configuration controls are conventional, but disabled proxy mode lacks an inline explanation.
- Accessibility/responsive: service cards combine labels; adaptive grids help. The service dependency order is not represented.
- Missing states: iPXE/client stages, binding/traffic/last-check evidence, impact, remediation, degraded dependency.
- Correction/risk: show a compact ordered dependency list with state, endpoint, impact, and known evidence. Missing DTO fields must read “Not reported,” not fixture values. Low UI risk.

### 6. Activity — readable but too static

- User objective: search/copy the evidence needed to understand recent changes.
- Primary action: filter/search and copy a report.
- Strengths: readable rows, severity labels, timestamps, selection-free copy action.
- Hierarchy/density: large container card and generous row spacing reduce log density.
- Interaction/native fidelity: no pause/live state, auto-scroll policy, row selection, context copy, or true export.
- Accessibility/responsive: text selection works; filters are generic and timestamps use relative runtime data in overview.
- Missing states: paused, live, service/session filters, selected event detail, failed export.
- Correction/risk: add compact timeline rows, explicit “Snapshot” state, per-event copy/context menu, and deterministic absolute fixture time. Low risk.

### 7. Diagnostics — good remediation, wrong prioritization primitive

- User objective: clear blockers safely before server start.
- Primary action: Run All Checks, then perform the safe remediation supplied by the helper.
- Strengths: summary, progress, status symbols, detail, remediation, privacy disclosure, and helper action exist.
- Hierarchy/density: a card grid makes reading order spatial rather than severity-driven.
- Interaction/native fidelity: no copy per check or export report; remedial actions are limited to helper approval.
- Accessibility/responsive: progress has an accessible value; severity is not colour-only. Grid ordering must be deterministic.
- Missing states: explicit Blocking/Degraded/Advisory/Passed sections and recovery after a command error.
- Correction/risk: sort and group into a compact severity-ordered list, add copy actions, retain only supported remediation. Low risk.

### 8. Settings — native but incomplete taxonomy

- User objective: manage persistent app preferences and understand unavailable future capabilities.
- Primary action: configure interface/helper and menu-bar behavior.
- Strengths: conventional Settings scene and grouped Forms; risky helper removal is explicit.
- Hierarchy/density: four toolbar tabs do not cover the planned settings taxonomy; network binding appears both here and operational Network screen.
- Interaction/native fidelity: disabled update and telemetry controls look inert without adjacent rationale; primary operations correctly remain outside Settings.
- Accessibility/responsive: native controls provide solid semantics; fixed 620×510 frame can constrain longer localized copy.
- Missing states: Storage, Downloads, Recipe Packs, Security, Appearance, About/Licences, and explicit future-contract sections.
- Correction/risk: use a native selectable settings sidebar with conventional groups, keep operational status read-only, explain unavailable contracts, and allow the window to resize. Low UI risk.

### Onboarding, menu bar, confirmations, and commands — generally healthy

- Onboarding accurately separates storage, network, helper approval, and explicit start; its 780×610 fixed sheet and oversized welcome art should compress for smaller windows and larger text.
- The menu-bar extra preserves service semantics and exposes Start/Stop, Open, and Quit. It should expose Diagnostics when degraded.
- Stop/Quit/remove confirmations state consequences. AppKit modal alerts are justified for termination coordination but normal in-window commands should prefer SwiftUI dialogs.
- Import, Start/Stop, and Diagnostics shortcuts exist. View/inspector commands and direct navigation shortcuts are missing.

## Prioritized corrections

1. Make the inspector optional, persistent, resizable, and reachable from toolbar/View menu/keyboard.
2. Establish semantic tokens for typography, spacing, radii, surfaces, status, motion, and accessibility variants.
3. Replace hand-built table lookalikes with native Table/List selection where the deployment target supports it.
4. Reduce headers, cards, empty regions, and decorative topology; promote blockers and active work.
5. Add deterministic local visual fixture states without changing backend contracts.
6. Complete keyboard, VoiceOver, Reduce Motion/Transparency, Increase Contrast, and responsive walkthroughs.

## Post-implementation verification

The UI-only correction pass implements the prioritized structural work without changing helper, daemon, XPC, or package contracts. The shipping shell now uses a two-column `NavigationSplitView` with a native optional inspector; Overview is readiness-first; image selection is set-based; Devices uses a native `Table`; Diagnostics is severity-ordered; Activity is a compact searchable timeline; Network presents an ordered dependency chain; and Settings uses a conventional selectable sidebar.

The accepted external evidence set is `/Users/terry/Documents/PXE-ui-artifacts-20260726/after`. It contains 28 deterministic captures covering server phases, library states and selection cardinality, active/failed operations, device states, diagnostics outcomes, three viewport classes, light/dark appearance, Reduce Transparency, Increase Contrast, Settings, and onboarding. The filenames form the fixture manifest; capture environments and acceptance rules remain documented in the visual-regression playbook.

Verification was limited to the inert local adapter. No privileged helper was installed or registered, no listener was started, and no network behavior was exercised. Keyboard semantics were verified through native `List`/`Table` selection and menu commands; accessibility metadata and system appearance hooks were source-reviewed; Reduce Transparency, Increase Contrast, light mode, dark mode, and responsive layouts were visually captured. A physical VoiceOver, Accessibility Inspector, localization, and production-helper walkthrough remains release validation rather than a claim of this audit.

Capabilities that still require backend contracts are intentionally disabled or labelled as unavailable: bulk image mutation, persisted production profile editing, download management, recipe-pack management, update delivery, crash-report transport, verbose service logging, per-dependency last-check telemetry, and complete per-client transfer evidence.
