# PXEase R0 — Pass 11 new-chat handover

Date: 2026-09-07. Predecessor: **CP10 PASS / CLOSED**. Current gate: **CP11 OPEN**.

## Mission and ownership

The user wants the work completed and Pass 11 continued in a new chat. This is
installed UI/accessibility confirmation of the completed Pass 09 design, not a
redesign or another attempt to solve the already-qualified Windows SMB install.
Finish CP11, write its exact disposition and next-pass handover, and commit/push
attributable work. Prior user authorization includes ordinary commit/push and
coordination with other PXE chats. Do not treat an interrupted test as PASS.

The outgoing chat will stop UI automation and source edits once ownership is
transferred. The new chat is the sole owner of PXEase foreground automation.
Other project work may be running on this Mac: parallelize read-only research or
independent source reviews, not foreground UI drivers, helper lifecycle or SMB
transactions. Leave the persistent privileged runner loaded.

Use the environment assigned by the new Codex task. If Codex creates its default
project worktree, keep attributable source work there, compare it to the accepted
candidate below, and integrate verified commits normally into saved `master`
before publishing. Do not switch a checkout that another task owns or create
additional implementation copies. Historical saved-master-only instructions
must be reconciled with the actual task environment before mutation.

## Read next

Start with this document and the linked records, not the entire old conversation:

1. [Pass 10 final identity](validation/PASS10_FINAL_IDENTITY.env) and
   [S35 closure](validation/PASS10_S35_FINAL_2026-09-04.md).
2. [Original Pass 11 handover](PXEASE_R0_LIVE_PASS_11_BUILD_116_UI_ACCESSIBILITY_HANDOVER_2026-09-04.md).
3. [V14 Pass 11 first prompt](../CODEX_LUNA_R0_RUNBOOK_V14/FIRST_PROMPTS/PASS_11_FIRST_PROMPT.md)
   and its routed authority, skill and Pass 09 records.
4. [Full S37 requirements](../CODEX_LUNA_R0_RUNBOOK_V10/PASS_11_UI_LIQUID_GLASS_ACCESSIBILITY.md),
   including the Image Library stability regression and control-ledger coverage.
5. [Pass 09 control ledger](validation/PASS09_CONTROL_LEDGER_2026-08-30.md) and
   [limitations](validation/PASS09_LIMITATIONS_2026-08-30.md).

Use applicable installed release-evidence, native SwiftUI/Liquid Glass,
device-interaction and test-modernization skills after reading their actual
instructions. Their names are not evidence of successful coverage. Preferred
device-interaction tooling was unavailable in the earlier session; native
Accessibility/XCTest was used as an explicitly recorded fallback.

## Locked candidate and fresh recheck

Pass 10 closure commit is `50c86f0a56daf4d1a57b554ed5661b4df029437e`.
Local `master`, fetched `origin/master` and GitHub matched it before this
handover's commits. There are no remaining CP10 rows.

| Identity | Accepted value |
| --- | --- |
| Product source commit | `3e9a4137aced4932595794f8ffd3b5a230b1c82a` |
| Product source tree | `d6d8b8516738e54491c5171ceb2cb714f0f64b2a` |
| Installed app | `/Applications/PXE Studio.app` |
| Receipt | `dev.pxestudio.local-helper.component`, version `116` |
| Package SHA-256 | `95ae0bed6c8e2fb274388c43568a1aa15b2923715c46d4fb53b5cc818b4cf1a8` |
| App arm64 CDHash | `98c38f30f95652e3cc6f9ffa486e25ff3a2e48f3` |
| Helper arm64 CDHash | `7d52d9190c01e86927da106f29ee29e50a7d3a40` |
| Installed/staged bundle-manifest SHA-256 | `fa453f80958c3b65af0bee43664e8ca713264c0d69c27dde2d74eca520335cac` |

Package location is recorded in `PASS10_FINAL_IDENTITY.env`. On September 7,
the package hash, receipt, both CDHashes, strict/deep installed code-signature
verification and both regenerated bundle manifests still matched. V14
`validate_v14.sh --require-final` returned `PASS_FINAL`; this validates existing
authority, **not** completion of CP11.

The root runner was still PID 527, parent 1, running
`/Applications/PXE Studio.app/Contents/Library/LaunchServices/PXEStudioDaemon --runner-only`.
No PXEase GUI, UI-test runner or xcodebuild process remained. PID is a historical
observation, not authority to signal a future reused PID. September 7 did not
repeat a complete listener/ledger audit; recheck Offline before new UI work.

## Retained campaign and host

Evidence root (abbreviated `E` below):

`/Users/terry/Documents/PXE-Evidence/2026-09-04/pass11-installed-ui-build116-20260904T172601Z`

Preserve it as historical evidence. Put new result bundles in a new dated
evidence root. [Resume evidence hashes](validation/PASS11_RESUME_EVIDENCE_2026-09-07.sha256)
seal six key retained files only; they are **not** the final CP11 evidence manifest.

- Physical Apple-silicon Mac; macOS 27.0 `26A5425a`.
- Xcode 27.0 `27A5252f`; selected developer directory
  `/Applications/Xcode-beta 2.app/Contents/Developer`.
- Test destination `platform=macOS,arch=arm64,id=00006040-001208D926F9801C`.
- September 4 displays: LG TV SSCR2 was main, logical 3200×1800, ID 2;
  built-in Color LCD was ID 1, logical 2419×1571, left/below the TV. Re-enumerate
  current display layout and IDs rather than assuming they stayed fixed.
- Before the campaign: Dark appearance; Reduce Motion, Reduce Transparency and
  Increase Contrast disabled. Snapshots are in `E/00-entry/`.
- Free space was about 45 GiB at entry, but only **14 GiB** on September 7.
  Reuse verified build products where valid, monitor space, and do not delete
  unrelated user data or accepted evidence to make room.
- The initial `PASS11_CAMPAIGN.md` route list is imprecise. Actual matrix IDs are
  `overview`, `images`, `drivers`, `downloads`, `profiles`, `deployments`,
  `network`, `activity`, `diagnostics`. Settings, About and onboarding are
  additional surfaces, not replacements for those nine routes.

## Completed attributable harness repairs

Only UI-test infrastructure changed; no product source, installed app or package
bytes were changed. Repair commit: `e093b538` (`fix(ui-tests): restore macOS 27
window automation`). Review that commit for the exact diff.

1. macOS 27 blocked distributed-notification posts from the XCTest runner's
   sandbox. Retained sandbox logs and a stuck-runner sample explain the failed
   fullscreen command and subsequent Xcode failure-reporting hang. Add the
   `distributed-notification-post` SBPL exception **only to the UI-test runner**
   through `Resources/Tests/PXEStudioUITests.entitlements` and both UI-test build
   configurations in `PXEStudio.xcodeproj/project.pbxproj`. The app's command
   receiver remains gated by its existing per-launch UUID. The entitlement is
   runner-scoped, not a per-notification sandbox restriction.
2. `exactMainWindow` incorrectly compared XCUI top-left coordinates to AppKit
   bottom-left `NSScreen` coordinates. Convert both full and visible screen
   frames through the existing `xcuiFrame(for:)` before containment checks.
   Exact app identity, unique window/display, foreground and bounds guards remain.

Fresh `build-for-testing` succeeded in
`E/02-build/coordinate-harness-build-for-testing-v2.xcresult` and its `.log`.
Generated runner entitlements contained HID control, signal and notification
posting exactly once each. `plutil -lint` for both edited plist/project files and
`git diff --check` also passed on September 7. An earlier compile failure and
diagnostic runner-signing experiments remain retained, not accepted results.

## Evidence disposition — do not overclaim

| Result | Evidence and interpretation |
| --- | --- |
| PASS, one method | `E/04-ui-tests/fullscreen-topology-coordinate-fixed.xcresult`: `testFullScreenTopologyRebindsTheExactAppWindow`, 1 passed, 0 failed, 17.885 seconds. Summary independently reread September 7. |
| FAIL, incomplete matrix | `E/04-ui-tests/01-presentation-matrix.xcresult`: 0 passed, 1 failed. Foreground contract failed opening deployments in `system-large`, app state 3, at 117.191 seconds. Summary independently reread September 7. |
| Diagnostic only | Initial `full-production-ui.log` reports three Settings/About methods passing before the runner hang. Its interrupted result bundle is not a clean completed suite; rerun those methods. |
| Diagnostic only | Other fullscreen runs record the old entitlement failure, a background-app failure and the old coordinate failure. Retain all; do not sum attempts into a suite PASS. |
| OPEN | Screenshots, full control-ledger reconciliation, complete accessibility/VoiceOver coverage, operational-state coverage and final clean-exit audit. |

The matrix log contains completed `system-minimum` and `system-default` route
traversal and partial `system-large`, but its enclosing method failed. The
background state is proven; **what caused the focus loss is not proven**. Do not
assert the user caused it or dismiss a reproducible product focus defect.

Screenshot capture was requested through `PXE_UI_CAPTURE_SCREENSHOTS=1` on
xcodebuild, but the latest matrix log shows hierarchy attachments and no named
`-screenshot` attachments. September 7 XCResult activity inspection confirms
automatic XCTest screenshots exist, alongside named matrix hierarchies, but no
`presentation-…-screenshot` attachments. Check propagation into the actual runner
and export the attachments before making any screenshot-completeness claim.
Use supported XCTest runner environment forwarding and confirm the emitted
images. Do not merely set a shell variable and assume the runner received it.

## Continue in this order

1. Inventory source changes, app identity, host/display/settings, running work
   and available disk. Establish sole foreground-test ownership. No duplicate
   PXEase UI or server campaign may run concurrently.
2. Reuse the valid runner only after confirming source/build identity. Existing
   DerivedData is `E/02-build/DerivedData`; its `.xctestrun` is
   `Build/Products/PXE Studio_macosx27.0-arm64.xctestrun`. The Debug app product
   is an exact copy of `/Applications/PXE Studio.app`, not the source-built app.
   Both manifests were rehashed and matched September 7. If rebuilding the
   runner, preserve the source-built product separately and restage a verified
   installed copy before `test-without-building`. Never overwrite the installed app.
3. Fix/verify screenshot environment forwarding and run the incomplete 16-case
   appearance matrix: system/light/dark × minimum/default/large/fullscreen,
   then four system accessibility profiles. If splitting its test wrapper into
   separately selectable cases, keep every assertion and all required coverage;
   make the change auditable. Do not add blind activation retries or weaken the
   foreground guard. Diagnose repeatable focus loss.
4. Dynamically enumerate `ProductionLaunchUITests` methods. There were **22** at
   handover. Use fresh per-method XCResults or manageable serial groups, always
   `-parallel-testing-enabled NO`. Fullscreen already has one clean result;
   remaining methods and control-ledger rows still need reconciliation.
5. Suggested run order: onboarding/core/Settings; navigation/Network/inspector/
   Image Library; keyboard/focus; VoiceOver isolated last. Include the 50-
   transition layout test, disposable source Fast Add/Verify test and retained
   S37 regression requirements, not just route screenshots.
6. App-gated accessibility overrides exercise rendering but do not prove actual
   macOS preference changes or assistive-technology operation. Measure real
   VoiceOver/system behavior where supported and record exact tooling residuals.
   Do not manufacture account, physical client, Secure Boot or soak evidence.
7. Capture direct installed-app state and required truthful error/loading/empty/
   Online/Offline cases. For any Online work use the user's established order:
   **open installed app → wait for readiness → run Preflight → wait for result →
   Start Server → wait for actual Online → run client/image scripts**. Startup
   can take minutes. Preserve existing Windows unattended profile/ISO and the
   self-contained Build 95-compatible SMB path in the current package; no Bazzite
   detour. Stop normally and prove cleanup afterward.
8. Compare settings before/after each new lane. September 4 snapshots are
   reference only after a three-day gap: do not blindly import old defaults over
   newer user changes. Restore only test-owned mutations. Revalidate visible
   Quit, no app crash/hidden relaunch, clean listeners/ledgers and preserved runner.
9. Write `PASS11_RESULT`, reconciled control ledger, limitations/evidence index,
   exact candidate identity and a complete immutable evidence manifest. Close
   CP11 only on supported evidence. A product-byte repair requires a new candidate
   and affected CP10 requalification; harness-only repairs do not themselves
   invalidate installed Build 116.
10. Commit, normally integrate and push verified work; fetch/reconcile and verify
    local/fetched/remote identities. Do not force-push or bypass a policy rejection
    with another transport/tool. Finish with a concrete Pass 12 handover; do not
    start Pass 12 inside the Pass 11 task.

Useful inspection commands (replace result paths with the actual new run):

```sh
xcrun xcresulttool get test-results summary --path /absolute/result.xcresult
xcrun xcresulttool export attachments --path /absolute/result.xcresult --output-path /absolute/new-attachments
rg -n 'func test' Tests/PXEStudioUITests/ProductionLaunchUITests.swift
shasum -a 256 -c Docs/validation/PASS11_RESUME_EVIDENCE_2026-09-07.sha256
```

## Delivery boundary

This document completes the current chat's transfer preparation, not CP11.
The new task must actually execute the remaining work, keep the user updated
with real results/screenshots, and carry Pass 11 to an evidence-backed outcome.
