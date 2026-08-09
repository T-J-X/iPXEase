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

## Automated UI status

The UI test bundle compiled successfully, but the focused Xcode UI test could
not establish a test session in this environment:

- With signing disabled, the runner exited before bootstrapping.
- With normal local signing, the runner rejected the test bundle because the
  mapped test bundle and process had different Team IDs.

Therefore this ledger does not claim an automated UI-test pass. The test code
is present and compiled; an actual runner pass requires a consistent local
code-signing/test-host setup.

## Repository gates and stage audit

- The focused Release lifecycle suite passed after its two stale assertions
  were updated to the current PXEase product wording.
- The full `ARCHS=arm64 ./Scripts/check.sh` run exercised the large package
  suites, but its parallel Swift Testing stress run remained nondeterministic:
  one run exceeded the generous daemon invalidation timing ceiling, and a
  later run timed out waiting for the cancellation mount hook. The affected
  daemon and service suites pass in isolation. This is recorded as unresolved
  rather than converted into a pass.
- Local UI/build and package-level work for Stages 1–5 is covered above, but
  Stages 6–8 remain open: no retained VM PXE boot evidence, physical ASUS
  client evidence, signed distribution run, or fresh-clone release audit was
  performed in this checkpoint.
