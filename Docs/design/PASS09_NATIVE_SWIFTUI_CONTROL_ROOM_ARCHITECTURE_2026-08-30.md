# Pass 09 native SwiftUI control-room architecture

Date: 2026-08-30  
Status: implementation contract  
Baseline: `2770a7b9df1a52014277ece2d34e6bfa9f1409ae`

## Product posture

PXEase is a native Mac control room for preparing network-boot material, publishing one daemon-authoritative service configuration, and monitoring concurrent client deployments on the selected switch-facing wired interface. It is not a web dashboard, a simulated deployment console, a switch-management client, or a release-evidence adjudicator.

The interface must optimize for three operator questions:

1. Is this Mac ready to serve a client safely?
2. What immutable publication and deployment run am I looking at?
3. What is blocked, stale, unavailable, or failing, and what real action is supported now?

## Information architecture

| Group | Destination | Primary objective |
|---|---|---|
| Home | Overview | Readiness, active publication, live deployments, blockers, and recent operations. |
| Prepare | Image Library | Import, inspect, organize, verify, and remove image material through supported typed operations. |
| Prepare | Drivers | Manage supported Windows driver sources and see applicability/provenance. |
| Prepare | Downloads | Queue, inspect, pause/resume/cancel/retry only where the service supports those mutations. |
| Prepare | Boot Profiles | Create/edit/reorder/enable profiles while preserving exact recipe and Secure Boot truth. |
| Deploy | Deployments & Clients | Group sessions only by daemon-issued run identity; inspect per-client progress and evidence at scale. |
| Deploy | Network & Services | Select the wired interface while offline, inspect service dependencies, run checks, and use the one global Start/Stop command. |
| Observe | Activity | Search/filter/select/copy daemon-authoritative events and expose stale/unavailable state. |
| Observe | Diagnostics | Run checks, inspect evidence, and invoke only supported remediation. |
| Utility | Settings | Persistent app preferences, storage/helper policy, appearance, downloads, recipes, security, updates, advanced details, and about/licences. |

Global navigation uses a labelled native sidebar. Settings remains a separate native Settings scene. Image Locations remains a standalone window because the attached-sheet topology has a documented macOS 27 constraint-loop failure.

## Window and responsive contract

- Minimum outer window: 900×620 points.
- Default outer window: 1,420×880 points.
- Inspector breakpoint: 1,020 points of detail-column geometry.
- Inspector hysteresis: 24 points.
- Inspector width: fixed 310 points on this macOS 27 beta unless replacement evidence proves a resizable topology safe.
- Geometry-driven inspector changes are coalesced and deferred to a later MainActor turn.
- Inspector content is latched while its column is hosted to avoid heartbeat-driven topology replacement during AppKit constraint negotiation.
- Inspector hides before the labelled sidebar collapses.
- No content or hit target may be placed beneath toolbar chrome.
- Full-screen/large layouts bound sustained-reading content; tables may grow, prose does not stretch indefinitely.

## Native shell

The Pass 08 floating `StudioToolbarDock` is removed. Native window toolbar items own only cross-workspace commands:

- Start/Stop Server — exactly one visible global authority in the main window.
- Operations — opens typed active/recent work.
- Inspector — toggles the stable inspector and exposes a disabled reason at compact widths or destinations without inspectable content.
- Destination-specific primary toolbar item only when it remains globally unambiguous; diagnostics commands otherwise live in Diagnostics.

Toolbar/menu/menu-bar presentations call the same model operation. They are alternate command surfaces, not duplicate authority or separate state machines.

## Visual language

The application uses semantic macOS surfaces and typography. Product character comes from precise hierarchy, excellent data presentation, small PXEase identity moments, and restrained violet/cyan accent—not from a card grid, oversized product mark, gradients behind every section, or a capsule around every control.

### Semantic type roles

| Token | SwiftUI implementation | Use |
|---|---|---|
| `type.screenTitle` | `.title2.weight(.semibold)` | One compact destination title. |
| `type.sectionTitle` | `.headline` | Major evidence/control group. |
| `type.rowTitle` | `.callout.weight(.medium)` | List/table primary label. |
| `type.body` | `.callout` | Operational explanation. |
| `type.metadata` | `.caption` | Timestamp, provenance, secondary evidence. |
| `type.machine` | `.callout.monospaced()` | IP, MAC, interface, port, UUID, hash. |
| `type.metric` | `.title3.monospacedDigit()` | A measured count/rate only when available. |

### Spacing and geometry

| Token | Value | Use |
|---|---:|---|
| `space.1` | 4 | Tight symbol/text or metadata. |
| `space.2` | 8 | Row internals and compact control groups. |
| `space.3` | 12 | Related controls. |
| `space.4` | 16 | Section internals. |
| `space.5` | 20 | Standard page inset. |
| `space.6` | 24 | Separation between major groups. |
| `space.7` | 32 | Rare top-level separation. |
| `radius.control` | 8 | Custom bounded controls only. |
| `radius.group` | 10 | Quiet grouped surface. |
| `radius.elevated` | 12 | Inspector/sheet/transient elevation. |

Capsules are limited to compact status labels and naturally capsule-shaped native controls. The normal section shape is not a pill.

### Surface roles

| Token | Contract |
|---|---|
| `surface.window` | Semantic window background; no decorative full-window gradient. |
| `surface.sidebar` | Native sidebar material and native selection. |
| `surface.content` | Flat, readable working canvas. |
| `surface.grouped` | Semantic control background with subtle separator; opaque when Reduce Transparency requests it. |
| `surface.elevated` | Sheets, inspector, popovers, and transient chrome only. |
| `surface.selection` | Native selection/focus plus restrained accent. |
| `surface.warning` | Symbol + label + impact + remediation; color is supplementary. |

### Liquid Glass contract

- Native toolbars, sidebar/navigation chrome, inspector chrome, and tightly related transient controls may use system Liquid Glass.
- Operational cards, tables, logs, scripts, destructive confirmation copy, and long evidence panels do not use independent glass effects.
- Adjacent custom glass controls share `GlassEffectContainer` where material merging is useful.
- Custom glass is availability-gated and preserves semantic opaque fallback on older systems and under Reduce Transparency.
- `interactive()` is used only on controls that are actually interactive.
- No hand-built gradient stack imitates glass.

## Motion contract

- All motion is interruptible and driven by state identity.
- Native hover/press/focus response is preferred.
- Inspector/selection/disclosure changes use a short native-feeling transition; Reduce Motion uses opacity or no movement.
- Progress animates only while daemon-reported work is active.
- Completion, warning, and failure transition once and remain readable; no endless pulsing status decoration.
- Large table updates do not apply broad implicit animation.

## Typed interaction contract

Every interactive surface has a stable `StudioControlID`, a typed model operation, and a `StudioControlAvailability` value. Availability includes both `isEnabled` and a useful operator-facing reason when disabled. Help text, menu validation, accessibility hints, and tests consume the same availability value.

Rules:

1. No empty action closure.
2. No local-only success state for a helper/daemon mutation.
3. Refresh helper status, service instance identity, owner/revision, and selected configuration at mutation boundaries.
4. Destructive operations name the target and consequence, and remain cancelable before commit.
5. Unsupported controls may be visible only when their disabled explanation is useful; otherwise omit them.
6. Dynamic rows derive stable IDs from immutable domain identity, never display labels or array indices.
7. Context-menu, menu-bar, command-menu, toolbar, and primary-surface variants call the same operation.

## Deployment monitoring contract

The daemon issues an optional versioned deployment-run identity on each new client session. A run identity binds:

- daemon service-instance UUID;
- immutable publication generation UUID when one exists;
- publication catalog revision when reported.

Old snapshots/sessions decode without this optional value and are shown as “Run identity not reported.” They are not heuristically merged. The UI groups only sessions with equal complete daemon-issued run identity. A service restart or publication-generation change creates a different run even if image/profile/interface values are identical.

The Deployments & Clients table must support concurrent clients and large history through stable identity, selection, native sorting/filtering, bounded row work, and a selection-driven inspector. It reports telemetry freshness explicitly:

- unavailable is not zero;
- stale is not live;
- ended without a terminal success stage is not complete;
- image/profile display metadata never replaces immutable IDs;
- no LAN scan, switch claim, switch credential prompt, or invented remote-node state.

## Trust vocabulary

UI labels and accessibility values use these distinctions exactly:

- Captured — bytes/observations exist.
- Record accepted — the record-specific acceptance checks passed.
- Campaign accepted — the complete campaign criteria passed.
- Published — the immutable publication is daemon-authoritative.
- Manual / Automated — never inferred from one another.
- Advisory — Gemma/model output; never deterministic authority.
- Unavailable / Stale / Live — telemetry state, never coerced into numeric zero.
- Secure Boot unsupported — fail closed until later physical proof.

The full Ubuntu VM memory identity is always 20 GiB / 20,480 MiB.

## Required state matrix

Every destination and auxiliary surface is reviewed in: loading, empty, populated, stale, unavailable, unauthorized, partial failure, large data, and restoration. A state may be structurally impossible only when a checked-in test or contract explains why.

Appearance/accessibility matrix:

- System, Light, Dark;
- Reduce Motion;
- Reduce Transparency;
- Increase Contrast;
- Differentiate Without Color;
- keyboard-only navigation and commands;
- VoiceOver labels, values, hints, grouping, and sort/selection state;
- 900×620, breakpoint edges with hysteresis, 1,420×880, large, and full-screen.

## Rejection criteria

- Hero-sized product identity or marketing copy displaces evidence.
- Overview is a grid of interchangeable rounded metric cards.
- Global commands float above or obscure content.
- Glass is applied to every card or row.
- Unsupported facts are displayed as zero, healthy, complete, secure, accepted, or live.
- A primary command exists only on hover.
- A control sits inside another control’s hit region.
- Multiple Start/Stop implementations carry independent authority.
- A control has an empty closure, fake delay, mock production deployment, or local-only success.
- A deployment grouping is inferred from timestamp, client address, image/profile display text, or nearby events.

## Qualification contract

Screenshots are appearance records, not interaction proof. Final evidence retains exact XCResults, generated-project determinism, serial Swift package results, native app/UI tests, security audit output, accessibility/resize captures, Time Profiler, Hangs, Animation Hitches, SwiftUI traces, the completed interaction ledger, and explicit blockers/limitations.

Physical laptop and Secure Boot qualification are excluded from Pass 09 and remain deferred to the immutable Pass 14 candidate immediately before Pass 15 soak.
