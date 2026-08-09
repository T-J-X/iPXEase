# PXEase Master Handoff — 2026-08-09

This is the authoritative restart document for the next Codex task. Read it before editing. The previous goal is paused, not complete. The repository contains a large, intentional, uncommitted integration tree and must be continued in place without discarding or flattening useful work.

## 1. Mission

Finish PXEase as a polished, Apple-silicon-first native macOS PXE control room that can safely catalog and prepare ISO media, explicitly start a ProxyDHCP/TFTP/HTTP service stack, present a reliable IPv4 PXE menu to physical and virtual clients, and launch supported Linux and Windows installer/live flows in either interactive or automated mode.

Completion is evidence-based. Passing unit tests, attractive screenshots, scaffolding, or a generated menu do not by themselves finish the project. Do not call PXEase an iVentoy replacement until the declared real boot gates pass end-to-end.

The user is currently using the app privately and will host it on GitHub. App Store distribution, Apple Developer signing, notarization, and public release are not required for the present milestone. A Homebrew/local installer path is acceptable. Preserve release-quality architecture so signing can be added later.

## 2. Exact repository state

- Workspace: `/Users/terry/Documents/PXE`
- Branch: `master`
- Current HEAD and `origin/master`: synchronized; run `git rev-parse HEAD`
  and `git ls-remote origin refs/heads/master` for the exact current hash.
- Last committed slice: this handoff alignment and the arm64 release/provider
  evidence immediately preceding it.
- Previous important commits:
  - `a85f953 Record current arm64 release build`
  - `330c2e7 Add verified older Ubuntu download artifact`
  - `62585d2 Fix macOS 27 navigation stability`
  - `c9eaf63 Fix macOS 27 hybrid ISO inspection`
  - `bed2e69 Harden disk image mounting and validation`
  - `42eb444 Prepare referenced images for PXE`
- Current working tree: clean at the checkpoint above; the reviewed integration and the older Ubuntu provider slice are committed and pushed. New edits must still preserve user work and be checkpointed semantically.
- Do not reset, checkout, clean, or overwrite the working tree. Existing changes belong to the user.
- Before editing, capture `git status --short`, `git diff --check`, and `git diff --stat`; if a new dirty integration appears, keep a patch backup outside the repo or under `.build/validation/`.

## 3. Immediate blocker — fix this first

The Settings sidebar now exposes only one custom control in the correct upper-left titlebar/navigation-column position, but the control is reported as not reliably toggling the Settings sidebar.

Relevant file:

- `Sources/PXEStudioApp/StudioNativeSettingsView.swift`

Historical design at handoff creation:

- `NavigationSplitView(columnVisibility: $columnVisibility)` owns the Settings sidebar.
- The visible control is `settings.toolbar.sidebar`.
- The automatic SwiftUI `navigationSplitView.toggleSidebar` toolbar item is removed by `StudioSettingsToolbarConfigurationView` to prevent the small centered duplicate that reappeared after changing Settings tabs.
- The visible button used an ambiguous `NSApp.sendAction` responder-chain call and a binding fallback.

Current checkpoint status:

- The responder-chain action has been replaced by the Settings-local
  `StudioSettingsSidebarAction` bridge, which captures the Settings window's
  actual `NSSplitViewController` and calls its native animated toggle. The
  binding remains only as a bounded fallback when the controller is not yet
  attached.
- The retained focused arm64 Debug result
  `.build/validation/settings-isolated-focused-pass5.xcresult` proves one
  Settings control, hide/show, tab churn, and reopen behavior. The later host
  runner stall is not counted as a product pass.

Likely failure mode:

- Responder-chain routing with `to: nil` is not deterministic when both the main PXEase window and Settings window exist. It may report success while targeting the wrong split controller or while failing to synchronize the Settings `columnVisibility` binding.

Required fix:

1. Keep exactly one visible Settings toggle. Never restore the small centered duplicate.
2. Target the Settings window's actual `NSSplitViewController` explicitly, or use one binding-owned SwiftUI action whose animation and state synchronization are proven. Do not send a global responder action to an ambiguous target.
3. The same control must hide and show the Settings sidebar, change its accessibility label/value between Hide/Expanded and Show/Collapsed, and retain the native horizontal slide motion.
4. It must keep working after selecting every Settings section, after repeated hide/show cycles, and after reopening Settings.
5. It must not change the main PXEase sidebar or right inspector.
6. Preserve the control's alignment with the macOS traffic lights and its 36 × 36 Liquid Glass appearance.

Suggested robust approach:

- Extend the existing localized `NSViewRepresentable` bridge so it captures the `NSSplitViewController` that belongs to the Settings window and exposes a narrowly scoped toggle closure/command back to SwiftUI. Do not search all application windows or use the global responder chain.
- Alternatively, remove the AppKit action entirely and mutate the bound `NavigationSplitViewVisibility` inside `withAnimation`, but only keep this if live validation proves native-equivalent motion and correct state after tab changes.
- Avoid private API. The existing toolbar-item identifier inspection is already a fragile containment measure; isolate it and cover it with UI regression tests.

Acceptance test for the blocker:

- Launch the actual Debug product.
- Open Settings from `sidebar.settings`.
- Assert exactly one button whose label is Hide Sidebar or Show Sidebar inside `com_apple_SwiftUI_Settings_window`.
- Click Hide → sidebar list disappears and value becomes Collapsed.
- Click Show → sidebar list returns and value becomes Expanded.
- Visit General, Storage, Appearance, Network, Downloads, Recipe Packs, Security, Updates, Advanced, and About & Licences; after every selection assert count == 1 and exercise hide/show at least once.
- Close/reopen Settings and repeat.
- Verify the main window's `toolbar.inspector` still controls only the right panel.

## 4. Product and design decisions that are already settled

Do not restart visual ideation. Refine only when evidence finds a defect.

- Product name: **PXEase**.
- Author identity in About: GitHub `T-J-X`, creation year 2026.
- Platform: native SwiftUI/AppKit, Apple-silicon-first, macOS 27-ready, deployment compatibility currently retained where the project defines it.
- Visual language: professional dark navy/OLED workspace, restrained frosted material, native Liquid Glass controls, Tiffany hover `#3DB5FF`, selected/active blue `#1672F9` (or accessible fill where white contrast requires it), healthy/running green only for confirmed healthy state.
- App icon direction: dark P/network/ISO mark with three blue breakout nodes. The selected current master is already integrated into the app icon set. Do not resume logo generation in this completion task unless there is a concrete export defect.
- Main sidebar: centered large app mark, PXEase name and version, fixed full-width hover/selected geometry, blue hover and active treatment, no resize-on-hover glitch.
- Main upper-right dock: right-panel toggle, History, Start/Stop Server, and Network-only Run Checks. The first toggle controls the right panel; it must never hide the left sidebar.
- Page headers: large Apple-style heading hierarchy with sleek monochrome/white symbols in glass tiles, centered content where appropriate, equal outer padding.
- Settings: native close-only window policy is acceptable; no duplicate custom traffic lights.
- Network screen: wide two-column primary + right rail and a compact stacked layout; the global inspector must not create a competing fourth Network column.
- ISO cards: rounded contents must clip to the same rounded card shape; no square gradient/background may bleed outside. Unknown/referenced ISO metadata must display truthful filename/pending/unavailable copy rather than invented OS claims or blank placeholders.
- First setup may add one or more ISO folders, but folder management must also exist later in Settings and the normal Image Library UI. Setup must not be the only path.
- Downloads must support current and older ISO sources plus configurable/direct links, with trust and metadata kept truthful.

## 5. Work already present in the current checkpoint

The next task must audit and preserve these integrated changes rather than
reimplementing them:

- PXEase product rename across product code, bundle strings, installer/build scripts, preferences migration, menu copy, and tests.
- New `Sources/PXEStudioApp/PXEaseApp.swift` and `StudioMenuBarView.swift`.
- Modern menu-bar extra and time/freshness-aware shell status projection to prevent false-green stale state.
- macOS 27 navigation crash stabilization from committed work plus additional compact/wide layout guards.
- Reworked main sidebar brand, hover, selection, accessibility, and stability tests.
- Modern page headers and frosted/navy design-system components.
- Reworked Network & Services wide/compact dependency presentation and right rail.
- App toolbar dock and server/check controls.
- Settings navigation/sidebar work described above.
- About identity/logo/version/GitHub/year presentation.
- ISO image presentation fallbacks, card clipping, metadata projections, and search/test changes.
- Linux hybrid ISO and Windows UDF mounting hardening from prior committed slices, plus current small follow-up changes.
- Library taxonomy inline failure behavior and tests.
- Large focused UI contract additions in `ProductionLaunchUITests.swift`.

Do not assume every dirty change is correct merely because it exists. Review it as one integration, fix only verified defects, then commit coherent slices.

## 6. Eight-stage completion plan

Stage 1 is checkpointed at the current commit: the Settings control uses the
scoped native bridge, the focused arm64 Debug evidence is retained, the
canonical arm64 gate has passed, and the tree is clean. The remaining items
below are the continuing Stage 2–8 audit, not an assertion that the project is
complete.

### Stage 1 — Stabilize and checkpoint the current tree

- Back up the diff.
- Fix the Settings toggle blocker above.
- Remove only obvious dead/no-op code identified by the completed review (for example unused Network traffic projection/index parameters and no-op sidebar scale properties) when behavior remains unchanged.
- Fix `ProductionLaunchUITests` so it does not reference app-only `StudioSpacing` from the UI-test target; use a local test constant.
- Run `git diff --check`.
- Build Debug and build-for-testing with the direct Xcode 27 binary.
- Run focused unit/UI tests and capture xcresults/screenshots.
- Commit the integration in semantic slices. Push only after all included slices pass their declared gates.

### Stage 2 — Seal the macOS 27 UI pass

- Exercise every destination at 900 × 620 and 1420 × 880, light/dark, Reduce Transparency, Increase Contrast, and Reduce Motion.
- Verify no header/dock/sidebar/rail/inspector overlap and no AppKit constraint-loop crash.
- Verify sidebar rows keep identical geometry between hover and selected states.
- Verify Network rail hide/show, main right-panel ownership, Settings sidebar hide/show, and Settings tab changes.
- Remove genuine same-surface duplicate actions; keep menu/shortcut/context-menu alternate access when it is a legitimate macOS pattern.
- Verify ISO cards with empty, referenced, managed Linux, and Windows media states.
- Record accepted screenshots and an accessibility hierarchy in `Docs/validation/`.
- Freeze the UI unless a later functional test exposes a real defect.

### Stage 3 — Core correctness, security, and cleanup

- Run the full unit suite and canonical `Scripts/check.sh` with arm64.
- Re-audit durable cleanup for disk-image mounts, cancellation, crash recovery, SMB sessions, and helper lifecycle.
- Ensure no stale status can render healthy/green anywhere.
- Verify no unsafe path, symlink, mount, or descriptor regression in referenced-image preparation.
- Resolve all compiler warnings and actual SDK deprecations that have a deployment-compatible replacement. Do not add dependencies just to silence tool noise.
- Confirm Debug and Release app/helper/http-server binaries are arm64; retain universal release support only where current release policy requires it.

### Stage 4 — Complete ISO library and download workflows

- Folder management: add/remove/reorder multiple watched ISO folders from Image Library and Settings, not only onboarding.
- Keep managed-copy versus referenced-only ownership explicit.
- Pull and persist trustworthy metadata after managed inspection; show truthful pending/unavailable fallback before inspection.
- Support Linux and Windows metadata without relying on filenames for readiness.
- Complete current/older download catalogs and configurable direct URLs with checksum/signature provenance where available.
- Validate cancellation, retries, resume, storage errors, duplicate content, stale bookmarks, moved folders, and offline behavior.
- Ensure cards remain clipped and visually complete for every state.

### Stage 5 — Complete client boot UX and automation contracts

- Client chooses IPv4 PXE and sees all eligible, Ready images, grouped and searchable as appropriate.
- Linux and Windows entries must reach their declared kernel/initrd/wimboot/install path.
- Every supported profile exposes Interactive or Automated mode only when its automation contract is actually complete.
- Linux automation: verified kernel arguments, seed/kickstart/autoinstall assets, secrets handling, and unattended failure recovery.
- Windows automation: wimboot/WinPE/SMB source flow, unattend injection, edition/architecture constraints, and explicit cleanup.
- Never advertise an automated mode backed only by a placeholder profile.

### Stage 6 — Q0/Q1/Q2 evidence gates

- Q0: prove firmware-to-iPXE/menu data plane in the declared VM paths, including BIOS and UEFI where supported. Usernet smoke is not final acceptance.
- Q1: boot representative retained Linux images to their declared installer/live entrypoint.
- Q2: boot representative Windows media through wimboot/WinPE to installer source access.
- Physical gate: on the user's ASUS/client laptop, IPv4 PXE discovers PXEase, lists eligible images, and launches selected interactive/automated paths.
- Save commands, hashes, network topology, screenshots/logs, and cleanup state. Distinguish simulations from physical evidence.

### Stage 7 — Local distribution and operations

- Produce a reproducible local/Homebrew-friendly build/install/uninstall flow that installs the GUI and privileged helper safely.
- Verify fresh install, upgrade, helper repair/removal, uninstall retention choices, and rollback.
- Keep listeners off until explicit Start.
- Document router/ProxyDHCP prerequisites and supported wired-network topology.
- App Store/notarized distribution remains deferred unless the user later requests it.

### Stage 8 — Release-candidate audit and honest finish

- Fresh clone/build/test on the supported toolchain.
- Full functional, accessibility, performance, security, packaging, and documentation audit.
- No dirty tree, no ignored validation target, no stale product name, no product-visible development-tool strings.
- Commit and push all accepted work.
- Update README, architecture/security docs, validation ledgers, supported-image matrix, known limitations, and release notes.
- Declare completion only when all locally achievable gates pass and every external/physical gate has retained evidence. If a gate is blocked, state the exact blocker and do not convert it into a pass.

## 7. Test and build commands

The installed Xcode 27 beta has an `/usr/bin/xcrun` arm64e mismatch in some shells. Prefer the direct binary:

```sh
export DEVELOPER_DIR=/Applications/Xcode-27-beta-3.app/Contents/Developer
XCODEBUILD="$DEVELOPER_DIR/usr/bin/xcodebuild"

"$XCODEBUILD" -project PXEStudio.xcodeproj -scheme "PXE Studio" \
  -configuration Debug -destination 'platform=macOS,arch=arm64' build

"$XCODEBUILD" -project PXEStudio.xcodeproj -scheme "PXE Studio" \
  -configuration Debug -destination 'platform=macOS,arch=arm64' build-for-testing

"$XCODEBUILD" -project PXEStudio.xcodeproj -scheme "PXE Studio" \
  -configuration Release -destination 'platform=macOS,arch=arm64' build

ARCHS=arm64 ./Scripts/check.sh
git diff --check
```

Focused Settings UI test:

```sh
"$XCODEBUILD" test \
  -project PXEStudio.xcodeproj \
  -scheme "PXE Studio" \
  -destination 'platform=macOS,arch=arm64' \
  -only-testing:'PXEStudioUITests/ProductionLaunchUITests/testSettingsUsesOneNativeSidebarToggleInTheNavigationPane'
```

If Xcode's generated UI-test runner has a Team-ID/library-validation failure, record that infrastructure failure precisely. Do not claim the product assertion passed. Manual Computer Use can supplement but not replace a runnable regression test.

## 8. Git and evidence policy

- Preserve unrelated/user changes.
- Use `apply_patch` for source edits.
- Never use destructive reset/checkout/clean commands.
- Commit coherent semantic slices; do not leave thousands of reviewed lines uncommitted once gates pass.
- Push accepted commits to the existing remote as authorized.
- Store validation evidence under `Docs/validation/`; large transient build artifacts remain under `.build/` and should not be committed unless the repository policy explicitly requires them.
- Use exact hashes for retained ISO evidence and avoid publishing private local paths or secrets.

## 9. New-task goal text

Create the following goal at the start of the new task:

> Continue PXEase from the exact working tree and authoritative handoff at `Docs/PXEASE_MASTER_HANDOFF_2026-08-09.md`. First make the single Settings titlebar sidebar control reliably toggle only the Settings NavigationSplitView in both directions with native slide motion and no duplicate after any tab change; prove it with focused UI coverage and a real arm64 Debug run. Then checkpoint and commit the entire reviewed integration safely, and execute Stages 2–8 of the handoff through every locally achievable UI, ISO-library, download, security, PXE boot, installer/automation, physical-evidence, packaging, and documentation gate. Preserve truthful production behavior and existing user work; do not claim completion from scaffolding, tests alone, screenshots alone, or simulated boot evidence.

## 10. First 30 minutes in the new task

1. Read this document and the repository's current master plan/security/architecture files.
2. Capture status/diff/HEAD and create a patch backup.
3. Reproduce the Settings toggle failure in the actual Debug product.
4. Replace ambiguous responder-chain routing with an explicitly scoped Settings split-controller or proven binding action.
5. Add tab-switch/reopen/repeat coverage, build, and run the focused regression.
6. Review the entire dirty diff once, run the fast arm64 gates, and make the first checkpoint commit.
7. Continue immediately into Stage 2 rather than reopening brand ideation.

## 11. Definition of done

PXEase is done only when:

- the UI is stable, accessible, non-overlapping, and visually accepted across declared macOS 27 states;
- multiple ISO sources and downloads work beyond onboarding;
- supported media has truthful metadata and validated readiness;
- a client can discover the PXE service and see all eligible Ready images;
- declared Linux and Windows interactive/automated entries reach their advertised outcomes;
- service/mount/share cleanup is safe under failure, cancellation, crash, and reboot;
- the local installer/update/uninstall story is reproducible;
- required VM and physical boot gates have retained evidence;
- docs match the shipping behavior;
- the canonical branch is committed, pushed, and clean.

Anything less must be reported as remaining work, not renamed as completion.
