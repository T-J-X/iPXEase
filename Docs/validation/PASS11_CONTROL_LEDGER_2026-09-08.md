# Pass 11 installed-candidate control ledger — in progress

Date: 2026-09-08. **CP11 OPEN. Fresh control execution NOT_RUN.**
This is a reconciliation and execution plan, not a live interaction PASS. The
first fresh XCTest attempt was blocked during runner initialization before any
selected About method executed. The GUI owner will append measured outcomes and
artifact references; method source, compilation, and prior source-scope PASS do
not close this ledger.

## Scope, identity, and authority

The qualification subject is the accepted **installed Build 116** at
`/Applications/PXE Studio.app`, source
`3e9a4137aced4932595794f8ffd3b5a230b1c82a`, tree
`d6d8b8516738e54491c5171ceb2cb714f0f64b2a`, private ad-hoc signing lane.
The authoritative identity is [PASS10_FINAL_IDENTITY.env](PASS10_FINAL_IDENTITY.env):
app arm64 CDHash `98c38f30f95652e3cc6f9ffa486e25ff3a2e48f3`, helper arm64
CDHash `7d52d9190c01e86927da106f29ee29e50a7d3a40`, receipt
`dev.pxestudio.local-helper.component` version `116`, package SHA-256
`95ae0bed6c8e2fb274388c43568a1aa15b2923715c46d4fb53b5cc818b4cf1a8`.
Pass 10 remains CLOSED/PASS at `50c86f0a56daf4d1a57b554ed5661b4df029437e`.
This ledger does not replay its shutdown or protected-SMB acceptance.

Fresh evidence root (`E` below):

`/Users/terry/Documents/PXE-Evidence/2026-09-08/pass11-installed-ui-build116-20260908T051724Z`

Entry identity, process/listener, display, appearance/accessibility and current
preference records are in `E/00-entry/`. `pair-manifest.txt` records the expected
app/helper hashes. `app-signature.txt`, `helper-signature.txt`,
`signature-verify.txt`, `package.sha256`, `receipt.txt`, `installed-manifest.tsv`
and `staged-manifest.tsv` retain the independent entry checks. No inspection of
those files proves a control was exercised.

The current task owns `/Users/terry/.codex/worktrees/525e/PXE`. The latest task
instruction and September 7 resume handover supersede V14's historical
saved-master-only execution instruction. Product bytes, installed helper,
Windows ISO and retained unattended profile must remain preserved. Product-byte
repairs require a new candidate and affected CP10 requalification. Attributable
harness/document changes use ordinary integration without overwriting concurrent
work. The separately reported push-policy blocker is not removed by this ledger.

Read authority:

- [September 7 resume handover](../PXEASE_R0_PASS_11_RESUME_HANDOVER_2026-09-07.md)
  and [September 4 Pass 11 handover](../PXEASE_R0_LIVE_PASS_11_BUILD_116_UI_ACCESSIBILITY_HANDOVER_2026-09-04.md).
- `/Users/terry/Documents/PXE/CODEX_LUNA_R0_RUNBOOK_V14/`: `README_FIRST.md`,
  `V14_AUTHORITY_INDEX.md`, `PASS09_FINAL_IDENTITY.env`,
  `PASS_00_09_RECONCILIATION.md`, `PASS_10_TO_16_ROUTE.md`,
  `V14_CHECKPOINTS.md`, `V14_BUILD_AUDIT.md`, `V14_SKILL_ROUTING.md`, and
  `FIRST_PROMPTS/PASS_11_FIRST_PROMPT.md`.
- `/Users/terry/Documents/PXE/CODEX_LUNA_R0_RUNBOOK_V10/`:
  `PASS_11_UI_LIQUID_GLASS_ACCESSIBILITY.md`,
  `19_IMAGE_LIBRARY_SIDEBAR_STABILITY_REGRESSION.md`,
  `07_EVIDENCE_MANIFEST_CONTRACT.md`, `07_EVIDENCE_MANIFEST_SCHEMA.json`,
  `07_EVIDENCE_HASHING.md`, and `validate_evidence_manifest.py`.
- [Pass 09 control ledger](PASS09_CONTROL_LEDGER_2026-08-30.md),
  [result](PASS09_RESULT_2026-08-30.md), [limitations](PASS09_LIMITATIONS_2026-08-30.md),
  [skill supply chain](PASS09_LIQUID_GLASS_SKILL_SUPPLY_CHAIN_2026-08-30.md), and
  [native architecture](../design/PASS09_NATIVE_SWIFTUI_CONTROL_ROOM_ARCHITECTURE_2026-08-30.md).

## Fresh initialization result and retained evidence boundaries

| Record | Exact scope and disposition |
|---|---|
| `E/04-ui-tests/00-screenshot-forwarding-about.xcresult` and `00-screenshot-forwarding-about-summary.json` | Raw XCTest result Failed, 0 passed, 1 runner-initialization error: “The test runner failed to initialize for UI testing. (Underlying Error: Timed out while enabling automation mode.)” This is **BLOCKED — platform authorization**, not an executed About assertion failure or product PASS. |
| `E/00-entry/ui-automation-authorization-prompt.txt` and `xctest-os-authorization.png` | `com.apple.LocalAuthentication.UIAgent` displayed “XCTest is trying to Enable UI Automation” and requested the current user's password. The GUI owner surfaced the concrete request. User-owned authentication is required; no tool, transport, agent or retry bypass is authorized. No password is retained. |
| Screenshot forwarding | **NOT_RUN as an executed proof**: runner initialization prevented the intended named screenshot attachment. The OS authorization screenshot is diagnostic evidence, not a candidate UI matrix screenshot. |
| September 4 root `pass11-installed-ui-build116-20260904T172601Z`, `fullscreen-topology-coordinate-fixed.xcresult` | Retained PASS for exactly `testFullScreenTopologyRebindsTheExactAppWindow`, 1 passed, 0 failed. Fresh execution remains NOT_RUN. |
| Same historical root, `01-presentation-matrix.xcresult` | Retained FAIL/incomplete: strict foreground contract failed on Deployments in `system-large`; cause of focus loss is not established. Completed substeps do not yield a complete matrix PASS. |
| Interrupted older UI campaigns | Diagnostic only; do not aggregate their passing log lines into clean final suite totals. |

## Coverage interpretation and safe fixture rules

All operation families below are imported from the **accepted Pass 09 source
ledger**. `WIRED`, `SYSTEM`, `DISABLED` and `INFORMATIONAL` are retained source
classifications, not fresh installed findings. Every fresh result starts at
`NOT_RUN`. For an executed subset of a row, record exact exercised members,
result, fixture identity, and artifacts; leave other members explicitly open.
Opening a dialog and cancelling proves opening/cancellation only. A disabled
control assertion proves the availability state, not the unavailable operation.

The installed app's UUID-gated UI-test launch uses
`VolatileStudioPreferencesStore`, seeded from the current durable baseline.
Appearance/control changes within that launch prove only the in-session round
trip; reloading the baseline does not prove a durable preference write. The
new `testPass11AppearanceControlsRoundTripWithoutChangingDurableBaseline`
method is correctly scoped to that behavior. **Actual durable preference
changes/readback/restoration remain NOT_RUN** in the direct installed-app lane.

The archived read-only audit in task
`01a07cbe-a490-73a1-bd11-f4609bb51644` was reused through the GUI owner's retained
mapping rather than repeated. Its 22-method source census provides these limits:

- The core method has direct Operations/Done, compact Image Library popover,
  native profile menu and Network picker actions. Route matrices do not exercise
  all controls within those routes.
- The 50-transition method exercises Overview and empty Deployments. It is not
  the required at-least-20-transition Image Library regression.
- Existing Account checks cover five readouts and three disabled sign-ins; the
  AI Features test checks existence of its toggle, not toggling/persistence.
- The wide-layout test assumes exactly two image cards and a real profile;
  Deployments checks assume empty data. These are fixture assumptions requiring
  adjudication, not authority to remove user records or fabricate state.
- Existing source-folder verification does not directly exercise Fast Add.
  The bounded VoiceOver method targets Overview only and cannot claim full
  spoken traversal. New harness methods remain unexecuted until fresh results.
- The current Settings route set includes `aiFeatures`, `security` and `about`
  beyond the older ledger's section list; current route enumeration is required.

Use a unique test-owned folder/source/card only where the installed candidate's
real importer accepts it. Record every created UUID before later operations;
never infer ownership from row position, first match, or a user-facing label.
Use draft edits followed by Cancel for existing profiles. Never regenerate the
accepted profile's SMB token, alter its Windows secrets, detach its source,
remove its image, change its boot claims, or replace its installed helper merely
for a control census. Compare current per-lane settings snapshots and restore
only test-owned changes; September 4 defaults are historical, not restoration
inputs. Clipboard tests must preserve the user's clipboard and keep copied
reports/identifiers redacted in shareable evidence.

Legitimate applicability decisions must distinguish these cases:

| Conditional operation | Disposition basis |
|---|---|
| Native account sign-in, activation, purchase recognition, entitlement refresh and billing invocation | **NOT_APPLICABLE to enabled-operation proof** under accepted disabled-shell authority; all visible disabled states/reasons remain applicable and NOT_RUN until inspected. Account integration is CP14. |
| Generic Test Boot configure/launch | **NOT_APPLICABLE to enabled-launch proof** while the accepted product has no reviewed client-only launcher. Verify disabled reason and no false permission/capability claims. Do not invoke historical qualification launchers as product controls. |
| Physical client, positive Secure Boot, 24-hour soak | **NOT_APPLICABLE to CP11**; retained gates remain CP14/CP15, with CP12/CP13 intervening. |
| Empty library or populated/active session actions absent in current user data | **NOT_RUN/OPEN**, not automatically NOT_APPLICABLE. A filtered zero-result view is not a genuinely empty catalogue. A safe eligible fixture may resolve the gap; otherwise name the missing scenario. |
| Job pause/resume/retry/cancel when no matching live job exists | Capture the actual empty/history state; conditional action is **NOT_RUN** until a suitable test-owned job exists, or explicitly limited after applicability adjudication. Do not manufacture a job-state PASS from source. |
| Helper repair/remove, existing media deletion, accepted profile/token mutations | UI availability and safe cancellation remain applicable. Confirmed mutation is **NOT_RUN/preserved-user-state limitation** in this pass unless a new authorized candidate-affecting defect requires it. Preservation alone does not turn an implemented operation into NOT_APPLICABLE. |

## Shared and system controls

The identifier grammar and suffix inheritance from Pass 09 remain in force.
The nine destination IDs are `overview`, `images`, `drivers`, `downloads`,
`profiles`, `deployments`, `network`, `activity`, and `diagnostics`.

| Identifiers / family | Retained source state | Bounded exercise plan | Fresh result |
|---|---|---|---|
| `toolbar.server`, `menu.server.toggle`, `menubar.server` | WIRED | Observe common availability; use installed readiness → Preflight result → Start → actual Online; inspect route stability; Stop normally. Scope parity separately for toolbar/menu/menu-bar. Preserve runner. | NOT_RUN |
| `toolbar.operations`, `menu.operations.show`, `menubar.operations` | WIRED | Open through each reachable entry point, bind exact sheet ancestry, inspect actual history/empty state, select Done. | NOT_RUN |
| `toolbar.inspector`, `menu.inspector.toggle` | WIRED | Toggle only when applicable; exercise intent off/on, narrow suppression, wider restoration, stable content and focus handoff. | NOT_RUN |
| `menu.import.open` | WIRED | Open exact native importer, inspect type/availability, Cancel without importing existing media. | NOT_RUN |
| `menu.updates.check` | WIRED | Inspect exact updater availability; bounded real Check only if it preserves installed bytes, then close. Never accept an update during candidate qualification. | NOT_RUN |
| `menu.diagnostics.run`, `menubar.runChecks` | WIRED | Invoke real checks when available, wait for terminal result, reconcile status and routing; retain redacted report. | NOT_RUN |
| `menu.navigate.<destination-id>`, `sidebar.<destination-id>` | WIRED | Exercise sidebar plus keyboard/menu routing for all nine destinations with exact app/window/foreground guards. | NOT_RUN |
| `sidebar.settings`, `menubar.settings` | SYSTEM | Open native Settings from each entry point, traverse current sections, return to same main window/PID. | NOT_RUN |
| `menubar.diagnostics`, `menubar.open`, `menubar.quit` | WIRED | Inspect menu-bar parity; navigate/open; reserve visible Quit for final clean-exit lane and prove no hidden relaunch or serving residue. | NOT_RUN |
| `window.main.close`, `window.main.minimize`, `window.main.zoom`, `window.main.fullscreen`, `window.main.sidebar.toggle` | SYSTEM | Exercise close/reopen, minimize/restore, zoom, fullscreen and sidebar separately; record exact display/window topology and expected process lifetime. | NOT_RUN |

## Static and dynamic controls

Every original census family appears below. Dynamic controls are applicable
only to a real state with the matching immutable identity; each variant must
receive its own evidence note when the family has mixed results.

| Surface / family | Identifiers from the accepted source ledger | Retained source state | Bounded exercise plan | Fresh result |
|---|---|---|---|---|
| Shell inspector/status | `shell.status.openDiagnostics`, `shell.status.runPreflight`, `shell.status.retryDiagnostics`, `shell.alert.ok` | WIRED | Route to Diagnostics; run Preflight/retry only on actual available state; dismiss a real alert. Verify hidden hosted controls are not reachable. | NOT_RUN |
| Read-only hierarchy anchors | `sidebar.navigation`, `workspace.root`, `screen.images`, `images.view.compact.popover`, `images.manage.compact.popover`, `images.sources`, `settings.librarySources`, `onboarding.librarySources`, `librarySource.<uuid>` | INFORMATIONAL | Capture exact app/window/sheet ancestry and unique AX IDs. Inspect labels/status without treating anchors as actions. | NOT_RUN |
| Overview routing | `overview.blocker.diagnostics`, `overview.readiness.network`, `overview.publication.profiles`, `overview.deployments.open`, `overview.operations.open`, `overview.activity.open` | WIRED | Invoke each available routing card and verify exact destination or Operations sheet; return using keyboard/sidebar. | NOT_RUN |
| Overview Test Boot | `overview.testBoot.configure`, `.firmware`, `.disk`, `.launch` | DISABLED | Inspect disabled reason, including keyboard/AX exposure. Do not enable or launch an unsupported client. | NOT_RUN |
| Overview Test Boot stop/cancel | `overview.testBoot.stop`, `.cancel` | WIRED | Cancel an available panel. Stop applies only to a daemon-reported running test client; do not confuse with Stop Server or Quit. | NOT_RUN |
| Settings appearance and chrome | `settings.appearance.preference`, `settings.alert.ok`, `settings.toolbar.sidebar`, `settings.menuBarItem` | WIRED | Snapshot current values; select System/Light/Dark; toggle sidebar/menu-bar setting where reversible; verify reflected state and restore only touched values. | NOT_RUN |
| Settings AI features | `settings.aiFeatures.gemmaAssistance`; read-only `settings.aiFeatures.modelStatus`, `settings.aiFeatures.modelStatusDetail` | WIRED / INFORMATIONAL | Read actual model status, toggle Gemma assistance off/on through UI, verify state/persistence and restore prior value. Existence-only baseline is insufficient. | NOT_RUN |
| Settings Account readouts | `settings.account.connection`, `.service`, `.entitlement`, `.plan`, `.licenceKey` | DISABLED | Verify current local build truth, unavailable connection/service and unverified entitlement; ensure no fabricated Trial, plan or raw key. | NOT_RUN |
| Settings Account actions | `settings.account.signIn.google`, `.signIn.apple`, `.signIn.email`, `.purchase.recognize`, `.entitlement.refresh`, `.licence.activate`, `.plans.view`, `.plan.change`, `.subscription.manage`, `.subscription.cancel` | DISABLED | Inspect every disabled action and useful reason. No live OAuth/billing capability is inferred from a screenshot. | NOT_RUN |
| Settings drivers/network | `settings.drivers.refresh`, `settings.network.interface`, `.address`, `.httpPort` | WIRED | Refresh; inspect actual interface and typed fields; avoid changing operational address/port. Draft/cancel only where a draft exists. | NOT_RUN |
| Settings recipes | `settings.recipes.install`, `.refresh`, `.rollback`, `.rollback.confirm`, `.rollback.cancel`, `.remove.confirm`, `.remove.cancel`, `settings.recipes.activate.<record-id>`, `settings.recipes.remove.<record-id>` | WIRED | Inspect availability/current records; open and Cancel install/remove/rollback dialogs where safe. Actual activate/remove/rollback remains separately unexecuted unless a test-owned eligible pack exists. | NOT_RUN |
| Settings helper | `settings.helper.repair`, `.remove`, `settings.helperRemoval.confirm`, `.cancel` | WIRED | Inspect current helper truth. Open/Cancel removal confirmation only if no mutation occurs before confirmation. Preserve accepted helper; repair/remove execution is not repeated for this ledger. | NOT_RUN |
| Settings updates/support | `settings.updates.check`, `.retry`, `settings.diagnostics.copy`, `settings.onboarding.show`, `settings.advancedMode`, `settings.openDownloads`, `settings.about.github` | WIRED | Inspect updater then close; copy redacted diagnostics with clipboard restoration; open onboarding/Downloads; toggle advanced presentation and restore without enabling authoritative DHCP; review link target before opening. | NOT_RUN |
| Settings navigation | `settings.section.<general\|account\|storage\|appearance\|network\|drivers\|downloads\|recipes\|helper\|updates\|advanced>` | WIRED | Enumerate actual installed section IDs, including newer aiFeatures/security/about. Traverse by UI and keyboard; do not freeze stale section counts. | NOT_RUN |
| ISO folders | `images.isoFolders.close`, `isoFolders.keepEditing`, `isoFolders.closeAnyway` | WIRED | Open manager and close; exercise Keep Editing/Close Anyway only with test-owned real dirty state; assert saved edits are not falsely discarded. | NOT_RUN |
| ISO observations | `images.discovered.<uuid>.fastAddReference`, `.addReference`, `.verifyIdentity` | WIRED | Use eligible disposable observation; Fast Add yields pending card, exact Verify upgrades same identity or exact-byte dedup; capture post-Fast-Add and post-Verify transitions. | NOT_RUN |
| Image locations | `images.locations.close`, `.refresh`, `.retry`, `.attach`, `.detach.confirm`, `.detach.cancel`, `.pickerError.ok`, `.prepare.start`, `.prepare.cancel`, `.prepare.retry`, `.managedCopyRemoval.cancel`, `.managedCopyRemoval.execute` | WIRED | Open/refresh/close; attach only test-owned media; Cancel detach/managed-copy removal/preparation where available; distinguish actual unavailable, retry and picker-error states. | NOT_RUN |
| Image-location rows | `imageLocation.<uuid>.actions`, `.makePrimary`, `.detach`, `.deleteManagedCopy` | WIRED | Inspect exact location menu; make-primary/detach/delete only within documented test-owned fixture. Cancel user-record destructive confirmations. | NOT_RUN |
| Deployments filters | `deployments.search`, `deployments.filter.state`, `.run`, `.profile`, `.image`, `.time`, `.reset` | WIRED | Exercise search and each filter/reset with current data; record genuine empty vs filtered-empty. Do not require an empty user catalogue. | NOT_RUN |
| Deployment/client rows | `deployments.client.<copyEvidence\|copyMAC\|copyIP\|inspect\|openDiagnostics>.<session-uuid>` | WIRED | Inspect/copy/navigate only existing real immutable sessions; preserve clipboard. Missing session-dependent actions remain explicitly unexecuted. | NOT_RUN |
| Activity | `activity.search`, `activity.filter.severity`, `.pause`, `.followNewest`, `.copyReport`, `activity.event.<uuid>.<copy\|copyFullReport>` | WIRED | Search/filter, pause/follow then restore; copy redacted report and a real event through exact row/context action; preserve clipboard. | NOT_RUN |
| Diagnostics | `diagnostics.runAll`, `.copyReport`, `diagnostics.copy.<check-id>`, `diagnostics.contextCopy.<check-id>` | WIRED | Run actual checks, wait, inspect truthful result, copy summary/context for exact checks with clipboard restoration. | NOT_RUN |
| Drivers | `drivers.addSource`, `.search`, `.refresh` | WIRED | Search/refresh; open source editor and Cancel. Test-owned driver source required before any real add mutation. | NOT_RUN |
| Downloads top-level | `downloads.addSource`, `.search`, `.refresh`, `.sourceRemoval.confirm`, `.sourceRemoval.cancel`, `.historyRemoval.confirm`, `.historyRemoval.cancel` | WIRED | Search/refresh; open source editor and Cancel; open/Cancel source/history removal only for safely identified records. | NOT_RUN |
| Download source editor | `downloads.sourceEditor.name`, `.url`, `.provenance`, `.filename`, `.byteCount`, `.sha256`, `.redirectHosts`, `.architecture`, `.operatingSystem`, `.rangeRequests`, `.confirmTrust`, `.cancel`, `.add` | WIRED | Edit a disposable draft across text/picker/toggle fields and invalid/valid eligibility, then Cancel. Confirm Trust alone must not add or download. | NOT_RUN |
| Download sources/artifacts | `downloads.source.<canonical-id>.<remove\|provenance>`, `downloads.artifact.<canonical-id>.<provenance\|publisher\|downloadOnly\|downloadAndImport>` | WIRED | Inspect source provenance/publisher links and canonical identity; download/import only suitable test-owned assets. Do not touch accepted Windows media. | NOT_RUN |
| Download jobs | `downloads.job.<uuid>.<pause\|cancel\|resume\|retry\|removeHistory>` | WIRED | Exercise only state-eligible test-owned jobs. Capture actual unavailable/empty state if none; do not infer pause/resume/retry from visible history. | NOT_RUN |
| Profiles top-level | `profiles.create`, `.importImage`, `.list`, `.delete.confirm`, `.delete.cancel` | WIRED | Open Create and Cancel; open Import and Cancel; inspect list; open and Cancel deletion only if safe and exact immutable target is known. | NOT_RUN |
| Profile editor base | `profiles.editor.form`, `.name`, `.image`, `.hardwareTarget`, `.enabled`, `.default`, `.timeout`, `.installMode`, `.automatedManifest`, `.windowsSource.tabs`, `.windowsSource.access`, `.kernelArguments`, `.customScript.enabled`, `.customScript.value`, `.cancel`, `.save`, `profiles.editor.firmware.<mode>` | WIRED | Use unsaved draft or safely opened existing editor; inspect available fields, change nonsecret draft inputs, Cancel and verify original unchanged. Save requires test-owned profile. | NOT_RUN |
| Profile customization | `profiles.editor.customization.displayName`, `.notes`, `.family`, `.baseFamily`, `.release`, `.edition`, `.language`, `.architecture`, `.partitionLayout`, `.sourceMode`, `.secureBootIntent`, `.driverSourceID`, `.assetPaths`, `.recipeDraft.enabled`, `.recipeDraft.id`, `.recipeDraft.notes`, `.recipeDraft.validity`, `.observedFacts`, `.firmware.<mode>.<enabled\|arguments>` | WIRED | Exercise supported draft fields and validation without saving user profile; verify read-only observed facts. Leave secret-bearing controls out of screenshots. | NOT_RUN |
| Windows profile fields | `profiles.editor.windows.account.username`, `.password.enabled`, `.password.value`, `.productKey.enabled`, `.productKey.value`, `.setup.hideEULA`, `.hideLocalAccount`, `.hideOnlineAccounts`, `.hideWireless`, `.autoLogon`, `.bypassTPM`, `.bypassSecureBoot`, `.bypassRAM`, `.bypassStorage`, `.bypassCPU`, `.preventDeviceEncryption`, `.postInstall.enabled`, `.postInstall.command` | WIRED | Inspect labels/availability in an unsaved draft; do not copy or overwrite existing password/key/token. Cancel; no unattended-install requalification claim. | NOT_RUN |
| Profile rows/inspector | `profiles.<select\|enabled\|menu\|makeDefault\|toggle\|moveEarlier\|moveLater\|edit\|duplicate\|delete\|runPreflight>.<uuid>` | WIRED | Select/inspect/menu/edit/Cancel; run Preflight when safe. Enable/default/order/duplicate/delete require a disposable profile and separately recorded restoration. | NOT_RUN |
| Profile SMB-token ceremony | `profiles.<createSMBToken\|regenerateSMBToken\|tokenLater>.<uuid>` | WIRED | Inspect availability only. Never create/regenerate accepted profile token for UI evidence; tokenLater is only applicable to a genuine existing ceremony, never manufactured. | NOT_RUN |
| Active client catalogue status | `bootCatalogue.status`, `bootCatalogue.status.list`, `bootCatalogue.entry.<canonical-id>` | INFORMATIONAL | Inspect authoritative current entries/cache state and reconcile status; never label unavailable/unverified content Ready or force preparation for a screenshot. | NOT_RUN |
| Images top-level | `images.search`, `.search.clear`, `.filter`, `.sort`, `.layout`, `.view.compact`, `.view.compact.done`, `.manage.compact`, `.manage.compact.done`, `.organize`, `.organizeSelection`, `.locations.manage`, `.manageSources`, `.importISO`, `.import.cancel`, `.removeSelected`, `.remove.confirm`, `.remove.cancel`, `images.profileDraft`, `images.locations.prepare` | WIRED / INFORMATIONAL | Search/clear/filter/sort/layout and compact popovers; open management/import/organization then Cancel; remove only test-owned cards; preserve accepted image. | NOT_RUN |
| Image rows | `images.<inspector\|organize\|locations\|locationsCompact\|remove\|releaseSource>.<uuid>` | WIRED | Select exact card; inspect/organize/locations and Cancel; release/remove only fixture-owned records, never accepted Windows source. | NOT_RUN |
| Network | `network.interfaces.refresh`, `.interface.picker`, `.address`, `.httpPort`, `.openDiagnostics`, `.runPreflight`, `network.dependency.<canonical-id>` | WIRED | Refresh/open picker without changing production choice; inspect address/port/dependencies; run Preflight and route Diagnostics; wide/compact layouts. | NOT_RUN |
| Operations | `operations.done`, `operations.appRequest.<uuid>.cancel`, `operations.import.<uuid>.cancel`, `operations.download.<uuid>.<pause\|cancel\|resume\|retry>` | WIRED | Open/Done plus actual operation-state controls on test-owned work. Empty history only proves empty state; no invented running or retry jobs. | NOT_RUN |
| Onboarding | `onboarding.postpone`, `.back`, `.continue`, `.skip`, `.interface`, `.interfaces.refresh`, `.routerDiagnostics`, `.importISO`, `.import.cancel`, `.profile.create`, `.diagnostics.run`, `.server` | WIRED | Exercise postpone/skip/back/continue and safe import/profile cancellation with exact test authority; verify no fabricated permission, no legacy management-owner gate. Server remains Preflight-gated. | NOT_RUN |
| Helper approval | `helper.approval.openSettings`, `helper.register` | WIRED | Inspect readiness and approval routing; do not register/replace a healthy accepted helper. A real OS authorization prompt belongs to the user. | NOT_RUN |
| Library sources | `images.isoFolders.addFolder`, `settings.librarySources.addFolder`, `onboarding.addSourceFolder`, the matching `.refresh.retry` controls, `librarySources.remove.confirm`, `.remove.cancel`, `.release.confirm`, `.release.cancel`, `.pickerError.ok`, `librarySource.<uuid>.<patterns\|includePatterns\|excludePatterns\|savePatterns\|enabled\|recursive\|askEveryTime\|moveEarlier\|moveLater\|authorizeAndScan\|scan\|chooseFolder\|release\|pruneCache\|remove>` | WIRED | Use disposable folder for patterns, recursion, enabled state, order, scan/refresh; exercise picker and cancellation; remove fixture source backing a referenced fixture card and verify schema self-heal/boot truth. Preserve user sources. | NOT_RUN |
| Organization | `organization.category.add`, `.tag.add`, `.category.delete.confirm`, `.category.delete.cancel`, `.tag.delete.confirm`, `.tag.delete.cancel`, `.bulk.apply`, `.bulk.cancel`, `.bulk.categories`, `.bulk.categoryMode`, `.bulk.tags`, `.bulk.tagMode` | WIRED | Use disposable taxonomy/draft to add/edit; Cancel bulk/delete where possible; apply/remove only test-owned terms and exact selected fixture cards. | NOT_RUN |
| Organization rows | `organization.category.<uuid>.<edit\|delete\|name\|parent\|order\|cancel\|save\|bulkSelection>`, `organization.tag.<uuid>.<rename\|delete\|name\|cancel\|save\|bulkSelection>` | WIRED | Resolve immutable category/tag; rename/edit/order/parent in test-owned draft; Cancel or save/revert only owned records; verify no user assignments changed. | NOT_RUN |

## Image Library stability and inspector-semantic reconciliation

The accepted Pass 09 result replaces the old native `.inspector` feedback path
with a stable hosted trailing column, 1020-point detail threshold, 24-point
hysteresis, fixed 310-point width, coalesced/deferred geometry updates, preserved
user intent, live immutable selection, and hidden-focus safety. V14 authority
precedence places that accepted result/current handover above older V10
implementation-specific instructions.

The old `d67eca2` contract clears persisted intent on forced dismissal until
explicit re-presentation. The accepted hosted design preserves intent across a
width-imposed hide and restores it when the fit policy permits. These are
**different semantics**. Test the accepted stable hide/restore behavior, intent
off staying off, intentional user re-presentation, absence of oscillation and
crash, and focus safety. Do not regress the installed product to satisfy stale
wording or write `forced_dismissal_latch_tested=true` for an intent-restoration
test. Retain the old field as false/unperformed with this explicit supersession
in a hashed companion adjudication record. The unchanged legacy validator
cannot canonical-PASS that record; schema validation is not permission to lie.

| Required installed scenario | Required observation | Fresh result |
|---|---|---|
| Cold launch → Image Library | One exact PID/window; no hidden relaunch | NOT_RUN |
| At least 20 counted Image Library away/back, sidebar and inspector transitions | Timestamped transition timeline; affected ~1280-point default, narrow and wide widths; intent on/off; keyboard/sidebar path | NOT_RUN |
| Actual empty library | Record genuine catalogue state without deleting user data; filtered-empty alone is insufficient | NOT_RUN |
| Populated library, pendingVerification and attached cards | Exact immutable card/source IDs, truthful Ready/availability states | NOT_RUN |
| Immediately after eligible Fast Add | Same pending card/UUID and non-Ready truth; no arbitrary unrelated fixture count | NOT_RUN |
| Immediately after Verify Identity / Verify Again | Same-card upgrade or exact-byte dedup; stale bytes downgrade claims | NOT_RUN |
| During/after source refresh and source removal self-heal | Real listing change; referenced card remains valid as a catalogue record without illegal boot claims | NOT_RUN |
| Bundled Gemma UI/enrichment | Real AI-suggested label, host review distinct from confidence, safe empty/long/malformed explanation, deterministic fields preserved; unavailable output stays explicit | NOT_RUN |
| FailureInsight/experimental model UI | Render only actual runtime output; state DETERMINISTIC_ONLY honestly where applicable; no invented diagnosis or promoted shadow result | NOT_RUN |
| Final stability evidence | Same before/after PID, unified-log slice, crash-directory query and new report scan for NSGenericException/Update Constraints plus any other crash/fatal/uncaught exception; no server ownership loss | NOT_RUN |

The 50-transition Overview/Deployments test is additional stability evidence;
it cannot substitute for any missing Image Library row. A separate
AppKitDialogBridge/NSAlert sheet-close SIGSEGV is a different defect family and
must not be labelled as the original constraint-loop regression.

## Matrix, accessibility, operational state, and final exit

| Coverage lane | Completion requirement | Fresh result |
|---|---|---|
| 16-case appearance matrix | System/Light/Dark × minimum/default/large/fullscreen, then four system accessibility profiles; all nine routes, exact foreground/window/geometry guards, named hierarchy **and named screenshot** for each required state | NOT_RUN |
| Required size pressure | Include 900×620, 1420×880, affected ~1280-point class, narrow and wide/fullscreen; enumerate current displays/scaling instead of assuming September 4 coordinates | NOT_RUN |
| Screenshot transport proof | Forward `PXE_UI_CAPTURE_SCREENSHOTS` into the XCTest runner using supported runner environment forwarding; confirm emitted named screenshot attachments by export. Shell/app environment alone is insufficient | NOT_RUN — initialization BLOCKED |
| Main native controls and transient surfaces | Toolbar/sidebar/window/menu behavior, Settings/About/onboarding, sheets/popovers, inspector and Network adaptation; direct actions plus stable rendering | NOT_RUN |
| Actual accessibility preferences | Current system settings readback before/after each change, rendered result, original-value restoration; app-only overrides are labelled rendering overrides, not system-setting proof | NOT_RUN |
| Keyboard and focus | Keyboard-only navigation/actions, menu shortcuts, Full Keyboard Access, exact focus handoff, hidden inspector not in focus/AX path | NOT_RUN |
| Accessibility audit and VoiceOver | Inspect actual labels/order/actions and bounded spoken traversal where available; retain exact manual vs automated coverage and platform failure artifacts | NOT_RUN |
| Known platform limitations | Remeasure Parent/Child instability, transient-menu AX enumeration, exact Overview scroll-edge contrast exclusion and VoiceOver enablement/testmanagerd failure. Historical limits are neither fresh FAIL nor PASS | NOT_RUN |
| Localization/long text/supported scaling | Record actual locale and supported text scaling; real localized/pseudolocalized or long-label fixture with clipped/overlap/focus checks. Existing English route screenshots do not prove this | NOT_RUN |
| Truthful empty/loading/error/Offline/Online | Capture real state and matching authoritative status; no fake operational state for images. Readiness → Preflight result → Start → actual Online precedes any scripts | NOT_RUN |
| Visible Quit and final cleanup | Normal Stop first where serving; visible Quit/Exit through product UI; expected PID exits once, no hidden relaunch/crash, no PXE/SMB children/listeners, persistent root runner retained; settings/profile/source preservation verified | NOT_RUN |

CP11 may close only after actual evidence adjudicates every applicable row and
names the precise accepted limits. No physical-client, Secure Boot, soak, final
release or CP12 performance claim follows from a UI result.

## Pinned skill supply-chain reconciliation

This documentation subtask used the installed release-evidence instructions and
read the project-skill-audit routing. It reused the accepted project audit and
retained session mapping; it did not restart a repository-wide audit or install
skills. The four required historical skill entry-point hashes and the Apple
article reference were independently rehashed on 2026-09-08 and match Pass 09:

| Installed path under `/Users/terry/.codex/skills/` | Fresh SHA-256 | Relation |
|---|---|---|
| `liquid-glass/SKILL.md` | `cf184b7c9f3adde2a1b684103619bfb29105c6979d7ac7a48f73743ec9105050` | MATCH |
| `liquid-glass-motion/SKILL.md` | `f2ec5a727e6390c54b1204a2210504061138bd72ef5097b00ff2aa350add5ac1` | MATCH |
| `apple-motion-feel/SKILL.md` | `88d984e59f3114f2e0b73e1ab0ac334c1a77fbe09b00de3049c94f78be2f34b3` | MATCH |
| `apple-swiftui-custom-liquid-glass/SKILL.md` | `31699001e84627277514790e6b34e7f28afbdbcb60b31f29422b69378c0d948d` | MATCH |
| `apple-swiftui-custom-liquid-glass/references/official-article.md` | `e9b29ad4e566c1814680c167a7a7daee46fafd3bad4b6e03f288c4767278f10c` | MATCH |
| `liquid-glass/references/availability-and-sdk27.md` | `ae04c7a738fd6370f64c6c191aa048d53df08bfcd122b107dd58326dc0033ce1` | Measured; no historical hash supplied in the Pass 09 record |

A hash match is only entry-point provenance. It does not re-attest the entire
37-file upstream supply chain, prove a skill was applied to all tested behavior,
or provide an installed UI result. The UI owner records complete applicable
skill reads and environment provenance for its execution lane.

## Evidence-manifest contract and exact sealing steps

The installed V10 schema currently requires **`schema_version="3.0"` and
`runbook_version=9.0`**. The introductory 1.8/7.6 values in
`07_EVIDENCE_MANIFEST_CONTRACT.md` are stale. Use the schema/validator actually
read and hash those authority files. Required top-level keys are
`schema_version`, `runbook_version`, `pass_id`, `run_id`, `started_utc`, `result`,
`authority`, `source`, `qualification_identity`, `tooling`, `commands`,
`artifacts`, `cleanup`, and `redaction_scan`.

1. Finish or bound the campaign first. Preserve all failed/blocked attempts in
   their original roots. Record UTC, host OS/Xcode/SDK/compiler, actual display
   and accessibility settings, source/harness identity, candidate bytes,
   receipt/signatures, settings deltas, PIDs and service state, commands with
   expected/observed outcomes/exit codes, and exact row-level dispositions.
2. Bind source `head` to the captured worktree commit, with SHA-256 of normalized
   `git status --porcelain=v1 --untracked-files=all`. Record dirty attributable
   harness/document changes separately. The accepted installed product source
   is `3e9a4137...`, not the later harness/document HEAD: use
   `qualification_identity.subject_kind=INSTALLED_HISTORICAL_PAIR`, relation
   `HISTORICAL`, and `current_tip_gate_closure_allowed=false` when that is the
   actual relationship. Include `authority_override` naming the resume/Pass 10
   authority and exact Build 116 target; never represent current HEAD as the
   installed product merely because its bytes are intentionally unchanged.
3. Keep direct `gate_ids` confined to gates directly qualified by this campaign.
   S37 is the intended CP11 direct scope when its evidence qualifies it.
   Historical S35/SMB gates belong only in `reviewed_gate_ids` with retained
   references; do not add S20/S21 or close CP10 again. While no S37 method has
   executed, use empty direct scope and record S37 as reviewed/open if needed.
4. Populate actual `tooling` fields. This desktop task uses apps/MCP and declared
   multi-agent assistance; approval is `never` and sandbox is
   `danger-full-access`. Do not label disabled or canonical anything used.
   The unchanged validator's canonical PASS profile conflicts with this real
   context, as it did in accepted Pass 09. A truthful schema-valid `SUBSET`
   execution-substrate label is separate from an independently adjudicated
   product result. A current blocked campaign remains `BLOCKED`; never use
   `SUBSET` to hide an unexecuted requirement.
5. Populate `ui_stability` only from live measured facts. The validator's
   PASS_11 PASS branch requires at least 20 transitions; identical PIDs; no
   relaunch/crash; all empty/populated/pending/attached/post-Fast-Add/post-Verify,
   narrow/wide, constraint-signature and forced-latch flags true; and hashed
   evidence references. The old latch requirement conflicts with accepted
   hosted intent restoration. Preserve this mismatch in a companion artifact
   and truthful manifest; do not change the field or validator to claim success.
   Source refresh/Gemma/explicit state semantics also need row-level evidence
   even though the legacy boolean schema does not fully represent them.
6. Copy final result/ledger/limitations/index and the inspector adjudication
   into an immutable evidence location before hashing, or bind their exact
   committed blobs. Do not hash mutable working docs and then silently edit
   them. Include every referenced command log, summary, exported screenshot,
   hierarchy, preference/identity snapshot, crash/log scan, failure artifact,
   and cleanup/redaction record. Any `ui_stability.evidence` reference must have
   a matching entry in `artifacts`. Add provenance/model artifacts if Gemma UI
   claims rely on the included model tier.
7. Use only the runbook's canonical `hash_evidence_artifact.py` /
   `evidence_hashing.py` implementation. Files use `file`/`file-sha256`, exact
   SHA-256 and size. XCResults and other bundles use
   `directory`/`tree-manifest-sha256`, equal `sha256` and
   `tree_manifest_sha256`, and `size_bytes=null`. Write each canonical tree
   manifest outside the directory it hashes. Absolute artifacts resolve
   literally; relative artifacts/tree-manifest paths resolve from the evidence
   manifest's directory. Avoid a self-referential root-directory hash.
8. Retain a redaction scan and inspect shareable screenshots for credentials,
   private data/paths and protected SMB secrets. Mark restricted diagnostics
   `RESTRICTED`; do not publish them as product screenshots. Required cleanup
   and redaction must be PASS before a product PASS is accepted.
9. Write `E/evidence-manifest.json`, using only schema-supported fields and
   exact outcomes. Document-only statuses such as OPEN/NOT_RUN are not valid
   top-level manifest result enums. Supported values are PASS, FAIL,
   INCONCLUSIVE, BLOCKED, HUMAN_GATE, OUT_OF_SCOPE, SUBSET and RUNNING.
10. Run structural/semantic plus artifact and authority verification with the
    actual runbook validator, retain stdout/stderr and exit status, and seal
    the final manifest hash in the evidence index after all referenced content
    is frozen. Validation success means schema/hash integrity; it does not
    transform a BLOCKED/SUBSET record into product PASS.

Concrete verification command after the owner writes the manifest:

```sh
python3 /Users/terry/Documents/PXE/CODEX_LUNA_R0_RUNBOOK_V10/validate_evidence_manifest.py \
  /Users/terry/Documents/PXE-Evidence/2026-09-08/pass11-installed-ui-build116-20260908T051724Z/evidence-manifest.json \
  --verify-artifacts --verify-authority \
  --repo-root /Users/terry/Documents/PXE
```

Use absolute authority paths for worktree-specific records and original
untracked runbook paths so this `--repo-root` cannot resolve a similarly named
but different file. No final manifest has been written or validated by this
documentation subtask.
