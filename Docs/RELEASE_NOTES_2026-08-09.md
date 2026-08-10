# PXEase validation checkpoint — 2026-08-09

This is a development validation checkpoint, not a public release.

## 2026-08-10 family qualification fail-closed slice

- The shared client-publication policy now blocks every image family without
  retained firmware-to-client qualification evidence. Ubuntu and Windows keep
  their specific Q0/Q1 and Q2 reasons; Debian, Fedora, Arch/derivatives,
  custom, and unknown Ready fixtures are blocked by the generic qualification
  reason. The pure Studio menu projection has a Ready CachyOS regression and
  the focused arm64 run passed 8/8; the follow-up atomic publication suite
  passed 22/22, including empty replacement and old-route revocation after
  demotion. The corrected canonical arm64 gate passed 20/169/372/79 (640
  tests), Debug build, fixture guard, and Q2 workflow smoke. See
  `Docs/validation/STAGE5_FAMILY_QUALIFICATION_2026-08-10.md`.

## 2026-08-10 Q0 VM smoke refresh (`cad9ca2`)

- The bounded non-vmnet Ubuntu ISO probe reached the SeaBIOS/iPXE/GRUB menu;
  the UEFI probe entered its internal shell after failing to find the virtual
  DVD. No PXEase menu or guest install marker was observed. See
  `Docs/validation/Q0_VM_READINESS_CAD9_2026-08-10.md` for the exact ISO hash,
  logs, and non-claim.

## 2026-08-10 arm64 Release artifact gate (`3c7ff12`)

- The exact synchronized tree produced a successful constrained arm64 Release
  app with arm64 PXEase, daemon, and HTTP binaries. The unconstrained universal
  attempt still hits Xcode 27 beta’s x86_64 Swift compatibility-link failure;
  universal Release support remains unclaimed. See
  `Docs/validation/RELEASE_ARM64_3C7FF12_2026-08-10.md`.

## 2026-08-10 exact-tip fresh-clone gate (`6e87b24`)

- A no-hardlink fresh clone of the exact pushed Windows identity checkpoint
  passed the pinned Xcode 27 arm64 lane: 20/168/372/79 products (639 tests),
  generated arm64 Debug build, production-content fixture guard, and Q2
  structural workflow smoke. See
  `Docs/validation/FRESH_CLONE_ARM64_GATE_6E87B24_2026-08-10.md` and
  `.build/validation/fresh-check-6e87b24-20260810.log`. This is local
  reproducibility evidence and does not close any external PXE or distribution
  gate.

## 2026-08-10 persisted Windows identity reconciliation

- Catalog loading now repairs stale Windows 10/11 family and display tokens
  only when an explicit mounted-media build is retained. Filename-only and
  generic provider metadata remain insufficient evidence, and readiness/client
  publication gates are unchanged. The focused arm64 readiness suite passed
  15/15; the canonical arm64 gate passed 20/168/372/79 products (639 tests).
  See `Docs/validation/WINDOWS_IDENTITY_NORMALIZATION_2026-08-10.md`.

## 2026-08-10 final exact-tip fresh-clone gate

- The synchronized pushed tip `a21a8cb48b1c5d9b7cd4cb0318f93d5664c90c68`
  passed the pinned Xcode 27 arm64 `Scripts/check.sh` gate from a local
  `--no-hardlinks` fresh clone: 20/168/369/79 SwiftPM products (636 tests),
  generated arm64 Debug build, production-content fixture guard, and Q2
  structural workflow smoke. The retained log is
  `.build/validation/fresh-check-a21a8cb-20260810.log`. This is reproducibility
  and local build evidence only; it does not close Q0/Q1/Q2 client evidence,
  physical PXE, unattended installation, Secure Boot, helper lifecycle, or
  signed distribution.

## 2026-08-10 authoritative Windows display identity

- Mounted/build-derived Windows 10/11 classification now wins over a
  contradictory provider `preferredDisplayName` (such as a stale “Windows 10”
  artifact label), while a consistent label may add edition detail. The
  focused arm64 `ReadinessTests` run passed 13/13. This corrects presentation
  metadata only; Windows publication remains Q2-gated.

## 2026-08-10 exact source-change fresh-clone gate

- The pushed source change `8e91ea20b9c7d26412c9d2908bf373def8c412f4` passed
  `Scripts/check.sh` from a local `--no-hardlinks` fresh clone with the pinned
  Xcode 27 arm64 lane: 20/168/370/79 SwiftPM products (637 tests), generated
  arm64 Debug build, production-content fixture guard, and Q2 structural
  workflow smoke. The retained log is
  `.build/validation/fresh-check-8e91ea2-20260810.log`. The outer shell wrapper
  reported a zsh variable-name error only after `check.sh` completed; the
  retained log's final success line is authoritative. This remains local
  reproducibility evidence and does not close Q0/Q1/Q2 client evidence,
  physical PXE, unattended installation, Secure Boot, helper replacement or
  rollback, or signed distribution.

## 2026-08-10 exact pushed-tip canonical gate

- The synchronized pushed tip `84beb74` passed the pinned Xcode 27 arm64
  `Scripts/check.sh` gate: 20/168/369/79 SwiftPM products (636 tests), arm64
  Debug build, production-content fixture guard, and Q2 structural workflow
  smoke. The retained log is
  `.build/validation/check-current-84beb74-20260810.log`. This is local
  build/test evidence only; it does not close Q0/Q1/Q2 client evidence,
  physical PXE, Secure Boot, helper lifecycle, or signed distribution.

## 2026-08-10 current-tip fresh-clone gate

- A no-hardlink fresh clone at synchronized tip `39275db` passed the pinned
  Xcode 27 arm64 `Scripts/check.sh` gate: 20/168/369/79 SwiftPM products
  (636 tests), generated arm64 Debug build, production-content fixture guard,
  and Q2 structural workflow smoke. The retained log is
  `.build/validation/fresh-check-39275db-39275db-20260810.log`; this verifies
  checkout reproducibility only and does not claim Q0/Q1/Q2 client evidence.
  See `Docs/validation/FRESH_CLONE_ARM64_GATE_2026-08-10.md`.

## 2026-08-10 synchronized arm64 gate

- Source checkout `0c69de1` passed a fresh pinned Xcode 27 arm64 canonical
  gate:
  20/168/369/79 SwiftPM products (636 tests), generated arm64 Debug build,
  production-content fixture guard, and Q2 workflow structural smoke. The
  focused demoted-profile publication regression passed 1/1. The explicit
  arm64 Release app/daemon/http build and bounded XPC peer-identity suite also
  passed. See
  `Docs/validation/ARM64_CANONICAL_GATE_2026-08-10.md`.

## 2026-08-10 local helper package 19 preflight

- The pinned Xcode 27 arm64 local-helper builder archived the synchronized
  source tip `8e8203e`, produced an unsigned package, and verified the exact
  ad-hoc app/helper pair (`dev.pxestudio.app` and `dev.pxestudio.daemon`) with
  per-build CDHashes and a passing daemon `--help` preflight. The package is
  not signed, installed, or SMAppService-approved; package 16 remains the
  installed local lane. See
  `Docs/validation/LOCAL_HELPER_PACKAGE19_PREFLIGHT_2026-08-10.md` and
  `.build/validation/local-helper-current-20260810.log`.

## 2026-08-10 current-tip canonical gate

- The synchronized checkout `aacb4ed` passed the pinned Xcode 27 arm64
  `Scripts/check.sh` run: 20/168/369/79 SwiftPM products (636 tests), arm64
  Debug build, production-content fixture guard, and Q2 structural workflow
  smoke. The retained log is
  `.build/validation/check-current-aacb4ed-20260810.log`; the Q2 result remains
  structural smoke rather than client-boot evidence.

## 2026-08-10 Q0 VM readiness smoke

- The bounded user-net Q0 probe reached SeaBIOS/iPXE and the Ubuntu GRUB menu
  in the ISO smoke path. OVMF entered its EFI shell and did not find the
  configured virtual DVD. No PXEase menu, guest marker, reboot, bridged
  capture, or physical-client result was observed. See
  `Docs/validation/Q0_VM_READINESS_CURRENT_2026-08-10.md` and the retained
  evidence root recorded there.

## 2026-08-10 Q0 VM readiness continuation

- A bounded user-net rerun from `cc990b0` again reached SeaBIOS/iPXE and the
  Ubuntu GRUB menu. OVMF entered its internal shell and did not find the
  virtual DVD. No PXEase menu, guest marker/reboot, installer entrypoint, or
  physical/bridged result was observed. The exact logs and ISO hash are
  retained under
  `Docs/validation/Q0_VM_READINESS_CONTINUATION_2026-08-10.md`; this remains
  transport/firmware smoke rather than Q0 qualification.

## 2026-08-10 local build launcher

- `Scripts/open-latest-local-app.sh` selects the newest local `.app` artifact
  by modification time; `/Users/terry/Desktop/PXEase Latest.command` invokes
  it for quick testing. The launcher was syntax-checked and its `--print`
  mode resolved the package-19 arm64 artifact. It does not install or replace
  the privileged helper.

## 2026-08-10 current-tip Settings regression

- The focused native Settings sidebar regression passed 1/1 on macOS 27
  arm64 in 250.551 seconds after exercising every Settings tab, repeated
  Hide/Show transitions, close/reopen persistence, and main-sidebar/inspector
  isolation. See
  `Docs/validation/SETTINGS_SIDEBAR_TOGGLE_2026-08-09.md` and
  `.build/validation/settings-current-tip-dbf592b.xcresult`.

## 2026-08-10 demoted-profile publication recovery

- Boot publication retries now omit profiles whose images were demoted after
  the profile was saved, allowing an empty/reduced immutable generation to
  revoke stale routes instead of preserving the old client menu. New invalid
  profile mutations remain rejected at the catalog gate. Focused arm64
  publication coverage passed 1/1; see
  `Docs/validation/DEMOTED_PROFILE_PUBLICATION_2026-08-10.md`.

## 2026-08-10 freshness-aware inspector slice

- The main right inspector now derives client count, throughput, and service
  health from freshness-aware evidence. Expired or unavailable observations
  render an explicit notice instead of raw green/current values; the menu-bar
  summary follows the same boundary. The direct
  Xcode 27 arm64 build-for-testing and canonical arm64 gate passed; the focused
  macOS 27 runner stalled before executing tests. See
  `Docs/validation/STALE_INSPECTOR_PRESENTATION_2026-08-10.md`.

## 2026-08-10 local publication-recovery slice

- Profile, removal, and boot-profile-order metadata mutations now create a
  durable `publishCatalog` operation before committing. Publication success
  closes that receipt; a failed immutable generation leaves an explicit,
  retryable `awaitingAction` record and is retried from the current catalog on
  startup/snapshot reconciliation. The Active menu remains generation-bound;
  no mutable desired profile is presented as live client truth. Focused Core
  contract coverage passed 6/6 and the direct Xcode 27 arm64 build-for-testing
  passed. See `Docs/validation/CATALOG_PUBLICATION_RECOVERY_2026-08-10.md`.

## Latest synchronized source gate

- Tip `33d8c85` passed the pinned Xcode 27 arm64 `Scripts/check.sh` gate:
  20/167/369/77 SwiftPM products (633 tests), arm64 Debug build,
  production-content fixture guard, and Q2 workflow structural smoke. The
  exact retained log and qualification boundary are recorded in
  `Docs/validation/ARM64_CANONICAL_GATE_FINAL_2026-08-09.md` and
  `.build/validation/check-final-33d8c85-20260809.log`.

- The built-in download catalog now seeds official Debian 13.6.0 amd64
  netinst and Arch Linux 2026.07.01 x86-64 entries alongside Ubuntu. Exact
  sizes, SHA-256 values, HTTPS sources, and publisher key fingerprints are
  pinned in immutable manifests; Debian and Arch remain Action Required for
  client publication. Focused provider/user-source coverage passed 6/6 and
  4/4 on arm64. See
  `Docs/validation/OFFICIAL_DOWNLOAD_CATALOG_2026-08-09.md` and
  `.build/validation/official-provider-catalog-focused-20260809.log`.
  The follow-up canonical gate for this code slice passed 20/167/369/78
  (634 total) plus the arm64 Debug build and Q2 structural smoke; see
  `.build/validation/check-official-download-catalog-redirect-20260809.log`.

## Latest local helper preflight

- Package 18 was rebuilt from synchronized source tip `bc271d7` with the
  pinned Xcode 27 arm64 lane. Archive, production-content guard, exact stable
  app/helper identifiers, per-build CDHash pair manifest, strict signature,
  helper `--help`, and package creation passed. The package was not installed;
  package 16 remains the installed lane. Details and the retained output are
  in `Docs/validation/LOCAL_HELPER_PACKAGE18_PREFLIGHT_2026-08-09.md` and
  `.build/validation/local-helper-package18-20260809.log`. This remains local
  preflight evidence only; no helper replacement, SMAppService approval,
  signed distribution, or physical PXE qualification is claimed.

## Current synchronized verification

- The default `Scripts/build-app.sh` archive path was exercised without an
  `ARCHS` override. Its universal attempt reproduced the pinned Xcode 27
  x86_64 compatibility-library link failure, then the new bounded fallback
  retried arm64 with `ONLY_ACTIVE_ARCH=YES`; the archive, production-content
  guard, and arm64 app/daemon/http checks passed. The retained log is
  `.build/validation/build-app-default-fallback.log`. This improves the local
  archive path only; it does not claim a universal archive or signed
  distribution.
- From source tip `c879943dae187a9fb8ed875f3791433eee2243a4` (the source
  parent of this evidence-only documentation commit), the explicit Xcode 27
  arm64 Release build passed with
  `ARCHS=arm64 ONLY_ACTIVE_ARCH=YES`; the production-content verifier also
  passed. The retained logs are `.build/validation/release-arm64-current-pass2.log`
  and `.build/validation/production-content-release-arm64-current.log`.
  The first unqualified Release attempt is retained separately as a known
  Xcode 27 beta universal-lane failure and is not counted as a pass.
- The broader `ProductionLaunchUITests` run built and launched the current
  product, then stalled in Xcode's interruption scan on an external
  `UserNotificationCenter` dialog before the first window interaction. It was
  stopped without a test result; the partial diagnostic is retained in
  `.build/validation/production-ui-current-suite.log`. The accepted focused
  Settings regression remains the current live UI evidence.
- Current synchronized tip is verified by `git rev-parse HEAD` and
  `git ls-remote origin refs/heads/master`. The latest pinned Xcode 27 arm64
  `ARCHS=arm64 ./Scripts/check.sh` run passed 19/167/369/77 SwiftPM tests
  (632 total), the Debug build, production fixture guard, and Q2 workflow
  smoke; the retained log is `.build/validation/check-stage45-continuation-20260809.log`.
- The bounded Q0 firmware/ISO rerun at this tip reached SeaBIOS/iPXE and the
  Ubuntu GRUB menu. OVMF reached its EFI shell/CD mapping but not an Ubuntu
  boot entry before timeout. The retained bundle is
  `/Users/terry/Documents/PXE-Evidence/2026-08-09/q0-vm-readiness-local-final/`;
  it remains readiness-only and does not claim PXEase menu delivery, guest
  installation, physical PXE, or Q0/Q1/Q2 acceptance.

- Prior source checkpoint `8b80a1b` was clean and passed the source/build gate;
  later documentation-only commits have advanced the synchronized tip while
  preserving that source result. `git rev-parse HEAD` and `origin/master` are
  authoritative for the current docs tip.
- The pinned Xcode 27 arm64 `Scripts/check.sh` gate for source checkpoint
  `8b80a1b` passed 19/167/369/77 SwiftPM tests (632 total), the Debug build,
  production fixture guard, and Q2 structural smoke. The exact retained log
  is `.build/validation/check-import-rebase.log`.
- A no-hardlink fresh clone detached at the exact synchronized checkpoint
  `89831b6` repeated the same gate successfully: 19/167/369/77 SwiftPM tests
  (632 total), arm64 Debug build, production fixture guard, and Q2 structural
  smoke. The retained command and result are in
  `Docs/validation/FRESH_CLONE_ARM64_GATE_2026-08-09.md`.
- A fresh non-privileged Q0 emulator probe reached SeaBIOS/iPXE and the
  Ubuntu ISO smoke path, while OVMF reached its firmware shell. It did not
  include PXEase listeners, a PXEase menu, an installer marker, a reboot, or a
  physical client, so it remains readiness evidence rather than Q0/Q1/Q2
  qualification.
- The explicit arm64-only Release artifact at the retained package checkpoint
  `d66bda4`
  Xcode 27 Release build passed with the production-content verifier. The app,
  embedded daemon, and embedded HTTP server are all arm64. The exact command
  and log are recorded in `Docs/validation/ARM64_RELEASE_BUILD_2026-08-09.md`;
  this remains local ad-hoc build evidence, not signed distribution.

- A fresh direct Xcode 27 Release build of the synchronized source, with
  `ARCHS=arm64 ONLY_ACTIVE_ARCH=YES` passed as build settings, also completed
  successfully; the retained log is
  `.build/validation/release-arm64-explicit-current.log`. The unqualified
  Release invocation remains a known Xcode 27 beta universal-lane failure.

## Included

- Devices & Sessions now derives its session pill, empty state, and warning
  tint from the age-aware evidence projection. An expired online snapshot can
  no longer present stale client telemetry as a current mint/Observed state.
  The focused shell-status suite passes 5/5, and the full arm64 gate is
  retained in `.build/validation/check-devices-stale-fix.log`.

- The current pinned-Xcode arm64 Release artifact was rebuilt for the local
  helper replacement. App, daemon, and HTTP server are arm64; the production
  fixture guard passes; and the package carries stable local identifiers with
  exact per-build CDHashes. The focused managed-dnsmasq-lease regression passes
  1/1. Package installation and helper replacement still require the explicit
  administrator-approved installer step.

- The dnsmasq supervisor now creates its private managed lease-file parent
  before launch, fixing the fresh-runtime `dnsmasq.leases: No such file or
  directory` failure shown by the local start path. The complete arm64
  PXEServiceKit target passed 369/369, and the canonical arm64 gate passed
  19/167/369/77 (632 total), Debug build, fixture guard, and Q2 workflow smoke;
  this is a local runtime fix, not PXE or client-qualification evidence. See
  `Docs/validation/DNSMASQ_LEASE_PARENT_2026-08-09.md`.

- Mounted Windows metadata is now decoded from bounded UTF-8 or UTF-16 files,
  so a renamed Windows 11 ISO with UTF-16 `idwbinfo.txt` is classified from
  its build metadata instead of falling back to Windows 10. The focused
  arm64 readiness run passed 11/11; publication and readiness gates remain
  unchanged.

- Mounted Windows media whose bounded metadata contains only build-channel
  flags now uses an explicit Windows 11 filename hint when no build or product
  family is present. An explicit Windows 10 product token remains authoritative;
  the hint changes presentation only and never unlocks readiness or publication.
  The focused Xcode 27 arm64 readiness run passed 12/12 in
  `.build/validation/readiness-windows11.log`.

- ISO imports now perform one bounded authoritative rebase when a concurrent
  catalog mutation advances the revision during the copy/inspection window.
  The rebase preserves the competing image, rechecks publication capacity, and
  rejects repeated conflicts or concurrent duplicate content. The Xcode 27
  arm64 durable-operation suite passed 16/16, including the forced concurrent
  revision regression; the canonical arm64 gate is recorded above.

- The follow-up mounted-media parser also accepts keyed `CurrentBuildNumber`,
  `BuildLabEx`, and dotted NT build forms, records the detected build in the
  classification version, and chooses the highest bounded candidate. The new
  ordinary and UTF-16 Windows 11 regressions passed on arm64 in
  `.build/validation/windows-mounted-metadata-focused-pass-20260809.log` and
  `.build/validation/windows-utf16-metadata-focused-pass-20260809.log`.
  The fresh canonical arm64 gate is
  `.build/validation/check-windows-metadata-current-20260809.log` (19/167/367/77
  SwiftPM tests, 630 total, Debug build, fixture guard, and Q2 structural
  smoke). This remains metadata-only evidence; it does not qualify Windows
  publication.

- CachyOS rows now show their detected Arch Linux base and CachyOS derivative
  relationship without relabeling them as qualified Arch media or enabling
  publication.

- Settings now owns one native sidebar toggle through a local bridge to its
  actual `NSSplitViewController`; it no longer routes through the global
  responder chain. The control is a custom native navigation `ToolbarItem`, so
  AppKit keeps its visible 36 × 36 control outside the traffic lights and
  delivers clicks in both expanded and collapsed states. The latest direct
  arm64 run passed 1/1 after every Settings tab, close/reopen, and main-panel
  isolation check.
- Settings tab changes, hide/show cycles, reopen persistence, and independent
  main-inspector ownership passed the retained macOS 27/arm64 focused UI test
  and a live accessibility pass.
- The live matrix was also manually exercised in the accessible light variant
  with Increase Contrast, Reduce Transparency, and Reduce Motion selected; the
  host was manually restored to its original dark/default accessibility
  settings afterward. This is operator evidence, not retained system-settings
  state output.
- Stale/disconnected shell evidence now drives the server action tint, status
  headline, inspector, and onboarding consistently; the compact Network view
  also refuses to retain the wide rail when the window is too small. Retained
  session, throughput, and service-dependency observations are now presented
  as stale or unavailable instead of appearing current.
- macOS 27 disk-image association parsing now ignores unrelated ambiguous
  attachments while remaining fail-closed for ambiguity affecting the exact
  requested ISO. A regression test covers that distinction.
- Watched ISO source folders now retain an explicit user-controlled order in
  catalog schema 13, while legacy payloads continue to append or preserve
  their existing position. The control plane is now protocol v19 so an older
  helper cannot silently discard a requested folder move or apply the prior
  Windows or Ubuntu client-publication behavior.
- Ubuntu and Windows-family media are now blocked independently by the Studio boot-menu
  projection, helper publication plan, capacity plan, and session preparation.
  A backend-Ready cached snapshot cannot advertise an unqualified family, and
  an Ubuntu/Windows-only desired menu can activate an empty generation and
  revoke the previous routes even when snapshot capacity reports zero available
  bytes. Ubuntu remains blocked pending Q0/Q1; Windows remains blocked pending Q2.
- `Scripts/launch-latest-debug.command` rebuilds the current arm64 Debug app with
  the pinned Xcode 27 binary into a stable path, but now stops first when an
  installer-managed local helper is present so a stale or unpaired Debug build
  is not mistaken for the protected installed app. `Scripts/launch-installed-pxease.command`
  opens the compatibility bundle path `/Applications/PXE Studio.app` for helper
  validation; the visible product name and UI are PXEase. Internal bundle,
  executable, module, XPC, and support-root names remain stable so installed
  helper registration and existing user data are not broken by a cosmetic
  rename.
- The canonical arm64 gate passes for source checkpoint `b1cf2e9`, including
  the full serial SwiftPM matrix (19, 167, 369, and 77 tests; 632 total),
  generated Xcode project, Debug app, production fixture guard, and Q2
  workflow smoke. The retained log is
  `.build/validation/check-dnsmasq-lease-parent.log`; its serial summaries are
  19/167/369/77 (632 total). This is build and workflow-smoke
  evidence only; VM, physical PXE, and signed-distribution gates remain open.
- The exact retained Windows LTSC media test passes local inspection, asset
  extraction, catalog reopen, and cleanup checks.
- ISO source-folder handling now accepts multiple new folders in one picker
  operation. The folder sheet explains that changes save immediately, uses an
  OK dismissal action, warns before closing during an active source operation,
  and hides files that a completed scan no longer finds while retaining their
  bounded audit identity. Discovery remains distinct from library admission:
  the discovered list does not copy, serve, or advertise an ISO until its exact
 bytes are verified and the image is explicitly admitted/prepared.
- The ISO importer now accepts multiple files in one panel, de-duplicates
  repeated selections, imports sequentially against each returned catalog
  revision, remains cancellable, and reports partial failures without
  discarding completed imports. The focused app suite passed 6/6, including
  this batch-import regression.
- Action Required and unpublished images now expose an Image Library inspector
  action for creating an editable, disabled boot-profile draft. The draft can
  configure only validated firmware modes, kernel arguments, and a custom iPXE
  draft; it cannot alter digest-bound image identity/readiness or bypass the
  Ubuntu/Windows publication gates. The focused `ProfileMutationTests` suite
  passed 7/7, with adjacent image/inspector presentation coverage at 10/10.
- Live service snapshots now carry the exact immutable boot-generation ID from
  startup and after every successful republish, so component health no longer
  reports a missing generation after an on-disk Active swap. This is recorded
  in `Docs/validation/ACTIVE_GENERATION_HEALTH_2026-08-09.md`; it remains
  observation evidence, not Q0/Q1/Q2 client-boot qualification.
- Newly published boot generations now use schema v3 and carry immutable,
  digest-bound menu entries, profile/image bindings, allowed firmware, default,
  and timeout metadata. Retained schema-v2 generations remain readable as
  legacy metadata without reconstructing a menu from mutable catalog state.
  Publication validation rejects unsafe, duplicated, missing, or mismatched
  menu routes. The daemon now exposes a generation-bound Active/None/Unavailable
  menu observation and Studio renders it separately from the mutable Next plan.
  Evidence is recorded in `Docs/validation/ACTIVE_MENU_MANIFEST_2026-08-09.md`;
  this is a Stage 5 foundation, not Q0/Q1/Q2 qualification.
- The final metadata/import canonical gate passed arm64 with 19/160/363/77
  serial SwiftPM suites (619 total), the production fixture guard, and Q2
  workflow smoke. The unqualified Release lane still fails on the Xcode 27
  beta's x86_64/arm64 Swift compatibility-library mismatch; the explicit
  arm64-only Release build passes.
- Exact mounted Windows facts now flow into Image Library metadata and search:
  validated build, servicing build, language, and editions are visible without
  trusting an ISO filename. The DTO compatibility test and Image Library
  presentation suite pass; this is presentation-only and does not qualify
  GPT/MBR, Secure Boot, driver injection, unattended installation, or client
  publication.
- Prepared managed and referenced ISOs now carry a bounded, persisted header
  inspection for GPT, MBR, Hybrid GPT/MBR, or Not detected. Image Library shows
  that fact in the inspector while keeping it advisory: it does not mutate the
  ISO, assert firmware/Secure Boot support, or unlock readiness/publication.
  The partition-layout inspector and catalog persistence are covered by the
  365-test PXEServiceKit run.
- The catalog mutation lane now prevents background reconciliation from
  invalidating an import's revision-bound save. The source-refresh suite passed
  18/18 after adding the missing-file working-list regression and the
  reselected-folder identity regression.
- The current continuation reran the source-refresh suite at 18/18 and the
  atomic publication suite at 22/22 with the pinned Xcode 27 arm64 Swift
  runner. These are local source/menu truth checks; they do not advance the
  still-open Q0/Q1/Q2, physical-boot, or signed-distribution gates.
- The immutable active-menu manifest foundation passed the full publication
  suite (22/22) and the canonical arm64 gate. The retained gate log is
  `.build/validation/check-active-menu-manifest-20260809.log`; it records
  19/157/362/75 serial suites, an arm64 Debug build, fixture guard, and Q2
  workflow smoke. The Q2 result remains structural smoke only.

## Not released or qualified

No physical PXE boot, bridged VM PXEase data-plane boot, Windows WinPE/Setup
boot, Secure Boot qualification, signed installer, notarization, or automated
profile is claimed by this checkpoint. The Ubuntu and Windows publication
blocks are fail-closed policy, not Q0/Q1/Q2 evidence. Stage 1 is checkpointed; Stages 2–5
remain open and partial, and Stages 6–8 remain open. See the [supported-image
matrix](SUPPORTED_IMAGE_MATRIX_2026-08-09.md) and [known
limitations](KNOWN_LIMITATIONS_2026-08-09.md).

GPT/MBR mutation, Windows VMD/storage-driver injection, and a complete
unattended-install path remain open Stage 4/5 work. The explicit
scope and evidence boundary are recorded in
`Docs/validation/ISO_IMPORT_BOOT_CONFIGURATION_SCOPE_2026-08-09.md`.

The administrator-authorized package-15 local helper lane is installed and
live: its exact root-owned app/helper pair is recorded, and
`launchctl print system/dev.pxestudio.daemon` reports the expected LaunchDaemon
running. The sandbox-safe interactive management-owner path was exercised in
the installed app and now reports Established. This remains private ad-hoc
preflight evidence; it is not SMAppService approval, signed/notarized
distribution, or PXE boot proof. Details are in
`Docs/validation/LOCAL_HELPER_INTERACTIVE_AUTHORIZATION_2026-08-09.md`.

The current source package-15 exact-pair artifact was then installed through
Installer with administrator authorization. Its app/helper CDHashes and stable
identifiers match the root-owned pair manifest, and `launchctl print` reports
the replacement LaunchDaemon running. The package is unsigned and remains
private preflight evidence only; no signed distribution or PXE qualification is
claimed.

A package-17 arm64 exact-pair preflight was built from the current source after
the dnsmasq fix. Its app/helper identifiers and CDHashes match the generated
pair manifest, and archive, production-content, architecture, signature, and
helper-launch checks passed. It was not installed; package 16 remains the
installed lane. Details are in
`Docs/validation/LOCAL_HELPER_PACKAGE17_PREFLIGHT_2026-08-09.md`.

The follow-up Ubuntu direct-ISO VM smoke reached the Ubuntu GRUB menu and was
cleanly interrupted after the bounded serial window without a guest marker,
installer completion, or reboot. It remains transport/firmware evidence only;
the retained record is
`Docs/validation/UBUNTU_UNATTENDED_NOCLOUD_VM_2026-08-09.md`.

The complete live-request register, including the working local slices and
the deliberately open GPT/MBR, driver-injection, unattended, Secure Boot,
Active-menu, helper, and physical-PXE boundaries, is recorded in
`Docs/validation/USER_REQUEST_REGISTER_2026-08-09.md`.

## Post-checkpoint local XPC fix preflight

- `ServiceXPCClient` now serializes and makes `resume()`/`invalidate()` idempotent;
  this closes the launch-time `_xpc_api_misuse` trap observed in the installed
  package-7 smoke test.
- The fix passed the focused 35-test XPC suite and the canonical arm64 gate
  (19, 153, 360, and 75 tests, Debug build, fixture guard, and Q2 structural
  smoke).
- Package 14 supersedes the package-9/10 local preflight. Its app launches
  through onboarding, the helper pair is verified, and Claim management owner
  completes without the former invalid/expired-proof error. The main app can
  still remain Offline when the pinned dnsmasq component is absent; this is not
  a claim of PXE listener, client-boot, or release qualification.

## Latest iVentoy-plan alignment gate

The source/test checkpoint is `b2e0d71` and passed the direct Xcode 27 arm64
`ARCHS=arm64 ./Scripts/check.sh` gate: 19/162/364/77 test products
(622 total), arm64 Debug build, production fixture guard, and Q2 workflow
smoke. The retained log is
`.build/validation/check-recipe-browser-b2e0d71-20260809.log`. This checkpoint
also proves CachyOS is classified as a detection-only custom derivative,
exposes the complete bundled recipe catalog in Settings, and confirms that
every ISO in a drag selection enters the existing ordered batch importer;
the focused logs are retained in the Settings ledger. The matching explicit
arm64 Release build and production fixture verifier passed in
`.build/validation/release-arm64-recipe-browser-b2e0d71-20260809.log`; the Image
Library search field is now bounded in the page header rather than an expanding
native toolbar item. This updates local
evidence only; Q0/Q1/Q2 guest outcomes, physical PXE, Secure Boot,
unattended-install adapters, and signed helper distribution remain open.

The exact synchronized tip `b1dee188a0315e273267a24e9a0894e202ab25a8` was
also checked from a fresh depth-one clone with no hardlinks. The same arm64
gate passed 19/162/364/77 test products (622 total), the Debug build,
production fixture guard, and Q2 workflow smoke; the clone log is retained at
`/tmp/pxease-fresh-b1dee18.pi6PsZ/fresh-check.log` on the validation host.

## Wide content/header dock reservation follow-up

The Image Library header now reserves a dedicated trailing band whenever the
workspace is wide enough to show the right toolbar dock. The search capsule
keeps its real visible accessibility frame while the header row reserves the
space, so expanding or focusing search cannot cover the inspector/history/
server controls. A pure layout-policy test covers the wide and compact cases,
and the production UI test asserts that the search control does not intersect
the dock at 1420 × 880. The direct arm64 build-for-testing passed. The fresh
canonical arm64 gate passed 19/165/365/77 tests (626 total), the Debug build,
fixture guard, and Q2 structural smoke in
`.build/validation/check-search-dock-final-20260809.log` (exit 0). The
explicit arm64 Release build and production-content verifier passed in
`.build/validation/release-arm64-search-dock-20260809.log` and
`.build/validation/release-arm64-search-dock-verify-20260809.log`.
This is layout/build evidence; the beta UI runner's interrupted follow-up is
not counted as a live full-matrix pass.

## Action Required firmware-intent drafts

The Boot Profile editor now lets a disabled Action Required draft record BIOS
or UEFI intent even when the image has no validated firmware projection. The
editor labels this as draft-only; Ready media and every enabled profile remain
restricted to image-validated firmware, and the publisher/readiness gates are
unchanged. Focused ProfileMutation coverage passed 8/8, and the canonical
arm64 gate passed 19/166/365/77 tests (627 total), Debug build, fixture guard,
and Q2 structural smoke. The explicit arm64 Release build and production
verifier also passed. Evidence is retained in
`Docs/validation/ISO_IMPORT_BOOT_CONFIGURATION_SCOPE_2026-08-09.md` and the
`action-required-firmware-*` logs under `.build/validation/`.
