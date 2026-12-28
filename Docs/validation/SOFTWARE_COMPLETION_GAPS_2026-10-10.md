# IPXease remaining software work — 10 October 2026

This is a read-only documentation/source reconciliation of opening commit
`3f7d87c605923217e0ab647e7310e0b2f33f818b` (Build123 source). Concurrent
October10 implementation is outside that baseline until separately built and
verified. The opening checkout had only the current runbook modified. No build,
test, GUI action, service operation, media mutation or physical test was run for
this review. No acceptance gate is newly marked PASS here.

The owner directs **software completion first and physical testing last**.
This changes scheduling; it does not waive physical, servicing, lifecycle,
soak or release requirements. Keep the useful installed app, software
acceptance and complete R0 release as separate milestones.

## What is already implemented

The September audit is an entry-state record, not the current task list.
Source-watch/schema25, native account foundations and local recipe authoring
were integrated by122. Build123 adds schema26, deterministic single-WIM x64
Windows10/11 inspection without an exact-ISO allowlist, same-ID managed-image
reinspection, an explicit flat driver-package delivery route and the attended
PC-test flow. Six selectable icon variants, command search, deterministic
Setup Assistant and the native redesign already exist.

The current runbook's October3 updates retain actual installed123 replacement,
inert ordinary launch, state preservation, same-ID 26H2 reinspection, explicit
VMD selection/save/enable and server menu publication. Those bounded records
supersede earlier “not installed” or “driver inventory only” statements for
those exact operations. They do not prove WinPE, device discovery or installation.
Do not restart those implementations merely because an older document lists
them as missing. [Current checkpoint](PROJECT_COMPLETION_RUNBOOK_2026-09-30.md#october-3--installed-122-recovered-exact-asus-installation-work-in-progress)

## Priority software checklist

No new P0 security/data-loss defect was established by this review. The
following concrete P1 tasks affect operator utility or contradict current facts.
“OPEN” identifies remaining work, not a failed newly executed test.

| ID | Priority / state at opening | Concrete remaining work | Acceptance before physical testing |
|---|---|---|---|
| SW01 | P1 / OPEN | Repair saved profile review text after same-ID media reinspection. The editor displays current Ready state alongside old `customization.blockedReasons` captured when the image was Action Required. Separate current readiness/remedies from saved historical review; preserve user notes, assets and choices. | Ready/blocked/changed-media transitions show consistent current facts; save/reopen retains intended choices; historical notes never govern publication. Verify the installed editor and small-window interaction. |
| SW02 | P1 / OPEN; approved October10 repair | Bind driver-delivery eligibility to the executing boot environment, not the install image. Inspector currently accepts boot WinPE build≥10240 but stores only install build; publisher permits `/InstallDrivers` using install build≥26100. Old boot Setup plus new `install.wim` can therefore pass an invalid capability check. Persist source-bound boot build facts, fail closed when unknown, and retain old metadata decoding. | Oldboot19041/newinstall26300 rejects this driver route; boot26100/install26300 admits it; altered facts fail source binding; existing catalogs/profile choices remain readable. Ordinary media without driver delivery retains its existing admission rules. |
| SW03 | P1 / OPEN | Explain driver prerequisites before attachment/Enable/Start. The profile editor currently offers its folder picker for all Windows images; the real Windows11/24H2/authenticated-source restriction is checked later in publication. Share the executing-boot capability policy with attachment, enabled-profile validation and clear remediation. | Unsupported/unknown media gives a useful reason early. Removing a package and saving a disabled draft remain available; persisted invalid profiles remain repairable. Save validates the exact materialized profile, and publication keeps its independent guard. |
| SW04 | P1 / OPEN | Make optional recognition useful on the current Windows-media path. New deterministic WIM/catalog facts are not supplied to the ISO9660/ElTorito-only local-model evidence bundle, so UDF/README-only sources may be deterministically prepared while optional recognition abstains. Improve bounded, current-source grounding and explain suggestions versus observations; do not treat a model swap as completion. | Actual default-provider/real-media dispositions, cancellation, physical child exit, latency and resource scope are recorded. Wrong/unsupported answers remain withheld. Deterministic Setup Assistant stays usable with AI disabled; suggestions open only a reviewed disabled draft. Retained raw12/16 failure stays historical FAIL. |
| SW05 | P1 / OPEN | Finish the generic client-only Local Test Boot launcher or obtain an explicit limited product scope. The shipping model defaults its launcher capability false; the runner also reports it absent. Qualification Capture is not this utility. | Owner/PID-bound BIOS/UEFI client uses the already-running immutable generation through the real network path, bounded cancellation/Stop/Quit and disposable-resource cleanup. It never starts/reconfigures PXE, republishes or injects a host kernel/installer shortcut. This gap is not S12: S12 covers launch/close/Quit. |
| SW06 | P1 / OPEN | Replace the protected-source fixed90-second stabilization hold only after instrumented, condition-based readiness is proven. It remains in the current coordinator even though TCP445 readiness already has a separate probe. | Bounded readiness/retry/failure/cancellation tests preserve exact share/credential/mount cleanup. Record installed cold/warm stage traces and distributions; do not remove the timer blindly or call unmeasured refactoring a speed improvement. Client outcomes remain for the later test phase. |
| SW07 | P1 / OPEN; Windows worker dependency | Complete the remaining SliceM driver extraction/trust/target binding and supported offline servicing workflow. Build123 flat-folder delivery is useful, but it is not vendor EXE extraction, authenticated HWID matching, catalog-signature qualification or DISM injection. Preserve the existing servicing harness; integrate an authenticated compatible Windows worker, immutable inputs/output, bounded cancellation/recovery and exact selected closure. | Malformed/traversal/unsigned/modified/wrong architecture/HWID/OS negatives; supported worker/target identity and transfer bounds; new output verification and rollback. Signature/device acceptance, required device visibility and end-to-end requalification remain later Windows/client results. S27 stays required unless a later explicit scope amendment removes that capability; copying files is not its PASS. |
| SW08 | P1 / OPEN; signing/trust input | Complete the local custom-recipe route beyond unsigned review export. Editor validation, Save/Open/preview/export exist; the operator cannot finish author→trust→activate→qualify→rollback solely through that unsigned artifact. Connect the reviewed signing/trust path to existing pack verification/lifecycle rather than rebuilding it. | Signed immutable recipe/asset/version binding, wrong signer/tamper/revoked asset/conflict negatives, activation/rollback and clear draft-versus-publish eligibility. Exact custom client qualification remains for the later test phase. |
| SW09 | P1 / BLOCKED on live service; native integration OPEN | Wire the native account foundation into real app composition/UI only after an actual reviewed service contract exists. Settings explicitly receives `.unavailable`; service clients alone do not implement sign-in/purchase recognition/licence activation/refresh in the app. Finish client lifecycle/error/cancel behavior independently while backend inputs are unavailable. | Approved origin/client/registered callback/verification keys; actual sign-in/activation/entitlement success plus offline/expiry/revocation/error/cancel. No simulated backend, invented endpoint or local-only change closes the live account gate. Local deployment workflows remain usable. |
| SW10 | P2 / OPEN | Reconcile current docs, capability labels and operator guidance with final source/installed identity. README and early rows still mention prior installed candidates or the old Gemma provider; preserve historical records and amend current summaries. Explain single-WIM x64 media, extracted flat packages, authenticated SMB, optional AI, absent Test Boot and unqualified physical/SecureBoot paths plainly. | Current README/architecture/development/requirements/support matrix/release notes describe the same exact candidate; old internal signing/service/data identifiers remain intentional compatibility identities. No “anyISO/anydriver” promise exceeds deterministic supported layouts. |

SW01 source: `StudioBootProfilesView.swift` opening lines1280–1323,
1691–1703 and1845–1847; runbook final October3 paragraph. SW02/03 source:
`WindowsMediaInspector.swift` lines166–212, `ServiceModels.swift` lines144–173,
`BootScriptPublisher.swift` lines2624–2638, profile picker lines2343–2370.
Microsoft documents `/InstallDrivers` support from WinPE beginning with
Windows11 24H2; this applies to the Setup execution environment, not merely
the installed OS payload. [Microsoft Setup options](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/windows-setup-command-line-options?view=windows-11#installdrivers)

SW04 source: `ManagedLibrary.identifyImageWithGemma`,
`ISOEvidenceBundleExtractor` and `LocalModelVerdictGrounding`; current runbook
retains raw12/16 failure separately from grounded withholding. SW05 source:
`StudioAppModel.swift` lines656 and1641–1644,
`PrivilegedRunnerLifecycle.swift` lines144–145 and runtime rejection path.
SW06 source: `PrivilegedWindowsSMBSessionCoordinator.swift` lines11 and614–619.
SW07/08: canonical SliceM/SliceO and current driver importer/recipe authoring
implementations. SW09: `StudioNativeSettingsView.swift` lines131–140 and267,
plus `NativeAccountOAuthClient`/repository/HTTPS clients.

## Software validation that remains independently open

These are acceptance packets, not speculative new features. The coordinator
owns shared builds, desktop checks and installation. No packet becomes PASS
because execution was deferred.
The October 10 runbook update defers new PXE, VM-install and physical
campaigns during implementation. The packets below identify later acceptance;
they do not authorize those campaigns to start in this implementation pass.

1. **Exact-source integration:** focused regressions for changed policies,
   migrations, cancellation and lifecycle; full native gate on the integrated
   source; intended project/locks/payload/license/security checks; candidate
   identity and exact package derivation. October3's2037-case gate proves its
   recorded123 bytes, not October10 edits.
2. **Installed operator acceptance:** all nine routes and applicable controls;
   media import/reference/recheck/dedup/source refresh/removal, assistant→draft,
   profile editing/save/reopen/enable/default/driver remove, recipe review,
   Settings/icons, operations and errors. Exercise keyboard/focus/caret through
   resize, actual narrow/wide/restored geometry, long text, Light/Dark/contrast,
   system accessibility preferences with restoration, scaling and VoiceOver
   where supported. Historical AX return anomalies and unexecuted keyboard
   checks remain separately identified.
3. **Host/service lifecycle and measured performance:** launch stays inert;
   reconnect/degraded recovery, explicit Start/Stop/Quit, helper/update/rollback
   compatibility, exact listener/process/mount/share/credential cleanup;
   multi-GiB/range/interruption behavior, large-library responsiveness and
   resource trends. Actual macOS minimum/Intel runtime claims need those hosts;
   universal compilation does not establish execution there.
4. **Software/VM network acceptance before physical tests:** current-generation
   Q0 and affected Ubuntu/Windows/manual/unattended routes, secret cleanup,
   negative admission/tamper/expiry, BIOS dimensions required by current scope
   and exact session cleanup. Do not substitute scaffold-only Q2 or parsed-WIM
   tests for a terminal client outcome.

## Separate dependencies and later gates

| Category | Actual remaining dependency / disposition |
|---|---|
| External account service | Reviewed deployed OAuth/licensing/entitlement service and registered native callback/client/key contract. Website tests do not validate native accounts. |
| Windows servicing | Licensed compatible Windows worker plus current supported host/target/ADK/WinPE/DISM/patch and signer/hardware inputs. Do not claim Windows-on-Arm can service an AMD64 target without supported evidence. |
| Custom recipe trust | Reviewed local signing identity/trust policy and exact qualified custom media/assets; unsigned exports remain review artifacts. |
| Runtime coverage | Actual declared minimum macOS and Intel hosts where those claims remain in scope. Current-host source/build results cannot supply them. |
| Physical, deliberately last | Named wired firmware/NIC/storage/topology/media/profile; Linux entry and Windows WinPE/Setup/device discovery/install/reboot as claimed, packet/video/terminal evidence and restoration. ASUS is the user's chosen test device, not a newly invented mandatory vendor-wide R0 matrix. Physical disk mutation stays an exact target/operator action. |
| Secure Boot | Complete-chain positive evidence or visibly Unsupported under the applicable scope. Stock parser, VM rejection and package signing are not a positive firmware boot. |
| Release/freeze/soak/fresh clone | One accepted immutable candidate,24 accountable hours, final installed matrix, clean exact clone, updater/package/receipt/rollback/source-offer/license/SBOM/claims audit and final Stop/uninstall cleanup. These remain OPEN and require their own later evidence. Public DeveloperID/notarization/appcast is a separate lane, not implied by the personal private release. |

Finish the bounded software defects and selected workflow integrations, qualify
the resulting software/VM candidate, then carry out the owner-directed physical
phase. Preserve the final freeze/soak/release requirements and the Section19.1
stopping rule; this report neither creates a scope waiver nor closes R0.

## Review coverage

Full September audit, current runbook1551 lines plus its October 10 update,
modernization1001 lines, canonical architecture2011 lines and whole-project
handoff2660 lines were reviewed, including every dated update. Two read-only
reviewers independently confirmed the full canonical and handoff reading.
The v5 scope, current source and the canonical H/M/O/Section19.1 requirements
were checked directly. Existing historical claims are retained, not refreshed
into evidence for the current candidate.
