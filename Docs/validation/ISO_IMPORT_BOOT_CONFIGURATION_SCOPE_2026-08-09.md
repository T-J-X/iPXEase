# ISO import and boot-configuration scope — 2026-08-09

This is the explicit product scope captured from the live ISO-folder review.
It is a worklist and truth boundary, not a qualification claim.

## Requested workflow

- Select one or more ISO source folders in one operation.
- Scan each folder and show every safe regular `.iso` discovered, including
  nested files when Include subfolders is enabled.
- When a later successful scan no longer finds a file, remove it from the
  working discovery list. Keep the bounded identity record for audit and allow
  the row to return if a later scan finds the file again.
- Make the distinction between discovery and library admission obvious.
  Discovery must not copy, serve, or advertise media by itself.
- Verify the exact bytes of a discovered ISO, then admit it as a referenced
  library image or import it as a managed image.
- Prepare and validate an admitted image before it can be selected by a boot
  profile or published to a client.
- Configure a boot profile for the intended client firmware (BIOS/legacy or
  UEFI x86-64) and retain an explicit, firmware-specific fallback.
- Represent GPT/MBR or other partition-layout facts as inspected media
  metadata, never as a user assertion that bypasses readiness checks.
- Represent Secure Boot as a separately qualified capability. A checkbox or
  static ISO property must not advertise Secure Boot while the complete
  firmware-to-payload evidence is absent.
- Support bounded driver payloads for Windows installation media, including
  storage/VMD drivers, with exact source hashes, architecture and injection
  location recorded. Driver injection must be fail-closed and must not mutate
  the original ISO.
- Make unattended versus manual installation an explicit profile choice. The
  unattended path must remain disabled until its exact seed, secret handling,
  firmware path, guest marker, reboot and cleanup evidence is retained.
- Keep a clear confirmation/close contract in the folder sheet: source changes
  save immediately; OK dismisses; if a scan/save is still running, warn before
  closing and explain that closing cannot undo an already committed change.
- Publish only the immutable, currently eligible client menu. A configured
  profile or a locally Ready image is not proof that the profile is on-wire.
- Optional metadata assistance must be advisory only. Mounted-media facts,
  exact digest/size, recipe binding, and readiness remain authoritative; an
  LLM must never relabel an image or unlock firmware/publication claims.

## Implemented in this checkpoint

- The canonical local archive script now keeps its universal-first behavior
  when supported and retries a failed universal Xcode 27 beta archive as an
  explicit arm64 build inside its private staging root. The real default path
  was exercised successfully; `.build/validation/build-app-default-fallback.log`
  records the universal failure, arm64 retry, archive success, and production
  fixture guard. This is local packaging evidence, not a signed or notarized
  distribution claim.
- The current synchronized arm64 Release lane completed with explicit
  `ARCHS=arm64 ONLY_ACTIVE_ARCH=YES`, and the production-content verifier
  passed for the resulting app. The retained logs are
  `.build/validation/release-arm64-current-pass2.log` and
  `.build/validation/production-content-release-arm64-current.log`. A broader
  production UI run built and launched but stopped without a result after the
  Xcode runner stalled on an external `UserNotificationCenter` interruption;
  `.build/validation/production-ui-current-suite.log` is diagnostic only.
- Current continuation evidence remains green: the pinned Xcode 27 arm64
  `SourceRefreshTests` suite passed 18/18 in
  `.build/validation/source-refresh-current-pass2.log`; the atomic
  `BootPublicationTests` suite passed 22/22 in
  `.build/validation/boot-publication-policy-current-all.log`; and the
  canonical arm64 gate passed 19/167/369/77 (632 total) in
  `.build/validation/check-stage45-continuation-20260809.log`. The Q2 result
  is workflow smoke only, not client-boot qualification.

- The source picker now accepts multiple folders for new sources. Replacing an
  existing source remains intentionally single-folder so one source identity
  cannot be overwritten by several selections.
- The ISO importer now accepts multiple files in one panel. It imports them
  sequentially against the helper's latest catalog revision, de-duplicates
  repeated selections, remains cancellable, and reports partial failures while
  retaining completed imports.
- Batch import now exposes a determinate progress bar and current filename in
  Image Library while those sequential, revision-bound commits run.
- Windows mounted inspection reads shipped build metadata from product.ini,
  idwbinfo.txt, and autorun.inf instead of trusting an ISO filename. CachyOS
  kernel/initramfs naming variants are recognized without changing the
  fail-closed recipe policy.
- Windows metadata decoding now accepts bounded UTF-8 and UTF-16LE/BE files,
  including UTF-16 `idwbinfo.txt` without relying on the source filename. The
  focused arm64 readiness suite passed 11/11 in
  `.build/validation/windows-metadata-focused-20260809.xcresult` and its log.
  This corrects the Windows 11-versus-10 presentation fallback only; it does
  not unlock Windows readiness, driver injection, or client publication.
- Import and verified-download provider labels are now treated as presentation
  hints. If mounted/build metadata has established Windows 10 or Windows 11,
  a contradictory provider label cannot overwrite that family; a consistent
  label may still add edition detail. The focused `ReadinessTests` run passed
  13/13 after this regression was added.
- The current parser follow-up additionally handles `CurrentBuildNumber`,
  `BuildLabEx`, and dotted NT build metadata and stores the bounded detected
  build as the classification version. Ordinary and UTF-16LE mounted-media
  regressions passed 1/1 each in
  `.build/validation/windows-mounted-metadata-focused-pass-20260809.log` and
  `.build/validation/windows-utf16-metadata-focused-pass-20260809.log`.
- CachyOS detections now carry a visible `Arch Linux base` / `CachyOS
  derivative` metadata label into Image Library presentation. This describes
  the detected relationship only; the image remains Custom, Action Required,
  and non-publishable until a derivative recipe and PXE evidence are complete.
  The focused presentation regression passed in the canonical arm64 run
  recorded at `.build/validation/check-cachyos-metadata-final-20260809.log`.
- Boot Profiles expose immutable Active client-menu metadata separately from
  the next eligible plan. Custom iPXE is editable only as a disabled draft;
  production publication continues to reject it.
- The folder sheet now says that changes save automatically, uses an OK action,
  warns when a source operation is still running, and keeps the existing stable
  accessibility identifier.
- Missing observations are retained as audit/reverification metadata but are
  hidden from the active discovered-file list after a successful scan.
- The catalog mutation lane now prevents background reconciliation from racing
  an ISO import or source scan revision. Reselecting an existing folder reuses
  its authoritative source identity instead of creating a duplicate bookmark.
- Direct Xcode 27 arm64 build-for-testing succeeded in
  `.build/validation/iso-folder-ux-20260809-build.log`.
- The `Library source refresh` suite passed 18/18 in
  `.build/validation/iso-folder-ux-20260809-source-tests.log`, including the
 missing-file projection regression.
- The current direct Xcode 27 arm64 app-test suite passed 6/6 in
  `.build/validation/batch-iso-import-action-suite-20260809.xcresult`,
  including multi-file import, duplicate-selection de-duplication, and
  revision-ordered snapshot application.
- The direct Xcode 27 Swift package run for the durable Stage 4 lanes passed
  33 download/source-observation tests and 11 provider/identity tests (44
  selected tests total) in
  `.build/validation/stage4-download-source-focused-final-20260809.log`.
  The initial `/usr/bin/xcrun` invocation is retained separately as an
  arm64e-toolchain infrastructure failure; the final run used the pinned
  Xcode Swift binary with its SDK and framework paths.
- The built-in official download catalog now contains exact Canonical Ubuntu
  24.04.4 and older 22.04.5 Desktop AMD64 artifacts. The older artifact is
  intentionally Action Required because its image-specific recipe and Q0/Q1
  client qualification are not retained; adding signed download provenance
  does not make it Ready or publishable. The focused provider regression passed
  5/5 and the durable catalog replacement/revision regressions passed 2/2
  with the direct Xcode 27 arm64 Swift runner.
- Exact mounted Windows inspection facts now travel through the service DTO
  into Image Library presentation metadata. Windows rows and the inspector
  can show the validated build, servicing build, language, and editions, and
  those values participate in search; this prevents a filename such as
  `Windows 10` from being the only visible identity when inspected media is
  Windows 11. The bounded Codable compatibility test passed in
  `PXECoreTests/ServiceDTOTests` (7 tests), and the Image Library presentation
  suite passed 5 tests in the direct arm64 Xcode run. This remains presentation
  metadata only: it does not unlock readiness, firmware, Secure Boot, driver
  injection, or client-publication policy.
- Prepared media now receives a bounded, read-only partition-header inspection
  after its exact bytes are copied and hashed. GPT, MBR, Hybrid GPT/MBR, or Not
  detected is persisted through catalog schema 14 and shown in the Image
  Library inspector. `PXEServiceKitTests` passed 366/366, including synthetic
  header classification and referenced-image persistence. This is advisory
  metadata only: changing a partition table, firmware policy, Secure Boot
  qualification, or publication state remains impossible through this fact.
- Action Required drafts can now record BIOS/UEFI firmware intent even when
  the image has no validated firmware modes. This is explicitly disabled draft
  metadata: enabling the profile still refuses unsupported modes, and the
  publisher continues to block the image family/readiness state. The focused
  ProfileMutation suite passed 8/8 in
  `.build/validation/action-required-firmware-focused-20260809.xcresult`.

## Firmware-intent draft follow-up

The profile editor now distinguishes operator intent from validated firmware
support. For a non-Ready image, firmware toggles are selectable only while the
profile remains disabled, and the editor labels the values as draft-only. A
Ready image and every enabled profile retain the existing image-supported
firmware restriction. No readiness, Secure Boot, partition, driver, or client
publication claim is changed by this UI path.

The direct arm64 Debug build-for-testing passed in
`.build/validation/action-required-firmware-build-20260809.log`. The current
canonical arm64 gate passed 19/167/366/77 tests (629 total), the Debug build,
fixture guard, and Q2 structural smoke in
`.build/validation/check-cachyos-metadata-final-20260809.log` (exit 0). The
Windows metadata focused suite is retained in
`.build/validation/windows-metadata-focused-20260809.xcresult`; no publication
qualification is implied.

The post-checkpoint parser change was included in a fresh
`ARCHS=arm64 ./Scripts/check.sh` run. Its retained log is
`.build/validation/check-windows-metadata-current-20260809.log`; it passed
19/167/367/77 SwiftPM tests (630 total), the arm64 Debug build, production
fixture guard, and Q2 structural smoke. The visible product name is PXEase;
`PXE Studio` remains only in compatibility paths and internal module/target
identifiers that are required by the installed helper contract.

## Still open and deliberately gated

GPT/MBR mutation (presentation is now implemented), Windows VMD/storage-driver injection,
complete unattended-install pipeline, Q0/Q1/Q2 client qualification, physical
PXE boot, Secure Boot acceptance, and full client qualification require
additional product code and retained evidence. Until those gates are closed,
PXEase must keep such media/profile paths Action Required and must not claim
that a folder scan, static ISO inspection, or optional metadata assistant proves
a working installer.
