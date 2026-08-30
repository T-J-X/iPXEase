# Pass 09 complete interaction ledger

Date opened: 2026-08-30  
Baseline: `2770a7b9df1a52014277ece2d34e6bfa9f1409ae`  
Status: **LIVE — must be closed before Pass 09 completion**

## Ledger contract

Every visible button, toggle, switch, picker, menu item, command, context action, link, sheet action, alert action, inspector action, Settings control, window action, and menu-bar action receives a stable identifier and one row in this ledger. Repeated dynamic controls use a documented immutable-ID suffix and one row per operation family.

Allowed closure states:

- **WIRED** — calls a real typed operation and has focused automated/source evidence.
- **DISABLED** — intentionally unavailable, with one useful typed reason exposed to sighted and assistive-technology users.
- **SYSTEM** — native window/navigation behavior whose action is owned by macOS and whose target semantics are tested.
- **BLOCKED** — implementation exists but required external authority/tool/hardware is unavailable; exact blocker recorded.

Forbidden states:

- empty closure;
- fake delay, fake local success, mock production deployment, or invented metric;
- a Boolean disabled state without an operator-facing reason;
- hover-only primary action;
- a control nested under another control’s hit target;
- duplicate Start/Stop authority or divergent menu/toolbar/menu-bar state;
- mutation without refreshed helper/owner/revision/service authority;
- unstable dynamic identifier based on display text, array index, or timestamp proximity.

## Identity grammar

Static controls use `surface.operation[.variant]`, for example `toolbar.server.toggle`. Dynamic controls append an immutable lowercase UUID/string identity, for example `deployments.client.inspect.<session-uuid>`. Tests must not parse localized labels to locate a control.

## Shared command rows

| ID | Surface/type | User-facing action | Typed operation / authority | Availability and disabled reason | Consequence / confirmation | Evidence | State |
|---|---|---|---|---|---|---|---|
| `toolbar.server.toggle` | main toolbar button | Start/Stop Server | `StudioAppModel.toggleServer()`; helper/daemon authoritative | Typed Start/Stop availability; reason mirrors menu and menu bar | Stop confirms active-client impact where required | focused model tests + XCUI command parity | OPEN |
| `menu.server.toggle` | Server command menu item | Start/Stop Server | Same operation as toolbar | Same availability object | Same consequence path | command parity test | OPEN |
| `menubar.server.toggle` | menu-bar button | Start/Stop Server | Same operation as toolbar | Same availability object | Same consequence path | menu-bar interaction test | OPEN |
| `toolbar.operations.show` | main toolbar button | Show Operations | Set Operations presentation through typed model method | Always available while app model is active | Non-destructive sheet | sheet presentation test | OPEN |
| `menu.operations.show` | Server command menu item | Show Operations | Same typed method | Same availability | Non-destructive sheet | command parity test | OPEN |
| `toolbar.inspector.toggle` | main toolbar button | Show/Hide Inspector | `toggleRightPanel()` through typed availability | Disabled when no inspectable content or compact layout; reason identifies which | Non-destructive layout change | breakpoint/hysteresis XCUI tests | OPEN |
| `menu.inspector.toggle` | View command | Show/Hide Inspector | Same operation/availability | Same reason | Non-destructive layout change | command parity + breakpoint tests | OPEN |
| `menu.import.open` | File command | Import ISO… | Present importer when import authority is available | Reason distinguishes active mutation/helper/authority gate | Imported bytes are not record/campaign acceptance | importer tests | OPEN |
| `menu.updates.check` | app command | Check for Updates… | `checkForUpdates()` | Disabled with update-contract reason when updater unavailable | No installation without updater confirmation | updater tests | OPEN |
| `menu.diagnostics.run` | Server command | Run Diagnostics | Navigate and invoke `runDiagnostics()` | Typed diagnostics availability/reason | Read-only checks unless a separate remediation is chosen | command and diagnostics tests | OPEN |
| `menu.navigate.<destination-id>` | Navigate command family | Open destination | Set `StudioDestination` | Always available | Non-destructive navigation | all-destination command test | OPEN |
| `sidebar.navigate.<destination-id>` | sidebar selection family | Open destination | Same destination state | Always available | Non-destructive navigation | keyboard/mouse/VoiceOver selection | OPEN |
| `sidebar.settings.open` | Settings link | Open Settings | Native `SettingsLink` | System-owned | Opens separate Settings scene | settings-window test | OPEN |

## Main-window system rows

| ID | Surface/type | Action | Authority | Evidence | State |
|---|---|---|---|---|---|
| `window.main.close` | window action | Close main window | macOS | close/reopen restoration | OPEN |
| `window.main.minimize` | window action | Minimize | macOS | native window test | OPEN |
| `window.main.zoom` | window action | Resize/zoom | macOS + 900×620 contract | resize matrix | OPEN |
| `window.main.fullscreen` | window action | Enter/leave full screen | macOS | full-screen matrix | OPEN |
| `window.main.sidebar.toggle` | native toolbar/menu action | Show/Hide Sidebar | NavigationSplitView/macOS | restore + compact tests | OPEN |

## Surface closure matrix

This matrix controls ledger completion. A surface remains OPEN until its source census, typed operations, disabled reasons, accessibility IDs, and evidence rows are complete.

| Surface | Buttons/actions | Toggles/pickers/fields | Menus/context/commands | Sheets/alerts/windows | Loading/empty/stale/unavailable/partial/large/restored | Status |
|---|---|---|---|---|---|---|
| Main shell/sidebar/toolbar | OPEN | OPEN | OPEN | OPEN | OPEN | OPEN |
| Overview | OPEN | OPEN | OPEN | OPEN | OPEN | OPEN |
| Image Library | OPEN | OPEN | OPEN | OPEN | OPEN | OPEN |
| Drivers | OPEN | OPEN | OPEN | OPEN | OPEN | OPEN |
| Downloads | OPEN | OPEN | OPEN | OPEN | OPEN | OPEN |
| Boot Profiles | OPEN | OPEN | OPEN | OPEN | OPEN | OPEN |
| Deployments & Clients | OPEN | OPEN | OPEN | OPEN | OPEN | OPEN |
| Network & Services | OPEN | OPEN | OPEN | OPEN | OPEN | OPEN |
| Activity | OPEN | OPEN | OPEN | OPEN | OPEN | OPEN |
| Diagnostics | OPEN | OPEN | OPEN | OPEN | OPEN | OPEN |
| Inspector | OPEN | OPEN | OPEN | OPEN | OPEN | OPEN |
| Operations | OPEN | OPEN | OPEN | OPEN | OPEN | OPEN |
| Onboarding | OPEN | OPEN | OPEN | OPEN | OPEN | OPEN |
| Menu bar | OPEN | OPEN | OPEN | OPEN | OPEN | OPEN |
| Settings | OPEN | OPEN | OPEN | OPEN | OPEN | OPEN |
| Image/source/folder/location management | OPEN | OPEN | OPEN | OPEN | OPEN | OPEN |
| Windows SMB token flows | OPEN | OPEN | OPEN | OPEN | OPEN | OPEN |
| App/window/confirmation lifecycle | OPEN | OPEN | OPEN | OPEN | OPEN | OPEN |

## Baseline defects to close

| Defect | Required correction | Status |
|---|---|---|
| `StudioISOFoldersSheet.swift` “Keep Editing” has `{ }` | Explicitly dismiss close-warning state and test that edits remain. | OPEN |
| `StudioNativeSettingsView.swift` helper-removal “Cancel” has `{}` | Explicitly clear confirmation state and test that helper state is unchanged. | OPEN |
| Global controls live in floating overlay dock | Move to native toolbar; prove no overlap at every size. | OPEN |
| Appearance has no persistent System/Light/Dark policy | Version preferences, apply to every scene, test migration and scene parity. | OPEN |
| Many `.disabled(Boolean)` sites have no shared reason | Introduce typed availability and use it for help/accessibility/menu validation. | OPEN |
| Dynamic accessibility IDs are incomplete | Centralize static IDs and immutable dynamic suffixes. | OPEN |

## Evidence closure rule

A source review alone may prove that an action is non-empty and reaches the correct typed operation. It cannot prove hit testing, keyboard/menu routing, sheet/alert presentation, accessibility exposure, resizing, or daemon outcome. Every material mutation therefore needs both focused contract/model coverage and native interaction evidence. Screenshots supplement those records; they never close a control row by themselves.
