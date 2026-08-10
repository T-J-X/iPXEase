# Settings sidebar toggle validation — 2026-08-09

## Scope

The Settings titlebar control is a custom SwiftUI `ToolbarItem` in the native
navigation placement. Its click is first routed through a local AppKit bridge
that captures only the Settings window's `NSSplitViewController` and calls its
animated `toggleSidebar(_:)`; the SwiftUI visibility binding is synchronized
without a second animation and remains a scoped fallback while the window is
being constructed. It never sends a global responder-chain action or draws a
negative-offset overlay into the window titlebar. AppKit therefore owns
traffic-light clearance and hit delivery. The focused UI test covers all
Settings sections, repeated hide/show cycles, reopening the Settings window,
and independence from the main workspace inspector toggle.

## Build evidence

- Direct Xcode 27 beta Debug build for `platform=macOS,arch=arm64`: passed.
- Direct Xcode 27 beta Debug `build-for-testing`: passed.
- Direct Xcode 27 beta Release build for arm64 with explicit
  `ARCHS=arm64 ONLY_ACTIVE_ARCH=YES EXCLUDED_ARCHS=x86_64`: passed.
- Debug and Release app executables, embedded `PXEStudioDaemon`, and embedded
  `PXEHTTPServer` each report `Mach-O 64-bit executable arm64`.
- `git diff --check`: passed.

The unqualified Release configuration was also attempted. Xcode 27 beta
tried to link an x86_64 slice against arm64-only Swift compatibility libraries
and failed; the explicit arm64 command above is the supported Apple-silicon
build used for this checkpoint.

## Current follow-up checkpoint

The current source checkpoint is `8e317d5` (`Persist bounded ISO partition
layout metadata`). The direct arm64 `Scripts/check.sh` gate passed with 19,
164, 365, and 77 serial SwiftPM test products (625 total), an arm64 Debug
build, the production-content fixture guard, and Q2 workflow smoke. The exact
log is `.build/validation/check-partition-layout-8e317d5-20260809.log`.
The matching explicit arm64-only Release build and production verifier passed
in `.build/validation/release-arm64-partition-layout-8e317d5-rerun-20260809.log`
and `.build/validation/release-arm64-partition-layout-8e317d5-verify-20260809.log`.

The follow-up adds a truthful Image Library path for Action Required or
unpublished media: `images.profileDraft` opens an editor for a disabled boot
profile draft. Firmware choices are limited to modes already validated by the
image, while kernel arguments and custom iPXE text are retained as disabled
draft configuration. The workflow cannot mutate ISO identity/digest/readiness,
enable a blocked profile, or bypass client-qualification policy. Its focused
ProfileMutationTests pass 7/7 in
`.build/validation/action-required-profile-draft-focused-20260809-rerun.log`;
adjacent image/inspector presentation tests pass 10/10 in
`.build/validation/action-required-profile-draft-ui-adjacent-20260809.log`.

The same checkpoint also persists a bounded GPT/MBR/Hybrid/Not detected header
fact for prepared media and shows it in Image Library. The PXEServiceKit
follow-up passed 365/365 in
`.build/validation/partition-layout-service-final-20260809.log`; this fact is
advisory and does not alter readiness, firmware support, Secure Boot, or
publication.

## Manual product evidence

Manual validation used the actual built Debug app and accessibility state, not
a mock view:

1. Settings exposed exactly one button with identifier
   `settings.toolbar.sidebar`, label `Hide Sidebar`, and value `Expanded`.
2. Clicking it changed that same button to `Show Sidebar` / `Collapsed` and
   removed the Settings sidebar list from the accessibility tree.
3. Clicking again restored `Hide Sidebar` / `Expanded` and the Settings list.
4. The collapsed state persisted when Settings was closed and reopened; the
   reopened control remained unique and correctly restored the sidebar.
5. The main workspace `toolbar.inspector` control independently changed only
   `workspace.inspector` between `Show Right Panel` / `Collapsed` and
   `Hide Right Panel` / `Expanded`; the main navigation sidebar was unchanged.
6. The rebuilt stable product at
   `.build/xcode-latest-debug/Build/Products/Debug/PXE Studio.app` placed the
   collapsed toolbar control beyond the traffic-light cluster and delivered
   both live clicks. The retained collapsed capture is
   `.build/validation/settings-native-toolbar-collapsed-20260809.jpeg`.

The direct manual interactions and the final focused automated run below are
the accepted evidence. Element indices were reacquired after every animation;
no cached accessibility index is treated as proof across a state transition.

The follow-up live matrix exercised Application, General, Storage, Appearance,
Boot service, Network, Downloads, Recipe Packs, Security, Support, Updates,
Advanced, and About & Licences. Every destination retained one
`settings.toolbar.sidebar` button and passed a hide/show round trip. The
accessibility hierarchy remained a Settings standard window containing the
Settings `SidebarNavigationSplitView`, its one titlebar button, the optional
`settings.sidebar` list, and a single content scroll area. The main workspace
retained its own `SidebarNavigationSplitView` and `toolbar.inspector` control.

The matrix was manually exercised under the host's accessible light variant
with Increase Contrast, Reduce Transparency, and Reduce Motion selected. This
records the operator exercise and retained screenshots, not retained
system-settings state output. The host was manually restored to its original
dark appearance with those accessibility options off after the run. Retained
local captures are:

- `.build/ui-audit-20260809/live-control-room-20260809.png` — dark default;
- `.build/ui-audit-20260809/live-control-room-light-20260809.png` — light;
- `.build/ui-audit-20260809/live-control-room-light-all-accessibility-20260809.png`
  and `.build/ui-audit-20260809/live-control-room-dark-all-accessibility-20260809.png`;
- `.build/ui-audit-20260809/live-settings-general-20260809.png` — Settings
  compact capture.

The retained live screen capture is 1235 × 768 and the compact Settings
capture is 900 × 608. Exact 900 × 620 and 1420 × 880 desktop frames were not
captured and accepted in this live pass, so those exact frame-size checks
remain open; the UI test source separately exercises those sizes where the
runner can set them.

## Automated UI status

The UI test bundle compiled successfully. Earlier focused-run attempts exposed
runner-infrastructure failures rather than product assertion failures:

- With signing disabled, the runner exited before bootstrapping.
- With normal local signing, the runner rejected the test bundle because the
  mapped test bundle and process had different Team IDs.
- A local-only self-signed identity experiment was also attempted. Xcode still
  reported the app, runner, and plug-in as ad-hoc signed with no Team ID; the
  direct `test-without-building` attempt then stalled immediately after app
  launch and was interrupted. No private key or signing artifact is part of
  the repository.

The final isolated arm64 run used the embedded app topology, cleared Xcode's
inherited dynamic-library overrides, and completed successfully. The retained
`.build/validation/settings-isolated-focused-pass5.xcresult` summary reports:

- macOS 27.0 on arm64;
- `testSettingsUsesOneNativeSidebarToggleInTheNavigationPane` passed;
- 1 test passed, 0 failed, and 0 skipped; and
- 247.816 seconds of test execution.

The corresponding
`.build/validation/settings-isolated-focused-pass5.log` ends with
`** TEST EXECUTE SUCCEEDED **`. This ledger therefore accepts the focused
automated regression pass; the earlier failures remain recorded as runner
diagnostics, not as the final test result.

The final current-tree direct Xcode 27 arm64 run is retained as
`.build/validation/settings-toolbar-native-final-20260809.xcresult` with its
matching `.log`. It passed 1 test with 0 failures or skips in 234.581 seconds
and ends with `** TEST SUCCEEDED **`. It exercised every Settings destination,
asserted one `settings.toolbar.sidebar` control after every tab change, clicked
Hide and Show on every destination, closed and reopened Settings, repeated the
round trip, enforced a 96-point titlebar traffic-light exclusion band, and
proved that the main sidebar and right inspector remained independent.

Two immediately preceding current-tree attempts are retained as diagnostics,
not passes. Both reached the product and failed only on overlay-era geometry
assertions (a 36-point outer accessibility height and a 12-point relationship
to the sidebar content frame). A native toolbar item correctly reports the
toolbar row as its outer accessibility frame and is not laid out inside the
sidebar content frame; the final test asserts the visible-control width,
bounded native-toolbar height, exclusion band, singleton state, and functional
round trips instead.

The current-tree native-bridge rerun is retained as
`.build/validation/settings-native-batch-focused-pass-20260809.xcresult` with
its matching `.log`. It passed 1/1 on macOS 27 arm64 in 240.266 seconds after
the explicit Settings split-controller bridge was restored. This run also
exercised the persisted main-inspector state without assuming a clean
preferences payload, so the Settings result is independent of the host's
previous inspector choice.

## 2026-08-10 current-tip rerun

The exact current-tip source rerun is retained as
`.build/validation/settings-current-tip-dbf592b.xcresult` with the matching
`.build/validation/settings-current-tip-dbf592b.log`. Direct Xcode 27 Debug
`xcodebuild test` on macOS 27 arm64 passed
`testSettingsUsesOneNativeSidebarToggleInTheNavigationPane` 1/1 in 250.551
seconds, with 0 failures and 0 skips. The result bundle reports arm64
MacBook Pro/macOS 27 and no runtime warnings. The log ends with
`** TEST SUCCEEDED **`.

This run again covered all Settings tabs, repeated hide/show transitions,
close/reopen persistence, singleton label/count checks, and isolation from the
main inspector and navigation sidebar. It supersedes the older retained pass
as the newest focused arm64 Debug evidence; no product UI assertion failed.

## Repository gates and stage audit

- The focused Release lifecycle suite passed after its two stale assertions
  were updated to the current PXEase product wording.
- The full direct-Xcode-27 `ARCHS=arm64 ./Scripts/check.sh` gate passed for the
  original integration. The repository
  script runs SwiftPM's full test matrix with `--no-parallel` because the
  toolchain's default Swift Testing scheduler overlapped timing-sensitive
  daemon/service fixtures even when SwiftPM reported parallel execution
  disabled. All four package test products passed; the retained log reports
  passing summaries of 18, 151, 351, and 75 tests. The gate then regenerated
  the Xcode project, built the arm64 Debug product, checked the production
  fixture, and completed the Q2 compatibility-workflow smoke validation. The
  earlier retained log is
  `.build/validation/check-arm64-ubuntu-q0q1-final.log`.
- The explicit arm64 Release artifact check also passes for the app,
  `PXEStudioDaemon`, and `PXEHTTPServer`. The unqualified Release invocation
  remains unsupported on this Xcode beta because it selects x86_64 against
  arm64-only Swift compatibility libraries.
- The unsigned local archive workflow passed on a clean retry with
  `ARCHS=arm64`; its production-content guard passed and it produced an
  arm64 archive plus app bundle. The installer entrypoint correctly failed
  closed before packaging when no 10-character release Team ID was supplied;
  Developer ID signing and notarization remain intentionally unverified.
- The retained exact Windows 11 LTSC media test passed after fixing the
  disk-image association parser to ignore unrelated global `hdiutil`
  attachments while still rejecting ambiguity for the requested ISO. The
  test verified Ready metadata, extracted boot assets, catalog reopen, and
  detached cleanup. A regression test covers an unrelated ambiguous system
  attachment.
- A no-hardlink fresh clone of the synchronized `master` at final checkpoint
  `f7122e3a582a04dbe3c17a9dea131c343923b18d` passed the same direct-Xcode-27
  `DEVELOPER_DIR=... ARCHS=arm64 ./Scripts/check.sh` gate. The retained
  `.build/validation/check-arm64-fresh-f7122e3.log` records passing summaries
  of 18 tests in 3 suites, 150 in 26, 350 in 24, and 74 in 16, followed by
  Xcode project regeneration, an arm64 Debug `** BUILD SUCCEEDED **`, the
  production fixture guard, and Q2 compatibility-workflow smoke validation.
  The clone was clean and resolved exactly to the hash above. This verifies
  the pushed final checkpoint independently of the original working copy;
  Q2 workflow smoke remains structural validation and is not VM or physical
  boot acceptance.
- Current Q0/Q1/Q2 and physical evidence remains incomplete. A retained Q0
  workflow reached SeaBIOS/iPXE and OVMF/EFI plus Ubuntu ISO smoke under
  user-network emulation, but vmnet bridge setup failed with a privilege
  error, so this is not PXEase PXE data-plane acceptance. The phase-0 packet
  capture was denied by the host's BPF permission; no physical ASUS-client
  boot was proven. The Q2 matrix currently validates required workflow paths
  structurally only; no Windows track was executed end-to-end.
- The local Stage 1 Settings/build checkpoint and the live Settings/accessibility
  matrix are covered above. Stages 2–5 remain open and partial: this record
  does not close the exact requested desktop frame-size matrix, the complete
  correctness/security audit, the complete ISO-library/download workflows, or
  the client boot and automation contracts.
  Stages 6–8 also remain open: no retained PXEase VM PXE boot, physical client
  evidence, or signed distribution run was performed in this checkpoint.

### Local helper follow-up (working-tree verification)

After the fresh-clone checkpoint, the private local-helper lane was rebuilt and
verified in the current working tree. The focused direct-Xcode-27 arm64 run
passed 9/9 tests across `XPCPeerIdentityTests`, `ServiceIdentityTests`, and
`LocalHelperPackagingTests`; its retained result is
`.build/validation/identity-final-focused-20260809-v2/Logs/Test/Test-PXE Studio-2026.08.09_13-02-28-+0100.xcresult`.
The canonical arm64 gate also passed with SwiftPM summaries of 19, 151, 356,
and 75 tests, an arm64 Debug `** BUILD SUCCEEDED **`, the production fixture
guard, and Q2 workflow smoke; the retained log is
`.build/validation/check-final-local-helper-20260809.log`. This gate covers the
local-helper commit currently at `8a4667a`; a future fresh-clone run should
still be repeated if this checkpoint is amended.

The subsequent readiness clarification is retained in
`.build/validation/check-final-notarization-readiness-20260809.log`. The
updated direct-Xcode-27 arm64 gate passed 19, 152, 358, and 75 tests, rebuilt
the Debug product, re-ran the production fixture guard, and completed the
structural Q2 workflow smoke. It also covers the exact embedded-daemon
projection that permits an explicit registration retry only for a structurally
valid bundle; it does not convert the private ad-hoc package into a notarized,
helper-capable product.

## Focused rerun note

A later focused rerun on 2026-08-09 was interrupted by the Codex desktop window
appearing over the test session while the test was changing Settings sections;
XCTest timed out waiting for the expected collapsed value. The retained
accepted result remains `.build/validation/settings-toolbar-native-final-20260809.xcresult`,
which passed the complete Settings round-trip and isolation assertions. The
interrupted rerun is treated as runner/display interference, not as new
product evidence, and no exact-frame matrix claim is added.

## Fresh-clone recheck after XPC lifecycle fix

After the lifecycle fix was pushed, a new clone from `origin/master` was
created at commit `bfb2cec2f8483856446fbdcccd87096bad481709` and checked with:

```text
env DEVELOPER_DIR=/Applications/Xcode-27-beta-3.app/Contents/Developer \
  ARCHS=arm64 ./Scripts/check.sh
```

The retained log is
`.build/validation/fresh-clone-xpc-fix-20260809/check3.log` in the validation
clone. It records 19, 153, 360, and 75 tests passing across the four SwiftPM
products, an arm64 Xcode `** BUILD SUCCEEDED **`, the production fixture guard,
the Q2 structural smoke, and the final line:
`All manifest, SwiftPM, and Xcode checks passed (validated architectures: arm64).`
The clone resolved from GitHub to the same commit as the canonical branch;
the validation log files are untracked artifacts created inside that clone
after checkout and are not product source changes.

A later all-method production UI class attempt was not accepted as a matrix
result: external Installer/Finder/Notification Center windows polluted the
desktop, and subsequent direct Xcode invocations were terminated by the host
test transport (signal 143). No new PXEase crash report was produced. The
retained focused Settings pass above remains the product UI evidence; exact
frame-size and full appearance/accessibility matrix claims remain open.

The canonical `master` HEAD was then re-cloned at
`b0db2b028d4228b8f968f29129d2718c273eed2b` and rerun independently. Its log is
`.build/validation/fresh-clone-final-b0db-20260809/check.log` in the validation
clone. That run passed the same 19, 153, 360, and 75 SwiftPM test products,
the arm64 Xcode build and production fixture guard, Q2 structural smoke, and
ended with `All manifest, SwiftPM, and Xcode checks passed (validated
architectures: arm64).`

## Post-checkpoint metadata/import slice

The reviewed metadata/import and immutable Active-menu slice was committed and
pushed at `c468f680f4c26465a9342e62cf9dbfaffbbd25ad` (`master`, synchronized
with `origin/master`). Its final canonical log is
`.build/validation/check-metadata-active-import-final-20260809.log`: 19, 160,
363, and 76 serial SwiftPM suites (618 tests total), arm64 Debug build,
production-content guard, and Q2 workflow smoke all passed. Focused Active-menu,
batch-import, and mounted Windows metadata tests also passed (4/4 and 1/1 in
the final focused log). The explicit arm64-only Release build passed in
`.build/validation/metadata-active-import-release-arm64-20260809.log`; the
unqualified Release invocation is retained as a known Xcode 27 beta failure
when it selects an x86_64 link against arm64-only Swift compatibility
libraries. No Q0/Q1/Q2, physical PXE, Secure Boot, unattended-install, or
signed-distribution claim is added by this local slice.

## Fresh-clone gate after package preflight

The pushed `master` at `e67373b646c469a44c6cc2fc343872a61b8c3235` was cloned
from GitHub into a new validation checkout and rerun with the handoff’s direct
Xcode command. The retained log is
`.build/validation/fresh-clone-e67373b-20260809.pmP8lw/check.log`. It records
serial SwiftPM summaries of 19, 160, 363, and 76 tests (618 total), an arm64
Debug `** BUILD SUCCEEDED **`, the production fixture guard, Q2 workflow smoke,
and `All manifest, SwiftPM, and Xcode checks passed (validated architectures:
arm64).` The external clone resolved to the same hash; no dirty-tree or
source divergence was introduced. Q2 remains structural smoke only.

## Final canonical gate after helper lifecycle slice

The current pushed `master` checkpoint is
`c24a564e4f6a19ffc05e05c60f55dceed309b020`. The direct Xcode 27 arm64
`ARCHS=arm64 ./Scripts/check.sh` gate was rerun against this tree and passed:
19, 160, 363, and 76 SwiftPM tests (618 total), arm64 Debug build,
production-content fixture guard, Q2 workflow smoke, and the final line
`All manifest, SwiftPM, and Xcode checks passed (validated architectures:
arm64).` The plan/status-only follow-up commit does not turn any Q0/Q1/Q2,
physical, unattended-install, helper-install, or signed-distribution boundary
into a pass.

## Current metadata/import follow-up

The current `master` checkpoint is `30f0b42`. Its direct Xcode 27 arm64
`ARCHS=arm64 ./Scripts/check.sh` run is retained at
`.build/validation/check-windows-metadata-20260809.log` and passed 19, 160,
363, and 77 serial SwiftPM tests (619 total), the arm64 Debug build, production
fixture guard, and Q2 workflow smoke. The follow-up adds only bounded,
authoritative Windows media presentation metadata (build, servicing build,
language, editions) and legacy-safe DTO decoding; it does not claim the open
GPT/MBR, driver, Secure Boot, unattended, physical PXE, or signed-helper
gates.

## Latest iVentoy-plan alignment gate

The source/test checkpoint is `b2e0d71`. Its direct Xcode 27 arm64
`ARCHS=arm64 ./Scripts/check.sh` gate passed 19, 162, 364, and 77 test
products (622 total), the arm64 Debug build, production-content fixture guard,
and Q2 workflow smoke. The exact retained log is
`.build/validation/check-recipe-browser-b2e0d71-20260809.log`. Focused arm64
tests passed 10/10 for mounted CachyOS classification in
`.build/validation/cachyos-classification-focused-20260809-final.log` and 7/7
for multi-ISO/drop selection in
`.build/validation/batch-drop-import-focused-20260809.log`; the existing 3/3
pure Windows menu projection gate remains retained separately.
The same source also passed the explicit arm64 Release build and production
fixture verifier in `.build/validation/release-arm64-recipe-browser-b2e0d71-20260809.log`.
The Settings recipe browser exposes all bundled recipes, including
detection-only CachyOS, while unsigned in-app authoring remains intentionally
blocked.
The Image Library search field is now bounded in the content header, so its
expansion cannot cover the workspace right-panel dock.
This is a local integration gate only: Q0/Q1/Q2 guest outcomes, physical PXE,
Secure Boot, unattended-install adapters, and signed helper distribution
remain open.

## Wide content/header dock follow-up

The wide Image Library header now reserves a trailing dock band instead of
putting invisible padding on the search control itself. This preserves the
search capsule's true accessibility/hit frame while keeping it clear of the
overlay toolbar dock. The pure `InspectorPresentationTests` policy coverage
passes for both compact (zero reservation) and wide (420-point reservation)
workspaces. The production UI test source checks the non-intersection at
1420 × 880; its build-for-testing compilation passed, but no new live UI
runner result is claimed because the beta runner's prior follow-up was
interrupted. The final arm64 gate and Release evidence are recorded in
`.build/validation/check-search-dock-final-20260809.log`,
`.build/validation/release-arm64-search-dock-20260809.log`, and
`.build/validation/release-arm64-search-dock-verify-20260809.log`.

A no-hardlink depth-one fresh clone of the synchronized `master` at exact
`b1dee188a0315e273267a24e9a0894e202ab25a8` reran the same direct Xcode 27
arm64 `ARCHS=arm64 ./Scripts/check.sh` command successfully. Its four test
products passed 19/162/364/77 (622 total), followed by the arm64 Debug build,
production fixture guard, and Q2 workflow smoke. The live clone log was
`/tmp/pxease-fresh-b1dee18.pi6PsZ/fresh-check.log`; this is independent
checkout verification, not new guest or physical PXE evidence.

## Current package and Stage 4/5 follow-up

The synchronized source checkpoint is `30368720801478b26178bcf370cf5ba08a023180`.
The arm64 Release local-helper package-16 preflight was built from that exact
tree at
`.build/validation/local-helper-current-20260809-package16/PXEStudio-local-helper-0.1.0-16-20260809T193552Z.pkg`.
Its visible app metadata is `PXEase`; the protected pair is
`dev.pxestudio.app` plus `dev.pxestudio.daemon` with exact per-build CDHashes.
The package was subsequently installed with administrator authorization. This
is still an unsigned private helper lane: no Developer ID, notarization,
SMAppService approval, or physical PXE qualification is claimed.

The focused Stage 4/5 suites passed from the same source:

- `BootPublicationTests`: 22/22, including Ubuntu/Windows qualification
  filtering, zero-capacity empty replacement, route revocation, and atomic
  Active-menu reads.
- `LibrarySourceTests`: 13/13, including multiple-source ordering, recursive
  scan reconciliation, changed/missing rows, stale bookmarks, cancellation,
  and stale-revision rejection.
- `CapabilityClaimPresentationTests`: 3/3.
- `ProfileMutationTests`: 8/8.

The bounded Q0 readiness rerun is retained at
`/Users/terry/Documents/PXE-Evidence/2026-08-09/q0-vm-readiness-20260809T194258Z`.
QEMU 11 and OVMF were present; vmnet bridging was not authorized, the user-net
firmware probes timed out at their bounded windows, and the configured Ubuntu
ISO path was absent so ISO smoke was skipped. This is readiness evidence only,
not Q0/Q1/Q2 or guest-install evidence.

## Current-tree focused rerun

After the dnsmasq lease-directory checkpoint, the direct Xcode 27 arm64 Debug
run from source tip `b4adeb8` reran
`testSettingsUsesOneNativeSidebarToggleInTheNavigationPane` and passed 1/1 in
241.978 seconds. It completed every Settings destination, repeated hide/show
round trips, close/reopen, and independent main-inspector checks. The retained
log is `.build/validation/settings-current-b4adeb8.log`; the result bundle is
`.build/xcode-settings-final-current/Logs/Test/`. This refreshes only the
focused Settings evidence; the exact-size and full accessibility UI matrix
remain open.
