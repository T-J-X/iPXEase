# PXEase app completion audit — 2026-09-30

This is a source and retained-evidence audit, not a new qualification result.
The inspected entry HEAD was `39e5497a5aa30637e6a37435652bf94d28700b6c`.
No build, XCTest method, app launch, network operation or hardware test was
executed for this audit. Concurrent repairs after that entry require their own
validation. The native product and `PXEase-Website/` have separate identities.

## Established boundary

README calls PXEase a working product under R0 qualification, not a finished
public release. The accepted historical installed candidate is Build 116,
product source `3e9a4137aced4932595794f8ffd3b5a230b1c82a`; later commits include
UI harness and documentation. Retained Q1/Q2 and Pass 10/S35 results establish
only their exact tested bytes, image/profile identities and routes. Their
current runtime state was not reverified here.

The latest retained Pass 11 checkpoint is **BLOCKED / CP11 OPEN**. Its first
XCTest attempt stopped at macOS UI Automation authorization before launching
PXEase or running the selected method: 0 methods passed, runner initialization
error, exit 65. The harness subsequently built successfully; that is compilation
evidence. The historical fullscreen-method PASS and failed aggregate appearance
matrix remain separate results. See [Pass 11 result](PASS11_RESULT_2026-09-08.md)
and [53-family control ledger](PASS11_CONTROL_LEDGER_2026-09-08.md).

## Gaps and acceptance criteria

| Area | Factual gap at entry | Work that can proceed now | Evidence required for acceptance |
|---|---|---|---|
| Native UI and navigation | Complete installed route/control matrix remains unexecuted; source suite contains 46 methods. | Repair reproducible layout, focus, state and control defects; compile current harness; run authorized serial GUI checks. | Exact candidate, named screenshots/hierarchies across all nine routes and 16 presentation cases; applicable ledger actions; stable foreground PID/window; no crash/constraint exceptions; actual cleanup. |
| Image Library | Current-library and disposable Fast Add/Verify/refresh regressions are implemented assertions, with no Sept 8 execution PASS. | Exercise disposable read-only sources and fix observed failures. | At least 20 actual transitions, same PID, genuine empty/populated/pending/attached states, same-card verification/dedup, durable scan advancement, refresh/removal recovery and truthful boot readiness. |
| Accessibility and preferences | Actual system preference changes, supported scaling/long text, keyboard paths, VoiceOver and visible Quit remain open. App-only overrides and volatile test preferences have narrower coverage. | Run supported audits/traversal; use direct installed-app preference readback/restoration and actual rendered states. | Labels/order/actions/focus and spoken transcript where available; before/after system preferences; restoration; long-text/scaling pressure; exact platform failures disclosed; visible normal Quit/cleanup. |
| Account and licence | `StudioNativeAccountShellState.unavailable` permanently disables ten actions; native sign-in, activation and entitlement refresh are absent. | Implement against an actual reviewed service, approved origin, redirect registration and verification-key contract; keep truthful unavailable/offline states. | Real sign-in/activation/purchase recognition plus offline/error/cancel/revocation/expiry paths. Missing deployed services or credentials remain BLOCKED/OPEN, not simulated success. |
| Protected Windows startup | Current source still waits a fixed 90 seconds before app-attributed SMB verification. Historical total startup was about 146 seconds. | Instrument the critical path; implement condition-based readiness while preserving authorization, ordering and rollback; test affected source. | Repeated raw measurements and latency distributions for one installed pair; required readiness/ownership and fail-closed failures; affected lifecycle, protected-SMB and UI requalification. A shorter stopwatch result alone is insufficient. |
| Local Test Boot | `clientOnlyTestBootLauncherAvailable` gates the UI because no reviewed client-only QEMU launcher is included. | Implement a bounded client-only launcher against the already-running immutable active generation if included in completion scope. | No automatic Start/republish or host-side installer/kernel injection; owner-bound PID, stop/cleanup, BIOS/UEFI predicates and real product PXE path. Qualification Capture is a separate workflow. |
| Windows drivers | ZIP/EXE extraction, trust verification and qualified WinPE servicing/injection remain gated; Settings explicitly says extraction is not implemented. | Finish bounded Windows-worker extraction/verification and connect verified inventory to preparation, or preserve an explicit limited support claim. | Signed/provenance-bound packages, exact hardware IDs/architectures, servicing outcome, target boot/install and cleanup. macOS advisory INF inventory does not qualify injection. |
| Compatibility | Current accepted routes are exact Ubuntu and Windows QEMU UEFI identities; physical PCs, broad BIOS/driver/media coverage and positive Secure Boot are not established. | Prepare the declared capability matrix and capture tools; retain fail-closed unsupported states. | A named physical wired target and firmware/NIC/storage/topology/media/profile, real network PXE chain and terminal outcome. Secure Boot requires complete-chain evidence; rejection controls do not prove a positive boot. |
| Current candidate | Source changes create a candidate different from historical Build 116. | Package a new correctly paired app/helper and capture source/tree/package/receipt/signatures/installed manifests. | Current-tip build/tests/security checks, authenticated helper readiness, affected lifecycle/UI/SMB evidence and fresh-clone reproduction for those exact bytes. |
| Soak and final audit | Pass 15's uninterrupted 24 accountable hours and Pass 16's final audit are open. | Prepare telemetry and immutable freeze after applicable prior acceptance. | One unchanged frozen source/package/config/media identity, continuous accountable telemetry, required service/operation coverage, post-soak byte equality and final claims/license/security/release audit. Time cannot be replaced by unit tests. |
| Public distribution | Ad-hoc personal R0 lane exists; production HTTPS appcast and Ed25519 key defaults are empty. | Configure and qualify the chosen distribution/update lane if public release is intended. | Developer ID/notarization/Gatekeeper/updater and package-replacement acceptance for a public lane. These remain separate from personal R0 acceptance. |

Account integration is described in the retained Pass 14 packet, performance in
Pass 12, current-tip qualification in Pass 13, physical/freeze in Pass 14,
soak in Pass 15 and final audit in Pass 16. The user's current broad authorization
permits necessary repair work; evidence dependencies still determine which
results may be carried forward after product bytes change.

## Verification commands and tool boundaries

For current source, use the supported selected Xcode and run `make check` once
coherent parallel edits are integrated. This validates payload metadata/hashes,
licenses, SwiftPM tests, generated Xcode app/resources and Q2 workflow smoke.
It does **not** execute the Xcode GUI suite. Its universal-build fallback can
finish with arm64 only: retain and report `validated architectures` explicitly.
`verify-generated-scheme.sh` regenerates the project twice, so coordinate it
with project-file edits.

`Scripts/qualify-swift64.sh --evidence-dir <fresh-absolute-path>` provides the
isolated non-UI Xcode gate. It requires a clean committed source tree, Developer
mode, exact Xcode 27.0 build `27A5252f`, Swift 6.4 and the local ignored Gemma
payload. It selects core, service, app and integration test suites, not UI tests.
Do not substitute it for CP11.

Build a current GUI runner, using a fresh result directory:

```sh
xcodebuild build-for-testing \
  -project '/Users/terry/Documents/PXE/PXEStudio.xcodeproj' \
  -scheme 'PXE Studio' -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath "$pxe_ui_evidence_root/DerivedData" \
  -only-testing:PXEStudioUITests -parallel-testing-enabled NO \
  -resultBundlePath "$pxe_ui_evidence_root/build-for-testing.xcresult"
```

Set `PXE_UI_CAPTURE_SCREENSHOTS=1` in the **UI test target runner's**
`.xctestrun` `EnvironmentVariables` before running a presentation method. A
shell variable or app `launchEnvironment` alone does not prove forwarding.
Run one method first and inspect exported evidence before broadening:

```sh
xcodebuild test-without-building -xctestrun "$pxe_ui_xctestrun" \
  -destination 'platform=macOS,arch=arm64' \
  -only-testing:PXEStudioUITests/ProductionLaunchUITests/testPresentationMatrixSystemMinimum \
  -parallel-testing-enabled NO \
  -resultBundlePath "$pxe_ui_evidence_root/system-minimum.xcresult"
xcrun xcresulttool get test-results summary \
  --path "$pxe_ui_evidence_root/system-minimum.xcresult"
xcrun xcresulttool export attachments \
  --path "$pxe_ui_evidence_root/system-minimum.xcresult" \
  --output-path "$pxe_ui_evidence_root/system-minimum-attachments"
```

The commands require owner-defined fresh absolute `pxe_ui_evidence_root` and
`pxe_ui_xctestrun` paths; no command above was run for this audit. For historical
Build 116 confirmation, use the separately preserved September 8
`RUN_AFTER_AUTHORIZATION.md` recipe after rechecking mutable candidate/staging
identity; do not mix its installed app with a current-source product claim.

GUI tests require an active built-in display, foreground/window continuity and
macOS UI Automation authorization. VoiceOver's automated service requires
macOS 27 or later; an older supported macOS host needs a separately disclosed
manual lane. The harness allows tests to skip when genuine populated Activity
or library state is absent; a skip does not qualify that row. Test window sizes
900×620, 1420×880 and 1728×1117 do not establish the separate affected
approximately 1280-point case without actual measured resizing.

Read-only host checks during this audit found the selected developer directory
`/Applications/Xcode-beta 2.app/Contents/Developer`, an existing xcodebuild,
enabled Developer mode, installed xcodegen/cargo, the ignored Gemma payload and
`/Applications/PXE Studio.app`. Compiler version, installed pair identity and
current UI Automation authorization were not reverified by this audit.

## Evidence-tooling mismatch

The legacy V10 validator's canonical PASS profile requires disabled delegation,
zero MCP servers and user-reviewed approvals; these do not describe the
currently authorized multi-agent desktop execution. Its Pass 11 PASS branch
also requires `forced_dismissal_latch_tested=true`, while the accepted hosted
inspector architecture preserves intent and restores it at a fitting width.
The September 8 checkpoint already records both conflicts. Preserve truthful
tooling and inspector semantics; reconcile current authority or retain a
separate product adjudication instead of setting false manifest fields.
Schema/hash validation establishes record integrity, not product completion.

No new critical code defect was established by this read-only audit. Missing
account/test-client/driver capabilities and the fixed startup delay are
concrete implementation gaps; platform authorization failure is not an app
assertion failure. A finished-app claim requires the applicable criteria above,
with hardware, service and time-dependent rows stated exactly.
