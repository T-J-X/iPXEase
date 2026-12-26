# PXEase native UI modernization — 30 September 2026

This records the native GUI revamp and its candidate evidence. Corrected Build
117 is installed and verified, with bounded GUI/lifecycle results in the
[installed baseline](INSTALLED_BUILD117_2026-09-30.md). **R0 and CP11 remain
OPEN.**

Build 118 is a **retained, uninstalled checkpoint**: source gate and universal
paired packaging passed; signed GUI build v6 passed, but fifteen GUI checks
remain unrun behind the shared-desktop dialog. The owner rejected its icon and
authorized Build 119 work: six selectable icon variants and deeper ISO/Gemma/
profile review. Fresh evidence is required for those changes; earlier results
retain their original candidates below.

## Candidate and evidence boundary

- Opening source HEAD: `39e5497a5aa30637e6a37435652bf94d28700b6c` (`39e5497a`),
  saved-checkout `master`. The revamp is the source delta after this opening
  revision; package qualification records its committed source identity.
- Initial committed revamp base:
  `0f3c2d8111b4267dd548ce1ca92d38a5bd861946`. Corrected package source is
  `76e52ec4fdc5a9aaaa3bd7cd1213dc3287ffa72f`, tree
  `325e8caf78f0a63516005ac4c2b3732f401d77d0`, including the verified compact
  firmware label correction.
- Historical accepted predecessor: installed Build 116, source
  `3e9a4137aced4932595794f8ffd3b5a230b1c82a`. Its identity and retained S35/Q2
  results remain in [PASS10_FINAL_IDENTITY.env](PASS10_FINAL_IDENTITY.env).
- First Build 117 package: build **PASS**, now **SUPERSEDED_UNINSTALLED**. It was
  built from `0f3c2d8111b4267dd548ce1ca92d38a5bd861946` before the last label fix,
  under `dist/app-completion-build117-20260930`; `build117-package.log` retains
  its package and app/helper signature output. It is not the final candidate.
- Corrected paired Build 117 passed packaging under
  `dist/app-completion-build117-20260930-final`. The first installation attempt
  failed on the package path after authorization. The same-hash staged retry
  subsequently installed successfully. Corrected read-only verification passed
  all eleven checks, with receipt 117 and idle runner PID 521; complete app-byte
  equality passed. The initial collector failure and original failed attempt
  remain retained in the [installed result](INSTALLED_BUILD117_2026-09-30.md).
- Evidence root:
  `/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-01`.
  `gui-before/` records the opening installed UI. `gui-after-preview/` records a
  signed intermediate refinement, before the full revamp below. Neither is
  final-revamp GUI acceptance. `gui-revamp-final/` contains signed v3 manual
  evidence; its directory name does not certify subsequent source fixes.
  `gui-revamp-v4/` retains the later bounded Light/AX/startup observations.
  `gui-installed117-20260930/` retains the installed Release baseline.
  `PXEase-Website/` is outside this native scope.
- Follow-up source evidence:
  `/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02`.
  Opening HEAD `63823e7df80a5a3a778e05921bf9b0f80bc42921` plus the attributed
  dirty source snapshot targets intended Build 118. Its signed Debug preview,
  pre-repair source gates and failed GUI test results are separate from
  installed Build 117. Later retained Build 118 uses committed source
  `00ca409ed1682d2c4334568980bf9ff8180ad634` and has a Release package; it is
  not installed. Build 119 changes and qualification remain separate.

## Research and design

[Design research](../design/NATIVE_APP_DESIGN_RESEARCH_2026-09-30.md) retains
Apple guidance and direct review of **11 official images from eight products**:
Proxyman 6, OrbStack, Raycast, TablePlus, Linear, Vercel, Railway and Docker
Desktop. Image/source provenance is in `design-references/sources.json` under the
evidence root. References inform composition; they do not prove vendor or PXEase
behavior.

The revamp combines native Liquid Glass commands and navigation with readable
layered work surfaces, compact headers, adaptive data views, useful selection
actions and a clear media → profile → network → checks → Start workflow.
Technical identifiers and long evidence descriptions use disclosures. The native
split-view workspace and stable hosted inspector remain; app/helper authority,
service composition and publication gates are preserved.

## Implemented behavior

| Area | Current source behavior |
| --- | --- |
| Shell and navigation | Compact brand and destination rows, grouped Prepare/Deploy/Observe labels, Settings and a real network-status shortcut. Native toolbar adds New (Import ISO / Setup Assistant), Command Search, a truthful status/endpoint shortcut, Operations, Start/Stop and Details. Native visibility priorities preserve essential commands as space narrows. |
| Overview | Expressive status-derived hero with one real next action; four metrics for prepared media, enabled profiles, selected/serving network and observed clients; compact actionable setup and client boot menu. Real saved operations and this-launch requests share a useful summary. Empty report cards disappear; service identifiers and local test-client limitations stay disclosed. An enabled degraded Stop never implies readiness to Start. |
| Network identity and service evidence | Offline local selections are labelled Selected; current serving values require confirmed service evidence. Stale values remain context, unavailable telemetry stays unavailable, and placeholder service addresses are not presented as configured endpoints. Compact boot-stage rows reveal one selected evidence/remedy panel, with interface configuration and preflight actions kept accessible. |
| Image Library | Compact title/count/import row and adaptive Search/Filter/Sort/Layout strip; table columns adapt to the actual detail width. Selection actions expose Details, Locations, Organize and Copy, with double-click Details and a calmer table background. Import selects the newly admitted identity; ambiguous concurrent same-name additions are not guessed. |
| Boot Profiles | Search and state filters, denser rows with real enable/default/edit actions, and one Preview/Published panel. Selected blockers point to actual remedies. Catalog configuration intent is editable when its prerequisites permit; enabled/default metadata never bypasses publication, firmware or automation checks. |
| Command Search | ⌘K searches actual loaded images, saved profiles, destinations and supported commands. Ranked, bounded results retain UUID identity; keyboard navigation skips disabled mutations. Opening a result reveals that catalog record. Modal handoff waits for dismissal and rechecks that the record still exists. |
| Setup Assistant | Deterministic guided media/goal/firmware review works without AI. Explicitly requested optional Apple `SystemLanguageModel.default` advice explains a restricted projection of setup facts and selects only offered next steps. Unavailability, invalid output, cancellation and timeout retain usable guidance. Review opens an unsaved, disabled, non-default draft in the Profile Editor; advice does not save, enable, publish or start services. |
| AI and network settings | AI Features presents optional Apple setup advice separately from the retained Gemma 3 270M ISO-recognition toggle and model status. Both remain advisory. Real storage/network settings links replace dead account workflows; network configuration keeps its existing helper and owner prerequisites. |
| Gemma startup | Ordinary status checks previously constructed Core ML and generated a token. Production now checks the sealed model files without inference; the first authorized classification loads the engine. Explicit runtime compatibility qualification remains separate. |
| Compact details | Explicit Details sheet works at narrow widths without changing durable inspector intent. Navigation cancels queued follow-ups. Import, Operations, organization, locations, Command Search and Setup Assistant defer until details close; sibling workflows cannot stack over an attached sheet. |
| Operations and downloads | Saved-history requests run independently of taxonomy loading and transfer polling; loaded history survives stale/error/cancelled refreshes. Active transfers, completed downloads and operation-specific recovery remain actionable. Follow-up source adds Show in Finder for a verified retained Download Only file and Show in Library for the actual imported image, with authority/path checks and current blocker help; these are not in installed Build 117. Download browsing leads with catalog/custom-source actions; release/integrity detail is disclosed and verification policy remains enforced. |
| Clients, activity and diagnostics | Compact utility/action strips and selected evidence replace repeated no-data cards. Unknown, stale and observed telemetry remain distinct. Missing setup prerequisites lead to real network, media, profile or diagnostics actions; unavailable observations are not fabricated. |
| Source folders and drivers | Reconnect Folder guidance explains missing/stale/denied access with original error details available. Driver inspection runs off the UI thread with single-flight progress and authority revalidation before commit; inventory survives refresh failures and retains inventory-only scope. |
| App identity | The 117/118 layered icon attempted the original P / split optical-disc X / branching-node motif. The owner rejected that representation on 30 September; six distinct selectable Settings variants are now requested for Build 119. Historical packaging/signature results do not establish visual approval. |
| Launch and tooling | Normal `run.sh` launch opens the installed app once without sudo, implicit reinstall or automatic PXE start. Runner-only automation entitlements survive project generation. Root AGENTS/SKILLS describe ownership, practical routing and current-versus-historical evidence. |

## Integrated review fixes and regression coverage

The source also corrects lifecycle and accessibility details found during
review. Cancelling a view-owned history poll restores idle without inventing an
error or discarding loaded history/freshness. Saved history polls separately from
transfer updates: 5 seconds with active work, 15 seconds when idle and 30 seconds
after errors; Overview backs off failed history refreshes to 30 seconds.
Accessibility containment preserves child control identities in compact details,
Setup Assistant, generation progress and the selected-profile next step. Command
Search exposes its selected result trait. Prepared-media copy describes local
readiness without claiming client-boot qualification.

Signed v3 inspection found additional width and accessibility issues. Changes
add containment to the detail host to stop its identifier from
replacing child screen/control identifiers; bound the assistant viewport; add
direct remedy buttons and defer their navigation until the assistant closes.
The advice prompt now distinguishes its proposed disabled draft from unknown
existing saved profiles. These fixes and the per-chunk hashing/autorelease pools
passed v8. Signed v4 confirms unique profile/setup identifiers, a bounded
assistant viewport, wrapped advice and actual deferred remedy navigation.
It also found the firmware picker at 609 points inside a 600-point sheet. The
visible automatic option is now shortened to “Automatic” with its validation
explanation in help. Ten assistant tests pass after this final copy correction;
the signed v5 build and targeted width check subsequently passed.

Meaningful coverage includes:

- Imported identity selection, duplicate basenames and ambiguous concurrent
  additions; existing batch cancellation remains covered.
- Compact inspector intent, deferred sibling workflows, sheet guards and
  cancellation of queued work during navigation.
- Saved failed publication visibility across launches, separate saved/request
  identities, status-derived next actions and degraded Stop presentation.
- Ranked catalog search, result bounds, stable identity, keyboard selection,
  removed-record revalidation and explicit workflow requests.
- Optional advice availability, bounded/allowlisted output, restricted prompt
  data, deterministic disabled drafts, cancellation, timeout and late-result
  rejection.
- Supported profile intent versus publication eligibility, invalid firmware and
  media, guest-SMB restrictions, and driver authority/single-flight behavior.
- Operation-only requests, coalescing, first-load recovery, stale retention and
  cancellation restoring idle; launch behavior and semantic status contrast.

`revamp-focused.log` records **54 tests in six suites passing**. This focused run
predates later integrated changes. The subsequent v8 gate passed **1,447 Swift
Testing tests plus one XCTest**, including all logic, hashing and AX fixes.
The final label-only correction follows that gate;
`setup-assistant-final-copy-tests.log` records **10 assistant tests passing in
0.043 seconds**. The separate signed v5 GUI width check also passed, as recorded
below.
`setup-assistant-inference-v2.log` records **one actual native-model test covering
three scenarios, passing in 5.839 seconds**, after a latest-source SwiftPM build
of 12.02 seconds: manual profile review, unsupported UEFI and blocked media.
Apple `SystemLanguageModel.default` returned the proper `reviewProfile`,
`reviewFirmware` and `prepareImage` remedy IDs and explicitly treated existing
saved-profile state as unknown in all three cases. This verifies the revised
draft-versus-saved prompt. The earlier `setup-assistant-inference.log` PASS of
4.545 seconds remains historical evidence. Neither run proves client boot,
service startup or automatic profile creation.

Signed v3 manual evidence contains all nine destinations at 900 × 620 and
1,420 × 880 in Dark appearance. All 18 route screenshots were reviewed without
additional main-page blockers.
Bounded assistant checks passed: actual Generate output, Cancel Generation,
review of a disabled Windows BIOS draft in the editor followed by Cancel without
Save, and Open Diagnostics followed by opening the toolbar palette (23 results).
These observations validate those paths in v3, before the newer fixes.

Signed v4 executable SHA-256 is
`9f7404aa3df2e467340bfdbe4f27c9d0c4f3b9d9f18143ed066fdf835298fb10`.
Overview, Images, Profiles and Network passed visual checks at both supported
sizes in Light appearance. The actual hierarchy has one `screen.profiles`, one
`profiles.setupAssistant` and one `workspace.detailHost`, with distinct enabled
profile controls. Windows setup text and generated advice stay inside the sheet;
advice text measured 524 points. Disabled-draft review/editor Cancel and
Diagnostics → palette → Close passed with native buttons. The remaining firmware
segment overflow prompted the v5 copy fix above. Settings AI → Assistant and
compact Details handoffs were not repeated in v4; their earlier evidence remains
version-specific.

The v1 XCTest attempt remains **3 PASS / 6 FAIL across nine tests** in
`gui-revamp-tests-v1.log` and its `.xcresult`. An unrelated SecurityAgent dialog
blocked keyboard/search input, but the subsequently confirmed detail-host
identifier inheritance is an independent app accessibility defect. The failed
run is not waived or wholly attributed to the system dialog. Its keyboard and
typed-search failures now have later bounded installed Build 117 observations
that passed; the next-source eleven-test automation retained eight passes and
three failures, and its three-test retry failed. Further repairs need fresh
validation. Broader
Light/accessibility acceptance remains open. The unrelated RevAMPed dialog
cleared and installation completed. The final-label check passed in the rebuilt
v5 candidate. The four Light routes above are a
bounded pass, not a claim that every Light screen and keyboard path was tested.

## Validation status at handoff

| Check | Status | Evidence / next update |
| --- | --- | --- |
| Focused revamp regressions | **PASS — earlier source subset** | `revamp-focused.log`: 54 tests / six suites; predates later integrated changes. |
| Actual optional Apple advice | **PASS — latest prompt, three bounded scenarios** | `setup-assistant-inference-v2.log`: one native inference test, 5.839 seconds after 12.02-second SwiftPM build; appropriate remedy IDs and unknown saved-profile state in all cases. |
| v7 native repository gate | **PASS — recorded source snapshot** | `make-check-revamp-v7.log`, exit 0: 39 integration + 350 app + 926 service + 132 core Swift Testing tests (1,447), plus one XCTest. Universal `arm64 x86_64` build, payload/license checks, deterministic project generation and Q2 scaffold smoke passed. Includes Gemma lazy loading and palette accessibility correction; precedes the latest GUI fixes. |
| v8 repository gate | **PASS — logic/hash/AX snapshot, before final copy** | `make-check-revamp-v8.log`, exit 0: 39 integration + 350 app + 926 service + 132 core Swift Testing tests (1,447), plus one XCTest. Universal `arm64 x86_64` build, payload/license checks, deterministic project generation and Q2 scaffold smoke passed. Includes detail-host containment, assistant viewport/remedies/deferred navigation, draft-state prompt contract and per-chunk hash autorelease pools. |
| Final assistant copy regressions | **PASS** | `setup-assistant-final-copy-tests.log`: ten tests / one suite, 0.043 seconds; final Automatic label follows v8. |
| Signed v3 manual GUI | **PASS — bounded Dark workflows** | `gui-revamp-final/inspection.md`: all 18 nine-route screenshots at 900/1,420 reviewed, Generate/cancel, disabled draft editor review/cancel and Diagnostics-to-palette handoff. |
| v1 native UI automation | **FAIL — 3 PASS / 6 FAIL** | `gui-revamp-tests-v1.log` and `.xcresult`; keyboard blocked by SecurityAgent and independent app identifier inheritance confirmed. Rerun after fixes and input blockage resolution. |
| Signed v4 manual GUI | **PASS — bounded Light/AX/handoff checks, with one defect** | `gui-revamp-v4/inspection.md`: four Light routes at both sizes, unique screen/setup IDs, Windows/advice wrapping, draft editor Cancel and Diagnostics-to-palette. Firmware picker overflow found; the final label fix is verified in v5 below. |
| Signed v5 final-label GUI | **PASS — targeted final correction** | `gui-revamp-build-v5.log` / `.xcresult`, strict deep signature verification and `gui-revamp-v5/` native captures. Executable SHA-256 `fdab016dd6c90120c9e522d1d7aef996e7b6b3ccdc537456fe6d0970bd5ae343`. Initial Ubuntu and long Windows firmware picker width is 304 points, fully inside the 600-point sheet; actual BIOS then UEFI selections update correctly, without saving. Keyboard/typed search was blocked by RevAMPed SecurityAgent in that specific run; later installed keyboard evidence is recorded separately. |
| Real-catalog startup memory | **PASS — bounded observed v4 run** | `gui-revamp-v4/startup-light/`: canonical LaunchServices PID 6154, two images / seven enabled profiles loaded; first 0–30 seconds RSS peak 454480 KiB, sample retained footprint peak 351.6M at about 79 seconds, settled footprint 170.0M. Did not reproduce v3 12.0G; no broader performance guarantee. |
| First Build 117 package | **PASS build — SUPERSEDED_UNINSTALLED** | `build117-package.log`, `dist/app-completion-build117-20260930`; source `0f3c2d8`, before final label correction. Excluded from final candidate acceptance. |
| Corrected paired Build 117 package | **PASS** | `build117-final-package.log`, exit 0; fresh `dist/app-completion-build117-20260930-final`. Source `76e52ec4fdc5a9aaaa3bd7cd1213dc3287ffa72f`; universal Release archive, production content/license verification, qualification checksums, app/helper signatures and exact pairing passed. `build117-final-artifact.json` records package SHA-256 and final identity. |
| First Build 117 installation attempt | **FAIL** | `install-build117.log`: administrator authorization succeeded, then `installer` rejected the Documents-folder package path as invalid. Protected-folder access is a possible cause, not established by that error alone. No receipt change to 117 occurred. |
| Staged Build 117 installation retry | **PASS — installation** | `install-build117-staged.log` records the successful upgrade followed by a **BLOCKED** initial collector result. Same verified package hash; receipt, bundle version and source subsequently match 117. The [installed result](INSTALLED_BUILD117_2026-09-30.md) preserves the failure and observer-only CLI correction. |
| Installed Build 117 identity / bytes | **PASS** | `installed-build117/20260930T124448.339583Z/`: eleven privileged identity/idle checks, exact both-architecture pairing and no idle owned sockets/children. `installed117-byte-comparison.json`: 284 entries, 160 regular files, 227,847,978 bytes, zero differences from the corrected packaged app. |
| Installed Build 117 GUI / idle lifecycle | **PASS — bounded navigation/keyboard/state/Quit subset; findings retained** | [Installed result](INSTALLED_BUILD117_2026-09-30.md) and `gui-installed117-20260930/inspection.md`: nine routes/two widths, 20 same-PID transitions, actual typed command/image search, disabled/non-default draft Cancel preserving seven profile IDs, preflight ten PASS without Start, two normal idle Quits. Profile-editor geometry **OPEN**, duplicate Settings-to-Assistant main window **FAIL**, stale renderings **OPEN**. Post-Quit process-only observation does not extend prelaunch privileged socket verification. |
| Whole-project guidance and frozen-runbook preservation | **PASS — documentation review only** | Full canonical plan/handoff and applicable complete runbook authorities reconciled in [the current project runbook](PROJECT_COMPLETION_RUNBOOK_2026-09-30.md), AGENTS.md and SKILLS.md. `v14-preservation-validation.log`: unchanged historical V14 packet passes `--require-final`, `PASS_FINAL (0 note(s))`. This is not current product qualification. |
| New-candidate live PXE/SMB qualification | **NOT_RUN** | Preserve preflight, explicit Start/Stop, exact media/profile identity, terminal outcome and cleanup evidence. |

The corrected package is
`PXEStudio-local-helper-0.1.0-117-20260930T085111Z.pkg` (81,263,530 bytes),
SHA-256 `f97a7994ba73215eb5c2c0af7c23874c89ad06a7de4909f18b048afc0314d6ce`.
Packaged application CDHashes are `ff87e39c03726fc4de6010479419fdc8e6c4cd16`
(arm64) and `a0a3bc1e0756de301ed38084d46b69d5e6ddd260` (x86_64). The exact
helper pair is retained in the artifact/build evidence. This private local
package does not claim Developer ID signing, notarization or public release
qualification.

The final v5 native AX search check also passed: setting a no-match query produced
zero results and exactly one `palette.empty` group, then closed cleanly. This
checks the actual search binding and corrected empty-state accessibility;
physical keyboard navigation and typed input were blocked by the unrelated
RevAMPed SecurityAgent prompt during that run. It subsequently cleared; fresh
actual installed keyboard and typed-search checks passed in
`gui-installed117-20260930/`. See the separate candidate-bound reports rather
than extending `gui-revamp-v5/inspection.md` to later outcomes.

The startup one-token Gemma probe was removed and lazy production assembly was
verified. The earlier 8.2-second direct-executable sample did not establish full
catalog loading and remains insufficient evidence by itself. The later v4
canonical launch sampled from startup through the first 30 seconds and confirmed
the actual two-image/seven-profile catalog before its settled sample. The
12.0G peak did not recur in that run after the scoped hashing change. This closes
the bounded observed regression on this catalog/run; it does not establish
universal memory behavior, long-run performance or client-boot throughput.

`make-check-v5.log` is a **passing intermediate gate** for the earlier refinement:
39 integration, 319 app, 926 service and 132 core Swift Testing tests (1,416 total),
plus one XCTest session-registration/expiry test; universal `arm64 x86_64` app
build, pinned payload/license checks and Q2 scaffold smoke also passed. These
results do not certify the later full revamp. Earlier Keychain package-resolution
stall evidence remains in `xcode-resolution-sample.txt`; the check/archive uses
Xcode's `-packageAuthorizationProvider netrc` with the existing pinned versions,
checksums and signing policy. Scaffold validation does not establish live PXE.

## September 30 retained Build 118 checkpoint; Build 119 scope

| Boundary | Disposition / exact evidence |
| --- | --- |
| Integrated local source commit | `f43212260e11f60f5121e46696c141765a31fed6`, tree `2a683489b6252764e3fd993f2653a3ead37b098b`, `2026-09-30T16:23:25.725347Z`; [commit record](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/refactor-source-commit.json) binds the same compiled source bytes from the passing dirty-snapshot gate. No push established. |
| GUI build v5 | **FAIL**, exit 65, only two test-runner references to internal `StudioControlID` at lines 3406/3416. [Repair](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/gui-build-v5-repair.json) uses existing `images.view.compact` AX string; production unchanged, failed logs/xcresult retained. |
| Test-only successor / package source | `00ca409ed1682d2c4334568980bf9ff8180ad634`, tree `575b38c19290888b745389c50fa57434756ab56d`; UI-test identifier fixes and SKILLS black-box guidance, two files / six insertions / two deletions. Production Sources/Scripts/generated project bytes unchanged from `f4321226` and the full-gate source. |
| Signed GUI v6 build | **PASS**, `2026-09-30T16:26:57.243304Z`: [candidate](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/gui-candidate-v6.json), arm64 Debug, strict deep signature PASS, executable SHA-256 `4a2571c6fda2043c4612d499e5ac7b00f347a126d3ee46cc9ff2229010128719`. Fifteen interactions **NOT_RUN**, blocked by unrelated ReelFinch Documents dialog. Installed 117 pairing remains separate. |
| Build 118 paired universal Release package | **PASS**, exit 0, `2026-09-30T16:32:54.852132Z`: [package record](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/build118-package-run.json); `dist/app-completion-build118-20260930/PXEStudio-local-helper-0.1.0-118-20260930T162830Z.pkg`, 81,347,591 bytes, SHA-256 `084b38d5265d9709ba508a2fd78c998ccd371e2d4109b772e372a4d3adcdfee6`, exact `00ca409e` source/tree above. |
| 118 acceptance / installed state | **OPEN / NOT_RUN**: retained checkpoint, not final or installed. Build 117 remains installed; R0/CP11 OPEN. |
| Owner-directed Build 119 | **OPEN / planned**: six distinct icon variants selectable in Settings, visibly preserving P / split-X ISO-disc / branching nodes; deep ISO recognition/readiness, Gemma admission/usefulness and profile workflow audit; concrete new build and fresh affected qualification. No new implementation or acceptance inferred from 118. |

The owner rejected the attempted icon representation on 30 September. The
requested six variants and selection workflow are new scope; “logo restored”
is not an accepted current design result. Preserve historical technical PASS
identities while auditing recognition, readiness and profile utility; generated
advice does not authorize profile save, publication or PXE Start.

## September 30 integrated refactor checkpoint — source gate PASS

Twelve reviewed app/service/test patches across 29 files are now integrated:
eleven in
[initial composition](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/refactor-source-integration-v1.json)
plus the final independently reviewed
[Profile Save patch](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/refactor-profile-save-integration.json),
SHA-256 `dd56e2268a16bd9601ea7a336378a7c34637300ed4638eec43762183a52c7d62`.
The source adds journal batching, bounded inspection, copy-digest work,
catalog-cache coalescing and reused profile eligibility; persistent library/
network/profile controls, status recovery and extracted Settings pages; Gemma
on-demand readiness/authority updates and live Profile Save feedback. The new
Settings file is in the regenerated project. No measured speedup, GUI result
or installed acceptance follows from applying these changes.

| Integrated-source check | Current status |
| --- | --- |
| Focused v1 | **FAIL — compilation**, exit 1: `refactor-focused-tests-v1.json` / `.log`, actor-isolated `operationJournalURL` access in `CatalogOperationBatchTests`; await added before fixture construction. No tests passed in this attempt. |
| Focused v2 | **FAIL — compilation**, exit 1: `refactor-focused-tests-v2.json` / `.log`, three new `ProfileMutationTests` `#require` captures of a mutating receiver; actual `operation.begin` evaluated before the macro with assertions/state transitions preserved. No test-run PASS. |
| Focused v3 | **FAIL — compilation**, exit 1: `refactor-focused-tests-v3.json` / `.log`, `ImportCopyDigestTests` `#expect` type-check budget; identical history predicate evaluated before the macro. No test-run PASS. |
| Focused v4 | **PASS**, exit 0: `refactor-focused-tests-v4.json` / `.log`, 110 app tests / nine suites in 1.356 seconds + 89 service tests / six suites in 6.391 seconds = **199 tests / fifteen suites**. Focused subset only; full gate and GUI remain separate. |
| Bounded regression waits / focused v5 | **PASS**, exit 0: `refactor-focused-tests-v5.json` / `.log`, 23 tests / two suites in 0.147 seconds after test-only bounds in `CommandPaletteHandoffTests.inFlightRequestIsSingleUse` and `DownloadCompletionPresentationTests.finderLookupIsSingleFlight`. Broken single-flight behavior fails boundedly, with owned task/continuation cleanup; independent rereview **PASS**, production bytes unchanged by this follow-up. |
| Narrow review repairs | **APPLIED; source gate PASS**: Settings recovery help uses Security; private MainActor `observingGemmaAuthorityChange` consolidates three wrappers while preserving exact comparison and notifications after success/error. Independent helper extraction review **PASS**; GUI behavior pending. |
| Native gate-script update | **APPLIED**, patch `201c16fb24de72dbdd6aef7cf5371ab495da987e171226d7adb20b912e93a69f`: physical DerivedData, local signing/strict all-architecture verification and 30-second owned-child helper linkage bounds. Syntax/independent source review/five isolated synthetic cases **PASS**; actual gate evidence remains separate below. |
| Fresh integrated full gate | **PASS**, exit 0, `2026-09-30T16:18:17.453544Z`: `refactor-make-check-v1.json` / `.log`; integration 39 / three suites / 3.298 seconds + app 401 / 51 suites / 8.995 seconds + service 961 / 67 suites / 129.179 seconds + core 132 / 23 suites / 0.586 seconds = **1,533 Swift Testing tests / 144 suites**, plus one XCTest / 1.524 seconds. Universal `arm64 x86_64` build, strict deep all-architecture signatures, both bounded bundled-framework helper linkage checks, production content, pinned metadata/license/payload, regenerated project and Q2 scaffold **PASS**. GUI and live boot are separate. |
| Integrated gate-app retention | **PASS**: `refactor-gate-candidate.json` / `refactor-gate-app-manifest.json`, 673 entries with exact path/type/mode/hash/symlink comparison and deep strict all-architecture signatures; source inputs unchanged. Universal Debug app executable SHA-256 `128f659f0c22d7fa6f43faecca2aed25718d4a72cad09ff6e5ecadc870b70aef`; no Release/install identity implied. |
| Integrated signed GUI v5 / v6 | v5 **FAIL**, exit 65, test-only identifier references; repaired signed v6 build **PASS**, above. GUI interactions remain unrun. |
| Integrated GUI / retained 118 package / install | Fifteen GUI checks **NOT_RUN / OPEN**; retained package **PASS**, installation **NOT_RUN**. Build 117 remains installed; 118 is not final acceptance. |

The [v1 compile repair](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/refactor-compile-repair-v1.json),
[v2 compile/review repair](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/refactor-compile-review-repair-v2.json)
and [v3 compile repair](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/refactor-compile-repair-v3.json)
preserve failures and exact fixes. The
[gate integration record](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/refactor-gate-integration.json)
and [independent final review](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/efficiency-proposals/check-gate-modernization-final-review-utility.json)
are bounded syntax/source/synthetic evidence. The initial protected-Python/DYLD
fixture failure and its limitation remain retained. The completed integrated
gate separately supplies real rebuilt-helper execution, while integrated UI
behavior still requires fresh results. No production
storage reserve or installed helper authentication was weakened.
The [completed full-gate record](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/refactor-make-check-v1.json)
binds the integrated command/source snapshot and exit 0. The
[post-integration adjustments](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/refactor-post-integration-adjustments.json)
retain eight exact repairs: actor wait, macro/type-check accommodations, shared
Gemma comparison/notification helper and test description, Security route and
two bounded concurrency-test waits. Four source-review roles completed;
Gemma helper and bounded-test reviews individually reported PASS. Its
`2026-09-30T16:14:38.771860Z` snapshot predates the completed full-gate result
above. Review and source-test timings do not establish measured app performance.
The [retained gate app](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/refactor-gate-candidate.json)
is bound at
`/Volumes/1 Tussy/PXEase-Development-Cache/checkpoints/refactor-full-gate-v1-20260930/PXE Studio.app`,
673 verified entries. App/daemon/HTTP executables are universal; helper SHA-256
values are `aab8739d3c6a72176e63e8ac222cdf233a33af614516fa66479644ccc55a0d25`
and `bb6b2139697515df446bd647a694c07d26abcf0ba201a4c9db37e8d810196e06`.
Subsequent GUI v5 failure, repaired v6 build and retained 118 package are
recorded above; fifteen interactions and installation remain unrun.

## September 30 follow-up — preserved pre-refactor checkpoint

The installed Build 117 pass found useful controls enabled through native AX,
alongside three follow-up boundaries: an editor exceeding the minimum parent
viewport, a Settings-to-Assistant handoff creating a second main window, and
stale hero/sidebar/preflight renderings that contradicted an Offline toolbar.
Their exact Build 117 results remain in the
[installed baseline record](INSTALLED_BUILD117_2026-09-30.md). Source repairs
and added completed-download utility now target intended Build 118.

| Area | Follow-up source behavior |
| --- | --- |
| Completed downloads | Show in Finder refreshes the authoritative retained job and checks completed/verified Download Only identity, exact managed relative path, descriptor-walked directories, ownership/modes, no symlinks, regular file/link count and expected size. It reveals a location without claiming current-byte requalification or importing/publishing it. Show in Library selects the actual retained imported image and gives a useful reason when it was removed. |
| Blocked download controls / driver settings | Control help now reports the actual busy/authority blocker. Driver configuration opens the current Settings route rather than an obsolete destination. Existing authorization and verification prerequisites remain. |
| Settings handoffs | A weak registry tracks the actual workspace NSWindows independently of scene identifiers. Settings activates a registered existing workspace, including a miniaturized one, and opens a new main scene only when no workspace exists. Closed workspaces leave the registry. |
| Profile editor | The scrolling viewport is bounded to leave room for native sheet chrome and persistent Cancel/Save at the minimum window. This is an editor-layout change; disabled draft, save validation and publication authority remain separate. |
| Idle freshness | The observation loop refreshes healthy Offline evidence at the normal cadence before TTL expiry, retaining a light idle read. It observes/reconnects without starting, republishing or restarting services, and keeps failure/backoff behavior explicit. |
| Search / palette follow-up repairs | A stable search header sits outside result-container replacement to retain typing focus. A bounded, cancellable palette request waits for its originating registered workspace and detached sheet before consuming the action, with stale/missing workspace rejection and recovery on timeout. Focused behavior is tested; fresh native GUI acceptance remains pending. |

Evidence root:
`/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02`.
[campaign-scope.json](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/campaign-scope.json)
records installed baseline 117 and opening HEAD
`63823e7df80a5a3a778e05921bf9b0f80bc42921`.
[gui-candidate.json](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/gui-candidate.json)
records the signed arm64 Debug preview and changed-file hashes;
`source-changes-before-gui.patch` retains source attribution. This pre-repair
working-tree preview is not the installed Release pair, the subsequent
search/handoff repair snapshot, or a frozen Build 118 identity.

| Follow-up check | Status | Retained evidence |
| --- | --- | --- |
| Focused regressions | **PASS — PRE-REPAIR snapshot** | `focused-tests-v2.log`: 75 tests / eight suites in 1.059 seconds, including file authority/presentation, workspace registry and idle observation. |
| Full native repository gate | **PASS — PRE-REPAIR snapshot** | `make-check.log`: 39 integration + 369 app + 926 service + 132 core = **1,466 Swift Testing tests**, plus one XCTest. Metadata, pinned payload/licenses, universal `arm64 x86_64` app build, deterministic project generation and scaffold-only Q2 smoke passed. These are not results for the later search/handoff repair snapshot. |
| Signed GUI build | **PASS — PRE-REPAIR Debug preview** | `gui-build.log` / `gui-build.xcresult`; strict deep verification in `gui-candidate.json`, executable SHA-256 `d2397799590047812b19d48b5db04529c6d6ca63e280a1701becaab4678b356e`. |
| Eleven selected GUI regressions, first follow-up run | **FAIL — 8 PASS / 3 FAIL** | `gui-tests-v1.log` / `.xcresult`, 393.678 seconds. Existing-image typed-search verification timed out (165.469 seconds); Client Menu remained after Escape (10.821 seconds); palette-to-Assistant sheet binding timed out (16.457 seconds). A host notification was observed around search input, without assigning every failure to that interruption. |
| New workspace/editor regressions within that run | **PASS — bounded Debug tests** | Existing workspace reused across repeated Settings handoffs, 33.808 seconds; minimum editor geometry, 23.313 seconds; review/editor Cancel, 23.498 seconds. These do not establish installed follow-up acceptance or erase the overall failed run. |
| Targeted retry of the three failures | **FAIL — 0 PASS / 3 FAIL** | `gui-tests-retry-v1.log` / `.xcresult`, 40.785 seconds. Typed search timed out (21.693 seconds), window-scoped Client Menu Escape failed (9.109 seconds), and Assistant action encountered a foreground-input contract failure (9.983 seconds). Native findings below remain separate from these failed automation outcomes. |
| Focused search/handoff repair gate | **PASS — repaired-source subset** | `focused-handoff-search-v1.log`: 38 tests / four suites in 0.097 seconds, covering bounded handoff/cancellation/workspace invalidation and related search/registry behavior. |
| First repaired-source full-gate attempt | **FAIL** | `make-check-v2.log`: integration 39, app 385, core 132 and one XCTest passed; service 926-test run failed with two `.capacityExceeded` issues, for publication-cache lifecycle and exact referenced-source preparation. The existing capacity policy and tests were preserved. |
| Build-cache migration | **PASS** | `build-cache-migration.json`: 36,829 entries, 31,485 regular files, 4,489,198,391 logical file bytes; exact hashes/modes/symlink targets verified before the original cache was removed. Local `.build` now points to the external development-cache target. |
| Capacity-recovery tests | **FAIL** | `capacity-recovery-tests.log`: 27 tests / two suites, 8.624 seconds, with the same two `.capacityExceeded` errors after cache relocation/rebuild. |
| Post-migration capacity | **FAIL — reserve floor unmet** | `capacity-after-cache-migration.json`, `2026-09-30T14:06:27.544Z`: `10,681,977,166` available bytes at both temporary locations, `55,441,074` bytes below the existing 10 GiB reserve. |
| Installer-download cache recovery | **PASS** | `installer-download-cache-recovery.json`: 30 cached installer archives, 1,274,532,667 logical bytes, verified external copies before original removal; per-file hashes retained. No installed tools/media/candidate/evidence removal. |
| Post-installer-cache capacity | **PASS — observed reserve floor only** | `capacity-after-installer-cache-recovery.json`, `2026-09-30T14:10:16.556Z`: `11,231,567,872` available bytes at both temporary locations, `494,149,632` above the unchanged reserve before pending/new physical bytes. |
| Full gate v3 | **FAIL**, exit 2 | `make-check-v3.log`: integration 39, app 385 and core 132 passed; 926 service tests retained the same two `.capacityExceeded` issues in 134.279 seconds. The prior capacity reading was a point-in-time observation. |
| External temporary-directory proposal | **NOT_USED** | `test-temp-environment.json`: zero tests run; Swift/Foundation ignored `TMPDIR`, the external volume uses `noowners`, and no sparse validation image was created. The private empty `t02` directory remains unused. |
| Deterministic storage repair focused gate | **PASS** | `deterministic-storage-focused-tests.log`: 38 tests / three suites in 9.206 seconds, exit 0, including preparation/cold reconnect/prune/revoke and four negative seam regressions. Independent source review found no actionable blocker; it is not executed-test evidence. |
| Full gate v4 | **BLOCKED**, command exit 2 | `make-check-v4.log`: integration 39 + app 385 + service 930 + core 132 = **1,486 Swift Testing tests**, plus one XCTest, and universal native build **PASS**. Exact helper `--help` PID 85268 stalled before `main` for more than five minutes and received coordinator-owned SIGTERM; `make` retains Error 143. Inputs remain in `source-gate-v4-input.json` and `.patch`; earlier failures remain FAIL. |
| Helper execution isolation / diagnosis | **BLOCKED — cause unestablished** | `helper-linkage-timeout.json`, `helper-internal-isolation.json`, `helper-resigned-isolation.json`, `helper-pre-main-diagnosis.md` / `.json`. Byte-identical internal helper/framework closure and normally ad-hoc re-signed disposable copy both timed out after 25 seconds, exit `-15`; no host security settings or original artifact/source changes. |
| Q2 stage inside the v4 command | **NOT_RUN** | Helper linkage execution blocked the command before this stage. The independent scaffold result does not turn v4 into PASS. |
| Independent Q2 compatibility scaffold | **PASS — scaffold only**, exit 0 | `./Scripts/run-q2-compatibility-workflow.sh all /Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/q2-scaffold-after-v4`; `q2-scaffold-after-v4.log`, `q2-scaffold-after-v4/q2-completion-manifest.json`: `qualification=scaffold-only`, `status=complete`, no missing paths. No build/GUI/Start or live boot/install/SMB/Secure Boot qualification. |
| Signed repaired-source GUI build v2 | **FAIL**, exit 65 | `gui-build-v2.log` lines 5347–5348: missing generated virtual filesystem overlay `all-product-headers.yaml` under relocated physical DerivedData, without a Swift source diagnostic. v2 GUI tests **NOT_RUN**. |
| Relocated Xcode metadata repair | **PASS — metadata retained; subsequent v4 build passed** | `relocated-xcode-metadata-repair.json`, `2026-09-30T15:21:55.609413Z`: generated `XCBuildData` and `PXEStudio.build` metadata retained in external quarantine; source unchanged. This does not close the independent full-gate helper blocker. |
| Signed repaired-source GUI build v3 | **FAIL**, exit 73 | `gui-build-v3.log`: `mkdtemp(.../T/swbuild.tmp.QeXzCuQY): No space left on device (28)` in `PXEStudioUITests`. Source compilation and much signing completed, but no accepted overall build, candidate JSON or GUI tests resulted. |
| Candidate archive relocation | **PASS** | `candidate-archive-relocation.json`, completed `2026-09-30T15:43:31.404204Z`: 1,201 entries / 3,508,235,955 logical bytes with path/type/mode/hash/symlink comparisons before original removal. Logical `dist` now symlinks to `/Volumes/1 Tussy/PXEase-Candidate-Archive/dist-20260930`, preserving historical candidate paths/package bytes. Manifest SHA-256 `938b1dd389a12a9892aba7b86d68ec768f4c59626e6fa173ff3ae47e71436f58`; immediate internal free bytes `4,112,261,120`. Source media, evidence and installed pair excluded. |
| Signed repaired-source GUI retry v4 | **PASS** | `gui-build-v4.log`, `gui-candidate-v4.json`, built `2026-09-30T15:46:55.227703Z`: arm64 signed Debug, strict deep signature **PASS**, executable SHA-256 `31f2bd08f0ddad1d515588f6ad3dfdde514726047d75aa5d0713827d809ba979`. Dirty source and generated project attributed to opening HEAD `63823e7df80a5a3a778e05921bf9b0f80bc42921`; no Release/installed identity implied. |
| Repaired-source GUI regression run v4 | **BLOCKED — shared desktop**, exit 73 | Eleven checks selected in `gui-tests-v4.log`; unrelated `ReelFinchUITests-Runner` Documents dialog obstructed PXEase. Owned PID 9621 received SIGINT at `2026-09-30T15:53:30.205658Z`; log retains `TEST EXECUTE INTERRUPTED` and action-log save failure after 30 seconds. `.xcresult` **INCOMPLETE**; one PASS, other ten **BLOCKED / NOT_RUN**, not eleven FAIL. No product-failure inference. |
| Partial account/settings GUI v4 check | **PASS — partial run only** | `testAccountSettingsExposeLocalWorkspaceWithoutDeadEndActions`, 22.220 seconds before interruption. Other selected tests were not accepted by this blocked run. |
| Supplemental signed Debug linkage / content | **PASS — separate checks** | `gui-v4-supplemental-linkage.json`: both helper `--help` launches exited 0 in 0.021 seconds each, expected rpath/framework paths; production-content exit 0. Does not relabel full gate v4 or establish installed-helper pairing/live PXE. |
| Pre-refactor source / GUI product retention | **PASS — preservation only** | `pre-refactor-source-checkpoint/manifest.json`: 32 exact changed files and tracked binary patch, HEAD `63823e7df80a5a3a778e05921bf9b0f80bc42921`, no new commit. `pre-refactor-gui-checkpoint.json`: 1,601 full Products entries verified by path/type/mode/hash/symlinks plus strict deep signature; original Products retained. Not completed GUI acceptance. |
| SDK / skill-routing review | **PASS — bounded review** | Selected Xcode export matched installed SwiftUI skill trees; native declarations inspected and `SKILLS.md` routing updated. No SDK/minimum-target change or new build/GUI/runtime qualification. |
| Later retained 118 / next candidate | **OPEN** | Integrated source gate, signed v6 build and 118 packaging PASS above; GUI/installation NOT_RUN. Installed pair remains 117; owner-directed 119 changes require fresh qualification. |

Installed status/freshness, real download reveal/library behavior and the repaired
Settings/editor paths require direct evidence for the next exact installed pair.
The source and Debug checks above do not close the full installed CP11 matrix,
new-candidate PXE/SMB behavior or later independent qualification gates.

The [native Debug investigation report](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/gui-debug-handoff-investigation/inspection.md)
is retained under `app-completion-02/gui-debug-handoff-investigation/`.
A valid native click and
character-by-character trace reproduced Image Library search losing focus when
the results became empty: `n`, `no`, then `no-`, with focus moving to the main
window. The search header is now kept stable outside the replaced result
container. Earlier unsuccessful tool actions remain inconclusive observations,
not product failures. Native Client Menu Escape **PASS** prompted an automation
input correction to the scoped application instead of the parent window; the
failed retry remains FAIL. All five valid native palette Create Boot Profile
trials **FAIL**: Return or AXPress dismissed the palette without presenting
the Assistant, while the app stayed frontmost and actions succeeded. Suspected
palette `onDismiss`/attached-sheet timing remains an inference from source
diagnosis rather than measured AppKit state. The deferred request is repaired
in source and passed the focused subset; its native acceptance is pending.
Direct Assistant open/Cancel passed; normal Debug Quit remains
**OPEN** behind the unpaired-preview unknown-service safety alert and cannot
inherit installed Build 117's separate Quit PASS.
No post-repair acceptance follows until fresh source, signed GUI and installed
candidate results are retained.

The [capacity investigation](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/disk-capacity-investigation.md)
records the production 10 GiB reserve and an actual Foundation important-usage
capacity value below that floor. Retained `.capacityExceeded` failures do not
justify reducing the production guard.
The [migration record](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/build-cache-migration.json)
now records **PASS**, verified at `2026-09-30T13:56:59.823324Z` and switched at
`13:57:37.567439Z`. `build-cache-file-manifest.json` is SHA-256
`ff9b8d1ba586284a1c1a98424581b0599260c32b0c0abf58aab8c1b982f1a194`.
All compared cache contents were retained before removing the original; source,
user media, packaged candidates and evidence were excluded. Internal `df`
availability rose from about 6.3 GiB to 9.9 GiB, while Foundation's important-usage
value remains the admission observation. The later
[capacity reading](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/capacity-after-cache-migration.json)
at `2026-09-30T14:06:27.544Z` reports `10,681,977,166` bytes for both temporary
locations: `55,441,074` bytes below the production `10,737,418,240`-byte reserve.
Recovery tests retained **FAIL**, 27 tests / two suites with the same two
capacity errors after relocation/rebuild. The later
[installer-cache recovery](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/installer-download-cache-recovery.json)
completed **PASS** at `2026-09-30T14:09:40.431078Z`, preserving 30 installer
archive copies and per-file hashes before removing the originals. The
[new capacity reading](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/capacity-after-installer-cache-recovery.json)
at `14:10:16.556Z` records `11,231,567,872` bytes and `494,149,632` bytes of
reserve headroom at both temporary locations. Full gate v3 subsequently failed
with the same two capacity errors; the snapshot remains a point-in-time floor
observation and does not establish restored test admission.

The [external temporary-directory proposal](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/test-temp-environment.json)
was **NOT_USED**, with zero tests run: Swift/Foundation ignored `TMPDIR` on
this host, the external backing volume uses `noowners`, and no sparse validation
image was created. The two host-dependent lifecycle fixtures now use explicit
deterministic capacity through a narrow internal `ManagedLibrary` initializer
that requires an exact standardized library-root match. The existing DEBUG-only
runtime test seam requires the exact runtime library root and safe idle state
before changing its context. Real ownership/descriptor checks and lifecycle
behavior remain exercised; the public/default library budget still observes
actual volume capacity and keeps the **10 GiB** reserve. Four new negative
regressions exercise invalid-root and unsafe-state rejection. Independent
review reported no actionable source blocker, without claiming an additional
executed-test result.

The [focused storage-repair log](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/deterministic-storage-focused-tests.log)
retains **PASS**, 38 tests / three suites in 9.206 seconds. Full gate v4 is
**BLOCKED** after its tests and universal build passed. The
[input snapshot](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/source-gate-v4-input.json)
and `source-gate-v4-input.patch` retain HEAD
`63823e7df80a5a3a778e05921bf9b0f80bc42921`, dirty-file hashes and the selected
Xcode/Swift toolchain at `2026-09-30T14:32:37.051891Z`. Tests run in Foundation's
default user temporary directory on the internal ownership-enforcing volume;
the external development cache does not change that filesystem authority.
Later status-document amendments do not rewrite this frozen input snapshot.

The [helper launch timeout](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/helper-linkage-timeout.json),
[exact internal-copy isolation](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/helper-internal-isolation.json)
and [disposable re-signing isolation](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/helper-resigned-isolation.json)
preserve distinct launch identities and failed bounded attempts. The
[read-only diagnosis](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/helper-pre-main-diagnosis.md)
records the `_dyld_start +0` sample and exact-URL AMFI/amfid observations without
declaring a cause. Internal-copy and ordinary ad-hoc re-signing timeouts rule
out treating external volume placement or a simple missing signature as a
resolved explanation. Incomplete framework verification is not a claim about
the separately rebuilding signed GUI product. Q2 inside v4 remains **NOT_RUN**;
the separately signed v4 GUI run is blocked by shared-desktop input. Further
authorized refactors were kept external during this validation checkpoint.
Its source/build evidence is preserved separately; subsequent integration is
recorded above. Reviews and experiments do not qualify that changed source.

The separately executed
[Q2 scaffold completion](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/q2-scaffold-after-v4/q2-completion-manifest.json)
retains **PASS**, exit 0, `qualification=scaffold-only`, `status=complete` and
no missing required paths. It does not resolve the v4 helper blocker or qualify
a live PXE client, WinPE/Setup, SMB or installation result.

The [Xcode metadata repair record](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/relocated-xcode-metadata-repair.json)
preserves signed GUI v2 **FAIL**, exit 65, and its missing generated
`all-product-headers.yaml` overlay. Generated metadata was retained in external
quarantine without changing source, followed by build v3 using the physical
DerivedData path. This metadata failure does not establish the earlier helper
stall's cause. The v3 command subsequently retained **FAIL**, exit 73, on an
internal temporary-directory `mkdtemp` space error in `PXEStudioUITests`; it
produced no candidate JSON or GUI tests. The
[candidate archive relocation](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/candidate-archive-relocation.json)
is **PASS**, completed `2026-09-30T15:43:31.404204Z`. The
[file manifest](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/candidate-archive-file-manifest.json)
binds the 1,201-entry / 3,508,235,955-byte archive, verified for path/type/mode/
hash/symlinks before original removal. Logical `dist` now symlinks to
`/Volumes/1 Tussy/PXEase-Candidate-Archive/dist-20260930`, preserving historical
candidate paths and package bytes. Immediate internal free bytes were
`4,112,261,120`; this is a point-in-time storage reading, not build acceptance.
Signed GUI retry v4 is **PASS** with unchanged configuration/frozen product
source. The physical candidate path, arm64 Debug executable SHA-256
`31f2bd08f0ddad1d515588f6ad3dfdde514726047d75aa5d0713827d809ba979`,
strict deep signature **PASS** and dirty-source/project attribution are retained
in [gui-candidate-v4.json](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/gui-candidate-v4.json).
Its selected GUI run is **BLOCKED** by an unrelated permission dialog, with
no aggregate GUI or installed Build 118 result. Source media, evidence, the
installed pair and unrelated project files
were outside this relocation. The
[SDK and skill review](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/ui-refactor-review/sdk-and-design/review.md)
retains exact selected-Xcode export comparisons for installed SwiftUI skills,
native declaration checks and routing improvements. It does not change the
SDK or macOS minimum, alter frozen candidate source or certify new runtime/GUI
behavior.

The [v4 desktop interruption](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/gui-v4-interruption.json)
and [screenshot](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/gui-v4-interruption-observation.png)
retain the unrelated `ReelFinchUITests-Runner` Documents dialog. XCTest's
default interruption monitor attempted `Don’t Allow` without confirmed
dismissal. The coordinator sent SIGINT only to owned test command PID 9621;
it completed with exit 73. `TEST EXECUTE INTERRUPTED` and the 30-second action-
log save failure leave the `.xcresult` **INCOMPLETE**. The account/settings
test's 22.220-second PASS is retained; other ten tests remain **BLOCKED /
NOT_RUN**, without a PXEase failure diagnosis. The coordinator reports no
remaining PXEase app/UI runner. Desktop input is paused awaiting coordination.

The [supplemental signed Debug linkage/content result](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/gui-v4-supplemental-linkage.json)
retains both helper `--help` exits 0, 0.021 seconds each, expected framework
paths/rpath and production-content exit 0. This exact signed Debug candidate
result is independent of the blocked full-gate helper launch, the interrupted
GUI run and installed Build 117 pairing; none is retrospectively relabelled.

The [next integration queue](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/NEXT_REFACTOR_INTEGRATION_PLAN.md)
retains the reviewed efficiency, persistent-control, Settings and Gemma proposals
as external **NOT_APPLIED / NOT_COMPILED** inputs at that earlier checkpoint.
Twelve reviewed patches have since been integrated as recorded above; keep
this proposal snapshot and pre-refactor source/build evidence under their
original identities.
Acceptance requires coordinated
integration and fresh focused/full source, GUI, installed-pair and measurement
evidence; prior passes do not qualify changed source. The later retained 118
package is recorded above, with no installed or completed 118 claim; new 119
changes require their own results.

The [source checkpoint manifest](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/pre-refactor-source-checkpoint/manifest.json)
retains 32 exact changed files and `tracked-changes.patch` at
`2026-09-30T15:56:08.188830Z`, with the same opening HEAD and no intermediate
commit. The [GUI Products checkpoint](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/pre-refactor-gui-checkpoint.json)
retains a verified 1,601-entry copy at
`/Volumes/1 Tussy/PXEase-Development-Cache/checkpoints/gui-v4-pre-refactor-20260930/Products`,
timestamp `2026-09-30T15:56:10.959762Z`. Full path/type/mode/hash/symlink
comparison and strict deep app signature passed; original Products remain.
`pre-refactor-gui-products-manifest.json` binds this preservation result, which
does not close the interrupted GUI run or qualify the next integrated source.

This checkout's `.build` symlink points to
`/Volumes/1 Tussy/PXEase-Development-Cache/build-20260930-app-completion-02`;
development commands using that cache require the external volume attached.
Retained candidate paths under the logical `dist` symlink likewise require that
volume; their package contents and historical identities remain unchanged.
The local `/.build` Git exclusion is recorded in `.git/info/exclude`. Installed
PXEase uses its packaged runtime and does not depend on this development cache.
The production reserve and actual-capacity admission policy remain unchanged.

## Remaining completion boundaries

Native account sign-in, purchase recognition, activation and entitlement refresh
remain unavailable. The reviewed client-only QEMU launcher and qualified driver
extraction/trust/WinPE injection remain incomplete. Their presentation and
supported workflows improved without representing missing capabilities as
implemented. Protected Windows startup performance remains separate work.

Installed UI/lifecycle/SMB acceptance, physical client and Secure Boot
qualification, immutable 24-hour soak, fresh-clone/final audit and any public
signing/notarization/update lane require their own results. The
[completion audit](APP_COMPLETION_AUDIT_2026-09-30.md) retains those criteria.
Source regressions, actual advice inference, polished GUI and successful client
installation establish different outcomes and require separate evidence.

## September 30, 19:18 UTC — Candidate 119 source and local recognition

Build 119 is coordinated dirty source on `master` / `00ca409ed1682d2c4334568980bf9ff8180ad634`,
not an installed candidate. Six Settings icon variants preserve the owner's P,
split-X disc and branching nodes; import progress/cancellation/recovery and
materialized profile Save/metadata/safe Windows defaults are implemented in
source. Settings removes the inert power-features switch and reopens the main
workspace for onboarding. Native UI acceptance is pending. See the
[119 draft](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/CANDIDATE119_VALIDATION_RECORD_DRAFT.md)
and [icon design record](../design/APP_ICON_VARIANTS_2026-09-30.md) for exact
source boundaries instead of treating these changes as installed GUI PASS.

Visible ISO recognition now uses **Identify with AI**. Original bundled Gemma
proved unusable in the retained Debug and optimized Release-118 diagnostics;
the isolated mask repair also failed and is **NOT_PROMOTED**. Official
Qwen3-0.6B raw matrices failed. The larger Qwen3-1.7B V3 correctly classified
all nine clear known cases but remains **raw corpus FAIL: 12/16**. Its four
unsupported positive answers and exact latency/resource scope are retained in
the [integration record](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/CANDIDATE119_LOCAL_MODEL_INTEGRATION_RECORD.md).
This is external synthetic evidence, not production recognition acceptance.

The additive owned local-model child, parent, locator/readiness and original-
evidence grounding are prepared in source; **the production default has not
switched**. Provider `3235c018e8cea093e12bc40ea9efa658aaf99968162ee33e135bd354cb6375e4`
and manifest SHA-256 `5ec95570dfff8ee60b1512a35ae0be738c4ea4faa75fbc32ae171c9175277a7c`
bind official 1.7B Q8_0 weights, llama.cpp b11146, framing/sampling and grounding.
Explicit artifact preparation is required for fresh clones; no launch/status
download or inference is introduced. Apple profile advice remains separate.

| Checkpoint | Retained result |
| --- | --- |
| Child target compile | [PASS](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/build119-local-runner-compile-v1.json), 193.16 s, with ten changed inputs; diagnostic compile only. Its warning was subsequently repaired in source. |
| Source model/framework verifier | [v1 FAIL](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/local-model-source-verify-v1.json) for the actual macOS lipo invocation; exact architecture-set repair followed by [v2 PASS](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/local-model-source-verify-v2.json), no input changes. |
| Verifier fixtures | [PASS, 19 tiny cases](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/local-model-verifier-v2.json), no input changes; not signed-app or inference proof. |
| Focused v3 | [FAIL — compile](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/build119-focused-v3.json), no tests ran; Core/ServiceKit `OperatingSystemFamily` name collision. Four explicit Core qualifications repaired name resolution without semantic change. |
| Focused v4 | [RUNNING](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/build119-focused-v4.json) from 19:15:18.341756 UTC; outcome not yet available. Prior focused-v1/v2 failures remain retained. |

Grounding vetoes unsupported answers without inventing corrected AI results.
Shared Arch layout requires abstention, which does not satisfy the frozen old
positive-only fixture. Windows EFI names permit only a reviewed boot-target
hint, not proof of WIM architecture. The [read-only Ubuntu full header](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/ubuntu-disk-info-readonly-v1.json)
informed bounded header parsing and prepared regressions; no full ISO hash or
app-parser acceptance occurred in that observation.

**Installed 117 and retained uninstalled package 118 remain distinct.** New 119
full gate, signed application, GUI, packaging/installation and useful model/
physical-child lifecycle are **NOT_RUN / OPEN**. The [remaining-work ledger](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/REMAINING_BUILD_AND_VALIDATION.md)
and [current runbook](PROJECT_COMPLETION_RUNBOOK_2026-09-30.md) retain the wider
build, boot, performance, account/driver, physical/Secure Boot, soak and release
gates; this source checkpoint does not close R0.


## September 30, 20:09 UTC — IPXease branding and compatibility source update

The owner selected **IPXease** as the sole current product brand. Current UI,
About, onboarding, Settings, accessibility prose, app entry type and application
product naming now follow that spelling. Necessary persisted keys, media paths,
helper identities and historical artifact names remain compatibility identifiers.
Authenticated download/recipe release-note bytes remain unchanged; only their
rendered product prose uses the new brand.

The [v5 focused scope record](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/build119-focused-v5-scope.json)
records **509 passing native regression cases** with unchanged Swift source,
tests and package/project inputs during execution. It does not validate the
concurrently edited packaging scripts or later presentation/graph/test changes.
The current full gate and signed 119 GUI/model/install checks remain **NOT_RUN**.
Prepared GUI selection now includes the actual IPXease About identity test and
requires 18 distinct successful test results. Manual checks separately cover
normal-preference icon persistence, Dock pixels, Settings-only behavior, window
sizes, keyboard/focus and idle/Quit behavior. Prepared tools establish no GUI PASS.

The current installed app/helper remains Build 117. The new local model factory
is selected only in the uninstalled source candidate and awaits actual signed
child qualification. See the latest [project runbook](PROJECT_COMPLETION_RUNBOOK_2026-09-30.md)
for the compatibility snapshot, upgrade review and remaining independent gates.


### September 30, 20:32 UTC — icon preferences preserve the predecessor reader

The initial schema 4 icon format is superseded in current source by an optional
icon field in schema 3. Exact Build 117 decoding was checked against its frozen
source: shared settings remain readable, and interim schema 4 payloads migrate
without resetting current choices. A later Build 117 save drops only the
unfamiliar icon field, so current IPXease then chooses Aurora. The 32 focused
preferences/icon/AI preference regressions passed in
`app-completion-03/build119-preferences-compatibility-v1.{json,log}`. Earlier
schema 4 evidence is retained as historical. Installed state is unchanged;
new-candidate GUI and actual persistence acceptance remain NOT_RUN.


### 2026-09-30 22:05 BST — Full source gate passed; live GUI inspection started

Build 119 passed the complete repository gate with 1,699 Swift tests, 21 resource
verifier cases, 20 executed native migration cases and a universal Debug app
build. One root-only native fixture was skipped. Evidence is retained as
`build119-make-check-v3` under the app-completion-03 evidence root. The separately
built GUI candidate is bound by `build119-gui-candidate-v5.json` and has unchanged
production input/artifact manifests. Its automated run executed zero tests after
macOS Automation Mode initialization timed out; this is not GUI acceptance.
Normal launch and app-scoped AX/capture are available, so actual visual inspection
continues. The current runbook records candidate identity and outstanding gates.


### September 30, 22:10 UTC — observed UI repairs and fresh manual evidence

The fresh signed GUI v7 candidate (`88bcbffd…ea2708`) passes production-content
and signature checks with no hosted test fixtures in the app. The additive
`IPXease-UI` scheme keeps GUI test products separate. Automated v8 remains
BLOCKED at macOS Automation Mode initialization, with raw FAIL/65 and zero tests.

Manual v7 confirms all six native icon buttons and unique selected values work
with only Settings open, and captures six distinct running Dock interior samples.
Light/System/Dark selection works. Ordinary-preference persistence was verified
separately by normal relaunch; exact original preferences were restored after
normal Quit. Actual Apple advice now renders verified current facts and correctly
distinguishes not-run preflight from failure. Five native inference scenarios and
the actual Ubuntu GUI request pass the bounded factual checks; profile Save,
publication and Start were not requested.

Settings resizing exposed a real remaining lock: the scene explicitly disables
resize, and actual dimensions remain 900×572 after failed minimum-size attempts.
That repair is OPEN. Read-only navigation controls were actually enabled; their
inactive screenshot appearance was not an action lock. Six smaller presentation
fixes are recorded in the current runbook, including port/year formatting,
duplicate architecture labels, Windows edition summaries and window reuse.

Exact artifacts, scopes and remaining gates are recorded in the
[project runbook](PROJECT_COMPLETION_RUNBOOK_2026-09-30.md). Installed Build 117
and its authenticated helper remain separate from uninstalled GUI 119.


### September 30, 22:35 UTC — resizable Settings and direct setup recovery verified

Full gate v5 passes all 1,713 Swift tests and the native build/resource checks.
Fresh signed GUI v9 (`bda573d9…532ff8`) reaches the actual 720×520 Settings minimum:
all 12 pages pass independent visual review, then resizing to 900×620 succeeds.
The prior explicit resize lock is resolved. The AI identification card now opens
Setup Assistant before any AI result; its Ubuntu draft remains disabled and Cancel
leaves the catalog unchanged. All 34 catalog tables/seven profiles and the exact
canonical preferences match their protected baseline after normal Quit.

Both retained Windows and Ubuntu images now pass bounded evidence extraction on
v9 frameworks with original full hashes intact. Windows remains an ISO-view-only
result; no UDF/setup recognition or new boot qualification is claimed. The current
[runbook](PROJECT_COMPLETION_RUNBOOK_2026-09-30.md) binds exact evidence and limits.
Automated UI execution remains blocked by macOS Automation Mode authentication;
private Release packaging and installed acceptance are the next separate gates.

### October 1 — Release 119 evidence retained; source 120 is a separate increment

Clean source `c75491f5c119945345d3b3c49d672df664bdd9e6` produced the universal
private Release 119 app and paired package without input drift. The
[Release build](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/release119-build-v1.json),
[accepted inventory](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/release119-artifact-inventory-v3.json)
and [expanded package PASS](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/release119-expanded-private-verification-v4.json)
bind the exact app, signatures, architecture CDHashes, peer pair, model resources
and native installer companions. Package SHA-256 is
`ed929c1c4d1f498b3e9f3419dbc0804fe5597209034e7018a6aa1b23673cfa71`.
An identical, byte/link/mode-verified internal copy was used for qualification;
the original USB artifacts and earlier failed observations remain retained.

Actual signed Qwen inference remains **raw corpus FAIL: 12/16**, not a complete
recognition success. All three process/request boundaries passed and all 19
supervised physical exits were observed. Release grounding of those retained
responses produced nine advisory acceptances and seven abstentions, withholding
all four raw wrong answers. It did not generate corrected AI results. Actual
Ubuntu media received advisory-only recognition; the Windows ISO-only evidence
caused `missingFamilyEvidence` abstention. The
[corpus result](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/corpus-grounding-release119-v1.json)
and [two-media correlation](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/production-media-grounding-release119-correlation-v1.json)
retain those exact limits; no Save, publication or boot readiness follows.

The authorized native install did not start: local macOS authentication returned
`User cancelled. (-128)`. The controller's original UNKNOWN result is preserved;
[subsequent read-only reconciliation](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/install119-auth-cancel-reconciliation-v1.json)
records **NOT_STARTED_OBSERVED**, absent root stage/modern app and receipt 117.
**Build 117 remains installed.** Installed 119 GUI, lifecycle, paired upgrade
and executed rollback remain **NOT_RUN / OPEN**; no retry was made.

The [source-120 integration](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/source-integration-v1.json)
adds useful read-only storage capacity/volume/budget feedback and Refresh Storage
guidance, prioritizes mounted Linux identity over filenames, vetoes non-x64 or
conflicting declarations before x64 recipe readiness, and assembles packages
on internal staging before exclusive checked publication. The 10 GiB reserve,
source-media ownership and original boot-readiness checks remain. This is
**APPLIED; validation OPEN**, separate from the accepted 119 bytes. Its first
[focused attempt](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/source120-focused-native-v1.json)
failed to compile on a missing SDK property; no source-120 GUI, package or measured
performance result is claimed. The website configuration patch has its own lane.
The [current runbook](PROJECT_COMPLETION_RUNBOOK_2026-09-30.md) records the
remaining whole-project gates; the redesign and artifact milestones do not close R0.

### October 1 — source 120 regression and signed Debug milestone

[Full gate PASS](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/source120-make-check-v1.json)
records 1,758 Swift tests (47 integration, 464 app, 1,075 service, 172 core),
universal `arm64 x86_64` production Debug build/resources/signatures and no input
drift. [Focused v4](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/source120-focused-native-v4.json)
passed 121 cases; v1/v2 compile failures and v3's one fixture failure remain retained.
The candidate is attributed dirty source on c754, not a clean Release120 identity.

The [signed Debug manifest](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/build120-debug-candidate-v1.json)
binds `/Users/terry/Library/Developer/IPXeaseBuildCache/120/xcode/Build/Products/Debug/IPXease.app`,
artifact digest `2b710981…054231`, strict deep/all-architecture signature PASS
and no hosted test bundles. GUI120 inspection is in progress; no GUI acceptance
or current-model execution PASS is claimed. The
[pre-GUI snapshot](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/pre-GUI120-user-state-v1.json)
matches all 34 schema-24 tables/seven profiles and canonical preferences without
writes; it does not substitute for the later post-GUI comparison.

Three obsolete helper messages are corrected: image-location Refresh and
source-folder Retry describe saved local state, while empty Recipe Packs offers
Refresh and its bundled catalog. These local reads use the app-owned control
plane; Start and protected operations retain authenticated runner prerequisites.
The new storage panel and mounted-identity/architecture vetoes retain their
real admission/source safety rules. [Installer publication fixtures](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/remaining-work/installer-publication-runtime-v1/RESULT_VALIDATION.json)
pass 19/19 bounded cases, but actual Release120 packaging/performance remains NOT_RUN.

[Website validation](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/website-validation-v1/validation-summary-v3.json)
passes 31 tests and TypeScript separately. Watcher, client Test Boot and native
account drafts remain NOT_APPLIED. Installed117 is unchanged after the cancelled
119 authorization; no retry, installed120, new boot/physical claim or R0 closure
is established. The [runbook](PROJECT_COMPLETION_RUNBOOK_2026-09-30.md) retains
exact source, artifact and independent remaining gates.

### October 1 — final source 120 and bounded Settings acceptance

[Full gate v2 PASS](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/source120-make-check-v2.json),
completed 00:57:38 UTC, passes all 1,758 Swift tests, universal Debug and full
resource/signature/tooling checks with no input drift. This gate covers the
final native storage Button/metric fix and Advanced logging copy; the earlier
v1 gate remains evidence for its preceding bytes.

[Signed Debug v4](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/build120-debug-candidate-v4.json)
(`0429f409…43b67f` executable) passes strict deep/all-architecture signature and
production-content checks. [GUI/full-gate binding PASS](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/gui120-v4-fullgate-binding-v1.json)
confirms the final-gate artifact has identical bytes, links, modes and source inputs.
[Actual storage control PASS](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/gui120-v4/storage-control-contract-v2.json)
proves advertised native AXPress, mouse open/close, distinct read-only metrics
and Refresh retention. Earlier inaccessible/inherited-action prototypes remain
failed candidates. The v1 harness error occurred before any action; no false
expanded screenshot or failed harness result is promoted.

[Final visual review PASS](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/remaining-work/gui120-v4-visual-review-v1/VISUAL_REVIEW-v2.json)
covers all 16 fresh captures: 12 Settings pages at 720×520, expanded Storage,
Advanced/About sidebar-bottom views and 900×620 Storage. It is a visible-layout
result, not complete keyboard, VoiceOver, appearance or below-fold acceptance.
[Normal Stop & Quit](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/gui120-v4/normal-quit-confirmation-v1.json)
observes actual app exit and no app/data/model children, with no Start/inference.
[Post-GUI comparison](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/post-GUI120-v4-user-state.json)
passes all 34 schema-24 tables/seven profiles and exact canonical preferences,
without restoration writes. The [bounded native review](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/remaining-work/source120-final-native-review-v1/INDEPENDENT_SOURCE120_NATIVE_REVIEW_CANDIDATE_RECORD.json)
has zero material findings.

Private Release120 packaging is planned after an attributable clean local commit;
actual package/install/current-model/live PXE and boot evidence remain separate
NOT_RUN/OPEN gates. Installed117 is unchanged; cancelled119 has no retry.
The [runbook](PROJECT_COMPLETION_RUNBOOK_2026-09-30.md) retains exact identities,
earlier failures and all remaining whole-project qualifications.


### October 1, 01:55 UTC — Release120 accepted; final tooling successor PASS

Clean source `174f840249abf4d4db1f733527bb452260262acc` produced the actual
[internal Release120](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/release120-build-v2.json) and
[expanded private package PASS](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/remaining-work/release120-verification-v1/expanded-package-verification-v2.json).
Exact app/pair/lifecycle/native-tool bytes remain source 174f. The USB-output v1
owner cancellation and exact failed-stage removal remain retained separately;
USB-backed Q2 scaffold smoke was slow but ultimately PASS, not cancelled or
live-client qualification.

Later five-file build-only commit `feca9ac01291fbcea03759d21ecc82242e43c259`
passes [full gate v4](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/source120-make-check-v4.json), 01:55:10 UTC: all 1,758
Swift cases, nine added lifecycle fixtures, metadata/signatures/universal Debug
and Q2 scaffold, 629 inputs/no drift. Gate v3's generated-resource seal FAIL
remains recorded. [Actual commit-boundary proof](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/incremental-signing-commit-boundary-v1.json)
proves ordinary build writes/seals true feca metadata, no manual re-sign bypass.
The prior GUIv4/gatev2 exact-artifact proof remains its own candidate; final
metadata changes are not retroactively labelled the same GUI bytes.

Retained captures cover the tested small/wide layouts; v4's native control
contract separately records AXPress, physical pointer and Refresh behavior.
Storage now reports volume/capacity and reserved/used/disposable budgets with
mounted identity checks and the unchanged 10 GiB reserve; existing explicit
source-preserving pruning remains. Mounted family/architecture vetoes retain
bounded scope, not new ARM or media boot qualification.

[Current raw model](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/remaining-work/model120-qualification-v1/production-local-model120-release-internal-v2/summary.json)
remains FAIL 12/16; [grounding](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/remaining-work/model120-qualification-v1/corpus-grounding-release120-results-v2.json)
withholds all four wrong predictions, nine advisory-only/seven abstained.
Identity/three boundaries/all 19 physical exits pass within synthetic scope.
Median 2.404s/peak exact-child 2,124,464,128 bytes is not general app performance.
Fresh catalog/schema 24/seven profiles/preferences preservation passes; installed
app/receipt 117 and cancelled 119 remain unchanged, no retry/install/migration.

The [current runbook](PROJECT_COMPLETION_RUNBOOK_2026-09-30.md) and
[external report](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/RELEASE120_QUALIFICATION_2026-10-01.md) distinguish
BUILT_NOT_QUALIFIED installed/UI/runtime gates from NOT_APPLIED/NOT_BUILT
source-watch/schema 25, account, Test Boot and recipe-authoring drafts. Useful
recognition, complete account/driver/boot engineering and physical/Secure Boot/
Intel/minOS/soak/fresh-clone/final release requirements remain OPEN, not full R0.


### October 1 — continuation121 integration and bounded GUI findings

Source-watch/schema 25, native account foundation and local recipe authoring are
now integrated on base `cef840ac9d6f7e94446f8a1b5665af1a1e2f345a` plus
retained dirty inputs, superseding their earlier current-queue NOT_APPLIED
labels. Client Test Boot/XPC23 remains an external NOT_APPLIED proposal.
[Focused339](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation121-focused-v8.json) and
[full-gate1902](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation121-make-check-v1.json)
pass; native migration fixtures are 41 PASS / one root-only skip of 42. Only expected
generated-project drift occurred during the full gate; universal compilation
does not qualify Intel execution.

The [launch identity](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/gui121/launch-v1.json)
binds Debug 121 PID 43375, executable SHA-256
`58e37afca30240aa035870385c63e7ac528ca0ae33b23658c10c6c6fb3504cbe`,
under `IPXeaseBuildCache/120/xcode-v2/Build/Products/Debug/IPXease.app`.
Ordinary production composition used an explicit owned data root. Host macOS
27.2 `26B5091g`, selected Xcode-beta 2/Swift 6.4 and the dirty source inventories
are retained in the gate record; installed 117 and Release 120 are separate.

The [GUI report](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/gui121/GUI121-REPORT-v1.md)
and [hashed observations/helpers](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/gui121/GUI121-REPORT-v1.json)
record these actual outcomes:

- **PASS:** recipe actions visible at 720×520; real keyboard input and resize
  preserve focus/selection, then `my-debian` with caret `[9,0]`.
- **PASS:** an absolute kernel path produces visible correction and disabled
  Export; native Save/Open/Export roundtrip retains a 370-byte draft and
  27,014-byte unsigned review. Dismiss/reopen retains the draft. Signing and
  exact-client qualification remain required.
- **PASS:** authorized fixture folder reaches Watching; empty browser is clear;
  a physical `observation-only.iso` event appears automatically. Cancel restores
  committed folder settings and Apply commits disabled scanning. Observation
  is not media recognition, preparation or boot acceptance.
- **FAIL:** Folder settings disclosure exposes no AX action. The painted arrow
  works with physical input; that does not close assistive-action access.
- **PASS:** normal Stop & Quit exits in 1.39 seconds, with only the preexisting
  installed 117 helper remaining. No Start or AI was requested; this is the
  idle-watcher lifecycle only.

[Post-Quit comparison](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation121-post-quit-user-state-v1.json)
confirms operator catalog typed rows and preferences unchanged. Only the
disposable presentation cache was [restored after Quit](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/gui121/presentation-cache-restoration-v1.json)
to exact pre-GUI bytes, preserving a backup of the isolated cache. Earlier v1
range/error observations were invalidated by the CFRange harness repair; v2
supplies the applicable recipe proofs. The external Python pointer-lifetime
SIGTRAP was a harness defect, fixed by retaining AX references, not an observed
app crash.

Post-GUI disclosure/lifetime source corrections are outside this accepted gate
and observed binary. Their focused/full-gate and affected GUI checks are
**pending, not accepted**; the initial lifetime fixture-setup failure is not
product red-test proof. Complete installed interaction/VoiceOver/appearance,
active lifecycle and measured performance remain open. The
[current runbook](PROJECT_COMPLETION_RUNBOOK_2026-09-30.md#october-1--continuation121-integration-and-exact-debug-gui-findings)
retains schema 25 compatibility limits, separate website 289/four-skip evidence,
real backend/signing/driver inputs and all boot/physical/Secure Boot/soak/
fresh-clone/release gates. No installation or full completion is asserted.


### October 1 — clean Build122 source and Folder settings retest

Clean native commit `78a5328de2d26caab1940b1a8a94807265623ae6`, following
website commit `3671a941b315120bad68078e51e554914466ece1`, passes the
[1,903-test full gate](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation122-make-check-v1.json)
without input drift. The catalog rejection statement-lifetime fix has a
genuine SQLITE_BUSY red regression followed by focused 42/full-gate PASS;
fixture-setup failures and Apple persistent-WAL behavior remain separate.

[GUI122](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/gui122/GUI122-REPORT-v1.md)
binds executable `0f129888…6e2a22`, PID 61192 and the clean source above:

- Native Folder settings Button advertises AXPress; actual expanded/collapsed
  state transitions and physical painted-label click **PASS**.
- Expansion's `-25200` AX return despite actual state change remains **OPEN**;
  successful collapse returns0. No speculative source fix was justified.
- Actual name typing, focus/caret retention across 720×520→900×620, Cancel
  restoring the saved name, bounded small-window layout and `1 ISO file` copy
  **PASS**. Persisted source reload is Watching.
- Button keyboard activation **NOT_RUN**: focus remained on the window and
  no Space was sent. This does not close keyboard/VoiceOver acceptance.
- Normal idle Quit and operator-state preservation **PASS**; only preexisting
  helper remains. Disposable presentation cache restored after process exit.
  No Start, inference or installed-helper change occurred.

This closes the prior candidate's missing advertised action only for Build122;
overall GUI qualification remains OPEN. Prior 121 recipe roundtrip and automatic
file-event proofs retain their own identity, preserved in its retained clone.
The [current runbook](PROJECT_COMPLETION_RUNBOOK_2026-09-30.md#october-1--clean-source122-and-bounded-gui-retest)
links full identities, regression evidence and remaining boundaries. Actual
private Release 122 build and expanded package verification now PASS for the
exact package `36be3aa4…b2ee42`; fresh protected backup and idle installed 117
observations also PASS. Release package checks do not transfer Debug GUI
acceptance to installed bytes. Installation 122 remains NOT_RUN while the
one-attempt controller is reviewed; no installed or full-R0 acceptance is claimed.


### October 1 — installed 122 GUI deferred after authorization timeout

The fresh Release 122 authorization transport timed out after 180 seconds before
root-stage creation. [Read-only reconciliation](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/install122-execution-v1/authorization-timeout-reconciliation-v1.json)
is NOT_STARTED_OBSERVED, preserving the original UNKNOWN controller result:
installed app/pair/receipt 117 and helper PID 521 remain; no automatic retry.
The [second separated observation](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/install122-execution-v1/authorization-timeout-reconciliation-v2.json)
74.31 seconds later confirms the same absent stages/app/journal and unchanged
old pair/receipt/helper, with no SecurityAgent process. Installation remains
NOT_STARTED_OBSERVED; original UNKNOWN remains untouched.
[Post-timeout preservation](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation122-install-timeout-user-state-v1.json)
passes all 34 schema 24 tables/seven profiles and canonical preferences. Real
operator-catalog migration and installed 122 GUI/lifecycle remain NOT_RUN.

The [prepared installed GUI route](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/installed122-gui-preparation-v1/README.md)
and [v2 guarded input](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/installed122-gui-preparation-v1/README-v2.md)
are ready within static scope, runtime NOT_RUN. The
[current runbook](PROJECT_COMPLETION_RUNBOOK_2026-09-30.md#october-1--release122-authorization-timeout-installation-not-started)
records exact accepted source/package, verified removable archive and resume
checks. Existing installation authorization persists; a new attended standard
macOS authentication request needs fresh reconciliation and a new spent-attempt
namespace, with any documentation-only successor bound through review. Prior Debug 122 functional results, AX return-code OPEN and Button
keyboard NOT_RUN retain their exact candidate scope.
