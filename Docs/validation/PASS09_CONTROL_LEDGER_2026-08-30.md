# Pass 09 complete interaction ledger

Date opened: 2026-08-30; finalized: 2026-09-01
Implementation baseline: `2770a7b9df1a52014277ece2d34e6bfa9f1409ae`; final source checkpoint `a99952844c2e9d1825a054200d3e35507fc82551`; final source tree `6ec0b5fe14e622ead2b32f5620d04a3d95944128`
Implementation disposition: **CLOSED AT SOURCE — COMMITTED AND PUSHED**
Runtime disposition: **PASS FOR APPLICABLE PASS 09 UI — NAMED LIMITATIONS/DEFERRALS ONLY**

## Ledger contract

Every visible button, toggle, switch, picker, menu item, command, context action,
link, sheet action, alert action, inspector action, Settings control, window
action, and menu-bar action is represented below. Repeated dynamic controls use
an immutable identifier suffix and one row per operation family.

Implementation state and evidence state are deliberately separate:

- **WIRED** — invokes a real typed operation or updates a real typed preference;
- **DISABLED** — intentionally unavailable and exposes one useful reason to
  sighted and assistive-technology users;
- **SYSTEM** — AppKit/SwiftUI owns the native window or navigation operation;
- **INFORMATIONAL** — a read-only, identity-bound status/AX surface that
  grants no mutation authority;
- **BLOCKED** — a typed implementation exists, but external authority is absent;
- **PASS** — the named evidence exercised the compiled implementation;
- **PENDING** — evidence has not yet passed against the final committed tree;
- **OPEN** — a known limitation remains and is named explicitly.

`WIRED` never means that a service operation is guaranteed to succeed. The
operation revalidates helper, owner, revision, publication, network, and service
authority at invocation time and fails closed through `StudioControlAvailability`.

## Identity grammar

Static controls use `surface.operation[.variant]`. Dynamic controls append an
immutable lowercase UUID or canonical string identity. Tests never parse a
localized label to locate a control. Read-only AX markers such as `screen.*`,
`workspace.*`, `network.layout.*`, and status fields are evidence anchors, not
additional controls. Where a row begins with one fully qualified identifier and
then lists suffixes, every suffix inherits that row's prefix; this is compact
notation, not an omitted identifier.

## Closure summary

| Class | Implementation disposition | Final evidence disposition |
|---|---|---|
| Typed application commands | WIRED | PASS — source review, full SwiftPM suite, `Scripts/check.sh`, and clean exact-process UI campaign |
| Native window/navigation commands | SYSTEM | PASS — minimum/default/large/full-screen, sidebar, keyboard, breakpoint and 50-transition evidence |
| Account, sign-in, purchase recognition, activation and billing actions | DISABLED | PASS as a fail-closed shell; live enablement is explicitly deferred before soak |
| Test Boot launch/configuration | DISABLED | PASS as truthfully unavailable; reviewed generic client-only launcher remains deferred |
| Conditional helper/catalog/network mutations | WIRED, fail-closed when authority is absent | PASS at source/model/in-process scope; live outcomes remain authority-dependent and are never inferred |
| Dynamic row actions | WIRED with immutable IDs | PASS at source/model scope with representative exact-window UI evidence |

## Shared and system commands

| Identifier or family | Typed authority | Implementation | Evidence |
|---|---|---:|---:|
| `toolbar.server`, `menu.server.toggle`, `menubar.server` | One `StudioAppModel.toggleServer()` path and one availability object; Stop confirmation preserves active-client consequence | WIRED | PASS — native toolbar glass/action/frame proof plus model suites |
| `toolbar.operations`, `menu.operations.show`, `menubar.operations` | `presentOperations()` | WIRED | PASS — exact-sheet ancestry and scoped accessibility audit |
| `toolbar.inspector`, `menu.inspector.toggle` | `toggleRightPanel()` with effective-width fit and content availability | WIRED | PASS — 995/996/1019/1020, sidebar, focus and 50-transition gates |
| `menu.import.open` | `presentImporter()` with typed helper/lifecycle/import gates | WIRED | PASS — source/model contract and production-composition UI census |
| `menu.updates.check` | `checkForUpdates()` with typed updater availability | WIRED | PASS — source/model contract and production-composition UI census |
| `menu.diagnostics.run`, `menubar.runChecks` | `runDiagnostics()` | WIRED | PASS — source/model contract and diagnostics presentation audit |
| `menu.navigate.<destination-id>`, `sidebar.<destination-id>` | `StudioDestination` selection for all nine destinations | WIRED | PASS — nine-route minimum and accessibility campaigns |
| `sidebar.settings`, `menubar.settings` | Native Settings scene | SYSTEM | PASS — fixed-window Account shell plus keyboard route proof |
| `menubar.diagnostics`, `menubar.open`, `menubar.quit` | Typed navigation/open/termination commands | WIRED | PASS — source contract and menu-command census; destructive app termination is not replayed merely for evidence |
| `window.main.close`, `window.main.minimize`, `window.main.zoom`, `window.main.fullscreen`, `window.main.sidebar.toggle` | Native macOS window and `NavigationSplitView` behavior; 900×620 minimum, 1420×880 default | SYSTEM | PASS — minimum/default/large/full-screen and sidebar-state matrix |

## Exhaustive static and dynamic identifier census

The state in this table is the source disposition for every member of the
listed family. Conditional controls consume `StudioControlAvailability`; a
temporarily unavailable operation remains `WIRED`, not silently dead.

| Surface | Identifiers / immutable families | State | Typed behavior or exact reason |
|---|---|---:|---|
| Shell inspector/status | `shell.status.openDiagnostics`, `shell.status.runPreflight`, `shell.status.retryDiagnostics`, `shell.alert.ok` | WIRED | Opens typed diagnostics, runs typed preflight/diagnostics, and explicitly dismisses the shell alert; the hidden hosted inspector is disabled, hit-test suppressed and AX-hidden |
| Read-only hierarchy anchors | `sidebar.navigation`, `workspace.root`, `screen.images`, `images.view.compact.popover`, `images.manage.compact.popover`, `images.sources`, `settings.librarySources`, `onboarding.librarySources`, `librarySource.<uuid>` | INFORMATIONAL | Exact navigation, screen, popover, manager and row ancestry used to bind accessibility and UI-test queries; these markers grant no operation authority |
| Overview routing | `overview.blocker.diagnostics`, `overview.readiness.network`, `overview.publication.profiles`, `overview.deployments.open`, `overview.operations.open`, `overview.activity.open` | WIRED | Navigates to the exact typed destination or presents Operations; no card is a decorative dead end |
| Overview Test Boot | `overview.testBoot.configure`, `.firmware`, `.disk`, `.launch` | DISABLED | “PXEase does not yet include a reviewed client-only QEMU launcher”; qualification capture never substitutes |
| Overview Test Boot stop/cancel | `overview.testBoot.stop`, `.cancel` | WIRED | Stop requires a daemon-reported running client; Cancel dismisses without launch |
| Settings appearance and chrome | `settings.appearance.preference`, `settings.alert.ok`, `settings.toolbar.sidebar`, `settings.menuBarItem` | WIRED | Versioned System/Light/Dark preference, native sidebar/menu-bar settings and explicit alert dismissal |
| Settings AI features | `settings.aiFeatures.gemmaAssistance`; read-only `settings.aiFeatures.modelStatus`, `settings.aiFeatures.modelStatusDetail` | WIRED / INFORMATIONAL | The toggle updates the typed in-process Gemma policy; status/detail report exact local model truth. Gemma remains advisory and cannot authorize readiness, publication, qualification, or a Boot Profile |
| Settings Account readouts | `settings.account.connection`, `.service`, `.entitlement`, `.plan`, `.licenceKey` | DISABLED | Read-only fail-closed shell: Not connected / unavailable / Not verified; masked-key field only |
| Settings Account actions | `settings.account.signIn.google`, `.signIn.apple`, `.signIn.email`, `.purchase.recognize`, `.entitlement.refresh`, `.licence.activate`, `.plans.view`, `.plan.change`, `.subscription.manage`, `.subscription.cancel` | DISABLED | No reviewed native OAuth, endpoint, origin, redirect, licence verification, billing capability or portal authority |
| Settings drivers/network | `settings.drivers.refresh`, `settings.network.interface`, `.address`, `.httpPort` | WIRED | Refreshes real interfaces and edits validated typed network configuration |
| Settings recipes | `settings.recipes.install`, `.refresh`, `.rollback`, `.rollback.confirm`, `.rollback.cancel`, `.remove.confirm`, `.remove.cancel`, `settings.recipes.activate.<record-id>`, `settings.recipes.remove.<record-id>` | WIRED | Signed-pack operations with explicit confirmation/cancel and model availability |
| Settings helper | `settings.helper.repair`, `.remove`, `settings.helperRemoval.confirm`, `.cancel` | WIRED | Typed helper maintenance; Cancel explicitly clears confirmation state |
| Settings updates/support | `settings.updates.check`, `.retry`, `settings.diagnostics.copy`, `settings.onboarding.show`, `settings.advancedMode`, `settings.openDownloads`, `settings.about.github` | WIRED | Real update state, redacted copy, onboarding/Downloads routing, persisted advanced mode and the configured developer-profile link |
| Settings navigation | `settings.section.<general|account|storage|appearance|network|drivers|downloads|recipes|helper|updates|advanced>` | WIRED | One canonical visual/keyboard order |
| ISO folders | `images.isoFolders.close`, `isoFolders.keepEditing`, `isoFolders.closeAnyway` | WIRED | Close warning is explicit; Keep Editing clears warning while retaining saved edits |
| ISO observations | `images.discovered.<uuid>.fastAddReference`, `.addReference`, `.verifyIdentity` | WIRED | Real reference creation or exact-byte identity verification with availability reasons |
| Image locations | `images.locations.close`, `.refresh`, `.retry`, `.attach`, `.detach.confirm`, `.detach.cancel`, `.pickerError.ok`, `.prepare.start`, `.prepare.cancel`, `.prepare.retry`, `.managedCopyRemoval.cancel`, `.managedCopyRemoval.execute` | WIRED | Standalone-window-safe location lifecycle with confirmation and retry |
| Image-location rows | `imageLocation.<uuid>.actions`, `.makePrimary`, `.detach`, `.deleteManagedCopy` | WIRED | Immutable location identity and typed mutation |
| Deployments filters | `deployments.search`, `deployments.filter.state`, `.run`, `.profile`, `.image`, `.time`, `.reset` | WIRED | Typed search/filters and deterministic reset |
| Deployment/client rows | `deployments.client.<copyEvidence|copyMAC|copyIP|inspect|openDiagnostics>.<session-uuid>` | WIRED | Redacted copy, immutable-session inspector selection, or typed diagnostics navigation |
| Activity | `activity.search`, `activity.filter.severity`, `.pause`, `.followNewest`, `.copyReport`, `activity.event.<uuid>.<copy|copyFullReport>` | WIRED | Real search/filter/follow state and redacted event/report copy from immutable event identity |
| Diagnostics | `diagnostics.runAll`, `.copyReport`, `diagnostics.copy.<check-id>`, `diagnostics.contextCopy.<check-id>` | WIRED | Real diagnostics invocation and bounded redacted summary/context copy |
| Drivers | `drivers.addSource`, `.search`, `.refresh` | WIRED | Typed source editor/search/refresh, gated by Windows driver-source authority |
| Downloads top-level | `downloads.addSource`, `.search`, `.refresh`, `.sourceRemoval.confirm`, `.sourceRemoval.cancel`, `.historyRemoval.confirm`, `.historyRemoval.cancel` | WIRED | Real source/download state with explicit destructive confirmations |
| Download source editor | `downloads.sourceEditor.name`, `.url`, `.provenance`, `.filename`, `.byteCount`, `.sha256`, `.redirectHosts`, `.architecture`, `.operatingSystem`, `.rangeRequests`, `.confirmTrust`, `.cancel`, `.add` | WIRED | Validated, provenance-bound source creation; no display-string authority |
| Download sources/artifacts | `downloads.source.<canonical-id>.<remove|provenance>`, `downloads.artifact.<canonical-id>.<provenance|publisher|downloadOnly|downloadAndImport>` | WIRED | Canonical provider/artifact identity and real download/import operations |
| Download jobs | `downloads.job.<uuid>.<pause|cancel|resume|retry|removeHistory>` | WIRED | Typed state-machine commands with confirmation where required |
| Profiles top-level | `profiles.create`, `.importImage`, `.list`, `.delete.confirm`, `.delete.cancel` | WIRED | Real profile editor/import/list and explicit deletion confirmation |
| Profile editor base | `profiles.editor.form`, `.name`, `.image`, `.hardwareTarget`, `.enabled`, `.default`, `.timeout`, `.installMode`, `.automatedManifest`, `.windowsSource.tabs`, `.windowsSource.access`, `.kernelArguments`, `.customScript.enabled`, `.customScript.value`, `.cancel`, `.save`, `profiles.editor.firmware.<mode>` | WIRED | Typed draft with validation and explicit save/cancel |
| Profile customization | `profiles.editor.customization.displayName`, `.notes`, `.family`, `.baseFamily`, `.release`, `.edition`, `.language`, `.architecture`, `.partitionLayout`, `.sourceMode`, `.secureBootIntent`, `.driverSourceID`, `.assetPaths`, `.recipeDraft.enabled`, `.recipeDraft.id`, `.recipeDraft.notes`, `.recipeDraft.validity`, `.observedFacts`, `.firmware.<mode>.<enabled|arguments>` | WIRED | Typed recipe/profile customization; observed facts remain read-only evidence |
| Windows profile fields | `profiles.editor.windows.account.username`, `.password.enabled`, `.password.value`, `.productKey.enabled`, `.productKey.value`, `.setup.hideEULA`, `.hideLocalAccount`, `.hideOnlineAccounts`, `.hideWireless`, `.autoLogon`, `.bypassTPM`, `.bypassSecureBoot`, `.bypassRAM`, `.bypassStorage`, `.bypassCPU`, `.preventDeviceEncryption`, `.postInstall.enabled`, `.postInstall.command` | WIRED | Typed manifest construction; secrets are not used as accessibility IDs or logs |
| Profile rows/inspector | `profiles.<select|enabled|menu|makeDefault|toggle|moveEarlier|moveLater|edit|duplicate|delete|runPreflight>.<uuid>` | WIRED | Immutable profile identity resolved live; hosted inspector never latches stale authority |
| Profile SMB-token ceremony | `profiles.<createSMBToken|regenerateSMBToken|tokenLater>.<uuid>` | WIRED | One-time protected SMB token lifecycle; no token in identifiers or logs |
| Active client catalogue status | `bootCatalogue.status`, `bootCatalogue.status.list`, `bootCatalogue.entry.<canonical-id>` | INFORMATIONAL | Displays only the immutable Active publication catalogue with exact Loaded/Unloaded/Preparing/Unavailable cache state; selection/preparation authority remains on the iPXE client route |
| Images top-level | `images.search`, `.search.clear`, `.filter`, `.sort`, `.layout`, `.view.compact`, `.view.compact.done`, `.manage.compact`, `.manage.compact.done`, `.organize`, `.organizeSelection`, `.locations.manage`, `.manageSources`, `.importISO`, `.import.cancel`, `.removeSelected`, `.remove.confirm`, `.remove.cancel`, `images.profileDraft`, `images.locations.prepare` | WIRED / INFORMATIONAL | Real library/query/import/organization/location operations with explicit native cancel actions and confirmation; profile/preparation markers expose the exact pending typed state |
| Image rows | `images.<inspector|organize|locations|locationsCompact|remove|releaseSource>.<uuid>` | WIRED | Immutable image identity resolved at action time |
| Network | `network.interfaces.refresh`, `.interface.picker`, `.address`, `.httpPort`, `.openDiagnostics`, `.runPreflight`, `network.dependency.<canonical-id>` | WIRED | Real interface/config/preflight/diagnostic routing; dependency rows are inspectable AX elements |
| Operations | `operations.done`, `operations.appRequest.<uuid>.cancel`, `operations.import.<uuid>.cancel`, `operations.download.<uuid>.<pause|cancel|resume|retry>` | WIRED | Typed operation-history and cancellation/resume commands |
| Onboarding | `onboarding.postpone`, `.back`, `.continue`, `.skip`, `.interface`, `.interfaces.refresh`, `.routerDiagnostics`, `.importISO`, `.import.cancel`, `.profile.create`, `.diagnostics.run`, `.server` | WIRED | Real resumable onboarding, shared import/diagnostics/server authorities |
| Helper approval | `helper.approval.openSettings`, `helper.register` | WIRED | Opens the correct system approval pane or performs typed registration |
| Library sources | `images.isoFolders.addFolder`, `settings.librarySources.addFolder`, `onboarding.addSourceFolder`, the matching `.refresh.retry` controls, `librarySources.remove.confirm`, `.remove.cancel`, `.release.confirm`, `.release.cancel`, `.pickerError.ok`, `librarySource.<uuid>.<patterns|includePatterns|excludePatterns|savePatterns|enabled|recursive|askEveryTime|moveEarlier|moveLater|authorizeAndScan|scan|chooseFolder|release|pruneCache|remove>` | WIRED | Immutable lowercase source identity, typed scan-policy edits, release/removal confirmations and picker error dismissal |
| Organization | `organization.category.add`, `.tag.add`, `.category.delete.confirm`, `.category.delete.cancel`, `.tag.delete.confirm`, `.tag.delete.cancel`, `.bulk.apply`, `.bulk.cancel`, `.bulk.categories`, `.bulk.categoryMode`, `.bulk.tags`, `.bulk.tagMode` | WIRED | Typed taxonomy and bulk-update drafts with explicit confirmation/cancel |
| Organization rows | `organization.category.<uuid>.<edit|delete|name|parent|order|cancel|save|bulkSelection>`, `organization.tag.<uuid>.<rename|delete|name|cancel|save|bulkSelection>` | WIRED | Immutable category/tag identity and validated drafts |

## Surface closure matrix

| Surface | Source state | Final Pass 09 evidence disposition |
|---|---:|---|
| Main shell/sidebar/toolbar | WIRED / SYSTEM | PASS — final source-actionable and appearance matrices cover nine routes, sizes, appearances, AX, compact intrinsic button sizing, and non-overlapping native toolbar glass |
| Overview | WIRED plus Test Boot DISABLED | PASS — presentation/accessibility matrix, typed routing, and disabled-reason tests; one exact scroll-edge contrast sample remains OPEN |
| Image Library and management windows | WIRED | PASS — 1400-point width, ISO-folder modal, source-folder verification, minimum route, AX, and standalone-window source/model coverage |
| Drivers and Downloads | WIRED | PASS — minimum route, keyboard, accessibility and model/integration suites |
| Boot Profiles | WIRED | PASS for native source/UI; protected-SMB replay is explicitly Pass 10 Build 98 |
| Deployments & Clients | WIRED | PASS — exact-process 50-transition crash gate and immutable-selection tests |
| Network & Services | WIRED | PASS — final restart campaign proves unique compact descendants, invariant fit, rail state, breakpoint combinations, AX grouping, and toolbar spacing |
| Activity and Diagnostics | WIRED | PASS — presentation/accessibility matrix and focused model tests |
| Hosted Inspector | WIRED | PASS — final breakpoint, Full Keyboard Access, 50-transition, and pure policy tests prove thresholds, fixed width, live-selection and hidden-focus safety |
| Operations | WIRED | PASS — exact sheet ancestry, modal-background exclusion and operation-state tests |
| Onboarding | WIRED | PASS — final 4/4 exact-app/window campaign proves legacy/current scroll, fixed-footer, transition, and accessibility contracts through a default-off UUID-token-gated test authority |
| Menu bar and command menus | WIRED / SYSTEM | PASS at source/command-parity scope; native transient menu AX action enumeration is a named platform limitation |
| Settings | WIRED; Account actions DISABLED | PASS — Account & Licence remains fail closed; AI Features has one typed Gemma toggle and exact status; visual order, keyboard, sidebar, Downloads window, and fixed-window presentation passed |
| App/window lifecycle | SYSTEM / WIRED | PASS for exact launched-process UI continuity; installed package lifecycle moves to Build 98/Pass 10 |

## Baseline defect disposition

| Defect | Disposition |
|---|---|
| ISO Folders “Keep Editing” had an empty closure | CLOSED — explicitly clears the warning and retains edits |
| Helper-removal Cancel had an empty closure | CLOSED — explicitly clears confirmation and leaves helper state unchanged |
| Global controls lived in a floating overlay dock | CLOSED — native toolbar; fixed spacers and overlap/hover evidence added |
| Appearance had no persistent System/Light/Dark policy | CLOSED — versioned preference applied to every scene |
| Disabled controls exposed no shared reason | CLOSED for the censused controls through `StudioControlAvailability` |
| Dynamic accessibility IDs were incomplete | CLOSED — centralized immutable UUID/canonical-string grammar |
| Native `.inspector` crashed during repeated macOS 27 layout negotiation | CLOSED AT SOURCE by a documented fixed 310-point hosted trailing column; native replacement remains a platform-workaround limitation |
| Network wide fit changed when its rail was hidden | CLOSED — wide candidate retains one invariant fit footprint |
| Hidden inspector retained stale authority or keyboard focus | CLOSED — live immutable selection resolution, disabled/AX-hidden subtree and visible-detail focus handoff |

## Evidence closure rule

Source review proves that a control is non-empty and reaches the intended typed
operation. Model/integration tests prove authority and state transitions. Native
UI evidence proves hit testing, keyboard/menu routing, layout, window identity,
and AX exposure. Screenshots supplement those records and never grant service,
hardware, purchase, licence, or SMB authority.

The retained evidence index binds these dispositions to source checkpoint
`a99952844c2e9d1825a054200d3e35507fc82551` and its reviewed evidence manifest. `AX
Parent/Child`, native transient-menu AX action enumeration, the exact Overview
scroll-edge contrast sampler, and VoiceOver automation remain named
platform/tooling limitations rather than hidden passes. Account/licensing and
Test Boot stay DISABLED by design;
physical laptop and Secure Boot proof are deferred and must not be inferred
from this ledger.
