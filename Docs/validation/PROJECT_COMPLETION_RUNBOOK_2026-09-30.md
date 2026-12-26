# PXEase current project completion runbook — 30 September 2026

This is the **current operational entry** for completing the native macOS
project after the authorized September redesign. Corrected Build 117 is
installed and verified, with a retained bounded GUI baseline. **R0 and CP11
remain OPEN.** `PXEase-Website/` has separate validation.

Build 118 is a **retained, uninstalled checkpoint**: source gate and universal
paired packaging passed; signed GUI build v6 passed, but fifteen GUI checks
remain unrun behind the shared-desktop dialog. The owner rejected its icon and
authorized Build 119 work: six selectable icon variants and deeper ISO/Gemma/
profile review. Fresh evidence is required for those changes; earlier results
retain their original candidates below.

## Authority and retained history

Read [AGENTS.md](../../AGENTS.md), [SKILLS.md](../../SKILLS.md), the
[current modernization evidence](UI_MODERNIZATION_2026-09-30.md), and the
[completion audit](APP_COMPLETION_AUDIT_2026-09-30.md) before acting. The full
product criteria remain in the canonical
[completion architecture and goal plan](../PXEASE_CANONICAL_COMPLETION_ARCHITECTURE_AND_GOAL_PLAN_2026-08-11.md),
especially Section 15's 49 named gates and every statement in Section 19.1.
This runbook organizes those requirements; it does not replace them with a UI
checklist or waive an applicable gate.

The [v5 execution scope](R0_EXECUTION_SCOPE_2026-08-29-v5.md) supersedes v1–v4
for current qualification status and scope, read together with later exact
results and V14's sequencing overrides. Its declared R0 exclusions are Windows
BIOS and public Developer ID distribution. Other unresolved applicable rows,
including Windows driver servicing, are not silently excluded.

The [V14 packet](../../CODEX_LUNA_R0_RUNBOOK_V14/README_FIRST.md) is preserved
byte-for-byte as historical, finalized Pass 09 instruction authority. Its
[strict integration contract](../../CODEX_LUNA_R0_RUNBOOK_V14/INTEGRATION_OWNER_FINALIZATION.md)
compares required packet files with the immutable documentation commit in
`PASS09_FINAL_IDENTITY.env`. Neither that attestation nor its validator is
rewritten to describe September 30. This external addendum is linked from
current project guidance instead.

The latest user instructions authorize the new professional native redesign,
useful workflows, parallel implementation, guidance updates, research and
computer use. Historical “confirm, do not redesign” and Build 98 entry wording
describe their frozen campaigns. They do not revoke the new authorization.
Historical Q0/Q1/Q2, Pass 09 and Build 116 PASS results retain their exact
candidate, media, firmware, route and cleanup boundaries.

The owner also renewed authorization for efficiency refactoring, new skills and
deep parallel reviews on 30 September. Proposals were kept external while the
pre-refactor source was frozen for validation. That checkpoint is preserved;
twelve reviewed refactor patches were integrated and packaged as the retained
Build 118 checkpoint. New owner-directed Build 119 changes require fresh
qualification; neither retained 118 nor earlier passes qualify them.

The [next refactor integration queue](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/NEXT_REFACTOR_INTEGRATION_PLAN.md)
retains the earlier **NOT_APPLIED / NOT_COMPILED** proposal snapshot. Applied
composition and later compile repairs are recorded in the current section
below. Its source/GUI/installed checks and workload measurements remain required;
the queue is not acceptance evidence for any later changed candidate.

**Owner clarification — 30 September 2026:** previously qualified large test
images, including SMB-related test images, were deleted after successful
qualification to recover space; some were approximately 80 GB each. Their
absence means retired test media and must not be reclassified as failed or
missing historical qualification. Retain the exact Build 116 and other
candidate PASS identities and their evidence. Recreate media only when a
specifically applicable new gate requires it, rather than to reproduce the
presence of a historical artifact. Build 118 UI and changed-source evidence
remain separate from those historical results.

**Scope reconciliation — 30 September 2026:** keep these acceptance dimensions
separate. The absence of retired test images does not change the accepted
historical rows; the missing evidence below is for distinct claims.

| Dimension | Current disposition and evidence boundary |
| --- | --- |
| Build 116 protected SMB / S35 | **PASS / CLOSED — accepted predecessor**, source `3e9a4137aced4932595794f8ffd3b5a230b1c82a`; exact identity, protected-SMB transaction and lifecycle evidence remain in [final identity](PASS10_FINAL_IDENTITY.env), [Pass 10 result](PASS10_RESULT_2026-09-02.md) and [S35 matrix](PASS10_S35_FINAL_2026-09-04.md). |
| Q1 Ubuntu and Q2 Windows UEFI attended/unattended | **PASS — exact accepted routes** in the [Q1/Q2 completion record](../PXEASE_R0_Q1_Q2_COMPLETION_2026-08-29.md) and [supported-image matrix](../SUPPORTED_IMAGE_MATRIX_2026-08-29.md). Preserve their candidate, media and firmware bounds; this does not establish later changed-source acceptance. |
| S20 BIOS bootstrap | **PASS — accepted Q0 predecessor**, product source `91cbedbf0a0cc84f03921d499c096dd55ff6bed8`, adjudicator `dbd1c41cb4187fed12bbe0987f2cbe2c847dfb48`; [Pass 04 handover §2](../PXEASE_R0_LIVE_PASS_04_HANDOVER_2026-08-22.md) binds evidence `q0-s20-91cbedb-20260822T183310Z-c8e7f412`, manifest SHA-256 `96bcb48a75dd8ce4df232a394e305921da75b104403739b8d864edefbc0855ef`. The accepted SeaBIOS NIC option ROM → product HTTP → Linux initramfs branch did not require TFTP bootstrap. |
| Ubuntu S22/S23 BIOS terminal installs | **OPEN**: no retained attended/unattended BIOS terminal-install result was found in the accepted records. S20 bootstrap and the exact UEFI installs do not supply those dimensions; retain OPEN absent a later explicit owner amendment or applicable direct result. |
| S11 exact-minimum / requested runtime matrix | **OPEN** for actual macOS 26.0 and 26.5 installed app/helper runtime results. The current macOS 27.2 arm64 host (`26B5091g`) does not establish those canonical runtime claims; an SDK or successful compilation is insufficient. |
| Claimed Intel runtime | **OPEN**: no accepted actual Intel installed-runtime/lifecycle PASS was found. Universal `arm64 x86_64` artifacts establish included architectures, not Intel runtime acceptance. The canonical plan permits an explicitly declared personal arm64 scope; a broader claim requires its own direct evidence. |

The current pass dependency route is the V14
[Pass 10–16 route](../../CODEX_LUNA_R0_RUNBOOK_V14/PASS_10_TO_16_ROUTE.md) and
[checkpoint criteria](../../CODEX_LUNA_R0_RUNBOOK_V14/V14_CHECKPOINTS.md), with
this dated candidate and scope reconciliation applied first. In particular,
physical qualification belongs to Pass 14 in the accepted V14 route, rather
than the obsolete Pass 09 physical wording in August scope records. The accepted
replacement Windows sequencing is **unattended first**, not the older
attended-first wording. Do not replay old campaigns merely to produce new
screenshots; rerun the boundaries invalidated by an actual change.

## September 30 candidate checkpoint

| Identity or result | Retained disposition |
| --- | --- |
| Accepted predecessor | Build 116, source `3e9a4137aced4932595794f8ffd3b5a230b1c82a`; exact Pass 10/S35 **PASS / CLOSED** in [final identity](PASS10_FINAL_IDENTITY.env), [S35 matrix](PASS10_S35_FINAL_2026-09-04.md) and [protected-SMB result](PASS10_RESULT_2026-09-02.md). This remains predecessor evidence. |
| Corrected new product source | `76e52ec4fdc5a9aaaa3bd7cd1213dc3287ffa72f`, tree `325e8caf78f0a63516005ac4c2b3732f401d77d0`; Build 117, version 0.1.0. Later documentation commits are not a new product-byte identity. |
| Corrected new package | **PASS** packaging/content/license/signature/pair verification; universal `arm64 x86_64` Release. `dist/app-completion-build117-20260930-final/PXEStudio-local-helper-0.1.0-117-20260930T085111Z.pkg`, 81,263,530 bytes, SHA-256 `f97a7994ba73215eb5c2c0af7c23874c89ad06a7de4909f18b048afc0314d6ce`. |
| Superseded first Build 117 package | Built from `0f3c2d8` before the final firmware label correction; retained **SUPERSEDED_UNINSTALLED**. Never substitute it for the corrected source/package. |
| First corrected-package install attempt | **FAIL** before installation: macOS administrator authorization was accepted, then `installer` rejected the package path beneath Documents as invalid. The cause may be protected-folder access; that diagnosis is not established by the error alone. |
| Staged retry | **PASS — installation** of the same-hash package staged beneath `/private/tmp`. The combined command subsequently returned an error from its read-only collector; that initial collector result remains **BLOCKED**, rather than an installation failure. Exact history and the observation-tool correction are in the [installed Build 117 result](INSTALLED_BUILD117_2026-09-30.md). |
| Installed Build 117 identity | **PASS — eleven privileged identity/idle checks** at `2026-09-30T12:44:48.339583Z`: receipt 117, expected source/tree, protected ownership, both architecture signatures/CDHashes, exact pairing, runner-only launchd and idle runner PID 521 with no owned sockets/children. Complete installed/package app-byte comparison **PASS**, 284 entries / 160 files / 227,847,978 bytes / zero differences. |
| Installed Build 117 GUI baseline | **PASS for bounded navigation, typed search, disabled-draft cancellation and normal idle Quit/relaunch**. Profile-editor geometry remains **OPEN**, Settings AI handoff creating a duplicate main window is **FAIL**, and contradictory stale renderings remain **OPEN**. Post-Quit process inventory retained only the idle runner; privileged post-Quit sockets were not rerun. The [installed result](INSTALLED_BUILD117_2026-09-30.md) links the final GUI report and evidence hashes. Whole CP11 remains **OPEN**. |
| New-candidate live PXE/SMB, physical, soak and final audit | **NOT_RUN / OPEN**, as applicable. Package creation, advice inference and GUI previews do not close these gates. |

Retained evidence root:
`/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-01`.
`build117-final-artifact.json` binds the corrected package and source;
`build117-final-package.log` retains its build and verification.
`install-build117.log` retains the failed first install;
`install-build117-staging.json` binds the verified retry path;
`install-build117-staged.log` records successful installation followed by the
initial collector's BLOCKED result. The corrected read-only collector's eleven
PASS checks are retained at
`installed-build117/20260930T124448.339583Z/`; byte equality is in
`installed117-byte-comparison.json`, and installed GUI/idle-Quit observations
are in `gui-installed117-20260930/inspection.md`. The older
`pending-installation.json` records the earlier authentication-wait checkpoint,
not the subsequent path rejection. `installation-retry-checkpoint.json` records
the later failed-attempt/staged-retry boundary and verification handoff.
Preserve these dated records as earlier checkpoints; they no longer describe
the current installed receipt.

The [modernization record](UI_MODERNIZATION_2026-09-30.md) retains the precise
source snapshots and checks: v8's universal repository gate passed 1,447 Swift
Testing tests plus one XCTest; the final copy correction passed ten assistant
tests; actual Apple advice passed three bounded scenarios. Signed v3/v4/v5 GUI
checks establish only their recorded routes, appearances, actions and widths.
The v1 automation run remains **FAIL**. Its unrelated RevAMPed SecurityAgent
blocker cleared, installation completed, and actual installed keyboard checks
now passed within the linked baseline's scope. The historical failed run is
not relabelled. The next-source automation described below has its own identity
and cannot establish complete installed CP11 acceptance by itself.

## September 30 retained Build 118 checkpoint; Build 119 scope

| Boundary | Current disposition |
| --- | --- |
| Integrated source commit | Local `f43212260e11f60f5121e46696c141765a31fed6`, tree `2a683489b6252764e3fd993f2653a3ead37b098b`, at `2026-09-30T16:23:25.725347Z`; [commit record](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/refactor-source-commit.json) binds the prior full-gate `63823e7` + dirty snapshot to the same now-committed source bytes. No push is established. |
| GUI build v5 | **FAIL**, exit 65: only two UI-test references to internal app `StudioControlID`, at lines 3406/3416. [Repair record](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/gui-build-v5-repair.json) retains replacement with existing accessibility string `images.view.compact`; no production change. Logs/result bundle remain retained. |
| Test-only successor / packaged source | Local `00ca409ed1682d2c4334568980bf9ff8180ad634`, tree `575b38c19290888b745389c50fa57434756ab56d`: two files, six insertions/two deletions, UI-test identifiers plus SKILLS black-box runner guidance. Production Sources, Scripts and generated project bytes remain unchanged from `f4321226` / the passing full gate. |
| Signed GUI build v6 | **PASS**, built `2026-09-30T16:26:57.243304Z`: [candidate](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/gui-candidate-v6.json), signed arm64 Debug, strict deep signature PASS, executable SHA-256 `4a2571c6fda2043c4612d499e5ac7b00f347a126d3ee46cc9ff2229010128719`. Fifteen GUI interactions **NOT_RUN**; unrelated ReelFinch Documents dialog persists. This preview is separate from the installed 117 helper pair. |
| Build 118 universal paired package | **PASS**, exit 0, completed `2026-09-30T16:32:54.852132Z`: [package record](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/build118-package-run.json). `dist/app-completion-build118-20260930/PXEStudio-local-helper-0.1.0-118-20260930T162830Z.pkg`, 81,347,591 bytes, SHA-256 `084b38d5265d9709ba508a2fd78c998ccd371e2d4109b772e372a4d3adcdfee6`. Source/tree are the exact `00ca409e` identity above. |
| Build 118 installation / whole acceptance | **NOT_RUN / OPEN**: retained checkpoint, not final or installed. Build 117 remains installed; R0 and CP11 remain OPEN. |
| New Build 119 scope | **OPEN / planned**: six distinct selectable Settings icon variants, each representing the owner's P / split-X ISO-disc / branching-node identity; deep ISO recognition/readiness, Gemma usefulness/admission and boot-profile workflow audit; a concrete next build with fresh source, GUI, package and installed evidence. New implementation/validation is not established by the retained 118 results. |

**Owner design decision — 30 September 2026:** the 117/118 icon attempted the
original motif, but the owner rejected its representation. The requested six
variants and Settings selection are new work, not an accepted “logo restored”
result. Preserve accepted historical technical evidence and exact support
boundaries while auditing ISO/Gemma/profile behavior; recognition and advice
do not establish boot qualification or authorize save, publication or Start.

## September 30 integrated refactor checkpoint — source gate PASS

The coordinator applied twelve reviewed app/service/test patches across 29
files: eleven in
[initial integration](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/refactor-source-integration-v1.json)
and the independently reviewed
[Profile Save integration](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/refactor-profile-save-integration.json)
(patch SHA-256 `dd56e2268a16bd9601ea7a336378a7c34637300ed4638eec43762183a52c7d62`).
This adds batched operation-journal metadata, bounded discovery inspection,
digesting during copy, catalog-cache coalescing, on-demand Gemma readiness and
authority notifications, reused profile eligibility, persistent library/network/
profile controls, status recovery, extracted Settings pages and live Profile
Save availability/failure feedback. The new Settings file is included in the
regenerated project. These are source changes, not measured speedups or GUI
acceptance.

| Current integrated boundary | Status and retained evidence |
| --- | --- |
| Reviewed composition | **APPLIED; source gate PASS**: twelve app/service/test patches plus the eight adjustments recorded below; opening HEAD remains `63823e7df80a5a3a778e05921bf9b0f80bc42921` plus attributed dirty changes. Fresh GUI and final package/installed qualification remain pending. |
| Focused attempt v1 | **FAIL — compilation**, exit 1: `refactor-focused-tests-v1.json` / `.log`; new `CatalogOperationBatchTests` read actor-isolated `operationJournalURL` without await. `refactor-compile-repair-v1.json` records awaiting that property before fixture construction; no production change. No test-run PASS. |
| Focused attempt v2 | **FAIL — compilation**, exit 1: `refactor-focused-tests-v2.json` / `.log`; three `ProfileMutationTests` `#require` expansions captured a mutating receiver as immutable. `refactor-compile-review-repair-v2.json` records evaluating `operation.begin` before the macro, preserving assertions/state transitions. No test-run PASS. |
| Focused attempt v3 | **FAIL — compilation**, exit 1: `refactor-focused-tests-v3.json` / `.log`; `ImportCopyDigestTests` `#expect` predicate exceeded the compiler's type-check budget. `refactor-compile-repair-v3.json` retains the same predicate evaluated before the macro; no production change. No test-run PASS. |
| Focused attempt v4 | **PASS**, exit 0: `refactor-focused-tests-v4.json` / `.log`, 110 app tests / nine suites in 1.356 seconds + 89 service tests / six suites in 6.391 seconds = **199 tests / fifteen suites**. This focused subset does not replace the full integrated gate or GUI acceptance. |
| Test-only bounded waits / focused v5 | **PASS**, exit 0: `refactor-focused-tests-v5.json` / `.log`, 23 tests / two suites in 0.147 seconds. After v4, `CommandPaletteHandoffTests.inFlightRequestIsSingleUse` and `DownloadCompletionPresentationTests.finderLookupIsSingleFlight` waits were bounded so broken admission/duplicate behavior fails instead of hanging; owned tasks/continuations are cleaned up. Independent bounded-wait rereview **PASS**; production bytes unchanged by this test-only follow-up. |
| Review follow-ups | **APPLIED; source gate PASS**: Settings recovery help routes to Security rather than General. Three Gemma authority-notification wrappers share a private MainActor `observingGemmaAuthorityChange` helper, preserving exact before/after comparison and notifications on success/error; independent helper extraction review **PASS**. GUI behavior remains pending. |
| Native gate-script repair | **APPLIED**, `refactor-gate-integration.json`, patch SHA-256 `201c16fb24de72dbdd6aef7cf5371ab495da987e171226d7adb20b912e93a69f`; `Scripts/check.sh` / Development updates use physical DerivedData, local signed products, strict all-architecture verification and 30-second owned-child helper linkage deadlines. Syntax/independent source review and five isolated synthetic cases **PASS**; real-gate evidence remains separate below. |
| Fresh integrated full gate | **PASS**, exit 0, completed `2026-09-30T16:18:17.453544Z`: `refactor-make-check-v1.json` / `.log`; 39 integration / three suites / 3.298 seconds + 401 app / 51 suites / 8.995 seconds + 961 service / 67 suites / 129.179 seconds + 132 core / 23 suites / 0.586 seconds = **1,533 Swift Testing tests / 144 suites**, plus one XCTest / 1.524 seconds. Universal `arm64 x86_64` native build, strict deep all-architecture signature, both bounded bundled-framework helper `--help` checks, production-content, pinned metadata/license/payload, regenerated-project and Q2 scaffold checks **PASS**. No GUI or live boot qualification is supplied by this gate. |
| Integrated gate-app retention | **PASS**, `refactor-gate-candidate.json` / `refactor-gate-app-manifest.json`: 673 entries copied with full path/type/mode/hash/symlink equality and deep strict all-architecture signature verification; source inputs unchanged. Retained universal Debug app executable SHA-256 `128f659f0c22d7fa6f43faecca2aed25718d4a72cad09ff6e5ecadc870b70aef`. No Release package or installation implied. |
| Integrated signed GUI v5 / v6 | v5 **FAIL**, exit 65, UI-test identifier references; test-only repair and signed v6 **PASS** are recorded above. No GUI interactions established. |
| Integrated GUI / retained 118 package / installation | Fifteen GUI checks **NOT_RUN / OPEN**; package **PASS** above, installation **NOT_RUN**. Installed pair remains Build 117; retained 118 is not final acceptance. |

Compile failures and repairs are retained in
[v1 repair](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/refactor-compile-repair-v1.json),
[v2 repair/review](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/refactor-compile-review-repair-v2.json)
and [v3 repair](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/refactor-compile-repair-v3.json).
The [gate integration](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/refactor-gate-integration.json)
and [bounded independent review](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/efficiency-proposals/check-gate-modernization-final-review-utility.json)
remain source/synthetic review evidence. The completed integrated gate separately
supplies actual rebuilt-helper execution; it does not relabel the historical
pre-refactor helper stall. The synthetic report retains five PASS cases and the protected
Python/DYLD fixture limitation; its initial fixture assertion failure remains
retained. The production 10 GiB reserve and installed pairing are unchanged.
The [completed full-gate record](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/refactor-make-check-v1.json)
binds the integrated command/source snapshot and exit 0. The
[post-integration adjustment record](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/refactor-post-integration-adjustments.json)
retains eight exact repairs: actor wait, two macro/type-check accommodations,
Gemma comparison/notification extraction and test description, Security help
route, and two bounded concurrency-test waits. Four source-review roles
completed; Gemma helper extraction and bounded-test reviews individually
reported PASS. That adjustment record was captured at
`2026-09-30T16:14:38.771860Z` while the full gate was running; the completed
gate record above supplies its final outcome. Review roles and source-test
durations do not establish measured application performance.
The [retained gate candidate](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/refactor-gate-candidate.json)
binds 673 verified entries at
`/Volumes/1 Tussy/PXEase-Development-Cache/checkpoints/refactor-full-gate-v1-20260930/PXE Studio.app`.
Its app, daemon and HTTP executables are universal; helper SHA-256 values are
`aab8739d3c6a72176e63e8ac222cdf233a33af614516fa66479644ccc55a0d25`
and `bb6b2139697515df446bd647a694c07d26abcf0ba201a4c9db37e8d810196e06`.
Subsequent GUI v5 failure, repaired v6 build and retained 118 package are
recorded above; fifteen GUI interactions and installation remain unrun.

## September 30 follow-up — preserved pre-refactor checkpoint

Evidence root:
`/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02`.
[Campaign scope](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/campaign-scope.json)
records opening HEAD `63823e7df80a5a3a778e05921bf9b0f80bc42921`, installed
baseline 117 and intended next build 118. Source attribution for the signed
Debug preview is in
[gui-candidate.json](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/gui-candidate.json)
and `source-changes-before-gui.patch`. This is an attributed **pre-repair**
working-tree snapshot, before the further search-focus/handoff changes below;
no frozen Build 118 source/package identity was established at that preview.
The later retained 118 package uses the exact `00ca409e` identity above.

The follow-up source adds authoritative completed-download Finder/library
actions and accurate blocked reasons, routes driver configuration to current
Settings, registers actual workspace windows so Settings handoffs reuse the
existing main window, bounds the profile editor's scrolling viewport while
retaining Cancel/Save, and refreshes healthy idle service observations before
their TTL expires. These repairs are not present in installed Build 117.
No observation loop starts, republishes or restarts PXE services.

| Follow-up boundary | Status at this checkpoint |
| --- | --- |
| Focused native regressions | **PASS — PRE-REPAIR snapshot**: `focused-tests-v2.log`, 75 tests / eight suites in 1.059 seconds, including download authority/presentation, workspace registry and idle observation regressions. |
| Full repository source gate | **PASS — PRE-REPAIR snapshot**: `make-check.log`, 39 integration + 369 app + 926 service + 132 core Swift Testing tests = **1,466**, plus one XCTest. Pinned metadata/license checks, universal `arm64 x86_64` app build, deterministic generated project and scaffold-only Q2 smoke passed. This does not qualify the later repaired source or live PXE. |
| Signed Debug build for GUI | **PASS — PRE-REPAIR preview**: `gui-build.log` / `gui-build.xcresult`, strict deep signature verification in `gui-candidate.json`; arm64 Debug executable SHA-256 `d2397799590047812b19d48b5db04529c6d6ca63e280a1701becaab4678b356e`. This preview predates the further source repairs and is separate from the installed Build 117 pair. |
| Eleven selected native GUI regressions, first follow-up run | **FAIL — 8 PASS / 3 FAIL**: `gui-tests-v1.log` / `.xcresult`, 393.678 seconds. Existing-image typed search timed out, Client Menu remained after Escape, and palette-to-Assistant sheet binding timed out. Preserve the completed failed run; no aggregate GUI PASS is established. |
| New workspace/editor regressions within that run | **PASS — bounded Debug tests**: `testSettingsSetupAssistantReusesExistingMainWindow` 33.808 seconds; `testSetupAssistantProfileEditorFitsMinimumWindow` 23.313 seconds; review/editor-cancel regression 23.498 seconds. These do not establish installed Build 118 acceptance. |
| Targeted retry of the three failures | **FAIL — 0 PASS / 3 FAIL**: `gui-tests-retry-v1.log` / `.xcresult`, 40.785 seconds on the pre-repair source. Search text verification timed out; Client Menu remained after window-scoped Escape; the Assistant action encountered a foreground-input contract failure. Keep this result alongside the first failed run and subsequent native findings. |
| Focused search/handoff repair gate | **PASS — repaired-source subset**: `focused-handoff-search-v1.log`, 38 tests / four suites in 0.097 seconds. The earlier pre-repair gates remain independent. |
| First repaired-source full-gate attempt | **FAIL**: `make-check-v2.log`. Integration 39, app 385, core 132 and one XCTest passed; the 926-test service run failed with two `.capacityExceeded` issues in managed publication-cache lifecycle and exact referenced-source preparation. No source or test capacity policy was weakened. |
| Build-cache migration | **PASS** in `build-cache-migration.json`: 36,829 entries / 31,485 regular files / 4,489,198,391 logical file bytes preserved with exact hashes, modes and symlink targets. Verified at `2026-09-30T13:56:59.823324Z`; local `.build` switched to the external target at `13:57:37.567439Z`, with the original removed only after exact copy verification. |
| Capacity-recovery tests | **FAIL** in `capacity-recovery-tests.log`: 27 tests / two suites, 8.624 seconds, with the same two `.capacityExceeded` issues after relocation and rebuild. Cache migration did not establish restored test admission. |
| Post-migration capacity reading | **FAIL — reserve floor unmet** at `2026-09-30T14:06:27.544Z`: Foundation important-usage capacity `10,681,977,166` bytes for both `/private/tmp` and the fixture's user temporary directory, `55,441,074` bytes below the production `10,737,418,240`-byte reserve before new/pending physical bytes. |
| Installer-download cache recovery | **PASS**: `installer-download-cache-recovery.json`, 30 cached installer archives / 1,274,532,667 logical bytes; originals removed only after verified external copies, with per-file SHA-256 retained. Installed tools, media, candidates and evidence were excluded. |
| Post-installer-cache capacity reading | **PASS — observed reserve floor only** at `2026-09-30T14:10:16.556Z`: `11,231,567,872` available bytes at both temporary locations, `494,149,632` bytes above the existing reserve before pending/new physical bytes. This is a volume reading, not the full test result. |
| Full gate v3 | **FAIL**, exit 2: `make-check-v3.log`; integration 39, app 385 and core 132 passed, while 926 service tests retained the same two `.capacityExceeded` issues in 134.279 seconds. The prior capacity reading was a point-in-time observation, not restored test admission. |
| External temporary-directory proposal | **NOT_USED**: `test-temp-environment.json`, zero tests run. Swift/Foundation ignored `TMPDIR` on this host; the external volume uses `noowners`. The private empty `t02` directory remains unused, and no sparse validation image was created. |
| Deterministic storage repair focused gate | **PASS**: `deterministic-storage-focused-tests.log`, 38 tests / three suites in 9.206 seconds, exit 0; includes initial preparation, cold reconnect, prune/revoke and four new negative seam regressions. Independent source review found no actionable blocker; it is not an executed-test result. |
| Full gate v4 | **BLOCKED**, command exit 2: `make-check-v4.log`; integration 39 + app 385 + service 930 + core 132 = **1,486 Swift Testing tests**, plus one XCTest, and universal native build **PASS**. Helper `--help` PID 85268 remained before `main` for more than five minutes; the coordinator terminated only that exact process with SIGTERM. Log retains `make` Error 143; full gate is not PASS. Source/toolchain inputs remain in `source-gate-v4-input.json` and `.patch`. |
| Helper execution diagnosis | **BLOCKED — cause unestablished**: `helper-linkage-timeout.json`, `helper-internal-isolation.json`, `helper-resigned-isolation.json` and `helper-pre-main-diagnosis.md` / `.json`. A byte-identical internal helper/framework copy and a normally ad-hoc re-signed disposable copy each timed out after 25 seconds and received SIGTERM. No source/original artifact or host security settings were changed for those diagnostic copies. |
| Q2 stage inside the v4 command | **NOT_RUN**: helper linkage launch blocked the command before this stage. The independently executed result below does not convert v4 into PASS. |
| Independent Q2 compatibility scaffold | **PASS — scaffold only**, exit 0: `./Scripts/run-q2-compatibility-workflow.sh all /Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/q2-scaffold-after-v4`; `q2-scaffold-after-v4.log` and `q2-scaffold-after-v4/q2-completion-manifest.json`, `qualification=scaffold-only`, `status=complete`, no missing paths. No build, GUI or PXE Start was performed by this command; no live boot/install/SMB/Secure Boot qualification is established. |
| Signed repaired-source GUI build v2 | **FAIL**, exit 65: `gui-build-v2.log` lines 5347–5348 report missing virtual filesystem overlay `all-product-headers.yaml` under relocated physical DerivedData. No Swift source diagnostic was reported for this failure. v2 GUI tests **NOT_RUN**. |
| Relocated Xcode metadata repair | **PASS — generated metadata retained; subsequent v4 build passed**: `relocated-xcode-metadata-repair.json` at `2026-09-30T15:21:55.609413Z` records generated `XCBuildData` and `PXEStudio.build` metadata moved to retained external quarantine; source unchanged. Physical DerivedData is explicit in the subsequent command. This does not resolve the full gate's independent helper-execution blocker. |
| Signed repaired-source GUI build v3 | **FAIL**, exit 73: `gui-build-v3.log`; `mkdtemp(.../T/swbuild.tmp.QeXzCuQY): No space left on device (28)` in `PXEStudioUITests`. App/service/test source compiled and much signing ran, but the overall build failed; no `gui-candidate-v3.json` or GUI test result was produced. |
| Candidate archive relocation | **PASS**, completed `2026-09-30T15:43:31.404204Z`: `candidate-archive-relocation.json`, 1,201 entries / 3,508,235,955 logical bytes verified for path/type/mode/SHA-256/symlink targets before original removal. Logical `/Users/terry/Documents/PXE/dist` now symlinks to `/Volumes/1 Tussy/PXEase-Candidate-Archive/dist-20260930`; historical candidate paths and package bytes preserved. File manifest SHA-256 `938b1dd389a12a9892aba7b86d68ec768f4c59626e6fa173ff3ae47e71436f58`; internal free bytes immediately afterward `4,112,261,120`. Evidence, source media and installed app/helper were not moved. |
| Signed repaired-source GUI retry v4 | **PASS**, built `2026-09-30T15:46:55.227703Z`: `gui-build-v4.log` and `gui-candidate-v4.json`, signed arm64 Debug preview with strict deep signature **PASS**, executable SHA-256 `31f2bd08f0ddad1d515588f6ad3dfdde514726047d75aa5d0713827d809ba979`. Candidate binds dirty source/generated project; opening HEAD remains `63823e7df80a5a3a778e05921bf9b0f80bc42921`. This is separate from installed 117 and any Release package. |
| Repaired-source GUI regression run v4 | **BLOCKED — shared desktop**, command exit 73: eleven checks selected in `gui-tests-v4.log`; unrelated `ReelFinchUITests-Runner` Documents-permission dialog obstructed PXEase. Coordinator sent SIGINT only to owned `xcodebuild` PID 9621 at `2026-09-30T15:53:30.205658Z`. Log retains `TEST EXECUTE INTERRUPTED` and an action-log save failure after 30 seconds; `.xcresult` is **INCOMPLETE**. One recorded PASS; other ten **BLOCKED / NOT_RUN**, not eleven FAIL. No product-failure inference. |
| Partial GUI v4 account/settings check | **PASS — partial run only**: `testAccountSettingsExposeLocalWorkspaceWithoutDeadEndActions`, 22.220 seconds before the interruption. Preserve this completed outcome separately from the blocked run and uncompleted selected tests. |
| Supplemental signed Debug linkage / content | **PASS — separate candidate checks**: `gui-v4-supplemental-linkage.json`, both `PXEStudioDaemon` and `PXEHTTPServer` `--help` exited 0 in 0.021 seconds each, with expected framework paths/rpath; production-content check exited 0. Does not relabel the original full `make-check-v4` command or establish installed-helper pairing/live PXE. |
| Pre-refactor source / GUI product retention | **PASS — preservation only**: `pre-refactor-source-checkpoint/manifest.json` retains 32 changed files and `tracked-changes.patch` at HEAD `63823e7df80a5a3a778e05921bf9b0f80bc42921`; this is a dirty-file checkpoint, not a new commit. `pre-refactor-gui-checkpoint.json` retains 1,601 complete Products entries with path/type/mode/hash/symlink equality and strict deep app signature PASS; originals remain. Preservation does not complete the interrupted GUI run. |
| SDK / skill-routing review | **PASS — bounded review**: selected Xcode export and installed SwiftUI skill trees compared; current native SDK declarations inspected and `SKILLS.md` routing updated. No SDK/deployment-target change, new build, GUI or runtime result is established by this review. |
| Later retained Build 118 / next candidate | Integrated gate, signed v6 build and 118 packaging **PASS**, recorded above; GUI/118 installation **NOT_RUN / OPEN**. Owner-directed 119 changes require fresh qualification. |
| Installed follow-up GUI / helper / lifecycle | **NOT_RUN** for Build 118. Repeat the repaired boundaries on the exact installed pair after packaging and verification. |

Use the [modernization record](UI_MODERNIZATION_2026-09-30.md) for the source
behavior and later candidate updates. Keep every failed, intermediate and
superseded result, including Build 117's genuine GUI findings.

The [native Debug investigation report](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/gui-debug-handoff-investigation/inspection.md)
under `app-completion-02/gui-debug-handoff-investigation/` confirms an actual
Image Library focus defect after a valid native search-field
click: character values reached `n`, `no`, then `no-`, and focus moved from the
text field to the main window when results became empty. Earlier unsuccessful
click/action attempts were inconclusive and are preserved separately. A native
Client Menu Escape observation **PASS** distinguishes the recorded automation
failure from a proven product Escape defect; the test now sends input to the
scoped application rather than its parent window. Five native palette Create
Boot Profile trials also **FAIL**: valid Return or AXPress dismissed the palette
without presenting the Assistant, while all actions returned success and the
app stayed frontmost. The suspected palette `onDismiss`/attached-sheet timing
is a source-diagnosis inference, not directly measured AppKit state.
The stable search header and bounded pending-request handoff are now in source
and passed the focused subset; full and GUI evidence remain pending. Direct Assistant
open/Cancel passed in the investigation. Normal Debug Quit remains **OPEN**
behind the unknown-service safety alert; this unpaired preview does not inherit
installed Build 117's normal-Quit PASS.

The [disk-capacity investigation](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/disk-capacity-investigation.md)
records the existing production **10 GiB free-space reserve** and an actual
Foundation important-usage capacity observation of `9,829,548,032` bytes for
the fixture's temporary volume, below the `10,737,418,240`-byte floor. The
investigation diagnoses the primary cache test's unchanged admission guard;
`make-check-v2.log` also retains the referenced-source preparation failure with
the same `.capacityExceeded` error. The failed gate remains FAIL. The
[cache-migration record](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/build-cache-migration.json)
records the verified **PASS** migration to the external APFS cache. Its retained
`build-cache-file-manifest.json` SHA-256 is
`ff9b8d1ba586284a1c1a98424581b0599260c32b0c0abf58aab8c1b982f1a194`.
The local symlink is
`/Users/terry/Documents/PXE/.build` →
`/Volumes/1 Tussy/PXEase-Development-Cache/build-20260930-app-completion-02`;
the checkout's local `.git/info/exclude` contains `/.build`. Source,
personal/media files, `dist` candidates and retained evidence are outside the
migration. Recorded internal `df` availability rose from approximately 6.3 GiB
to 9.9 GiB; the actual Foundation important-usage observation and recovery test
result remain required rather than substituting `df` for admission evidence.

The subsequent [capacity reading](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/capacity-after-cache-migration.json)
at `2026-09-30T14:06:27.544Z` remained below the reserve by `55,441,074` bytes.
`capacity-recovery-tests.log` consequently retains **FAIL**, 27 tests / two
suites with the same two capacity errors after relocation/rebuild. The verified
cache migration remains PASS, and that failed recovery checkpoint is preserved.
The later [installer-cache recovery](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/installer-download-cache-recovery.json)
completed PASS at `2026-09-30T14:09:40.431078Z`: 30 expendable cached installer
archives, 1,274,532,667 logical bytes, retained external copies verified before
originals were removed. The [new capacity reading](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/capacity-after-installer-cache-recovery.json)
at `14:10:16.556Z` records `11,231,567,872` bytes at both temporary locations,
`494,149,632` bytes above the unchanged reserve. Full gate v3 subsequently
retained **FAIL**, with the same two capacity errors. That capacity snapshot
remains a point-in-time floor observation; neither recovery attempt resolved
the fixtures' dependence on actual host headroom.

The [external temporary-directory proposal](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/test-temp-environment.json)
is **NOT_USED**, with zero tests run. Actual Swift/Foundation temporary-directory
resolution ignored `TMPDIR`, and the external volume uses `noowners`; no sparse
validation image was created. The repair instead supplies deterministic
capacity to the two storage lifecycle fixtures through a narrow internal
`ManagedLibrary` initializer. The injected budget must match the exact
standardized library root; the existing DEBUG-only runtime seam also validates
the runtime's library root and idle/lease/publication state before any mutation.
Real filesystem ownership, descriptor authority and lifecycle behavior remain
exercised. The public initializer and default shared budget retain actual
volume capacity and the existing **10 GiB** production reserve. Four negative
regressions cover invalid-root and unsafe-state rejection. Independent review
was source review only, with no actionable blocker reported.

The [focused storage-repair result](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/deterministic-storage-focused-tests.log)
is **PASS**, 38 tests / three suites in 9.206 seconds. Full gate v4 remains
**BLOCKED** after its tests and universal build passed, against the
[retained input snapshot](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/source-gate-v4-input.json)
and `source-gate-v4-input.patch`, captured at
`2026-09-30T14:32:37.051891Z`: HEAD
`63823e7df80a5a3a778e05921bf9b0f80bc42921` plus recorded dirty-file hashes,
selected Xcode `/Applications/Xcode-beta 2.app/Contents/Developer`, Swift 6.4
(`swiftlang-6.4.0.33.1`, `clang-2100.3.33.1`) and arm64 macOS 27.2 host. Tests
continue to use Foundation's default user temporary directory on the internal
ownership-enforcing volume. Later status-document edits do not rewrite that
retained input snapshot or establish a completed source gate.

The [helper launch record](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/helper-linkage-timeout.json)
retains PID 85268's pre-main stall and exact SIGTERM after more than five
minutes. The [byte-identical internal isolation](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/helper-internal-isolation.json)
and [disposable ad-hoc signing isolation](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/helper-resigned-isolation.json)
each retain a 25-second timeout, exit `-15`. The
[bounded diagnosis](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/helper-pre-main-diagnosis.md)
records `_dyld_start +0` observations and exact-URL AMFI/amfid diagnostics, but
does not establish their causal role. External volume location, inode identity
and simple ad-hoc re-signing are insufficient explanations after these failed
isolations. No application source cause or security-setting change is
established. An incomplete framework-verification observation is retained as
incomplete, rather than attributed to the separately rebuilding signed GUI
candidate. Q2 inside the v4 command remains **NOT_RUN**. Keep the passed tests
and build separate from the blocked full command and pending GUI validation.

The independently executed
[Q2 scaffold completion](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/q2-scaffold-after-v4/q2-completion-manifest.json)
is **PASS**, exit 0, with `qualification=scaffold-only`, `status=complete` and
no missing required paths. This is separate from the blocked v4 command and
does not qualify any live PXE client, WinPE/Setup, SMB or installation outcome.

The [relocated Xcode metadata record](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/relocated-xcode-metadata-repair.json)
preserves signed GUI build v2's **FAIL**, exit 65, and the generated metadata
quarantine. Its missing `all-product-headers.yaml` failure is separate from the
helper's pre-main stall. Build v3 used the explicit physical DerivedData path
and subsequently retained **FAIL**, exit 73, when the `PXEStudioUITests` target
could not create its `swbuild.tmp.QeXzCuQY` directory on the internal temporary
volume. No candidate JSON or GUI tests resulted. The
[candidate archive relocation](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/candidate-archive-relocation.json)
is **PASS**, completed `2026-09-30T15:43:31.404204Z`; its
[retained file manifest](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/candidate-archive-file-manifest.json)
binds 1,201 entries / 3,508,235,955 logical bytes, with path/type/mode/hash and
symlink comparisons completed before original removal. Logical `dist` now
symlinks to `/Volumes/1 Tussy/PXEase-Candidate-Archive/dist-20260930`, preserving
historical candidate paths. Internal free bytes immediately after relocation
were `4,112,261,120`; this snapshot does not establish a passing GUI build.
Signed GUI retry v4 is **PASS**, with unchanged signed configuration/frozen
product source and the physical candidate path bound in
[gui-candidate-v4.json](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/gui-candidate-v4.json).
Its arm64 Debug executable SHA-256 is
`31f2bd08f0ddad1d515588f6ad3dfdde514726047d75aa5d0713827d809ba979`;
strict deep signature verification passed. The GUI run is now **BLOCKED** by
the shared-desktop interruption described below; no complete GUI or installed
Build 118 acceptance follows yet. No source media, evidence, installed app/helper or other
project's files were relocation targets. The
[SDK and skill review](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/ui-refactor-review/sdk-and-design/review.md)
retains selected-Xcode skill-export comparisons and actual declaration
availability; it changed skill routing only, without raising the minimum
macOS target or altering the frozen candidate source.

The [v4 interruption record](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/gui-v4-interruption.json)
and [retained screenshot](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/gui-v4-interruption-observation.png)
bind the unrelated `ReelFinchUITests-Runner` Documents dialog and coordinator's
owned PID 9621 SIGINT. XCTest's built-in interruption monitor attempted
`Don’t Allow`; dismissal was not confirmed. The account/settings test passed
in 22.220 seconds before the blockage. The command completed with exit 73;
`TEST EXECUTE INTERRUPTED` and the 30-second action-log save failure leave the
`.xcresult` **INCOMPLETE**. The other ten selected tests remain **BLOCKED /
NOT_RUN**, without a product-failure inference. The coordinator reports no
remaining PXEase app/UI runner. Further desktop input is paused pending
coordination; the asynchronous question does not constitute an answer.

The [supplemental signed Debug checks](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/gui-v4-supplemental-linkage.json)
passed both helper linkage launches in 0.021 seconds each with expected
framework paths, and production-content validation exited 0. These checks
apply to the exact signed v4 Debug candidate, separately from the blocked
unsigned full-gate launch and from the installed Build 117 pair. They do not
rewrite the retained v4 full-command outcome or qualify live PXE.

**Pre-refactor checkpoint handoff:** the
[source manifest](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/pre-refactor-source-checkpoint/manifest.json)
retains 32 exact changed files and a tracked binary patch, captured at
`2026-09-30T15:56:08.188830Z`. The
[GUI Products retention](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-02/pre-refactor-gui-checkpoint.json)
is **PASS**, 1,601 entries at
`/Volumes/1 Tussy/PXEase-Development-Cache/checkpoints/gui-v4-pre-refactor-20260930/Products`,
captured at `2026-09-30T15:56:10.959762Z`: full path/type/mode/hash/symlink
comparison and strict deep signature passed, with original Products retained.
`pre-refactor-gui-products-manifest.json` binds the retained contents.
This preserves source/build evidence without creating an intermediate commit
or changing its recorded qualification. Accepted refactors are now integrated;
continue fresh checks while shared desktop input is blocked.
Attribute each later focused/full gate, signed GUI candidate and installed
result to the integrated source. The later retained 118 package is recorded
above; this pre-refactor checkpoint is neither an installed 118 claim nor an R0
completion claim.

**Development cache requirement for this checkout:** attach `/Volumes/1 Tussy`
before using development commands that depend on `.build` or retained
candidate paths under `dist`. These symlinks are a
local workspace arrangement; installed PXEase uses its verified application
payload and does not use this development cache. A fresh checkout retains its
own declared build configuration. No production capacity guard was lowered.

## Execute from the current checkpoint

1. Inventory branch, HEAD/tree, dirty changes, ownership, exact selected
   toolchain, capacity, candidate artifacts and live installed state. Work in
   the saved `master` checkout; preserve concurrent changes. One coordinator
   owns shared builds, project generation, packaging, installation and desktop
   interaction. Continue independent read-only and owned source work.
2. Preserve the retained pre-refactor source/build/partial-GUI checkpoint and
   signed Debug Products. Retain the integrated focused/full-gate PASS and build
   the fresh signed GUI candidate; retain the prior v4 helper blocker
   and separate scaffold-only Q2 result without relabelling them. Obtain signed
   GUI results when the desktop is available before
   selecting the next Build 119 source identity and universal paired package.
   Verify receipt, source-identity resource, full
   installed/package byte equality, architecture signatures/CDHashes, pair
   manifest, ownership and launchd registration after the already authorized
   installation. Do not launch duplicate installers or count Debug observations
   as installed-pair acceptance.
3. Launch the newly verified installed app normally. Launch is inert: no PXE Start,
   reinstallation or password prompt is part of ordinary `Scripts/run.sh`.
   Observe authenticated helper status, catalog loading, current versus stale
   state and absence of serving listeners. Exercise normal Quit and cleanup.
   An idle launchd runner may persist; do not kill it to manufacture cleanliness.
4. Map the changed candidate to affected Pass 10/S35 and live Q1/Q2 boundaries.
   Run required affected rows in fresh evidence roots before claiming their
   acceptance for the new candidate. Retain Build 116 and Build 117's results
   independently. Explicitly
   justify any byte-identical component inheritance; never infer full lifecycle
   acceptance from a package check or a single launch.
5. Complete the installed Pass 11 matrix and the remaining implementation work
   below. Give each result an exact candidate and status. Changes to product
   bytes require a fresh candidate and affected reruns before performance,
   physical qualification or freeze. Documentation-only commits preserve the
   product source identity rather than pretending to rebuild it.

Before **every** live Start, verify the wired interface/address, router DHCP
authority, owned/free ports, helper pairing/readiness, exact eligible media and
profile/publication, capture plan, disk headroom and cleanup target. Start is an
explicit operator action. Stop and Quit retain listener, child, mount and
temporary-share cleanup. Original ISOs and source folders remain read-only and
are never cleanup targets. PXEase is proxyDHCP-only.

Normal composition is app-owned `InProcessStudioService` for catalog, profiles,
publication and user-lane HTTP, plus the authenticated restricted
`ProductionStudioService` runner surface for privileged operations. The sealed
mini-TFTP server is separate from proxy-only dnsmasq. Do not restore the retired
control-plane facade, bypass pairing, or introduce fixtures to make the UI ready.

## Implementation work still required

| Workstream | Useful work and acceptance boundary |
| --- | --- |
| Account, activation and licensing | Current local workflows remain usable; native sign-in/purchase/activation/entitlement refresh are unavailable. Integrate only an actual reviewed service with approved origin/redirect/key contract. Prove success and offline/error/cancel/revocation/expiry paths, or retain exact **OPEN / BLOCKED / NOT_APPLICABLE** scope. A calmer account page or simulated response is not service implementation. |
| Local Test Boot | The reviewed generic client-only QEMU launcher is absent. If implemented, bind a bounded owner/PID to the already-running immutable generation; prove BIOS/UEFI boot through the real product network path and exact client Stop/cleanup. No automatic server Start, republish, attached-installer shortcut or host kernel injection. Keep unavailable controls truthful until accepted. |
| Windows drivers | Advisory folder/INF inventory is not extraction, trust verification or WIM injection. Preserve the existing DISM qualification harness while completing the reviewed product worker, bounded ZIP/EXE extraction, signed INF/CAT/payload closure and exact HWID/architecture/OS selection on a Microsoft-supported ADK/WinPE/DISM stack. Preserve original inputs, derive and verify new output, and prove wrong/unsigned/tampered/unavailable negatives, rollback, real target boot/install and cleanup. [Driver acceptance matrix](WINDOWS_DRIVER_ATTENDED_UNATTENDED_ACCEPTANCE_MATRIX_2026-08-11.md) remains applicable. S26/S27 are not closed by browsing a driver folder. |
| Startup and runtime | Instrument the protected-Windows startup critical path and replace the fixed stabilization hold only with proven condition-based readiness. Preserve authorization, ownership, SMB verification, publication, rollback and full cleanup. Retain at least five valid cold and five valid warm Start traces, stage timings and min/p50/p95/max, with failures/retries separate. Use declared S38 budgets; where none exists, record `NO_AUTHORITY_BUDGET`, not an invented timing PASS. |
| Media and custom boot | Reconcile every claimed media/firmware/manual/unattended/driver dimension. Recognition, parser success or “prepared” UI do not establish boot support. Validate bounded custom recipes/assets, exact publication admission, tamper/asset-change rejection and rollback. Preserve exact historic Ubuntu/Windows routes without claiming broad distro, BIOS or physical compatibility. |
| Optional assistance | Keep deterministic setup usable without a model. Apple advice is explicit, bounded and advisory; it can open an unsaved disabled draft, not save/enable/publish/Start. Gemma remains the pinned ISO classifier, with status checks avoiding inference. Production Gemma runtime/cancellation/cache/resource benchmarks remain separate from Apple advice inference. Model replacement requires its own license/runtime/payload review and new candidate evidence. |
| Security, providers and updates | Reconcile API/provider/dependency/toolchain/advisory currency and unresolved findings. Verify URL/redirect/integrity claims, selected update trust boundary, payload/license/SBOM/source-offer and actual update/interruption/rollback behavior. Personal ad-hoc qualification does not prove Developer ID, notarization, Gatekeeper public acceptance or a deployed appcast. |

Account integration is adjudicated before the Pass 14 freeze. Missing external
services are identified specifically; no cloud capability is invented. Personal
R0 and optional public distribution have distinct applicability. A genuine
scope exclusion needs an explicit authority basis and visibly limited claims;
it is never counted as PASS. Current authorization permits repair work now;
evidence dependencies govern when its result can be accepted.

## Remaining pass criteria

| Checkpoint | Required evidence for the current candidate |
| --- | --- |
| CP11 / S37 installed UI | All nine routes and applicable control families; toolbar/sidebar, Settings/onboarding, sheets/details, actual empty/loading/error/Offline/Online states, minimum/restored/900/1,420/wide geometry and the affected approximately 1,280-point case. Exercise at least 20 same-PID library/navigation/detail transitions, Fast Add/Verify/dedup/source refresh/removal, keyboard/focus/search, long text/localization, light/dark/contrast, actual accessibility preferences with restoration, text scaling and VoiceOver where supported. Preserve exact tool failures and zero/skipped tests as non-PASS. [Full Pass 11 authority](../../CODEX_LUNA_R0_RUNBOOK_V10/PASS_11_UI_LIQUID_GLASS_ACCESSIBILITY.md). |
| CP12 / S38 runtime/performance | Installed host-version matrix, cold/warm launch and authenticated readiness, instrumented Start/Online/Stop, failure/rollback/reconnect, rate-limited multi-gigabyte HTTP full bytes/hash across former timeout windows, mini-TFTP/rebind, large-library/import responsiveness, process/task/descriptor/resource trends, actual Gemma production benchmark and cancellation/cache/conflict behavior. Include all app/HTTP/runner children and declared budgets. [Full Pass 12](../../CODEX_LUNA_R0_RUNBOOK_V10/PASS_12_RUNTIME_AND_PERFORMANCE.md) and [Start trace plan](../../CODEX_LUNA_R0_RUNBOOK_V10/22_START_SERVER_LATENCY_AND_RUNNER_REFACTOR.md). |
| CP13 clean current tip | Exact clean attributable commit/tree and intended remote relationship; dynamically enumerated complete applicable source, non-UI Xcode, UI, lifecycle, driver, security/static/concurrency and packaging checks. Retain meaningful structured results with no unexplained skips or zero-test filters. Prove current model/runtime manifest identity, generated project/locks, no production fixture/bypass and exact package derivation. A passing `make check` is an important source gate, not the entire CP13 matrix. [Full Pass 13](../../CODEX_LUNA_R0_RUNBOOK_V10/PASS_13_CLEAN_CURRENT_TIP_QUALIFICATION.md). |
| CP14 account/physical/freeze | Exact account disposition; any byte changes return through CP13 and affected earlier rows. Declare physical hardware/firmware/NIC/topology/media/profile and applicable IPv4/BIOS/UEFI/Secure Boot predicates. Require complete-chain evidence for positive Secure Boot; VM and rejection tests cannot prove it. Physical disk mutation has an exact target/approval boundary. Freeze one verified source/package/installed/config/media/observer identity in a retained hash-verified `candidate-freeze.json`. [V14 scope](../../CODEX_LUNA_R0_RUNBOOK_V14/FIRST_PROMPTS/PASS_14_FIRST_PROMPT.md) and [full freeze requirements](../../CODEX_LUNA_R0_RUNBOOK_V10/PASS_14_PRE_SOAK_FROZEN_CANDIDATE_QUALIFICATION.md). |
| CP15 / S39 soak | Only the accepted CP14 freeze; concrete observer/scenario/host/exposure/abort plan and applicable authorization before starting. Independent durable observer, at least 24 accountable hours, all scheduled scenarios, retained heartbeat/resource/client/state/interruption evidence, exact cleanup and unchanged final identity. No patch, substitute, hidden restart or evidence splice. A relevant defect requires repair, requalification, new freeze and a complete new soak. [Full S39 authority](../../CODEX_LUNA_R0_RUNBOOK_V10/PASS_15_S39_FROZEN_SOAK.md). |
| CP16 / S40–S44 final audit | Same soaked candidate: S40 final installed matrix, S41 fresh clone of exact synchronized remote commit from empty build state, S42 chosen-lane package/update/license/source-offer/receipt/rollback integrity, S43 all docs/claims/API currency/evidence reconciliation, and S44 complete Stop/Quit/reboot/uninstall cleanup. Adjudicate all 49 gate IDs and every Section 19.1 statement with applicability, authority, exact direct evidence hashes and identity. Perform only authorized normal remote/tag/publication actions; never force or rewrite history. No candidate-affecting patch after soak. [Full final authority](../../CODEX_LUNA_R0_RUNBOOK_V10/PASS_16_POST_SOAK_FINAL_AUDIT_AND_FREEZE.md). |

The complete gate set is:
`S00,S01,S02,S03,S04,S05,S06,S07,S08P,S08A,S08B,S09,S10,S11,S12,S13,S14A,S14B,S15,S16,S17,S18,S19,S19N,S20,S21,S22,S23,S24,S25,S26,S27,S28,S29,S30,S31,S32,S33,S34,S35,S36,S37,S38,S39,S40,S41,S42,S43,S44`.
Keep direct transaction `gate_ids` separate from final reviewed-gate IDs. An
applicable open, failed, blocked or unrun gate prevents R0 COMPLETE. Unsupported
and explicitly out-of-scope rows require their authority basis and narrow claims.

## Evidence and handoff contract

Use **PASS, FAIL, BLOCKED, OPEN, NOT_RUN or NOT_APPLICABLE** truthfully. Preserve
source, packaged artifact, installed pair and runtime identities separately.
For each operation retain exact commands/UI paths, source/tree/dirty attribution,
toolchain/host, package/signatures/receipt, inputs, result, artifacts/hashes,
duration and cleanup. New semantic repairs restart affected operations in fresh
evidence roots. Keep credentials, private media and user secrets out of records.

The legacy V10 validator's disabled-delegation/zero-MCP execution profile and
forced-dismissal latch fields do not describe the authorized modern multi-agent
desktop execution or accepted hosted-inspector intent restoration. Preserve
truthful provenance and behavior, reconcile schema applicability explicitly, and
retain any product adjudication separately; do not set fictional fields for a
green validator. Hash/schema integrity is not product acceptance.

Before final closure, walk Section 19.1 individually: declared scope; accepted
A–T exits and security findings; API/advisory currency; updater trust boundary;
brand/identity migration; source lease/cache/no-delete and import recovery;
deterministic metadata and exact qualification authority; supported media,
custom boot, Windows driver/unattended and physical/Secure Boot claims; helper
lifecycle; distribution lane; installed UI/accessibility; performance; soak;
fresh clone; mutually consistent documentation; and exact clean remote/freeze
identity. The current status remains **R0 OPEN** until that adjudication is
supported by retained evidence.

The unchanged historical V14 packet passed `validate_v14.sh --require-final`
with `PASS_FINAL (0 note(s))` during this reconciliation; the retained log is
`v14-preservation-validation.log` in the evidence root. That result establishes
preservation of its existing attestation, not qualification of Build 117.

This document is a dated read/reconciliation result, not a new test or live
qualification. Later installed results must append a dated, exact checkpoint
here or in a clearly linked result record; they must not overwrite failed,
superseded, intermediate or historical evidence.

## September 30, 19:18 UTC — Candidate 119 recognition checkpoint

Current branch is `master`, HEAD `00ca409ed1682d2c4334568980bf9ff8180ad634`
plus coordinated dirty changes, selected Xcode `/Applications/Xcode-beta 2.app`
(`27A5252f`) / Swift 6.4. **Installed 117 remains the baseline; packaged 118
remains uninstalled.** Six selectable icon variants, import progress/recovery,
profile materialization/metadata and safe Windows defaults, Settings cleanup
and explicit **Identify with AI** are now present in source. Their exact
behavior and earlier selected regressions are retained in the
[119 validation draft](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/CANDIDATE119_VALIDATION_RECORD_DRAFT.md);
they do not inherit the 118 gate or installed acceptance.

The [local-model integration record](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/CANDIDATE119_LOCAL_MODEL_INTEGRATION_RECORD.md)
preserves the unusable original Gemma output and unsuccessful external mask
repair (**NOT_PROMOTED**), then the official Qwen experiments. Qwen3-0.6B failed
its raw matrices. Qwen3-1.7B V3 passed all nine clear known cases but only
**12/16 raw cases overall: FAIL**. Misleading filename, conflicting families,
conflicting architectures and an instruction-only filename produced unsupported
positive answers. Retain those failures separately from grounded suggestions.

The additive unprivileged `PXELocalModelRunner`, bounded parent, payload locator,
explicit readiness bridge and original-evidence grounding veto are source
implementation, **not a default-provider switch or qualified runtime**. The
manifest now binds official Qwen3-1.7B Q8_0 revision
`90862c4b9d2787eaed51d12237eafdfe7c5f6077` and llama.cpp b11146 revision
`7fe450e19305b828c199d602c23a8337aaa1f03b`; manifest SHA-256
`5ec95570dfff8ee60b1512a35ae0be738c4ea4faa75fbc32ae171c9175277a7c`,
provider `3235c018e8cea093e12bc40ea9efa658aaf99968162ee33e135bd354cb6375e4`.
Weights, runtime, framing, grammar, sampling and grounding are bound together;
all recorded version integers are 1. Prepare ignored artifacts explicitly with
`Scripts/fetch-local-model.sh` before resolving a fresh clone.

| New result | Actual boundary |
| --- | --- |
| Child target compile | [PASS](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/build119-local-runner-compile-v1.json), exit 0, Swift-reported 193.16 s; ten inputs changed during this diagnostic run. A subsequently repaired deprecation warning remains in its log. This is not a frozen candidate or full app build. |
| Actual prepared source payload/runtime | [Verifier v1 FAIL](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/local-model-source-verify-v1.json), macOS `lipo -verify_arch` behavior; exact `-archs` set guard repaired. [Verifier v2 PASS](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/local-model-source-verify-v2.json), no input changes. This verifies source weights and unsigned universal framework, not signed app content. |
| Verifier regressions | [PASS, 19 controlled tiny cases](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/local-model-verifier-v2.json), no input changes; archive/path/link/staging/hash and exact universal-slice refusal coverage. |
| Focused source v2 | Retained **FAIL**: app 109/11 suites and core 28/3 passed; service selection had one timestamp identity fixture issue. Whole-second fixture repair awaits a completed rerun. |
| Focused source v3 | [FAIL — compile](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/build119-focused-v3.json), 19:10:18.713478–19:14:46.070347 UTC, exit 1, no input changes; **no tests ran**. Grounding resolved the existing ServiceKit `OperatingSystemFamily` instead of the Core domain type. Four references were qualified as `PXECore.OperatingSystemFamily`; behavior is unchanged by that name-resolution repair. |
| Focused source v4 | [RUNNING](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/build119-focused-v4.json), started 19:15:18.341756 UTC; no completed result is claimed at this checkpoint. |

Grounding can veto an answer, never replace it with a fabricated AI success.
Shared Arch-derived layout alone must abstain; the frozen positive-only Arch
fixture cannot be counted PASS after that stricter disposition. Complete
Windows setup markers plus a single EFI target support a review-required
**boot-target suggestion**, not inspected WIM payload architecture or boot
support. The [actual read-only Ubuntu header](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/ubuntu-disk-info-readonly-v1.json)
led to bounded canonical-header handling and prepared positive/negative tests;
that extraction did not verify the full ISO hash or exercise the app parser.
Passive status and restored permission do not establish payload readiness;
inference stays explicit and cancellation retains admission until child exit.
Apple Setup Assistant advice remains separate.

119 full native gate, signed Debug/Release app, GUI, paired package,
installation, real-media recognition and physical-child lifecycle are
**NOT_RUN / OPEN** here. The [remaining build and validation ledger](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/REMAINING_BUILD_AND_VALIDATION.md)
identifies source watching/continuation, client-only QEMU, Windows servicing,
custom recipe authoring, real accounts/entitlements and storage controls.
Affected boot, measured performance, physical/Secure Boot, clean-tip, immutable
24-hour soak, fresh clone and Section 19.1 remain independent. Historical
attested packet bytes and accepted predecessor results are unchanged.


## September 30, 20:09 UTC — IPXease compatibility and focused regression checkpoint

The owner has set the sole current product brand to **IPXease** and explicitly
required compatibility with older versions. Current UI copy, the app entry type,
application product/executable, bundle name and primary scheme now use IPXease.
Existing authenticated `dev.pxestudio.*` identities, saved preference keys,
cooperative instance lock, media roots and historical evidence retain their
compatibility roles. The old installed app is still Build 117; this source
checkpoint does not establish a new installation.

- **PASS — focused native regression:** [v5 result](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/build119-focused-v5.json)
  and [scope record](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/build119-focused-v5-scope.json)
  retain 509 passing Swift Testing cases: app 185/20 suites, services 262/15,
  Core 62/6. Compile completed in 985.43 seconds. Swift source, test source and
  package/project graph did not change during this run. Packaging scripts and
  the local helper plist changed concurrently; their full gate is still pending.
- **Resolved fixture failure:** v4 compiled but recorded five locator-test
  failures because Foundation normalized its temporary path through `/var`, a
  symlink. Fixtures now use the existing physical cache-directory pattern.
  Production no-follow descriptor checks were retained; their cancellation and
  ancestor-replacement regressions pass in v5.
- **Implemented, not runtime-qualified:** the uninstalled candidate now selects
  the passive local GGUF factory; historical Core ML composition remains for
  regression coverage. The exact signed production child, actual media,
  cancellation and GUI behavior still require fresh execution before installation.
- **Upgrade preparation:** a private, mode-0700 pre-upgrade snapshot retains a
  consistent catalog backup (schema 24, integrity check PASS), preferences and
  old helper pairing metadata. See the [metadata-only snapshot record](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/pre-IPXease-upgrade-119-v1/snapshot.json).
  This is recovery preparation, not an installed upgrade/rollback result.
- **Source changes after v5:** rendering-only release-note branding, the
  canonical-only SwiftPM product/development launcher adjustment, and the
  installer/selector regression additions require the full gate. The two-product
  SwiftPM mapping produced dependency-scan warnings in the selected toolchain;
  the current graph repair must be checked without suppressing that diagnostic.
- **NOT_RUN:** current full repository gate, signed 119 GUI/model qualification,
  paired installation and installed lifecycle. Exact 18-test GUI wrappers and
  bounded app-window/Dock inspection helpers are prepared, not executed.

The rename installer is under independent review, including standard macOS
`/Applications` permissions, exact registered-job ownership, protected retained
bundles, interrupted payload quarantine and exclusive renames. No installer,
rollback or interruption PASS is claimed from source review. User catalogs and
media are not installer cleanup targets.

Durable paged ISO-folder reconciliation and client-only Test Boot have external
implementation drafts. They are not integrated or validated product capabilities
at this checkpoint. Whole-project R0 completion remains **OPEN** under the
existing independent UI, runtime, boot, physical, soak and release gates.


## September 30, 20:32 UTC — backward-readable preferences and rename regression checkpoint

Current source remains the dirty Build 119 campaign at
`00ca409ed1682d2c4334568980bf9ff8180ad634`; installed Build 117 is unchanged.
The fresh internal build cache is
`/Users/terry/Library/Developer/IPXeaseBuildCache/119/`. Existing external caches,
candidates, user media and historical evidence were retained.

- The all-Swift attempt completed 1,698 tests: app 443 and core 172 passed;
  integration 47 and services 1,036 reported 14 issues confined to six new
  launcher/packaging tests. Exact retained failures are in
  `app-completion-03/build119-all-swift-v1.{json,log}`. Repairs corrected mock
  hashes, physical fixture paths and obsolete installer/name expectations;
  production peer-authentication checks were not weakened. The focused replay
  passed all 47 applicable tests with no changed inputs:
  `build119-rename-tooling-v2.{json,log}`.
- Reading the actual installed predecessor's source revealed that schema 4
  preferences would make Build 117 use defaults. Current source now writes
  schema 3 with an optional icon field, preserves that field on current-app
  reload, and migrates interim schema 4 payloads back to 3. Earlier schemas
  retain their migration contracts. The exact frozen Build 117 Codable shape
  reads the shared fields written by the new app. All 32 preferences/icon/AI
  preference regressions passed, with no input changes:
  `build119-preferences-compatibility-v1.{json,log}`. If Build 117 subsequently
  saves, it drops the unfamiliar icon field; the new app then uses Aurora.
  This is not a claim that every newer catalog or user-data format is readable
  by old releases. No installed preferences were changed.
- The generated IPXease Xcode project and internal-cache package resolution
  passed. Native installer-helper syntax/type checks passed for both arm64 and
  x86_64 on a retained provisional source copy. Native fixture execution, full
  repository gate, signed 119 GUI/runtime qualification and installation remain
  NOT_RUN at this checkpoint. Source review and these focused checks do not
  establish a passing installed upgrade or rollback.

Evidence root: `/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03`.
The full project and independent R0 gates remain OPEN.


### 2026-09-30 22:05 BST — Build 119 source gate and GUI initialization checkpoint

The renamed, dirty-source candidate at `00ca409ed1682d2c4334568980bf9ff8180ad634`
passed `make check` using the selected Xcode 27.0 (27A5252f), Swift 6.4 and
internal `/Users/terry/Library/Developer/IPXeaseBuildCache/119` caches. Evidence:
`/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/build119-make-check-v3.json`
and the adjacent `.log`. All 1,699 Swift tests passed (47 integration, 444 app,
1,036 services, 172 core), as did 21 model/resource verifier cases. Native
migration fixtures executed 20 passing cases; the separate foreign-owner case
requires root and was skipped. The universal Debug app build and resource/signature
checks passed. Input manifests showed no source drift during this gate. Earlier
failed attempts remain retained with their repair evidence. The scaffold Q2 smoke
is not new real PXE/physical boot evidence.

The dedicated signed arm64 GUI Build 119 candidate is
`/Users/terry/Library/Developer/IPXeaseBuildCache/119/gui/Build/Products/Debug/IPXease.app`.
Its executable SHA-256 is
`12efb349b4a62f8165981fb89a1c4a46056e9a822491eec58333b99102944c0f`;
`build119-gui-candidate-v5.json` binds its complete input/artifact manifests.
`build119-gui-tests-v5` exited 65 before executing any of the 18 selected tests:
XCTest timed out enabling Automation Mode. Read-only `automationmodetool` reports
Automation Mode disabled and user authentication required. This is a host test
initialization failure, not a passing GUI campaign or an app assertion result.
Normal production launch, targeted app AX access and app-window capture work;
manual visual inspection is in progress. An unrelated keychain prompt was left
untouched. Build 117 remains installed and the Build 119 Debug app is not a
validated match for its privileged helper.

Status: source/full repository gate **PASS**; automated GUI attempt **FAIL** at
host initialization with zero cases; manual GUI **OPEN**; Release 119 package,
installation/upgrade/rollback, actual production model inference and installed
lifecycle **NOT_RUN**. No new PXE Start, publication or media qualification is
established by this checkpoint. Folder-generation/watch/UI, local test-boot and
recipe-authoring work is being prepared separately and is not included in this
candidate or its passing source gate.


### September 30, 22:10 UTC — live compatibility, icons and advice checkpoint

Installed Build 117 remains unchanged. Current source is the coordinated dirty
Build 119 campaign at `00ca409ed1682d2c4334568980bf9ff8180ad634`. Evidence root is
`/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03`.

- **PASS, full gate v4:** `build119-make-check-v4.{json,log}` records all 1,699
  Swift tests, 21 verifier cases, 20 executed native migration fixtures (one
  root-only fixture skipped), universal Debug build and strict resources/signatures,
  without changed inputs. This precedes the later advice and ISO extractor repairs.
- **Observed GUI defect repaired:** ignoring the icon button's accessibility
  children had erased its native role/action behavior. Removing that override
  restored all six `AXButton` roles and unique Selected values. With only Settings
  open, all six choices changed successfully without recreating the main window.
  Manual production relaunch had separately confirmed ordinary Glacier persistence.
- **Fresh signed GUI v7 PASS:** `build119-gui-candidate-v7.json` binds
  `/Users/terry/Library/Developer/IPXeaseBuildCache/119/gui/Build/Products/Debug/IPXease.app`,
  executable SHA-256
  `88bcbffd6c9efbebe56ab61f284e622491b9ab87cb7e34028f3d512174ea2708`.
  The dedicated `IPXease-UI` scheme excludes hosted unit-test fixtures; production
  content, signed local-model resources and strict app signature checks pass.
  Earlier v6 fixture-contamination failure remains retained; no guard was weakened.
- **Automated GUI BLOCKED:** v8's raw result is FAIL/exit 65 with zero tests
  executed: macOS timed out enabling Automation Mode. It does not establish an
  app assertion failure or a passing 18-test campaign. Normal app AX inspection works.
- **Manual GUI v7 PASS for bounded actions:** PID 74868, ordinary production
  launch, all six Settings-only icon selections and exact Dock interior samples
  passed (`gui119/gui7-icons-settings-only-result-v1.json`). The 60% samples
  prove distinct running icon pixels, not a full Dock-tile composition. Light,
  System and Dark radio selections passed and Dark was restored.
- **New usability issue OPEN:** Settings explicitly disables resizing. Attempts
  to set 720×520 returned AX error -25200; actual size stayed 900×572. The image
  named `gui7-appearance-light-minimum-v1.png` therefore does not prove a minimum
  window. A narrowly scoped resizable-Settings repair is under review.
- **Actual Apple advice defect repaired:** the earlier model invented a failed
  preflight and absent actions. Output now contains only offered option/fact IDs;
  host-owned facts render the explanation and distinguish all six preflight states.
  `build119-advice-iso-focused-v1` passed 14 assistant and 30 extractor tests.
  `build119-setup-native-proof-v2` passed five actual on-device scenarios in
  6.096 seconds. Remedy presence and factual binding pass; ideal prioritization
  is not established (needs-attention diagnostics appeared second in one case).
  GUI v7's actual Ubuntu advice correctly said preflight had not run, then offered
  checks and a disabled draft. The owner cancelled without saving or starting.
- **Compatibility PASS for observed data:** `gui119/catalog-after-advice-draft-cancel-v2.json`
  retains equal contents for all 34 schema-24 tables, including seven profiles.
  `preferences-restoration-physical-v4.json` records normal Quit and exact original
  preference-payload restoration after GUI v7, with unrelated keys unchanged.
  Use the absolute physical preference domain: short-name `defaults export`
  resolves the older sandbox container on this host. That legacy container was
  preserved. [Development guidance](../Development.md) records the distinction.
- **Real media: overall FAIL, partial repair verified:** both retained media
  content hashes were checked through held read-only descriptors. GUI v7 now
  parses the Windows image's declared 112-byte ISO9660 root and reports only its
  README-only ISO view; Windows setup is in UDF and no Windows payload facts are
  invented. Ubuntu still exceeded the old 256-directory/512 KiB subquota.
  A complete bounded diagnostic found 273 directories, 1,891 records and 757,534
  physical bytes, within the existing 854,016-byte aggregate. The shared-budget
  repair is being tested without increasing that aggregate or omitting directories.

Six presentation repairs also remove duplicate download architecture text,
shorten repeated Windows edition lists while retaining full searchable metadata,
correct Drivers Refresh help, display ports/years without digit grouping, and
reuse the existing main window from Settings Downloads. The navigation review
confirmed Review Checks, Network and Open Diagnostics are enabled; inactive
window screenshots alone did not justify removing a control guard.

The latest complete source gate after all repairs, final Release 119 package,
production Qwen child inference/cancellation, paired installation and installed
lifecycle remain OPEN/NOT_RUN. External folder-watching, Test Boot and recipe
authoring drafts are not applied product capabilities. Boot, physical/Secure Boot,
measured performance, clean-tip/fresh-clone, immutable soak and final R0 gates
remain separate; no historical qualification identity or attested packet changed.


### September 30, 22:35 UTC — final Debug 119 source and GUI checkpoint

The Settings resize lock and complete-ISO evidence budget repairs are now
verified. Evidence remains under
`/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03`.

- **PASS, full native gate v5:** `build119-make-check-v5.{json,log}` records
  1,713 Swift tests (172 core, 1,045 service, 449 app, 47 integration), 21 Python
  verifier cases, 20 executed native migration fixtures plus one root-only skip,
  universal Debug build, production resources and signatures. No source drift.
- **PASS, signed GUI v9 build:** `build119-gui-candidate-v9.json` binds the app at
  `/Users/terry/Library/Developer/IPXeaseBuildCache/119/gui/Build/Products/Debug/IPXease.app`,
  executable SHA-256
  `bda573d95b795e870c763bfc5efd0b6135c30bb4197b37dfa67f0dc0a7532ff8`.
  All 18 selected UI test methods compile. No automated retry was attempted after
  v8's host-authentication failure; compiled tests are not executed GUI evidence.
- **PASS, actual Settings resizing:** PID 86204/window 2375 reached exactly
  720×520, all 12 Settings pages were captured and independently visually reviewed
  without material horizontal clipping, overlap or toolbar collision, and the
  window then grew to 900×620. Longer forms use vertical scrolling. Review:
  `gui119/gui9-settings-minimum-visual-review-v1.{json,md}`. This minimum-size
  inspection used Dark appearance; below-fold actions and keyboard navigation
  are not established by those screenshots.
- **PASS, actionable image recovery:** the selected Ubuntu image's enabled
  Open Setup Assistant button worked before any AI identification result.
  Review opened an unsaved profile with Enabled off; Cancel discarded it.
  `gui9-assistant-open-v1`, `gui9-draft-result-v1`, `gui9-draft-cancel-v1` retain
  AX evidence. No inference, Save, publication or PXE Start was requested.
- **PASS, preserved data:** after normal Stop & Quit, PID 86204 exited.
  `gui119/gui9-state-preservation-v1.json` records all 34 schema-24 catalog tables
  and seven profiles equal to the protected pre-upgrade backup, and the canonical
  preference payload byte-identical. No preference restoration write was needed.
- **PASS, real bounded media extraction:** `production-media-evidence-debug119-v5.json`
  and `production-media-evidence-debug119-run-v5.{json,log}` bind both retained images by
  same-descriptor full SHA-256. Windows parses its exact 112-byte README-only
  ISO9660 root in 0.021117 seconds; no UDF/setup facts or boot support is inferred.
  Ubuntu's complete 273-directory tree yields its actual release header and
  CASPER kernel/initrd paths in 0.020023 seconds. The existing 854,016-byte total
  read cap is unchanged. Probe time is not general runtime qualification.

The source checkpoint will preserve this campaign before private Release 119
packaging. Installed Build 117 remains unchanged. Actual packaged Qwen inference,
paired upgrade/rollback, installed GUI/lifecycle, boot/physical/Secure Boot,
measured performance, fresh-clone/clean-tip, immutable soak and release gates
remain independently OPEN/NOT_RUN. External feature proposals remain unapplied;
candidate 119 does not migrate the catalog beyond schema 24.

## October 1 — retained Release 119; next source increment under validation

This dated update supersedes earlier pending-status prose for the boundaries
below without changing historical records. **Build 117 remains installed;
Release 119 is qualified only within the listed artifact and advisory scopes.
Source 120 is a new, uncommitted increment, not a built or installed successor.**

| Boundary | Current disposition and exact evidence |
| --- | --- |
| Release 119 source/build | **PASS** from clean local source `c75491f5c119945345d3b3c49d672df664bdd9e6`, branch `master`; [Release build](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/release119-build-v1.json) completed 22:53:31 UTC on September 30, with no input drift. The accepted source follows full gate v5's 1,713 passing Swift tests and bounded GUI v9 results above. No push or installed acceptance is implied. |
| Paired private package | **PASS — expanded payload and exact app/pair/script/native-tool binding** in [v4 verification](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/release119-expanded-private-verification-v4.json), report SHA-256 `ebe4e3c9a5af1d3083627034deb46498593731f814861cd21eb023807e0b5573`. Package `IPXease-local-helper-0.1.0-119-20260930T223728Z.pkg`, 1,808,424,822 bytes, SHA-256 `ed929c1c4d1f498b3e9f3419dbc0804fe5597209034e7018a6aa1b23673cfa71`. This is private packaging, not public distribution or an installed upgrade. |
| Internal qualification copy | **PASS — exact origin/copy byte/link/mode equivalence**, bound by [inventory v3](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/release119-artifact-inventory-v3.json) and its [coordinator acceptance](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/release119-artifact-acceptance-v3.json). Original artifacts remain at `/Volumes/1 Tussy/PXEase-Candidate-Archive/dist-20260930/IPXease-build119-release-v1`; the identical app/package/pair were qualified at `/Users/terry/Library/Developer/IPXeaseBuildCache/119/qualification-release-v1`. v4 freshly revalidated the internal bytes and retained the earlier USB comparison as historical; it did not reread the USB origin. The earlier external signature-timeout and v3 BOM failure remain retained. |
| Actual bundled raw model | **FAIL — 12/16 raw corpus cases**, with four confident wrong answers, in the [signed Release runner summary](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/production-local-model119-release-internal-v1/summary.json). Exact identity passed; all three cancellation/invalid-request boundaries passed and physical exit was observed for all 19 supervised cases. These results do not establish universal useful recognition or Intel runtime. |
| Production grounding of those responses | **PASS for bounded mapping/veto behavior**, [corpus result](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/corpus-grounding-release119-v1.json): nine advisory acceptances and seven abstentions; all four raw wrong answers were withheld. The diagnostic reused exact retained responses through the candidate's Release grounding code; it performed no new inference and did not replace the raw FAIL result with corrected answers. |
| Two actual retained images | [Raw signed-runner labels](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/production-local-model119-actual-media-release119-v1/summary.json) passed for Windows and Ubuntu. [Release grounding/provenance correlation](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/production-media-grounding-release119-correlation-v1.json) binds the prompts, responses and candidate frameworks: Ubuntu is `acceptedAdvisoryOnly`; Windows abstains with `missingFamilyEvidence` because its bounded ISO9660 view lacks UDF/setup payload facts. Neither is a new boot qualification, saved profile or readiness claim. |
| Native administrator attempt | **BLOCKED — local authentication cancelled**, native `User cancelled. (-128)` at 23:48:55 UTC. The [controller result](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/install119-native-result-v2.json) remains `UNKNOWN_REQUIRES_READ_ONLY_RECONCILIATION`. The later [read-only reconciliation](/Users/terry/Documents/PXE-Evidence/2026-09-30/app-completion-03/install119-auth-cancel-reconciliation-v1.json) records `NOT_STARTED_OBSERVED`: fixed root stage absent, modern app absent, receipt/app still 117, only the old idle helper observed, no surviving installer or transport. No retry occurred. |
| Installed upgrade/rollback | **NOT_RUN / OPEN for 119**. No protected migration journal or new installed pair was created by the cancelled attempt. Source/fixture/package validation and retained recovery tooling do not establish an executed installed rollback. Build 117's earlier exact acceptance remains separate. |
| Source 120 validation | **OPEN — new source applied; validation in progress**, [integration record](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/source-integration-v1.json). The first [focused native attempt](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/source120-focused-native-v1.json) is retained **FAIL at compilation**, with no test-run PASS; the selected SDK lacks `URLResourceValues.volumeURL`. Repairs and successor results require their own evidence. No 120 full gate, GUI, package, installed or performance acceptance is established here. |

The packaged 119 source selects the owned on-demand GGUF classifier in
[ordinary service composition](../../Sources/PXEStudioApp/InProcessStudioService.swift);
the original CoreML factory remains historical/test code. Explicit runner proof
and grounding diagnostics do not by themselves prove the complete installed
interactive recognition flow. Apple setup advice remains a separate optional
feature, and normal launch/status must not trigger either inference path.

Source 120 adds a [read-only boot-preparation storage observation](../../Sources/PXEServiceKit/BootPayloadStorageStatus.swift) using the
existing admission ledger and a consistent volume identity, with visible
capacity/reservation/reserve figures and Refresh Storage/recovery guidance in
Settings. It preserves the 10 GiB production reserve, original ISO ownership,
active payloads and explicit prune actions. [Mounted Linux identity metadata](../../Sources/PXEServiceKit/ISOClassifier.swift)
takes precedence over filenames; conflicting family/architecture declarations
and non-x64 media are vetoed before an x64 recipe can appear ready. This is a
negative compatibility check, not positive kernel/WIM architecture verification
or a new ARM boot recipe.

The [paired private builder](../../Scripts/build-local-helper-installer.sh) moves `pkgbuild` assembly onto the existing internal private
staging volume, then checks a completed copy and publishes it exclusively to
the requested output. No measured speedup or successful new package is claimed
before actual validation. The separate website Paddle configuration-compatibility
patch is also applied; it does not supply native account/entitlement integration
or a deployed paid-service result. Folder watching, client Test Boot and local
recipe-authoring proposals remain outside this increment. Catalog schema 24
and the compatibility preference contract remain unchanged.

The SDK-property repair is retained in
[its source manifest](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/storage-sdk-repair/MANIFEST.json).
The subsequent [focused v2 attempt](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/source120-focused-native-v2.json)
also remains **FAIL at compilation**, now on an exhaustive-switch requirement
after the new storage error case. Neither attempt ran the selected tests.
Overall source-120 qualification remains OPEN; later repairs do not relabel
these failed attempts.

Continue with attributed source-120 repairs and affected gates before creating
its package/install plan. Preserve the cancelled 119 attempt and clean-c754
admission contract; a changed checkout is not permission to weaken it or reuse
an already-started attempt. Authentication is a local macOS action and credentials
do not belong in chat. Independent source work continues while it is unavailable.
CP11–CP16 and the applicable 49 named gates/Section 19.1 remain **OPEN**,
including installed UI/lifecycle, measured performance, native account/driver/
Test Boot integration, physical/Secure Boot, supported runtime claims,
fresh-clone/clean-tip, immutable soak and final release. No attested V14 bytes,
Build 116 accepted routes, or Build 117 installed identity were revised.

## October 1 — source 120 full gate passed; GUI and packaging remain separate

The new source-120 milestone supersedes the earlier in-progress native status,
while preserving each failed attempt. Current source remains `c75491f5` plus
attributed dirty changes on `master`; it is not a new clean-tip or installed identity.

| Boundary | Retained result |
| --- | --- |
| Focused native regression | [v4 PASS](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/source120-focused-native-v4.json), 121 cases. v1/v2 compilation FAIL and v3's one failing storage fixture remain retained; repairs do not relabel them. |
| Full native repository gate | [PASS](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/source120-make-check-v1.json), completed `2026-10-01T00:15:21Z`: 1,758 Swift cases (47 integration, 464 app, 1,075 service, 172 core), production resources/signatures and universal `arm64 x86_64` Debug validation. No input drift. This is source/build validation, not installed lifecycle, Intel execution or current-model acceptance. |
| Signed Debug candidate | [Manifest PASS](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/build120-debug-candidate-v1.json): `/Users/terry/Library/Developer/IPXeaseBuildCache/120/xcode/Build/Products/Debug/IPXease.app`, build 120, strict deep/all-architecture signature PASS, no hosted test bundles. Artifact manifest digest `2b710981f11f858a9c96c9840ba49a7cf0169fd71c64e139afb17f2209054231`; executable SHA-256 `0c07b3336282c6f0426d75405050d0faa55e9c1af9d9febcd6ca1067d27a2e7e`. This Debug app is separate from the installed117 pair. |
| User state before GUI | [PASS](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/pre-GUI120-user-state-v1.json): read-only comparison preserves all 34 catalog tables/seven profiles, schema 24 and the canonical preference payload; no preference write or old-container change. This is a pre-GUI baseline, not a post-GUI preservation result. |
| Installer publication regression | [19/19 bounded fixture PASS](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/remaining-work/installer-publication-runtime-v1/RESULT_VALIDATION.json): exact extracted builder functions, small synthetic packages, internal/external publication, partial copies, pre-existing destinations and cleanup identity refusals. Actual Release120 package build and measured packaging speed remain NOT_RUN. |
| Separate website lane | [PASS](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/website-validation-v1/validation-summary-v3.json): 31 configuration tests and whole-website TypeScript check. No live billing/backend, credentials, browser/build/deployment or native account proof. |
| GUI120 / Release120 / installation | GUI inspection is **IN_PROGRESS, acceptance OPEN** under the coordinator's ownership. Release120 package, current-model runtime, paired installation and executed rollback are **NOT_RUN**. Installed117 and the cancelled119 attempt remain unchanged; no automatic retry. |

Three help/empty-state fixes now match the existing app-owned control plane:
image-location Refresh says it reloads saved locations; source-folder Retry
reloads saved folders; empty Recipe Packs directs Refresh and the bundled catalog.
They no longer tell an operator to enable the privileged helper merely for
these local reads. The authenticated runner and genuine Start/publication
prerequisites remain intact. See [locations](../../Sources/PXEStudioApp/StudioImageLocationsSheet.swift),
[source folders](../../Sources/PXEStudioApp/StudioLibrarySourcesView.swift) and
[recipe-pack Settings](../../Sources/PXEStudioApp/StudioNativeSettingsView.swift).

The storage/identity/internal-assembly work is now source validated within the
gate's exact scope, without a performance or new boot-support claim. Larger
watcher, client Test Boot and native account proposals are **NOT_APPLIED**;
local recipe-authoring remains separately staged. The website pass does not
close them. CP11–CP16, applicable supported runtime/boot/driver/account claims,
installed UI/lifecycle, measured performance, physical/Secure Boot,
clean-tip/fresh-clone, immutable soak and final R0 release remain **OPEN**.

## October 1, 00:57 UTC — final source 120 gate and bounded GUI PASS

Final [full gate v2](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/source120-make-check-v2.json)
completed at `2026-10-01T00:57:38.267163Z`, exit 0, no input drift: all 1,758
Swift cases (47 integration, 464 app, 1,075 service, 172 core), universal
`arm64 x86_64` Debug and the full production resource/signature/tooling checks
pass. Report SHA-256 is `264cd1ec61c911d05fbe6e17486b79f51756110734711cc56c0db366badb7ae7`.
The earlier v1 gate remains a PASS for its earlier bytes; it does not validate
the intervening storage disclosure/metric and logging-copy changes by itself.

The final [signed Debug v4](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/build120-debug-candidate-v4.json)
is `/Users/terry/Library/Developer/IPXeaseBuildCache/120/xcode-v2/Build/Products/Debug/IPXease.app`.
Executable SHA-256 `0429f409c796d4c6734d00941ed6434ddbd89ea52cfccf7587b2ab3c7243b67f`,
artifact digest `30a30d5a5f50a83517ec25acb4d00807eff75486eab97d83897db9509a0fdb68`;
strict deep/all-architecture signature passes, with no hosted test bundles.
Its build and final gate have 628 shared input hashes and zero differences.
The [fresh final-gate artifact manifest v5](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/build120-debug-candidate-v5.json)
and [GUI/full-gate binding PASS](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/gui120-v4-fullgate-binding-v1.json)
confirm the same executable and artifact, with zero byte/link/mode or source-input
differences. The actual GUI observations therefore bind the final-gate app.
The manifest's earlier pending full-gate field is preserved as capture history;
the later v2 result supplies the final source gate. This remains Debug evidence,
separate from the installed117 pair and any future Release120 artifact.

- [Native storage control PASS](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/gui120-v4/storage-control-contract-v2.json):
  Payload usage is a native Button advertising AXPress. Actual AXPress opens it,
  painted-label mouse clicks close/open it, read-only metrics retain distinct
  identities, and Refresh retains expansion. The inaccessible DisclosureGroup
  and inherited-action metric prototypes remain failed earlier candidates.
  [Harness v1](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/gui120-v4/storage-control-contract-v1-failure.json)
  failed on CFArray conversion before any action; its expanded screenshot name
  does not establish expansion and the capture is excluded from the final review.
- [Visible layout PASS](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/remaining-work/gui120-v4-visual-review-v1/VISUAL_REVIEW-v2.json):
  all 16 fresh captures were inspected, including 12 Settings pages at 720×520,
  expanded minimum-size Storage, Advanced/About sidebar-bottom states and
  Storage at 900×620. Report SHA-256 `dfb5e519df0b6f29055e87e3dc029d530f6d30ec71fe8d8f0fed60812edd56ab`.
  This covers visible layout only; below-fold reachability, complete keyboard/
  VoiceOver/appearance and the whole interaction matrix remain separate.
- [Normal Stop & Quit PASS](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/gui120-v4/normal-quit-confirmation-v1.json):
  actual app exit and no app/data/model children observed. No PXE Start or AI
  request occurred; idle Quit is not proof of an active network cleanup cycle.
- [Post-GUI state PASS](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/post-GUI120-v4-user-state.json):
  all 34 schema-24 catalog tables/seven profiles and canonical preferences match
  the baseline, without restoration writes or legacy-container changes.
- [Independent bounded source review PASS](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/remaining-work/source120-final-native-review-v1/INDEPENDENT_SOURCE120_NATIVE_REVIEW_CANDIDATE_RECORD.json):
  zero material findings for the owned native changes; review does not replace
  actual runtime, packaging, boot or installed qualification.

No further source-120 feature change is planned at this checkpoint. The
coordinator next creates an attributable clean local commit and builds the
private Release120 package; **that package and installation remain NOT_RUN**.
Retained119 artifacts, raw model failures and cancelled authorization are
unchanged, with no retry; Build117 remains installed. The earlier website31/
typecheck and publication19 synthetic fixtures retain their separate bounds.
Watcher, client Test Boot, native account and recipe-authoring proposals remain
outside the current native product. CP11–CP16 and all applicable installed,
performance, supported runtime/boot, physical/Secure Boot, fresh-clone/clean-tip,
immutable soak and final R0 gates remain **OPEN**.


## October 1, 01:55 UTC — accepted Release120 and final tooling gate PASS

The [clean native checkpoint](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/source120-commit-checkpoint-v1.json) is
`174f840249abf4d4db1f733527bb452260262acc`, tree
`c42517be17aebf2d8bca8fde619c357131a7d618`. The actual accepted package and
measured model remain bound to this source. Later [build-only commit](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/build-tooling-commit-v1.json)
`feca9ac01291fbcea03759d21ecc82242e43c259` changes three packaging/check
scripts, `project.yml` and the generated project; it changes no app/domain/
service code, source resources or installer-payload scripts. These are separate
identities, not a retroactive update to the accepted package.

| Observation | Exact result and boundary |
| --- | --- |
| Final native/tooling gate | [v4 PASS](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/source120-make-check-v4.json), completed `2026-10-01T01:55:10.328853Z`, exit 0, clean feca, 629 inputs/no drift: all 1,758 Swift cases (47 integration, 464 app, 1,075 service, 172 core), nine added lifecycle fixtures, metadata/signatures, universal Debug and Q2 scaffold smoke. Report SHA-256 `adb1a29c41eeac1b0e4d96f6027813856ca6aa65efb0b0118ce3efc9527c93ef`. Universal slices are not actual Intel execution. |
| Incremental seal repair | [v3 FAIL](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/source120-make-check-v3.json) remains retained: Swift/fixtures and Xcode build passed, final qualification-resource seal failed. Directory outputs repaired the generated-resource graph; actual rebuild/signature checks passed. [Actual commit-boundary PASS](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/incremental-signing-commit-boundary-v1.json), SHA-256 `8ca9f8cb08ba1cb219e0e281f1a10a78e08ef82ba9dc0b03e55c0d5f9ddc5f35`, proves ordinary same-cache build across 174f→feca writes the real feca SOURCE_IDENTITY and seals both metadata files. No manual re-sign or forged identity bypass. |
| Actual Release120 build | [Internal-output v2 PASS](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/release120-build-v2.json), completed 01:24:57 UTC, clean 174f/no drift. Origin `120/release-internal-v2`; qualification copy `120/qualification-release-v2`. The earlier USB-output [v1 FAIL](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/release120-build-v1.json) owner cancellation and [exact failed-stage removal](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/release120-failed-staging-cleanup-v1.json) remain separate and excluded from acceptance. |
| Private package | [Acceptance](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/remaining-work/release120-verification-v1/artifact-acceptance-v2.json) and [expanded verification PASS](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/remaining-work/release120-verification-v1/expanded-package-verification-v2.json) bind app/pair/launchd, exact lifecycle/native-tool bytes, source scripts and pinned payloads/aliases. Package `IPXease-local-helper-0.1.0-120-20261001T012016Z.pkg`, 1,808,520,394 bytes, SHA-256 `914216724f04bd7bcefeb0ae4bd030c29f33733bd6ad1909fda30d70b8598004`. Expanded report SHA-256 `3557ee9dc21e009994ed3832e3777700dd8c17c772680ba9bb273b1b82d53d70`. Hardened ad-hoc universal/private qualification, not installation or public distribution. |
| Actual bundled raw model | [FAIL 12/16](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/remaining-work/model120-qualification-v1/production-local-model120-release-internal-v2/summary.json), four confident wrong predictions. Exact identity and three boundaries PASS; physical exit observed for all 19 supervised children. Synthetic classifier cases, not current real-media/default-factory/GUI/installed/Intel/boot proof. |
| Grounding and review | [All 16 mapped](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/remaining-work/model120-qualification-v1/corpus-grounding-release120-results-v2.json): nine advisory-only/seven abstained, all four wrong answers withheld, no new inference/catalog mutation. Raw FAIL remains. [Independent saved-evidence review PASS](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/remaining-work/model120-final-review-v1/INDEPENDENT_FINAL_MODEL_REVIEW.json) within its recorded scope. |
| Measured child scope | [Observations](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/remaining-work/model120-qualification-v1/release120-model-observations-v2.json): median 2.404s, range 2.311–13.002s, maximum exact-child peak RSS 2,124,464,128 bytes. First observed request includes load cost; no controlled cold-cache, whole-app, Intel or general performance acceptance. |
| Preservation/installed state | [Fresh preservation PASS](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/final-release120-user-state-v1.json): all 34 schema-24 tables/seven profiles and exact canonical preferences unchanged, no restoration writes or legacy-container touches. [Fresh observation v2](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/final-release120-installed-observation-v2.json) confirms installed app/receipt 117, modern app absent and only old idle --runner-only helper. v1's missed bundle-relative helper filter remains retained. No auth retry or 120 install/journal/rollback. |

The USB-backed Q2 scaffold smoke was slow but ultimately **PASS**, not cancelled;
it does not qualify live PXE, WinPE/Setup, SMB or installation. It is distinct
from the earlier owner-cancelled Release build v1 package publication.

Retained GUIv4 and gatev2's exact-byte binding, layout/actions, idle Quit and
state results above remain candidate-specific. Final feca gate validates the
regenerated Debug metadata/signatures; unchanged UI code does not make that
new Debug resource graph byte-identical to the earlier GUI artifact.

### Actionable remaining work

- **BUILT_NOT_QUALIFIED:** install the exact accepted private candidate under a
  new candidate-bound plan, then prove pairing, idle launch, active Start/Stop/
  Quit cleanup, state compatibility and executed migration/rollback. Complete
  keyboard/VoiceOver/appearance, whole operator interaction, measured app/PXE
  performance and actual Intel/minimum-OS execution remain OPEN.
- **BUILT; raw recognition FAIL:** improve useful bounded recognition and
  qualify the current default factory/real media. Retained Windows ISO9660 is
  README-only; bounded UDF/setup evidence is needed for grounded family advice.
  Abstention is not boot readiness or a corrected raw answer.
- **NOT_APPLIED / NOT_BUILT in the app:** external source-watch/schema 25,
  native account, client Test Boot and executable recipe-authoring proposals.
  [Account repair](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/remaining-work/native-account-draft-repair-v1/CHECKPOINT.md) has canonical validated licence JSON/cancellation fixes and nine-file
  syntax PASS, compilation/tests NOT_RUN. [Source-watch rebase](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/remaining-work/source-watch-rebase-v1/CHECKPOINT.md) needs compilation, generation/lifecycle and old schema-24 reader/migration evidence;
  preserve operator writes rather than assuming an old app rolls schema 25 back.
- **OPEN engineering/external inputs:** actual backend origin/OAuth redirect/
  keys and live account paths; complete Windows driver worker, signed closure,
  Microsoft-supported servicing/distribution and matching hardware; supported
  runtime/boot, security/updater, physical/Secure Boot, immutable soak,
  fresh-clone/clean-tip and applicable final release gates. Public distribution
  has its separate Developer ID/notarization/Gatekeeper lane.

Installed 117 and cancelled 119 are unchanged. CP11–CP16/Section 19.1 and full R0
completion remain OPEN. The [external qualification report](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/RELEASE120_QUALIFICATION_2026-10-01.md)
retains exact artifact paths, measurements, scope and next steps. Website 31/
typecheck remains separate from native account or deployed billing acceptance.


## October 1 — continuation121 integration and exact Debug GUI findings

This dated milestone supersedes the preceding current-queue `NOT_APPLIED /
NOT_BUILT` labels for source-watch/schema 25, native account foundation and local
recipe authoring. Their earlier external-draft and syntax-only evidence remains
historical. **Client Test Boot, including the proposed XPC23 contract, remains
NOT_APPLIED.** This is not installation, release or full R0 acceptance.

### Source, toolchain and completed gate

Source is `master` at `cef840ac9d6f7e94446f8a1b5665af1a1e2f345a` plus
the retained dirty/untracked input inventory; that commit alone does not identify
the tested changes. [Focused v8](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation121-focused-v8.json)
passes **339 tests** (33 + 76 + 180 + 50). [Full gate v1](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation121-make-check-v1.json)
completed at `2026-10-01T04:02:16.990356+00:00`, exit 0: **1,902 Swift tests**
(47 integration, 492 app, 1,159 service, 204 core), universal `arm64 x86_64`
Debug, metadata, production-content and signature checks. The native migration
suite discovers 42 cases: **41 PASS / one root-only ownership case skipped**.
Q2 smoke remains scaffold-only. The [gate log](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation121-make-check-v1.log)
retains those boundaries. Only expected regeneration of
`PXEStudio.xcodeproj/project.pbxproj` changed inputs during the gate; this is
not a no-drift run. The starting 661-file inventory has canonical sorted compact
JSON SHA-256 `8850f74e144353496cce2d3575aba2a87b4b87a8f3c297827716498485bb3fa0`.

Selected Xcode is `/Applications/Xcode-beta 2.app/Contents/Developer`, Swift
6.4 (`swiftlang-6.4.0.33.1`, clang `2100.3.33.1`); observed host is macOS
27.2 build `26B5091g`. Deployment minimum remains macOS 26. Universal build
slices do not establish actual Intel or minimum-OS execution.

The [GUI launch record](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/gui121/launch-v1.json)
binds Debug Build 121, catalog reader 25, PID 43375 and executable SHA-256
`58e37afca30240aa035870385c63e7ac528ca0ae33b23658c10c6c6fb3504cbe` at
`/Users/terry/Library/Developer/IPXeaseBuildCache/120/xcode-v2/Build/Products/Debug/IPXease.app`.
The cache path's `120` component is not its build number. Ordinary service
composition used the explicit owned `continuation-01/gui121/production-root-v1`
data root. No PXE Start, AI request or installed-helper change occurred.

### Implemented boundaries and actual observations

| Area | Result and remaining boundary |
| --- | --- |
| Folder observation | Schema 25, production FSEvents/polling reconciliation, bounded scans, revision/cursor admission and native source controls integrated. Actual owned-folder grant reached Watching; the empty browser showed zero records; a physical file event automatically produced `observation-only.iso`. Draft Cancel restored state and Apply committed disabled scanning. Synthetic file discovery does not prove valid-media recognition or boot support. |
| Recipe authoring | Local bounded draft validation, iPXE preview and native Save/Open/Export integrated. Actual 370-byte draft and 27,014-byte unsigned review retained `my-debian`; dismissal/reopen preserved edits. Canonical review-manifest digest matches. Trusted signing, activation and exact-client qualification remain separate. |
| Account client | Typed contract, PKCE/state, bounded no-redirect HTTPS, revision-bound Keychain, cancellation/refresh rotation and real URLSession/Keychain factory compiled and tested. Fresh noninteractive LAContext and control-byte header rejection retain the security boundary. Default configuration remains unavailable; no live native account/licence success or offline-lease authority is supplied. |
| Installer guard | Reader capability and signed utility binding, bounded physical-home/local identity discovery and read-only descriptor-based catalog preflight integrated. Current authenticated verification can guard historical recovery. Actual installation, interruption and rollback remain NOT_RUN. |
| GUI layout/input | Recipe actions visible at 720×520; corrected v2 observations retain keyboard focus/selection across resize. Actual typing changed `my-linux` to `my-debian`, caret `[9,0]`. Invalid `/invalid/vmlinuz` showed the relative-path correction and disabled Export. |
| GUI accessibility | **FAIL:** Folder settings AXDisclosureTriangle exposes no actions; clicking its painted arrow expands controls. This candidate does not pass that accessibility requirement. A later source correction is pending fresh validation. |
| Idle Quit/state | Normal Stop & Quit physically exited in 1.39 seconds; only preexisting installed Build 117 helper PID 521 remained. Post-Quit preferences and all catalog typed rows unchanged. This proves the bounded idle/watcher path, not active-transfer cleanup. |

The [GUI report](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/gui121/GUI121-REPORT-v1.md)
and [hashed JSON](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/gui121/GUI121-REPORT-v1.json)
retain exact observations, document and helper hashes. Earlier v1 range/error
observations were invalidated by the AXValue CFRange harness repair; v2 provides
the applicable recipe proof. An external Python SIGTRAP from AX pointer lifetime
was corrected by retaining child references during traversal. It is not an app
crash result. No failed harness attempt is promoted to interaction acceptance.
[Post-Quit preservation](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation121-post-quit-user-state-v1.json)
and [presentation-cache restoration](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/gui121/presentation-cache-restoration-v1.json)
are separate: after physical Quit, the empty isolated disposable cache was
backed up and exact pre-GUI cache bytes restored; catalog and preferences were
not restoration targets.

### Schema 25 compatibility and separate website result

The [actual frozen 24/new 25 probe](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/source-watch/catalog-probe-v2/RESULT.json)
passes real migration/write/read and typed old/new-row preservation. Frozen 24
load/save correctly refuse schema 25; main database and all preexisting fixture
bytes remain unchanged. **Strict full-directory comparison remains FAIL**
because old-reader refusal creates empty WAL/SHM auxiliaries. No after-refusal
cleanup or DELETE-journal normalization hides this result.

The [exact system-SQLite diagnosis](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/source-watch/catalog-probe-system-sqlite-v1/RESULT.json)
observes Apple SQLite 3.54.0 with `PERSIST_WAL=1`, no outstanding statements and
successful close/close_v2 while retaining zero-byte WAL plus 32,768-byte SHM.
`NO_CKPT_ON_CLOSE` output was inconclusive. The native guard accepts only stable,
securely held zero-WAL/optional valid-SHM shapes; nonempty WAL, orphan SHM,
recovery journals, unsafe ownership/links and growth/replacement still refuse.
It never runs SQLite recovery or mutates operator catalogs. This does not prove
that an old immutable installer is safe or authorize dropping later writes.

The separate website [auth action-grant adapter](/Users/terry/Documents/PXE-Evidence/2026-10-01/auth-action-grant-adapter-v1/validation-summary.json)
passes **289 tests / four existing live-server skips**, whole-site TypeScript
and changed-file type-aware lint/format/snapshot checks. Independent read-only
source review found no actionable blocker. Encrypted durable grants and
migration 0004 are source-only; providers remain closed. PostgreSQL integration,
durable full auth composition, deployment configuration and real public native
OAuth/account/licence endpoints remain OPEN. Website checks do not validate the
native app or deployed entitlement behavior.

### Current successor and unclosed gates

**The tested candidate above is not the post-GUI source successor.** Disclosure
and catalog-statement-lifetime changes made afterward require their own focused
regression, full gate and affected GUI retest. The initial lifetime-test attempt
failed on its SQLite fixture setup; it is not accepted red-test proof. No fresh
successor acceptance is claimed in this entry.

Installed 117, cancelled 119/no automatic installation retry and the retained
Release 120 artifact remain unchanged. Raw model quality stays **FAIL: 12/16**;
grounding withheld all four wrong predictions and does not convert raw quality
to PASS. Full installed UI/keyboard/VoiceOver/appearance, active lifecycle,
measured app/PXE performance, actual runtime/architecture, real accounts/licence,
signed recipes, Windows worker/signed servicing closure, required boot paths,
physical/Secure Boot, immutable soak, clean-tip/fresh clone and Section 19.1 /
CP11–CP16 release gates remain independently OPEN or NOT_RUN as applicable.
No existing gate or historical attestation is waived.


## October 1 — clean source122 and bounded GUI retest

This supersedes only continuation121's pending successor-validation status.
Native commit `78a5328de2d26caab1940b1a8a94807265623ae6` follows the separate
website adapter commit `3671a941b315120bad68078e51e554914466ece1`.
[Full Build122 gate](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation122-make-check-v1.json)
completed `2026-10-01T04:30:10.495448+00:00`, **PASS: 1,903 Swift tests**
(47 integration, 492 app, 1,160 service, 204 core), clean starting source and
no input drift. Universal Debug/content/signature checks passed; native
migration fixtures remain 41 PASS / one root-only skip of 42. Q2 remains
scaffold-only, and universal slices are not actual Intel execution. Selected
Xcode remains `/Applications/Xcode-beta 2.app/Contents/Developer`, Swift 6.4;
host macOS 27.2 build `26B5091g`. Exact commands/toolchain are in the gate record.

The catalog rejection regression now has a meaningful [red v3](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation121-statement-red-v3.json)
and [failure log](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation121-statement-red-v3.log): malformed persisted
schema SQL is rejected, but the prior implementation leaves a schema read
statement alive and a subsequent exclusive writer gets `SQLITE_BUSY` (5).
The fixture uses an explicitly owned rollback-journal database to expose the
retained read lock. It is separate from the earlier original-WAL compatibility
probe and does not normalize any operator catalog. Finalizing the statement on
throwing exits fixes this path; [focused122](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation122-focused-v1.json)
passes 42 tests (21 app + 21 service), no input drift, before the later clean
commit/full gate. The earlier fixture-setup failures remain failures and are
not the red proof. This correction does not explain away Apple's independent
`PERSIST_WAL=1` behavior or change the strict-directory compatibility FAIL.

The [exact GUI122 report](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/gui122/GUI122-REPORT-v1.md)
and [hashed results](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/gui122/GUI122-REPORT-v1.json)
bind Build122 Debug, PID 61192, executable SHA-256
`0f1298883a52b373887c2021540cae184bdf06d86ee1e1321af0a890b96e2a22`.
The build ran at the same `120/xcode-v2` Debug path cited previously, so that
mutable location must not be used to identify Build121. Its [retained clone](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/gui121/retained-candidate-v1.json)
is `/Users/terry/Library/Developer/IPXeaseBuildCache/121/gui-candidate-v1/IPXease.app`,
with Build121's original executable hash and strict signature verification.

- **PASS:** persisted owned source reloads as Watching. Folder settings is a
  native Button advertising AXPress; observed expansion and collapse work.
  A hit-tested physical painted-label click also collapses it. This repairs the
  prior missing-action defect for the new candidate.
- **OPEN:** two AXPress expansion calls returned `-25200` despite actual
  expansion; collapse returned 0. The numeric returns are coordinator-reported;
  retained state snapshots directly prove transitions. Independent source review
  found no justified speculative fix. Complete assistive behavior is not closed.
- **PASS:** actual typing produces `Watch fixture 122`; focus and reported caret
  `[17,0]` survive 720×520 to 900×620 resize. Cancel restores the saved name.
  The tested small layouts fit and browser copy correctly reads `1 ISO file`.
- **NOT_RUN:** keyboard activation of the Folder settings Button. Attempted AX
  focus left focus on the window; no Space key was delivered. This is not a
  keyboard PASS or a demonstrated product activation failure.
- **PASS:** normal idle Stop & Quit physically exits in 1.18 seconds, leaving
  only preexisting installed 117 helper PID 521. [Post-Quit state](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation122-post-quit-user-state-v1.json)
  confirms unchanged operator preferences/catalog typed rows. Disposable cache
  restoration is separately retained. No Start, inference or helper mutation
  occurred; active-transfer cleanup is not claimed.

Build121 recipe Save/Open/Export and real automatic file-event results retain
their earlier exact candidate scope; this narrow Build122 rerun does not relabel them
as same-byte evidence. Schema25 data-preservation PASS/strict-directory FAIL,
website 289/four-skip source scope, unavailable live account/licence configuration
and unsigned recipe/trust boundaries remain as recorded above. Client Test
Boot/XPC23 remains NOT_APPLIED.

### Accepted private Release122 package; installation not run

[Actual Release122 build](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation122-release-build-v1.json)
completed `2026-10-01T04:43:37.528958+00:00`, **PASS**, exit 0, clean
`78a5328de2d26caab1940b1a8a94807265623ae6` with no input drift. The
[artifact inventory](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/release122-verification-v1/artifact-inventory-v1.json),
[coordinator acceptance](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/release122-verification-v1/artifact-acceptance-v1.json) and
[expanded package verification](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/release122-verification-v1/expanded-package-verification-v1.json)
accept these exact private universal artifacts within their recorded scope.
The retained package is
`/Users/terry/Library/Developer/IPXeaseBuildCache/122/qualification-release-v1/IPXease-local-helper-0.1.0-122-20261001T043926Z.pkg`,
**1,809,381,313 bytes**, SHA-256
`36be3aa4a3fc4efc78fa7cd3ededc0bd815d125657d971b45b860e00bab2ee42`.
Origin/qualification copy equivalence, exact signed app/helper pair, integer
catalog reader 25, native tool/source binding and expanded payload/metadata
checks passed. This is the private ad-hoc lane, not Developer ID/notarization
or public release; expansion executes no installer code. Debug GUI122 is
separate from this Release artifact.

The [fresh protected backup](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/pre-IPXease-upgrade-122-v2/snapshot.json)
is **PASS**, captured `2026-10-01T04:46:37.927044+00:00`: a read-only-source
SQLite online backup has matching before/backup/after typed rows, integrity
and schema 24, with canonical schema 3 preferences and installed 117 pair/launchd
metadata retained. Source media was not copied or changed. This recovery backup
is never an automatic schema downgrade or authority to discard later writes.

Fresh [installed identity](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/preinstall122-observations-v1/installed117-identity.json)
and [idle observation](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/preinstall122-observations-v1/idle.json)
at `2026-10-01T04:49:41.366033+00:00` confirm app/receipt 117, modern app
absent, all app copies closed, only registered helper PID 521, no observed
PXE UDP listeners, empty relevant runtime ledgers and absent privileged SMB/
migration roots. A stale August 31 source-mount ledger was retained; its named
mount/device was absent, and no cleanup was performed. These are point-in-time
preflight observations, not active-PXE lifecycle acceptance.
[Prior-attempt reconciliation](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/preinstall122-observations-v1/previous-attempt-reconciliation.json)
retains cancelled 119 as NOT_STARTED_OBSERVED, with no outstanding installer or
automatic 119 retry.

**Installation 122 remains NOT_RUN at this checkpoint.** The one-attempt
controller is under review; package acceptance and backup readiness are not
installed pairing, migration, rollback or release acceptance. The coordinator
will append the actual attempt and readback disposition separately. Installed
117 and retained Release 120 remain their own identities. Raw model 12/16 FAIL/grounded withholding, complete installed UI and
active lifecycle, measured performance, supported runtime/boot, driver worker,
physical/Secure Boot, immutable soak, fresh clone and Section 19.1/CP11–CP16
remain independent requirements. Append later package/install outcomes only
when their exact retained results exist.


## October 1 — Release122 authorization timeout; installation not started

Fresh attempt `7c4f6da962ed47e49d7e27678c111c98` reached a 180-second
authorization-transport deadline before any protected root-stage start. The
original controller result remains **UNKNOWN_REQUIRES_READ_ONLY_RECONCILIATION**;
it has not been rewritten as a successful or failed installation.
[Read-only timeout reconciliation](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/install122-execution-v1/authorization-timeout-reconciliation-v1.json)
at `2026-10-01T05:01:39.688521+00:00` records **NOT_STARTED_OBSERVED**:
root/observation stages and modern app/migration journal absent, exact old
app/pair/receipt still 117, only helper PID 521, and the owned transport reaped.
The [second separated observation](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/install122-execution-v1/authorization-timeout-reconciliation-v2.json)
at `2026-10-01T05:02:53.997916+00:00`, 74.31 seconds later, confirms both
stages, modern app and migration journal still absent, old 117 receipt/helper 521
unchanged and no SecurityAgent process. Final observed installation disposition
is **NOT_STARTED_OBSERVED**; original UNKNOWN is retained. **No automatic retry.**

[Post-timeout user-state comparison](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation122-install-timeout-user-state-v1.json)
is **PASS**: all 34 schema 24 tables/seven profiles and canonical preferences
unchanged, without restoration writes or legacy-container touches. Installed
Build 122, migration of the real operator catalog to 25 and installed GUI/lifecycle
are **NOT_RUN**. Debug fixture migration/GUI and accepted package verification
remain their own completed scopes.

The [extra removable package archive](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/release122-verification-v1/removable-package-archive-v1.json)
is **PASS** at
`/Volumes/1 Tussy/IPXease-Candidate-Archive/122/package-v1/IPXease-local-helper-0.1.0-122-20261001T043926Z.pkg`,
1,809,381,313 bytes, SHA-256
`36be3aa4a3fc4efc78fa7cd3ededc0bd815d125657d971b45b860e00bab2ee42`.
Package/pair archive verification does not run installation; the accepted
internal qualification copy remains installation authority. No user media or
state was copied, replaced or removed for this archive.

The owner’s installation authorization persists. A new attended macOS
authentication request requires fresh baseline/reconciliation and a new
spent-attempt namespace; never repeat v1. The accepted native artifact remains
source `78a5328de2d26caab1940b1a8a94807265623ae6` and the exact internal
Release 122 package/hash above. Keep the current checkout: a documentation-only
descendant may be used only through a reviewed successor binding, with unchanged
build/runtime inputs and an explicitly reviewed README-only manifest difference.
Refresh installed identity, idle/recovery state and the
protected backup before the next attended request; do not reset the checkout
or reuse the earlier cancelled 119 attempt. The installed pair and reader
capability must pass before launching against real operator data.

The [installed GUI preparation](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/installed122-gui-preparation-v1/README.md)
with [v2 keyboard guard](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/installed122-gui-preparation-v1/README-v2.md)
and [v2 preparation state](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/installed122-gui-preparation-v1/PREPARATION-v2.json)
is **PREPARED_STATIC_PASS_RUNTIME_NOT_RUN**. Its source and AST checks are
preparation only, not installed interaction evidence. The
[state comparator preparation](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/installed122-state-preparation-v1/README.md)
and [preparation record](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/continuation-01/installed122-state-preparation-v1/PREPARATION.json)
retain five inert synthetic tests and AST PASS; live installed comparison,
catalog/backup-row and preference reads remain NOT_RUN in that harness.
AX return-code consistency,
Button keyboard activation, broader installed UI/active lifecycle/performance,
accounts/licensing, driver/boot/runtime, physical/Secure Boot, immutable soak,
fresh clone and final release remain independently open.

## October 3 — installed 122 recovered; exact ASUS installation work in progress

The owner authorized an attended IPv4 installation of
`en-us_windows_11_iot_enterprise_version_26h2_x64_dvd_7788c4bc.iso` on an ASUS
ROG Strix G533ZW using its built-in Ethernet. The owner subsequently authorized
authenticated SMB for this immediate test. Do not substitute the historical
LTSC image or describe local-source mode as network ISO delivery. Preserve
manual disk selection. The expected operator flow is automatic IPv4 discovery,
without requiring a manually entered client MAC address.

**PASS, installed recovery:** the October 3 native Installer attempt exposed
a real migration defect: zsh ran the `EXIT` trap on return from the journal
initialization function, before preparation wrote its protected record. The
trap now resides at script scope, with a five-case executable regression in
`Scripts/test-product-migration-trap-scope.py`. The corrected package reuses
the sealed accepted Release122 payload; its SHA-256 is
`f555625ab23ee84c3770e5c2c5d783d1a41fcbc96c1e0bb362404c2f734e5c7f`.
After a reviewed recovery of the partial pair, native installation completed
successfully at 14:10 BST. Receipt, installed app and paired helper are 122.
The old installed app was retired into the protected migration journal.
The exact app executable remains
`66c674e8a0e52c6b554cb2e90d19c048a122bfc19db9f33a16e695585a7dfec7`.

[Recovery and installer evidence](/Users/terry/Documents/PXE-Evidence/2026-10-01/app-completion-04/install122-native-recovery-20261003-v1)
retains the original failure, both authorization attempts, exact scripts,
package verification, successful native installer result and installed GUI
observations. First launch migrated schema 24 to 25, retained all seven
profiles and the schema-3 preference payload, and passed visible preflight on
en7 / 192.168.68.107. Prior source-observation rows changed to reflect an
existing stale folder bookmark; the retained column-level comparison identifies
those changes. Do not report all catalog rows unchanged after launch.

**OPEN, successor source:** generic Windows WIM inspection, source-bound
metadata, explicit driver-package delivery, and a scoped attended PC-test flow
are being integrated and validated. They are not in installed Build122.
The source ISO SHA-256 is
`3807fa4ede895c2c20c05b6d2b43999f3ce5121e0394313c94985f4ef02b786d`;
its 8,593,068,032 bytes contain x64 Setup build 26100.9457 and installation
build 26300.9457. Intel VMD package 20.2.6.1025 is the selected user-provided
storage driver. Source inspection is not physical boot/install qualification.
No ASUS boot, disk write, installation or Secure Boot pass has occurred at this
checkpoint. Current development evidence is retained in
[/Users/terry/Documents/PXE-Evidence/2026-10-03/iso-http-development](/Users/terry/Documents/PXE-Evidence/2026-10-03/iso-http-development).

### October 3, 16:17 BST — successor 123 native gate passed

**PASS, current source:** `BUILD_NUMBER=123 make check` completed at
15:17:42 UTC on selected Xcode beta 2 / Swift 6.4. The retained
`full-check123-v3.log`, result JSON and source-binding JSON in the development
evidence directory bind base revision `b3a19c8507e53e30f2924007c85cb1e289fa28f0`
plus the recorded changes. All 2,037 Swift Testing cases passed; the native
arm64+x86_64 build, signatures, helper linkage, pinned payload and local-model
checks passed. The Q2 workflow result is scaffold evidence only. The generated
Xcode project was the sole expected source-tree change during this run.

The first full run caught the obsolete Stop-lock assertion and a real driver
staging-cleanup defect caused by comparing a directory's original link count
after adding files. The fix retains original device/inode/owner/mode authority
and compares the current named directory with its still-owned descriptor.
Exact package-reuse, tamper rejection and staging-removal assertions now pass.
The second run had one unchanged source-observation shutdown timeout; its exact
retry and the complete third run passed without increasing production timeouts.

The exact 26H2 ISO passed the integrated production inspector in the retained
v6 mounted-media smoke; its read-only inspection mount was detached. The actual
five-file VMD package passed import, full byte validation and identical reimport
checks without changing source files. These remain preparation evidence, not a
Windows Setup or physical install result.

**PASS, pre-upgrade preservation:** ordinary installed122 Quit completed.
`pre123-state-v1` retains a verified schema-25 backup of all 37 catalog tables,
including ten stored profile rows and one driver record, plus schema-3
preferences and current pair metadata. Schema 26 preserves the catalog during
the new same-ID Windows reinspection migration; older readers must refuse it.
**OPEN:** private paired123 packaging/installation, installed interactions,
ASUS IPv4 boot, disk discovery, Windows installation and Secure Boot evidence.

### October 3, 16:23 BST — paired123 packaged; native authentication pending

**PASS, package:** commit `3f7d87c605923217e0ab647e7310e0b2f33f818b` produced
the private universal Release123 app/helper package with a clean source tree.
`paired123-v1-build.json` and its log retain the successful archive, signature
and package checks. The package in `paired123-v1` is
`IPXease-local-helper-0.1.0-123-20261003T151843Z.pkg`, 1,810,035,080 bytes,
SHA-256 `2c08254457ed1f8cfe6664ab6ee2235ad185dc5542c1444e856ef803fbb68be0`.
The app executable SHA-256 is
`14d5200802093d32d418838a35051b556a823ce3967d520d3702951d6814e2e6`;
the helper SHA-256 is
`22cc64eff6af22eedebba0adb6589c8d16f04a79b042491c4f74bb088be52cc2`.
The exact current catalog and preference payload still matched the pre123
backup immediately before the installation request.

**BLOCKED, installed successor:** the native request is waiting for the owner's
macOS password in SecurityAgent's administrator-access dialog, labelled as a
script started by Python. This is system authentication for the already
authorized paired replacement, not a new project approval. The input package
is staged privately outside Documents for the native installer's TCC boundary.
At this checkpoint the installed receipt remains 122, and no 123 launch or
physical ASUS result is claimed. Resume the pending native installer, verify
its resulting receipt/pair/data, then use the recorded installed operator route
to recheck the existing ISO and attach VMD to the existing IOT profile.

The owner's app-size question was checked against installed122: its logical
size is 1,940,962,641 bytes, of which the bundled Qwen3-1.7B Q8_0 model accounts
for 1,834,426,016 bytes. The rest is approximately 107 MB. No model or pinned
runtime was changed merely to reduce this candidate's size.

### October 3, 19:44 BST — paired123 installed and launched

**PASS, installed replacement:** native administrator authentication completed;
`install123-native-result-v2.json` records installer success at 18:44:13 UTC.
The installed receipt is 123. The installed app/helper executable hashes match
`paired123-v1-preinstall.json`, strict code-sign verification passed, and the
root peer-pair manifest hash is
`5fbdf423e8c76b2a0718a801621a06184f04f3c5bb2dd2310b478364ebc66ecc`.
Immediately before first launch all 37 catalog tables and the schema-3 preference
payload still matched the verified pre123 backup. This comparison is recorded
in `installed123-prelaunch-verification.json` and does not describe subsequent
migration or operator changes.

**PASS, ordinary installed launch:** `/Applications/IPXease.app` launched as
PID 93553 at 19:44:32 BST; its build and executable identity are bound in
`installed123-gui/launch.json`. Launch left PXE offline. The installed helper
process is PID 92907. The selected wired interface is en7 / 192.168.68.107.
**IN PROGRESS:** same-ID reinspection of the existing 26H2 ISO through the
installed Image Library, followed by explicit VMD profile attachment and the
attended ASUS test. Physical boot, disk discovery and installation remain OPEN.

### October 3, 19:52 BST — installed123 prepared and serving ASUS test menu

**PASS, preservation:** `installed123-state-v1/comparison.json` records schema
25 → 26 migration preservation, all ten saved profiles and their child rows,
the existing driver inventory identity, image/source-folder bookmarks and the
schema-3 preference payload. Recipe-pack activation, scanner observations and
subsequent requested Windows reinspection are separately identified writes.

**PASS, installed operator workflow:** Image Library → Recheck & Prepare
completed for the existing image `2D82B792-5AC4-4DA1-931C-344F04593F5B`.
The same 26H2 ISO is Ready with three x64 editions, build 26300.9457. Through
the native profile editor, the complete user-provided VMD folder was selected,
prepared, saved, and then the existing `Windows 11 26H2 IOT` profile was enabled.
Profile `C87EEACC-2EB5-404A-B621-2D0F179E3C7A` is revision 3, Manual,
UEFI x64, provider-managed authenticated SMB. It retains existing driver-source
identity `51F06279-202F-4C24-89E0-7E878451C0B4`; the sealed payload manifest
matches SHA-256 `017c333d0056a50e98e008833b4bd46597c3d90577984de7a432fbba681ea21b`.
`installed123-saved-profile.json` retains the nonsecret saved-state comparison.
Product key is absent, first-logon commands are empty and ordinary compatibility
bypasses remain off. Manual rendering omits saved unattended disk/edition
selection fields; target-disk selection remains the operator's action in Setup.

**PASS, server start:** the visible Try on a PC → Start Network Installation
flow completed. Preflight reported all ten required checks passed. The installed
UI reports Online with ProxyDHCP, TFTP and HTTP Running on wired en7 /
192.168.68.107. HTTP listens on port 9091. An ordinary GET of `/boot/menu.ipxe`
returned 200 and exactly one selectable UEFI x64 test entry:
`Test: Windows 11 26H2 IOT`. Runtime catalogue identifiers are opaque, so the
UUID-search field in the initial menu observation is false by design; the
separate `published-menu-assessment.json` verifies the actual entry. The client
selection route was not invoked by the coordinator. SMB source provisioning is
on demand when the physical client selects the profile. The consumed-token
banner concerns the next installation and was dismissed with Later.

**OPEN, physical evidence:** the user was told the server is online and to boot
the ASUS Strix G533ZW using UEFI IPv4. At this checkpoint no physical client was
observed; actual WinPE entry, VMD signature acceptance, SSD discovery, Windows
installation and reboot remain unverified. This generic path does not claim
Secure Boot support. The four-hour attended test remains running for the user;
Stop/cleanup for this run has therefore NOT_RUN. Prior evidence is unchanged.

**OPEN, UI presentation issue:** the existing profile's saved customization
still displays its older Action Required explanation under Authoritative review
even though current image readiness is Ready. Read-only source review confirms
that profile saving preserves new image metadata/assets and this stale note does
not govern the current test admission. No new source build was introduced during
the installed test preparation.

### October 10 — owner resumes software completion, physical testing last

The owner explicitly directed software completion first and physical testing
last. Current implementation is coordinated in the
[October 10 workboard](SOFTWARE_COMPLETION_WORKBOARD_2026-10-10.md). New PXE,
VM-install and physical campaigns are deferred during this implementation pass;
relevant compilation and regression checks remain part of source verification.
This order supersedes the October 3 immediate-ASUS-test next action without
reclassifying any historical PASS or unobserved physical outcome. Account service
configuration and Windows servicing dependencies remain separately identified.
