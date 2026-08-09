# Settings sidebar toggle validation — 2026-08-09

## Scope

The Settings titlebar control now owns only the `StudioSettingsView`\'s
`NavigationSplitView` visibility binding. It no longer sends a global
`NSSplitViewController.toggleSidebar(_:)` responder-chain action. The focused
UI test covers all Settings sections, repeated hide/show cycles, reopening the
Settings window, and independence from the main workspace inspector toggle.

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

The direct manual interactions are the accepted evidence. A bulk automation
loop that attempted to exercise every tab in one accessibility transaction
was not used as evidence because its cached element indices were unreliable
during animation.

The follow-up live matrix exercised Application, General, Storage, Appearance,
Boot service, Network, Downloads, Recipe Packs, Security, Support, Updates,
Advanced, and About & Licences. Every destination retained one
`settings.toolbar.sidebar` button and passed a hide/show round trip. The
accessibility hierarchy remained a Settings standard window containing the
Settings `SidebarNavigationSplitView`, its one titlebar button, the optional
`settings.sidebar` list, and a single content scroll area. The main workspace
retained its own `SidebarNavigationSplitView` and `toolbar.inspector` control.

## Automated UI status

The UI test bundle compiled successfully, but the focused Xcode UI test could
not establish a test session in this environment:

- With signing disabled, the runner exited before bootstrapping.
- With normal local signing, the runner rejected the test bundle because the
  mapped test bundle and process had different Team IDs.
- A local-only self-signed identity experiment was also attempted. Xcode still
  reported the app, runner, and plug-in as ad-hoc signed with no Team ID; the
  direct `test-without-building` attempt then stalled immediately after app
  launch and was interrupted. No private key or signing artifact is part of
  the repository.

Therefore this ledger does not claim an automated UI-test pass. The test code
is present and compiled; an actual runner pass requires a consistent local
code-signing/test-host setup.

## Repository gates and stage audit

- The focused Release lifecycle suite passed after its two stale assertions
  were updated to the current PXEase product wording.
- The full `ARCHS=arm64 ./Scripts/check.sh` gate now passes. The repository
  script runs SwiftPM's full test matrix with `--no-parallel` because the
  toolchain's default Swift Testing scheduler overlapped timing-sensitive
  daemon/service fixtures even when SwiftPM reported parallel execution
  disabled. The serial run passed 583 tests across all package targets, then
  regenerated the Xcode project, built the arm64 Debug product, checked the
  production fixture, and completed the Q2 compatibility-workflow smoke
  validation.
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
- A fresh clone of the synchronized `master` at commit `61170fb` passed the
  same `DEVELOPER_DIR=... ARCHS=arm64 ./Scripts/check.sh` gate, including
  manifest validation, the serial SwiftPM matrix, Xcode project regeneration,
  arm64 Debug build, production fixture guard, and Q2 workflow smoke. This
  verifies the pushed tree independently of the original working copy.
- Current Q0/Q1/Q2 and physical evidence remains incomplete. A retained Q0
  workflow reached SeaBIOS/iPXE and OVMF/EFI plus Ubuntu ISO smoke under
  user-network emulation, but vmnet bridge setup failed with a privilege
  error, so this is not PXEase PXE data-plane acceptance. The phase-0 packet
  capture was denied by the host's BPF permission; no physical ASUS-client
  boot was proven. The Q2 matrix currently validates required workflow paths
  structurally only; no Windows track was executed end-to-end.
- Local UI/build and package-level work for Stages 1–5 is covered above, but
  Stages 6–8 remain open: no retained PXEase VM PXE boot, physical client
  evidence, or signed distribution run was performed in this checkpoint.
