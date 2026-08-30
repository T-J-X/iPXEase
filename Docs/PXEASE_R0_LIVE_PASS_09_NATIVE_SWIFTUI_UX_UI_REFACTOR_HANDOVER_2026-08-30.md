# PXEase R0 live Pass 09 handover — complete native SwiftUI UX/UI refactor — 2026-08-30

**Disposition:** authoritative Pass 09 execution specification and starter
prompt. Pass 09 is a complete native macOS product refactor, not a styling
patch. It must leave every visible control functional, every state truthful,
and every accepted backend/security boundary intact.

**Product direction selected by Terry:** a professional 2027 SaaS-quality
native control room for preparing and monitoring PXE deployments, including
multiple concurrent client deployments on a selected wired interface connected
through a switch. It must feel designed by an experienced Apple-platform team,
not generated from generic dashboard components.

**Physical-client timing:** the real laptop is deliberately deferred. The
representative wired laptop and physical Secure Boot/client route move to Pass
14 against the immutable frozen candidate, immediately before Pass 15 soak.
Pass 09 must not wait for, simulate, or claim that physical result.

## 1. Authority and supersession

Read this document completely before changing source. For Pass 09 it has
precedence over older UI notes or the former Pass 09 physical-client route.

Authority order:

1. this handover;
2. `Docs/validation/PASS08_RESULT_2026-08-30.md`;
3. `CODEX_LUNA_R0_RUNBOOK_V13/PASS_04_TO_16_ROUTE.md`, revision 2026-08-30;
4. the accepted Q1/Q2 and Build 97 records named below;
5. current architecture, security, development, image-matrix, and limitation
   documents;
6. older UI/control-room documents as historical context only.

The former Pass 09 physical-client section in V10 is not deleted; it is now a
Pass 14 pre-soak input. The design-selection gate in
`Docs/validation/S12_NATIVE_CONTROL_ROOM_2026-07-29.md` is superseded because
Terry has selected the complete native 2027 control-room direction. Useful old
technical evidence remains historical, but old visual approval is not a reason
to retain the current amateur presentation.

## 2. Accepted predecessor state

### Immutable identities

- Selected source anchor before the current Pass 08 working-tree changes:
  `30c8eb7421c3d47d499bd18b1b2044b285e9a59e`.
- Current Pass 08 implementation commit observed at handover:
  `2770a7b9df1a52014277ece2d34e6bfa9f1409ae`
  (`Implement application updates`).
- Historical Build 95 Q1/Q2 package SHA-256:
  `48e33a588797dcd2b7e4dfabc9d52e08570139695f516e5ad919c3bba19b8899`.
- Installed Build 97 post-Q2 baseline package SHA-256:
  `c5639bffbc3852285bfbeb268286732db4e02d218785b5c1ca974a1cb4ae33c5`.
- Xcode: 27.0, build `27A5252f`.
- Swift driver: 1.168.6; Apple Swift 6.4
  (`swiftlang-6.4.0.33.1`, `clang-2100.3.33.1`).
- Package deployment floor: macOS 26; Swift tools 6.4; Swift language mode 6.

Build 95 remains Q1/Q2 live authority. Build 97 remains an installed
engineering baseline. Do not call a new source build either package and do not
rerun Q2 merely to obtain proof for this UI pass.

### Pass 08 result carried into the UI

- Exact schema-2 qualification records and reviewed campaigns can authorize
  fresh normal menu generations route by route.
- Capture, record acceptance, campaign acceptance, publication, expiry, and
  revocation are distinct states.
- Manual and Automated profiles are separate exact authorities.
- Recipe packs are canonical-signature verified, immutable, versioned,
  activatable, rollbackable, and exact-manifest bound.
- Gemma is advisory only in daemon and in-process compositions.
- Secure Boot remains `OPEN / fail-closed unsupported for production` because
  the exact 20 GiB virtual route did not reach the required graphical
  live/installer frame. The UI must never call it verified or supported.
- Full Ubuntu VM memory identity is always **20 GiB / 20,480 MiB**. The retained
  16 GiB experiment is non-authoritative history and must not become a default,
  fixture, label, or qualification claim.

### Working-tree preservation

During handover, the repository advanced from the selected anchor to Pass 08
commit `2770a7b9df1a52014277ece2d34e6bfa9f1409ae`; its source, tests, and Pass 08
validation records are the implementation baseline. The comprehensive Pass 09
handover and any later handover amendments may still be working-tree files, so
read `git status` before editing and preserve them. The following two tracked
Rust target outputs predated the Pass 08 work as unrelated user-owned changes,
are present in the current commit, and remain outside Pass 09. Do not modify,
revert, reformat, or delete them:

- `Tools/WinPEBootstrap/target/debug/.fingerprint/pxease-winpe-bootstrap-6aa2ffd92fd066b5/dep-test-bin-pxease-winpe-bootstrap`;
- `Tools/WinPEBootstrap/target/debug/deps/pxease_winpe_bootstrap-6aa2ffd92fd066b5`.

The recovered Pass 08 state passed `git diff --check` and the full
`swift test --no-parallel` lane with exit code 0 after the Mac restart.

## 3. Mission

Refactor the complete `PXEStudio.xcodeproj` application into a coherent native
macOS control room. This includes the main shell, every workspace, Settings,
onboarding, menu-bar extra, inspectors, operations/history, sheets, standalone
windows, alerts, confirmation dialogs, commands, context menus, loading/error
states, and all interaction transitions.

The outcome must satisfy all of the following simultaneously:

1. professional visual hierarchy and information density suitable for a 2027
   infrastructure SaaS product while remaining recognizably native macOS;
2. complete real behavior—every button, toggle, switch, picker, menu item,
   command, link, row action, and keyboard shortcut works or is truthfully
   disabled with a useful reason;
3. coherent System, Light, and Dark appearance choices;
4. excellent pointer, keyboard, VoiceOver, reduced-motion, reduced-transparency,
   and increased-contrast behavior;
5. polished, interruptible native animation without decorative motion noise;
6. responsive layouts from the minimum supported window through full screen,
   with no overlap, clipping, hidden controls, or buttons rendered underneath
   other buttons or chrome;
7. a first-class monitor for multiple concurrent deployment sessions on the
   selected switch-facing wired interface;
8. measured launch, update, scrolling, resizing, and animation performance;
9. no weakening of helper ownership, publication admission, recipe trust,
   Secure Boot truth, Gemma isolation, or the protected Windows SMB sequence.

## 4. Non-negotiable trust invariants

The UI is a presentation and command client. It is never a second authority.

| Boundary | Pass 09 invariant |
| --- | --- |
| Qualification | The UI displays exact helper-authoritative Captured, Record Accepted, Campaign Accepted, Published, Expired, and Revoked states. It cannot infer acceptance from a successful capture or make a route available by changing local presentation state. |
| Publication | Start and menu presentation use only the exact active immutable generation and its sealed route admissions. Cached cards, desired profiles, or optimistic local edits never impersonate Active truth. |
| Manual/Automated | A Manual result never enables Automated and one answer-bundle digest never enables another. Labels and enabled states must preserve that distinction. |
| Recipe trust | Suggested, bundled, installed, verified, active, previous, and invalid recipe states remain separate. Activation/rollback/removal use real revisioned service commands. |
| Secure Boot | Ordinary UEFI is not Secure Boot. Until the exact physical/frozen route passes, show Secure Boot as unavailable or action required with the retained reason; never green, verified, or supported. |
| Gemma | Model output is explicitly marked advisory. It cannot set Ready, accept evidence/campaigns, activate recipes, publish, or change deterministic session facts. |
| Windows SMB | Preserve credential creation, immutable read-only image binding, native SMB lease, ACL/share, broker, app-attributed mount/read, publication, launch, revoke-before-cleanup, and exact Stop order. UI concurrency must not reorder it. |
| Helper ownership | Management-owner checks, connection freshness, authorization, and optimistic revisions are revalidated at the command boundary. A delayed sheet or picker cannot rely on stale authority. |
| Telemetry | Unavailable is not zero, stale is not live, helper readiness is not preflight, and local service health is not client success. Color is never the only distinction. |
| Destructive work | Removal, revoke, release-access, cleanup, rollback, Stop, and Quit consequences remain explicit and command-bound. No broad cleanup or silent destructive shortcut. |

If a proposed UI simplification obscures one of these distinctions, reject the
simplification.

## 5. Product character: what “2027 SaaS” means here

PXEase should feel calm, exact, fast, and operationally trustworthy. Use space
and typography to establish hierarchy; use color and material sparingly to
communicate state and interactivity. Dense infrastructure information should be
scannable without becoming a wall of tiles.

### Required qualities

- Native macOS window, sidebar, toolbar, inspector, table, list, form, search,
  menu, popover, sheet, alert, and command semantics.
- A clear distinction between Prepare, Deploy, and Observe work.
- One obvious primary action per context, with related secondary actions close
  to the object they affect.
- Stable alignment, restrained semantic color, deliberate typography, and
  consistent spacing/radius rules.
- Progressive disclosure: summaries first; exact hashes, revisions, evidence,
  and advanced controls in inspectors/disclosure groups where appropriate.
- High information density when monitoring many clients, with sorting,
  filtering, selection, and detail rather than repeated oversized cards.
- Natural empty states and actionable failure states, not promotional filler.
- System-standard labels and SF Symbols whose meaning survives without color.

### Explicit anti-slop rules

Do not ship:

- generic “hero” headers with large dead space;
- a dashboard made of interchangeable rounded metric cards;
- random gradients, glows, neon outlines, blobs, or decorative mesh effects;
- glass on every card, row, panel, metric, or background;
- excessive pills for ordinary text or every status value;
- emoji as product icons;
- fake charts, fake live metrics, sample counts, placeholder devices, or mock
  deployments in production composition;
- unrelated corner radii, shadows, tints, or animation timings;
- giant icons beside sparse copy where a native list/table is clearer;
- hidden primary actions that appear only on hover;
- duplicated Start/Stop controls whose enabled state can disagree;
- custom controls that imitate a native Button, Toggle, Picker, Table, Form,
  Toolbar, or NavigationSplitView less successfully;
- words such as Healthy, Verified, Live, Supported, Secure, or Complete without
  the authoritative evidence required by the existing contracts.

## 6. Platform and architecture constraints

- Native SwiftUI is the default. Use AppKit only for a documented macOS
  integration or framework defect that SwiftUI cannot correctly express.
- Use Observation and structured concurrency with Swift 6 isolation. UI state
  and mutations that affect views remain `@MainActor`; expensive transforms,
  search, hashing, and trace parsing do not block the main actor.
- Use SF Symbols and Apple frameworks. No WebView, Electron, React, HTML/CSS,
  JavaScript UI, cross-platform shell, or third-party visual component system.
- Do not add a UI dependency merely to achieve styling, animation, charts, or
  state management. Any new package would require a separate supply-chain and
  license decision and is outside the default authorization.
- Keep `project.yml` as generated-project source authority. Regenerate
  `PXEStudio.xcodeproj` only when inputs require it and prove deterministic
  repeat generation.
- Existing service/XPC/domain contracts remain typed and versioned. A view must
  not decode helper persistence directly or reach into filesystem authority.
- AppKit bridges must be small, isolated, documented, and covered by a native
  behavior test where practical.
- No production UI may select fixture composition through an environment flag.

## 7. Information architecture

Use a native `NavigationSplitView` shell with a clear operational taxonomy.
Retain recognizable feature names where they are already user-facing, but
reorganize navigation and headings when it materially improves the workflow.

Recommended final hierarchy:

```text
Home
  Overview

Prepare
  Image Library
  Drivers
  Downloads
  Boot Profiles

Deploy
  Deployments & Clients
  Network & Services

Observe
  Activity
  Diagnostics

Bottom utility
  Settings
```

“Devices & Sessions” may become “Deployments & Clients” if the final copy is
used consistently in navigation, commands, help, tests, accessibility labels,
and documentation. Do not create two competing pages with the same data.

The global window toolbar should use native toolbar placements and contain only
cross-workspace actions:

- current wired interface/deployment context when it affects all operations;
- authoritative connection/service state;
- Start/Stop as one stateful command surface;
- Operations/history;
- inspector toggle when the selected workspace has detail;
- native search only where the current destination supports it.

Replace the current floating overlay action dock if a native toolbar can
provide the behavior. No toolbar control may overlay page content. When width
is constrained, secondary actions should use a native overflow/menu or a
reviewed `ViewThatFits` arrangement; primary Start/Stop and status must remain
reachable.

## 8. Multi-deployment and switch-connected monitoring contract

Terry’s “multi deployment if connected to a switch” requirement means the app
must handle and monitor several simultaneous client deployment sessions on the
selected local wired layer-2 network as a first-class workflow.

### R0 product semantics

- A **PXEase node** is the local installed app/helper/service composition.
- A **deployment run** is an authoritative local service instance plus active
  immutable publication generation/configuration and its bounded lifetime.
- A **deployment wave** is a presentation grouping of one or more client
  sessions consuming routes from that exact run. Grouping must be based on
  daemon-authoritative IDs such as service instance, generation, profile,
  image, and session—not guessed from visual timestamps.
- A **client deployment** is an authoritative client session moving through
  firmware discovery, boot-resource transfer, installer handoff, completion,
  failure, expiry, or telemetry-gap states.
- A **switch-connected view** means the selected active wired interface can
  show multiple observed clients concurrently. It does not imply switch
  management, SNMP, port identity, VLAN authority, or switch health unless a
  future authenticated contract explicitly provides those facts.

If the current DTO does not expose a stable deployment-run identity, add the
smallest versioned helper-authoritative field/DTO needed and test old decoding.
Do not group unrelated sessions using an unstable heuristic. Do not invent a
remote-node protocol as a UI shortcut.

### Required monitor experience

- At-a-glance run header: Offline/Starting/Online/Stopping/Degraded,
  connection freshness, selected wired interface/address, active generation,
  start time, and explicit telemetry availability.
- Summary derived only from current truth: active clients, completed, failed,
  transfer count/rate when available, and sessions with telemetry gaps.
- A sortable/filterable native Table for active and retained sessions with
  device, MAC/IP, firmware/architecture, profile/image, stage, progress/rate,
  elapsed/last-seen, and result.
- Group or filter by deployment run, generation, profile, image, state, and
  time. Preserve exact identities in detail; do not leak protected credentials.
- Selection opens a stable inspector with stage timeline, exact event evidence,
  deterministic failure, advisory Gemma insight, and copyable redacted
  summary.
- Multiple active clients update without selection loss, row jumping, full-list
  animation, or main-thread stalls.
- Explicit states for telemetry unavailable, stale, partially dropped, helper
  disconnected, service stopped, no clients yet, and no search result.
- User actions are limited to real supported operations. Do not add a fake
  pause/retry/cancel client button if no safe daemon command exists.
- No broad LAN scan, multicast discovery, automatic credential request, switch
  login, or remote control is introduced. A future multi-node feature requires
  authenticated discovery, authorization, protocol, threat model, and separate
  scope.

Test at minimum 0, 1, 8, 32, 128, and the contract maximum retained sessions,
including simultaneous updates, long hostnames, duplicate display names,
unavailable rates, stale rows, failures, and retention rotation.

## 9. Screen-by-screen product contract

### 9.1 Overview

Build a useful command center, not a tile collage.

- Lead with one concise authoritative service status and the next meaningful
  action or blocker.
- Present active deployment/client summary, current publication, selected
  interface, preparation blockers, active operations/downloads, and recent
  failures from real state.
- Provide direct navigation to the object requiring action.
- Show unavailable/stale facts as such; omit meaningless zero metrics.
- Use a compact trend or chart only if retained typed history supports it and
  the chart answers an operational question. Otherwise use text/table state.

### 9.2 Image Library

- Native search, filtering, sorting, and scalable list/grid behavior.
- Import ISO, add/reference source, verify, prepare, inspect locations, remove
  managed bytes, detach references, and retry actions must call the real model
  path with current authority/revision checks.
- Readiness, source ownership, location, recipe, qualification, profile, and
  stale/unavailable state must remain distinct.
- Selection remains stable while the inspector opens, service snapshots
  refresh, search changes, or the window resizes.
- Batch import reports every success/failure and preserves completed results.
- Destructive actions state exactly which managed bytes, derived assets,
  profile dependencies, and user-owned source files are or are not affected.

### 9.3 Drivers

- Present bounded driver-source inventory using native tables/lists.
- Search/filter by provider, architecture, phase, verification, hardware ID,
  and review state where the data exists.
- Import/source selection, refresh, and removal use real commands and explicit
  failure states.
- Executable installers remain review-only; never imply execution or injection
  where the trust contract blocks it.
- Wrong architecture, incomplete payload closure, missing catalog, stale
  source, and unsupported hardware coverage are readable without relying on
  color.

### 9.4 Downloads

- Separate available trusted artifacts/sources from active queue and history.
- Native progress, pause, resume, retry, cancel, remove-history, download-only,
  and download-and-import actions must reflect the durable job state machine.
- Custom source creation must retain explicit local-trust confirmation, exact
  size/hash, host/redirect policy, architecture/family, and range semantics.
- Source removal and history deletion confirmations explain retained ISO and
  imported-image consequences accurately.
- Large histories remain responsive and do not animate every progress tick.

### 9.5 Boot Profiles

- Use a clear list/detail or sidebar/editor pattern; avoid a form embedded in a
  nest of cards.
- Manual and Automated mode, firmware, image, menu label/order/default/timeout,
  answer settings, Windows requirements, and support state are understandable
  before Save.
- Validation appears close to the field and again in a concise Save summary;
  it never silently mutates user choices.
- Save, duplicate, enable/disable, reorder, delete, regenerate protected token,
  and qualification-related actions use exact optimistic revisions and
  consequences.
- Secure Boot controls remain disabled/action-required with the actual S30
  reason until later authority exists.
- Sensitive one-time SMB tokens are never copied into general logs, persisted
  in presentation caches, or exposed after their defined lifetime.

### 9.6 Deployments & Clients

- Implement the complete contract in Section 8.
- Prefer one dense native Table and stable inspector over repeated session
  cards.
- Offer saved or obvious filters for Active, Completed, Failed, and Telemetry
  Gaps; filter counts must come from the same snapshot.
- Provide a readable stage timeline and redacted copy/export action.
- Advisory Gemma remediation is visually subordinate and explicitly labelled.
- Make client handoff/completion semantics honest: an ended session without a
  terminal observation is not Complete.

### 9.7 Network & Services

- Make selected wired interface, IPv4, router DHCP authority, ProxyDHCP/TFTP/
  HTTP/SMB ownership, helper connection, publication, and diagnostics easy to
  scan.
- Keep one authoritative Start/Stop control. Starting, stopping, failure,
  stale, unavailable, and maintenance states remain distinct and guarded.
- Preflight results show Passed, Advisory, Failed, Running, Stale, and Not Run
  without allowing advisory findings to block Start or stale results to enable
  it.
- Component detail belongs in rows/disclosure/inspector, not nine decorative
  cards.
- Interface change, sleep/wake, helper outage, owner loss, listener conflict,
  protected SMB readiness, and cleanup errors each have a precise action or
  explanation.

### 9.8 Activity

- Use a performant native event list/table with time, severity/type, operation,
  resource/client, and bounded message.
- Filter/search without modifying the durable journal.
- Show retention gaps and journal reset explicitly.
- Copy/export only redacted supported data. Do not invent an export that leaks
  bookmarks, credentials, opaque protected share names, or reusable tokens.

### 9.9 Diagnostics

- One clear Run Diagnostics action with real disabled/running state.
- Group results by actionable domain and rank failures before advisories and
  passes.
- Each result includes evidence, consequence, and safe next action where one
  exists.
- Copy/share actions produce a bounded redacted report.
- A failed request exits Running and cannot leave Start enabled through stale
  cached success.

### 9.10 Settings

Use native macOS Settings structure and controls. Recommended sections:

- General: launch/menu-bar behavior and appearance choice `System`, `Light`,
  `Dark` with real persistence and immediate preview;
- Library: source access policy, organization, and derived-cache controls;
- Network: safe defaults and interface/port preferences where user-editable;
- Downloads & Updates: trusted sources entry point and signed update channel;
- Helper & Privacy: status, install/repair/remove, management ownership, Local
  Network explanation, and exact disabled/remediation states;
- Advanced/Qualification: recipe versions and qualification records/campaigns
  only if the real service surface is exposed; no fake local acceptance.

Settings must have one native sidebar toggle, correct tab/row focus order, no
duplicate global navigation, and no control whose value disagrees with the
main window.

### 9.11 Menu bar, onboarding, operations, sheets, and windows

- Menu bar state follows the same freshness/lifecycle projection as the main
  app and exposes only safe real actions.
- Onboarding is concise and truthful about helper and Local Network
  authorization. It cannot bypass a denied permission with optimistic copy.
- Operations/history shows active and recent durable work, progress, cancel
  availability, errors, and completion without modal lock-in.
- File importers, source editors, image-location management, library
  organization, token renewal, destructive confirmations, and all alerts must
  support keyboard cancellation and preserve parent selection/state.
- Retain standalone-window workarounds where attached sheets cause the known
  macOS 27 constraint-cycle failure, unless a replacement is proven stable by
  stress tests.

## 10. Every-control interaction ledger

Before changing behavior, create a checked-in Pass 09 control ledger. Inventory
the current code’s buttons, toggles, switches, pickers, menus, table row/context
actions, toolbar/command items, links, gestures, sheets, alerts, and keyboard
shortcuts. There are hundreds of current interaction/accessibility call sites;
sampling is not sufficient.

Each final control row must record:

| Field | Required content |
| --- | --- |
| Stable ID | Accessibility/test identifier that remains unique in its window. |
| Surface | Window, destination, inspector, sheet, menu bar, Settings, menu, or command. |
| User intent | Concrete action in user language. |
| Real command | Model method and service/XPC/domain operation, or read-only navigation. |
| Authority | Owner/helper/connection/revision/preflight requirements. |
| Enabled rule | Typed predicate and a user-visible reason when disabled. |
| Progress | Immediate feedback, in-flight state, cancellation, and duplicate-click behavior. |
| Success | Authoritative refresh or durable result that proves completion. |
| Failure | Inline/alert presentation and retained truth; no optimistic success. |
| Destructive consequence | Confirmation, exact target, rollback/undo if supported, cleanup. |
| Input paths | Pointer, keyboard, menu command, VoiceOver action, context menu where appropriate. |
| Tests | Unit/presentation and runtime UI coverage, including one negative path. |

A control is incomplete if it only changes local appearance, logs a message,
closes a sheet before the command commits, relies on a stale cached permission,
has an empty closure, is obscured, or has no reachable keyboard/VoiceOver path.
Decorative glyphs must not look interactive.

## 11. Appearance and design system

Refactor `StudioDesignSystem.swift` instead of layering another theme on top of
it. Delete obsolete tokens and components after call sites migrate.

### Semantic foundations

- Use semantic surfaces based on system window/content/list/sidebar materials;
  do not encode light-mode RGB values as universal backgrounds.
- Define a small role-based palette: primary/secondary/tertiary text, accent,
  success, warning, critical, info, selection, separator, and focus. Each role
  must pass in Light, Dark, and Increased Contrast.
- Use system text styles or a documented compact native type scale. Monospaced
  text is for hashes, addresses, ports, IDs, rates, and log evidence—not all
  technical copy.
- Establish a small spacing/radius set and component dimensions. Density may
  vary by table/form context, but the hierarchy must remain consistent.
- Keep icon placement consistent: leading for row identity, adjacent to the
  labelled action for buttons, trailing only for disclosure/status where native
  convention supports it.
- Use semantic separators and grouping before inventing card backgrounds.

### Appearance setting

Support `System`, `Light`, and `Dark` as a persisted typed preference. System is
the safe default. Apply it consistently to every app-owned window, Settings,
menu-bar extra, sheet, popover, inspector, onboarding surface, and preview/test
fixture. Never hard-code a dark-only background beneath system text.

## 12. Liquid Glass policy

Use the installed Liquid Glass skills and Apple’s official custom-view article.
The target is macOS 26+, but availability must still follow the active SDK for
26.1/27-specific APIs and renamed interfaces.

### Native-first order

1. Use standard native toolbar, button, search, sidebar, sheet, menu, popover,
   inspector, and tab/settings components that receive the correct platform
   treatment automatically.
2. Establish content hierarchy without custom glass.
3. Add custom Liquid Glass only to genuinely custom functional chrome whose
   purpose and interaction require it.

Suitable candidates may include a compact Start/Stop command surface, a
contextual deployment status/control cluster, or a custom transient control
whose system peer cannot represent the interaction. Content cards, tables,
list rows, metric tiles, backgrounds, and every inspector section are not
default glass candidates.

### Correctness rules

- Verify every API against developer.apple.com and active SDK interfaces.
- Apply `glassEffect` after layout and appearance modifiers.
- Use intentional shape, restrained semantic tint, and `interactive()` only on
  an actual interactive custom surface. Native glass buttons already provide
  interaction.
- Put nearby effects in one reviewed `GlassEffectContainer`; choose its spacing
  with layout spacing because it controls sampling and morph eligibility.
- Never stack glass on glass, set opacity below 1 on a glass ancestor, or create
  a container per control.
- Use `glassEffectUnion` only when several geometries intentionally form one
  stationary material.
- Use stable unique IDs in one shared namespace for true hierarchy-change
  morphs. Animate insertion/removal explicitly; use matched geometry for close
  related shapes and materialization for simpler/distant changes.
- Never imitate glass morphing with a plain opacity fade.
- Custom-shaped hit targets require a correct `contentShape`; verify the full
  visual target responds.
- Do not use conditional `.if` modifier helpers around glass/animated identity.
- Let system accessibility adaptations handle Reduce Transparency and Increase
  Contrast; test them instead of fighting them.
- Limit simultaneous custom effects and containers, then prove the result with
  Instruments on populated views.

Audit the current `StudioInteractiveGlassSurface.swift`,
`studioLiquidControl`, custom material cards, and floating toolbar dock. Keep
only implementations that still satisfy the native-first policy and active SDK
contracts.

## 13. Motion and feedback

Motion communicates hierarchy, causality, and changed state. It is never a
substitute for state or an attempt to make the UI look expensive.

- Tap-driven selection, toggles, expansion, and button feedback should be
  critically damped/no-overshoot—prefer a named native preset such as
  `.smooth` when it states the intent.
- Momentum-driven drag release may carry restrained bounce and real release
  velocity. Do not add bounce to a button-opened panel because “drawers bounce.”
- One animation source owns each property. Do not combine an implicit
  `.animation`, explicit `withAnimation`, and scroll updates for the same value.
- Input remains available while motion is in flight. Retarget from the current
  presentation rather than queueing or jumping.
- Large table updates do not animate every row. Animate insertion/removal or a
  selected state only when it improves tracking.
- Use transforms before frame changes and frame changes before identity swaps.
- No looping decorative animation, pulsing “live” dot, shimmer on settled
  content, or gratuitous parallax.
- Progress uses `ProgressView` and authoritative values. Indeterminate work is
  never shown as fabricated percentage progress.
- Every app-authored animation has a Reduce Motion branch. Preserve useful
  feedback with a short non-bouncy transition or immediate state change.
- Glass transitions follow the companion motion skill; no opacity animation on
  the glass material itself.

## 14. Accessibility and input

Accessibility is an acceptance gate, not cleanup after visual work.

- VoiceOver: unique useful labels, values, hints only where needed, logical
  rotor/read order, grouped status content, announced progress/failure changes,
  and no duplicate reading caused by decorative symbols.
- Keyboard: complete navigation, visible focus, Space/Return activation,
  Escape cancellation, native menu commands, table selection, inspector and
  sidebar access, and no pointer-only hover action.
- Contrast: WCAG AA text and non-text contrast across Light/Dark and Increased
  Contrast; destructive/warning/success remain understandable without color.
- Reduce Motion, Reduce Transparency, Differentiate Without Color, and Increase
  Contrast are each exercised—not merely compiled.
- Hit targets and pointer regions match their visual controls. Small SF Symbol
  glyphs receive adequate labelled control area.
- Text can grow where macOS accessibility settings affect it; long English and
  representative expanded/localized strings do not clip controls.
- Tables expose useful column labels and sortable state. Charts, if any, have
  accessible summaries and equivalent exact values.
- Do not disable focus rings globally or replace native controls with gestures.

## 15. Responsive layout and no-overlap contract

Required outer-window matrix:

| Case | Size/condition | Required result |
| --- | --- | --- |
| Minimum | 900x620 outer frame; current SwiftUI content minimum 900x568 | Every primary workflow remains reachable; no inspector; toolbar reflows/overflows without covering content. |
| Breakpoint below | 1019 points content-width policy case | Inspector remains safely absent/dismissed according to stable policy. |
| Breakpoint exact | 1020 points | Inspector can appear without oscillation or clipping. |
| Hysteresis | 24-point margin while presented | Resize jitter cannot repeatedly add/remove the inspector. |
| Default | 1420x880 | Full intended control-room hierarchy with comfortable density. |
| Large | Representative 1728x1117 or current display-safe large window | Content uses space without uncontrolled line lengths or giant empty regions. |
| Full screen | Current display | Sidebar, toolbar, inspector, sheets/popovers, tables, and focus remain correct. |
| Sidebar hidden | Every width above | Content and inspector policy remain stable; no stale reservation. |
| Inspector open/closed | Every eligible width | Fixed or proven-safe replacement sizing; selection and content do not jump. |

Preserve the existing macOS 27 stability knowledge unless a replacement is
proved under stress:

- deferred/coalesced layout reconciliation outside the active layout pass;
- 1020-point inspector threshold and 24-point hysteresis;
- stable inspector child topology;
- fixed 310-point inspector width to avoid repeated AppKit min/max constraint
  negotiation;
- top control/content reservation that prevents overlay;
- standalone image-location window where attached-sheet churn triggers the
  known constraint-cycle abort.

These are regression constraints, not sacred implementation details. A native
toolbar or new shell may remove the need for a workaround, but deletion
requires repeated resize, selection-change, heartbeat-update, inspector-toggle,
sheet/window, and long-running stress evidence with no
`NSGenericException`, oscillation, or overlap.

For each matrix size, inspect both Light and Dark, all destinations, empty and
populated content, open menus/popovers/sheets, progress/error banners, long
text, and keyboard focus. No control may occupy the same visible/hit-test region
as another unrelated control.

## 16. Required state matrix

Every feature must deliberately render applicable states:

- first load;
- loading with no prior value;
- populated/current;
- empty/current;
- refreshing with last-known truth;
- stale last-known truth;
- disconnected/helper unavailable;
- unauthorized/not management owner;
- unsupported/not applicable;
- partial telemetry or partial operation failure;
- validation failure;
- long-running/in-progress and cancellable/non-cancellable work;
- success requiring authoritative refresh;
- destructive confirmation;
- offline, starting, online, stopping, degraded, and maintenance;
- search/filter with no match;
- large data and retention boundary;
- interrupted operation, app relaunch, and state restoration.

Do not replace last-known truth with an empty success state after a failed
refresh. Do not display skeletons indefinitely when a bounded failure exists.
Use inline errors for local feature failures and alerts only when the user must
acknowledge a cross-feature or destructive result.

## 17. Presentation architecture and source refactor

The current `StudioAppModel.swift` is large. Do not create a second giant model
or move the same complexity into one “new design system” file.

Preferred direction:

- retain one app-level coordinator for shared service lifecycle, navigation,
  command admission, and cross-feature state;
- extract pure typed projections and feature-scoped presentation state for
  Overview, Library, Downloads, Profiles, Deployments, Network, Activity,
  Diagnostics, Settings, and qualification/trust surfaces;
- make enabled/disabled predicates pure and testable;
- keep service commands in one typed facade and authority refresh at mutation
  boundaries;
- use immutable view input where possible so snapshot updates do not invalidate
  the whole window;
- use stable row IDs and bounded collections;
- isolate formatters, search/filter/sort, and view-only grouping from mutation
  logic;
- remove obsolete components and compatibility wrappers only after all call
  sites migrate and tests prove behavior.

Do not rename public/core service types for visual taste. A domain/API change is
allowed only when the UI requirement cannot be represented truthfully by the
current typed contract, such as a missing daemon-authoritative deployment-run
identifier. Such changes require Codable compatibility, validation bounds,
XPC envelope tests, and fail-closed old-client behavior where applicable.

## 18. Implementation sequence

### Phase 0 — inventory and baseline

1. Read the handover and all required skills.
2. Record `git status`, source/toolchain/project identities, existing tests,
   current app launch behavior, and known host limitations.
3. Build a complete screen/control/action/state inventory.
4. Capture baseline Light/Dark screenshots and a short interaction/performance
   trace at minimum/default/large sizes.
5. Identify every current overlay, custom card/control, duplicated action,
   misleading label, empty action, stale authority gap, constraint workaround,
   and performance hotspot.
6. Write the target IA, semantic tokens, component rules, and control ledger
   before large-scale source churn. Terry has selected the direction; do not
   pause for another concept-selection round.

### Phase 1 — foundations and shell

1. Implement semantic appearance preference and foundational tokens.
2. Refactor root navigation, native toolbar, window chrome, sidebar groups,
   inspector contract, global status/Start/Stop, and Settings entry.
3. Preserve all commands and accessibility identifiers or migrate tests and
   ledger rows deliberately.
4. Prove minimum/breakpoint/default/large resize stability before feature teams
   build on the shell.

### Phase 2 — core operational vertical slices

Complete in this risk order:

1. Network & Services Start/Stop/preflight/helper truth;
2. Image Library import/reference/prepare/remove flows;
3. Boot Profiles Manual/Automated editing and exact Save behavior;
4. Deployments & Clients multi-session monitoring;
5. Downloads and operations state machines;
6. Drivers, Activity, Diagnostics, Overview aggregation;
7. Settings, onboarding, menu bar, remaining sheets/windows/alerts.

Each slice includes source, model projection, every state, every action, unit/
presentation tests, runtime UI tests, Light/Dark, accessibility, resize, and
performance checks before it is called complete.

### Phase 3 — Liquid Glass and motion

Apply glass and motion after information hierarchy and native controls work.
Audit every custom effect against the skills, active SDK, accessibility, and
Instruments. Removing unnecessary glass is a successful result.

### Phase 4 — integration, adversarial testing, and simplification

Run cross-feature scenarios, helper interruption, stale revisions, resize
stress, large-data updates, appearance/accessibility matrices, and Instruments.
Then use the simplification/review skill to remove duplicate components,
obsolete tokens, dead paths, debug output, and needless abstraction without
weakening tests or authority.

## 19. Safe parallel-work map

Parallel work is encouraged after Phase 1 freezes shared shell/token contracts.
Use disjoint file ownership and one integration owner.

| Track | Scope | May begin when | Must not independently change |
| --- | --- | --- | --- |
| A | Root shell, toolbar, sidebar, inspector, appearance/tokens | Immediately after audit | Backend/XPC contracts; feature behavior |
| B | Image Library, Drivers, Downloads, Operations | Shell/token interfaces are stable | Root navigation; shared service semantics |
| C | Boot Profiles, qualification/recipe trust presentation | Shell/token interfaces are stable | Windows SMB order; qualification authority rules |
| D | Deployments & Clients, Network & Services, Activity, Diagnostics | Shell plus deployment projection contract are stable | Publication/telemetry truth; remote protocol invention |
| E | Settings, onboarding, menu bar, auxiliary windows | Shell/token interfaces are stable | Duplicate settings authority or lifecycle commands |
| F | Test infrastructure, control ledger, accessibility automation, screenshot/trace harness | Starts with audit and follows every track | Product behavior decisions without integration review |

Shared files such as `StudioAppModel.swift`, `StudioDesignSystem.swift`,
`StudioRootView.swift`, `project.yml`, and the generated project require explicit
integration ownership. Parallel agents must not produce competing edits to
those files. Merge vertical slices frequently; do not wait for a giant visual
rewrite before compiling.

## 20. Performance contract

Measure before and after using the SwiftUI, Time Profiler, Hangs, and Animation
Hitches instruments where available. Use the installed trace scripts only
after reading their skill instructions; record exact app/build/scenario and do
not enable all-process capture without an explicit need.

Required representative scenarios:

- cold launch to useful shell and first current snapshot;
- destination switching and sidebar/inspector toggling;
- continuous window resize across the inspector breakpoint while heartbeats
  update;
- Image Library populated/search/selection/inspector;
- 128 actively changing session rows and the retained maximum;
- active download progress plus Operations sheet;
- Start/Stop UI progression using controlled non-live fixtures/tests, not an
  unauthorized network transaction;
- Light/Dark switch and accessibility variants;
- sheet/popover/menu interactions and interruption.

Set the final numeric budget from the retained baseline before optimization.
At minimum, completion requires:

- no main-thread hang in ordinary scripted interaction;
- no repeated layout/constraint cycle or window crash;
- smooth pointer, scroll, selection, and resize behavior on the current Mac;
- no full-table animation or O(n²) projection on snapshot ticks;
- bounded model/view caches and no sustained memory growth after repeated
  navigation/sheet/inspector cycles;
- no unexplained regression greater than 10% in median or 15% in p95 for a
  directly comparable core UI scenario;
- any unavoidable regression documented with trace evidence and a specific
  user-value justification, not visual preference.

Screenshot smoothness or subjective inspection alone is not performance proof.

## 21. Verification and evidence

### Required test layers

1. Pure domain/presentation tests for every enabled rule, state projection,
   grouping/sorting/filtering rule, semantic label, appearance preference, and
   accessibility value.
2. Service-stub/in-process tests for every action success, authority loss,
   stale revision, error, cancellation, and authoritative refresh.
3. Native Xcode app tests for window/shell/platform behavior.
4. Runtime UI tests for every destination and every high-value control path,
   using production composition guards and stable accessibility identifiers.
5. Accessibility inspection for VoiceOver/focus order, labels/values, contrast,
   Reduce Motion, Reduce Transparency, Increase Contrast, and color-independent
   state.
6. Resize/overlap tests and captured evidence for every size in Section 15.
7. Instruments traces for Section 20.
8. Full repository and generated-project checks after source settles.

### Baseline commands

Resolve paths and current schemes first; do not copy a stale command blindly.
The current project exposes scheme `PXE Studio` and destination `platform=macOS`.
Expected final lanes include:

```bash
swift test --no-parallel

xcodebuild \
  -project PXEStudio.xcodeproj \
  -scheme "PXE Studio" \
  -destination 'platform=macOS' \
  -configuration Debug \
  -derivedDataPath .build/pass09-xcode-tests \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  test

./Scripts/verify-generated-scheme.sh
./Scripts/check.sh
```

Run focused tests during slices; run broad lanes after integration. UI tests
that need an unlocked desktop must record that precondition and retain a
non-zero public XCResult. Never call `build-for-testing` a runtime interaction
PASS.

### Required evidence artifacts

Create a fresh Pass 09 evidence root outside the repository and a checked-in
result index. Retain:

- source/toolchain/project/package-lock identities;
- before/after screen inventory and complete control ledger;
- IA/design-system decision record and removed anti-pattern list;
- Light and Dark screenshots for every screen at minimum, default, and large
  sizes, plus relevant inspector/sheet/popover/error/empty/loading states;
- Increased Contrast and Reduce Transparency screenshots for representative
  glass/chrome surfaces;
- short interaction recordings or ordered frames for motion/interruptibility
  where screenshots cannot prove behavior;
- VoiceOver/focus/keyboard audit results;
- unit, Xcode, and UI XCResults/log summaries;
- Instruments `.trace` files and interpreted before/after metrics;
- generated-project determinism hashes when regenerated;
- final `git diff --check`, status, process/listener check, and exact open
  limitations;
- a Pass 10 handover bound to the final source state.

Images supplement but never replace interaction, accessibility, command, or
backend evidence.

## 22. Acceptance criteria

Pass 09 closes only when all applicable rows are true:

- [ ] Every main destination, Settings section, menu-bar state, inspector,
  operations surface, sheet, alert, confirmation, and standalone window uses
  the coherent new native system.
- [ ] The complete interaction ledger has no unexplained control, empty action,
  false enabled state, unreachable keyboard path, duplicate authority, or
  untested destructive flow.
- [ ] Start/Stop, import/reference/prepare/remove, profile edits, downloads,
  helper actions, diagnostics, operations, and Settings are wired to real typed
  behavior with current authority checks.
- [ ] Multiple concurrent switch-connected client sessions are monitorable in
  a scalable, stable, truthful deployment view.
- [ ] System/Light/Dark work across all app-owned surfaces without clipped text,
  broken contrast, or dark-only assumptions.
- [ ] Liquid Glass is native-first, restrained to functional chrome, API-
  verified, accessible, hit-test correct, and performance measured.
- [ ] Motion is coherent, interruptible, non-decorative, and has Reduce Motion
  alternatives.
- [ ] 900x620, 1020 breakpoint, 1420x880, large, full screen, sidebar states,
  and inspector states have no overlap, clipping, hidden controls, oscillation,
  or constraint crash.
- [ ] Empty/loading/populated/stale/unavailable/unauthorized/partial/failure/
  large-data states are intentionally designed and tested.
- [ ] VoiceOver, keyboard, focus, contrast, Reduce Motion, Reduce Transparency,
  Increase Contrast, and color-independent status pass.
- [ ] Performance traces meet the recorded budget with no unbounded growth or
  main-thread/layout pathology.
- [ ] Qualification, publication, recipe, Secure Boot, Gemma, helper ownership,
  and Windows SMB invariants remain covered and green.
- [ ] `swift test --no-parallel`, applicable Xcode tests/UI tests, generated-
  project checks, and `git diff --check` pass; any known issue is named and not
  hidden.
- [ ] No physical-client or Secure Boot support claim is manufactured. Pass 14
  remains the real laptop pre-soak gate.
- [ ] Final source status, evidence, limitations, cleanup, and Pass 10 handover
  are exact.

“Looks much better,” one screenshot, compilation, or a partial screen refresh
cannot close this pass.

## 23. Required skills and references

Run `project-skill-audit` first. Read every selected `SKILL.md` completely before
task actions, then follow its routed references as required. The following
installed entry points are mandatory for this pass:

1. `/Users/terry/.codex/skills/project-skill-audit/SKILL.md`
2. `/Users/terry/.codex/skills/swift-best-practices/SKILL.md`
3. `/Users/terry/.codex/skills/swift-concurrency-expert/SKILL.md`
4. `/Users/terry/.codex/skills/swiftui-specialist/SKILL.md`
5. `/Users/terry/.codex/skills/swiftui-whats-new-27/SKILL.md`
6. `/Users/terry/.codex/skills/swiftui-ui-patterns/SKILL.md`
7. `/Users/terry/.codex/skills/swiftui-view-refactor/SKILL.md`
8. `/Users/terry/.codex/skills/liquid-glass/SKILL.md`
9. `/Users/terry/.codex/skills/apple-swiftui-custom-liquid-glass/SKILL.md`
10. `/Users/terry/.codex/skills/liquid-glass-motion/SKILL.md`
11. `/Users/terry/.codex/skills/apple-motion-feel/SKILL.md`
12. `/Users/terry/.codex/skills/swiftui-performance-audit/SKILL.md`
13. `/Users/terry/.codex/skills/device-interaction/SKILL.md`
14. `/Users/terry/.codex/skills/modernize-tests/SKILL.md`
15. `/Users/terry/.codex/skills/audit-xcode-security-settings/SKILL.md`
16. `/Users/terry/.codex/skills/review-and-simplify-changes/SKILL.md`

The Liquid Glass material skill requires its availability firewall before code:

`/Users/terry/.codex/skills/liquid-glass/references/availability-and-sdk27.md`

The Apple custom-view skill requires:

`/Users/terry/.codex/skills/apple-swiftui-custom-liquid-glass/references/official-article.md`

Live Apple authority:

<https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views>

Requested skill repository and pinned audit:

- <https://github.com/YordiLorenzo/liquid-glass-skills>
- commit `a6bac94c5a7a65ac42207452e3e63bb4eb7518e8`;
- supply-chain record:
  `Docs/validation/PASS09_LIQUID_GLASS_SKILL_SUPPLY_CHAIN_2026-08-30.md`.

Use additional installed native Swift/Xcode skills only when the initial audit
finds them relevant. Do not use web/frontend skills to design or implement this
native macOS product. A skill is advice until active SDK inspection, local code,
tests, accessibility, and trace evidence agree.

## 24. Copy-ready starter prompt for the new Pass 09 task

```text
PXEase R0 / Codex — PASS 09: Complete Native SwiftUI UX/UI Refactor

Work in /Users/terry/Documents/PXE and carry forward the current working-tree
state. Do not discard, revert, overwrite, stage, or reformat unrelated changes.
In particular, preserve the two user-owned tracked Rust target outputs named in
the Pass 09 handover. The source anchor before Pass 08 is
30c8eb7421c3d47d499bd18b1b2044b285e9a59e and the current Pass 08 implementation
commit observed at handover is 2770a7b9df1a52014277ece2d34e6bfa9f1409ae.

Read completely, in this order:
1. Docs/PXEASE_R0_LIVE_PASS_09_NATIVE_SWIFTUI_UX_UI_REFACTOR_HANDOVER_2026-08-30.md
2. Docs/validation/PASS08_RESULT_2026-08-30.md
3. Docs/validation/PASS08_QUALIFICATION_CAMPAIGN_DESIGN_2026-08-30.md
4. Docs/validation/PASS08_RECIPE_PACK_TRUST_RESULT_2026-08-30.md
5. Docs/validation/PASS08_GEMMA_ADVISORY_TRUST_RESULT_2026-08-30.md
6. Docs/validation/PASS08_SECURE_BOOT_MATRIX_OPERATION_2026-08-30.md
7. Docs/validation/PASS09_LIQUID_GLASS_SKILL_SUPPLY_CHAIN_2026-08-30.md
8. CODEX_LUNA_R0_RUNBOOK_V13/PASS_04_TO_16_ROUTE.md
9. CODEX_LUNA_R0_RUNBOOK_V13/PASS_08_TO_16_STARTER_PROMPTS.md
10. Docs/PXEASE_R0_Q1_Q2_COMPLETION_2026-08-29.md
11. Docs/validation/BUILD97_POST_Q2_STARTUP_HARDENING_2026-08-29.md
12. Docs/validation/R0_EXECUTION_SCOPE_2026-08-29-v5.md
13. Docs/SUPPORTED_IMAGE_MATRIX_2026-08-29.md
14. Docs/KNOWN_LIMITATIONS_2026-08-29.md
15. Docs/Architecture.md, Docs/Security.md, and Docs/Development.md

Then run project-skill-audit. Read every selected SKILL.md completely before
source changes. At minimum use the installed skills for Swift best practices,
Swift concurrency, SwiftUI specialization, SwiftUI 27, native UI patterns, view
refactoring, Liquid Glass material, Apple custom Liquid Glass, Liquid Glass
motion, Apple motion feel, SwiftUI performance, device interaction, test
modernization, Xcode security settings, and final review/simplification. Their
absolute paths and required references are listed in Section 23 of the
handover. Re-fetch Apple’s live custom-view article and inspect active SDK
interfaces before relying on an exact Liquid Glass signature.

This pass is a complete native macOS UI/UX overhaul, not a mini patch and not a
concept exercise. Implement the whole professional 2027 SaaS-quality PXEase
control room in SwiftUI, using AppKit only for documented macOS integration
gaps. Do not use WebView, Electron, React, HTML/CSS, or a third-party UI/design
system. Use native components first, disciplined Liquid Glass only for
functional chrome, SF Symbols, semantic System/Light/Dark appearance,
excellent interruptible native motion, and complete accessibility.

Every visible button, toggle, switch, picker, menu, command, context action,
sheet, alert, inspector action, Settings control, window control, and menu-bar
action must execute a real typed operation or be truthfully disabled with an
explanation. Build and maintain the complete interaction ledger required by the
handover. No empty closures, local-only fake success, fake metrics, mock
production deployments, duplicated Start/Stop authority, or hover-only primary
action is acceptable.

Implement scalable monitoring for multiple concurrent client deployments on
the selected switch-facing wired interface. Treat the local service instance,
immutable generation, profiles/images, and daemon session IDs as authority.
Add a minimal versioned DTO only if a stable deployment-run identity is absent.
Do not infer unstable groups, scan the LAN broadly, claim switch management, or
invent an unauthenticated remote-node protocol.

Preserve all Pass 08 trust boundaries: capture is not acceptance; record
acceptance is not campaign acceptance; campaign acceptance is not publication;
Manual is not Automated; recipe signatures and revisions remain exact; Gemma
is advisory only; unavailable telemetry is not zero; stale is not live; the
protected Windows SMB order is unchanged; Secure Boot remains fail-closed and
unsupported until the later physical frozen-candidate gate. Full Ubuntu VM
memory identity is always 20 GiB / 20,480 MiB.

Preserve or prove safe replacements for the macOS 27 layout protections: the
900x620 minimum window contract, 1020-point inspector breakpoint, 24-point
hysteresis, stable/deferred inspector topology, fixed 310-point inspector, top
control reservation, and standalone image-location window workaround. Prove no
overlap, clipping, buttons underneath controls, oscillation, or constraint
crash at minimum, breakpoint, default 1420x880, large, and full-screen sizes in
Light and Dark.

Proceed autonomously. Do not ask Terry to choose among concepts; the direction
is selected. Start with inventory, baseline screenshots/traces, IA, semantic
tokens, and the control ledger. Establish the shell before parallel feature
slices. After shared shell/token contracts are stable, parallelize disjoint
feature tracks exactly as described in Section 19, with one owner for shared
files and frequent compile/test integration.

Complete every screen and state in the handover, including Overview, Image
Library, Drivers, Downloads, Boot Profiles, Deployments & Clients, Network &
Services, Activity, Diagnostics, Settings, menu bar, onboarding, Operations,
inspectors, sheets, standalone windows, alerts, and confirmations. Exercise
loading, empty, populated, stale, unavailable, unauthorized, partial failure,
long-running, destructive, disconnected, large-data, and restoration states.

Measure with SwiftUI, Time Profiler, Hangs, and Animation Hitches instruments.
Run focused tests per vertical slice, then the full serial Swift package lane,
native Xcode app/UI tests, generated-project determinism checks, Xcode security
audit, accessibility/resize matrices, and final review-and-simplify pass.
Screenshots are supporting evidence, never the only proof. Preserve exact logs,
XCResults, traces, appearance/size screenshots, the completed control ledger,
open limitations, cleanup, and a Pass 10 handover.

Do not perform or claim the physical laptop qualification in Pass 09. Terry has
deferred it to Pass 14 against the immutable candidate immediately before the
Pass 15 soak. Do not rerun Q2 merely for proof. Do not use sudo unless a
specific in-scope operation genuinely requires it; report the exact blocker if
root authority becomes necessary.

Begin now: inspect the current tree and skills, create the Pass 09 baseline and
interaction inventory, then implement and verify the refactor through to the
acceptance criteria. Continue until the complete result is genuinely handled,
or stop only for a true user-only decision, missing authority, or external
hardware gate.
```
