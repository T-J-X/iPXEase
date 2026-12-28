# IPXease native handoff • 26 December 2026

## Reconcile sources before installation

The cloud review used a separate native-only working copy. No Mac or PC
was attached. The latest local Git state and installed app are unverified.

| Source | What the retained files establish |
| --- | --- |
| Historical GitHub master `39e5497` | September harness and records for PXEase Build 116. XPC 22 and SQLite reader 24. |
| Installed Build 123 record | The [project runbook](PROJECT_COMPLETION_RUNBOOK_2026-09-30.md) records the paired installation and schema 26. Its local Windows preparation and attended menu are bounded results. |
| October source `11f934a7` | The combined Build 125 candidate declares XPC 23 and SQLite reader 28. Its first full gate stopped in service tests before the Xcode and package phases. |
| Saved master `bb53bbf9` | Fixture corrections followed the failed run. Seven targeted tests passed. The [workboard](SOFTWARE_COMPLETION_WORKBOARD_2026-10-10.md) has no completed second full run. |
| Later saved files | The 18–20 October snapshot contains 18 changed and 18 additional source and project files. These edits are separate from the saved Git tip. |

The initial cloud comparison used synthetic commits for the two October
inputs. The original October IDs above come from the saved repository
metadata. [Recovery PR #4](https://github.com/T-J-X/iPXEase/pull/4)
recorded an owner-signed checkpoint at `24b60e17e8646216f034d93c13e07ba46b2d5049`
with tree `eca6a846e464537b961f7723421cc585ba4b0e6c` on top of September
master. All 863 retained paths in the [recovery record](../import/IMPORT_STATUS_2026-12-26.md)
matched that checkpoint. The excluded WinPE executable remains absent.

**27 December source integration.** GitHub master
`b6fd3a6d9dc41af69aa919c9dfe2cf5c3ec4669d` matches Qualification 14's
exact source tree `5b37ef7a6eaf590153c0c35a4aef24cc37d659db`. The
owner-signed original commit `646ceb29f431f09344fb11ba4603ac005708f844`
is retained by the verified annotated, non-release tag
`archive/ipxease-recovery-20261227`. PRs #4 and #6 are closed. This is
source recovery, not an installed or release-qualified candidate. Preserve
the existing historical import manifest and archive. Do not reapply the
already included cumulative or incremental patches.

**28 December portable checkpoint.** [PR #9](https://github.com/T-J-X/iPXEase/pull/9)
integrated the reviewed tree `3ac4ee92ff58f15371d645b3086a5e894409741f`
at signed `master` commit `a79b53d298a1249bde0c50dfc866d9260d00a7fa`.
This includes reviews 15 through 38. The source and host checks recorded
596 Swift, 136 Python and 10 Rust passes with nine Darwin skips.

[PR #10](https://github.com/T-J-X/iPXEase/pull/10) added the protected
display cache. The signed review `97859534e84f156d70545b18952afe0755e0eeaa`
and the unsigned integration `bca39c5166eb53523788526ff8a0c7806a7f9a22`
share the exact review 39 tree `a13015f2e8bd7bf2354e3663723dec978e19aba5`
and the same PR #9 parent. Verify the signed review separately. The merge
did not transfer its signature. The verified non-release tag
`archive/ipxease-q39-owner-20261228` preserves the original signed review.
Its historical exact-tree cloud receipt remains 599 Swift, 136 Python and
10 Rust passes with nine Darwin skips.

[PR #11](https://github.com/T-J-X/iPXEase/pull/11) integrated Qualification 40
at owner-signed master commit `e50bdcdea3bf61417e6e29f18c0b448b7a1647e2`
with tree `87ee6a6674db2771c6ff8c055f7b3cc5ba676ad8`. Its separate cloud
source receipt (28 December, 05:00:38-05:03:51 UTC) records 599 Swift, 136
Python and 10 Rust passes with nine Darwin skips. The exact imported source
was independently replayed; no independent full test rerun occurred during
signing or the subsequent documentation-only cleanup. Test Boot admission
and retirement of stale account responses changed; actual Mac UI, XPC, trust
and cleanup are not qualified. Do not reapply Qualification 40 or earlier
patches. Preserve the separately signed Q39 archive and all current source.

Use the [current native queue](SOFTWARE_COMPLETION_WORKBOARD_2026-10-10.md#current-native-queue).
Reconcile any newer Mac changes non-destructively before installation,
including the owner's still-unverified S3 report; preserve the original
checkout, tracked diffs and untracked source. For new
reviews only, use the verified current parent in a separate worktree.

The V14 packet has the same Git tree in both sources. Historical validation
requires the original ancestry, remote tracking reference, V10 documents
and Pass 09 evidence. The synthetic review history cannot establish those
facts. With the original Git history and all 12 archived V10 references in
a temporary checkout, the unchanged V14 validator still reported the missing
Pass 09 evidence directory.

1. Record the Mac's branch, `git rev-parse HEAD`, `git status --short --branch`,
   tracked diffs and untracked source. Preserve the original checkout and its
   working edits. Do not replace it with the September repository.
2. In an isolated review copy including the later source edits, check the native
   patch with `git apply --check --whitespace=error <patch-file>`. Compare any
   mismatch manually, especially the app identity, generated project, servicing,
   local model, profile state and installer scripts. Retain newer fixes.
3. Review the resulting diff without settings, build products, caches, private
   keys, model weights, user media or original evidence logs. Regenerate the
   project from `project.yml` and compare the generated changes. Keep
   `dev.pxestudio` identities and existing data roots stable.

The repository uses **S3** for the [archived operations, events and telemetry milestone](https://github.com/T-J-X/iPXEase/blob/39e5497a5aa30637e6a37435652bf94d28700b6c/Docs/validation/S3_OPERATIONS_EVENTS_TELEMETRY_2026-07-29.md).
On 28 December we checked the SHA-256 metadata for **all 510 Swift files**
under `Sources` and `Tests` in the saved October Drive copy, including six in
nested folders. Every hash matched the preserved October inputs. The private
manifest records the ordered inventory and comparisons. The digest of the
sorted checksum list is `6415cd6c82c3c98d962fc5301794d961a75a373339e112f53b7ab590f1ab170d`.

| Compared with the October inputs | Identical | Changed | Missing | Added |
| --- | ---: | ---: | ---: | ---: |
| Recovery `24b60e1` | 481 | 29 | 0 | 4 |
| Signed master `5d7d384` | 423 | 87 | 0 | 18 |
| Signed master `a79b53d` | 367 | 143 | 0 | 20 |

The latest four Swift files in that copy concern Windows CAB handling on
20 October. Preserve the later extraction checks on master. The original
S3 record and [Build 123 gap report](SOFTWARE_COMPLETION_GAPS_2026-10-10.md)
also matched. No Swift file in this copy names S3 as a distinct token.
This does not establish which fix the owner remembers. Compare the latest
Mac source, uncommitted changes and a reproducing case before deciding
whether a change is missing.

The new telemetry regression tests use synthetic dnsmasq log lines. They
check that the parser ignores partial event names and extended hardware
addresses and discards oversized hostnames without truncating them. Compare
`ServiceTelemetryModels.swift` with any newer Mac changes before adoption.
Subsequent regressions exercise split records, interrupted output, typed
gaps, HTTP diagnostic boundaries and large transfer rates. Compare the
supervisor, dnsmasq adapter, service runtime and app presentation together.
These source checks establish no live session or network result.

## Tools and access

On 27 December the Linux workspace had Git 2.56.1, GitHub CLI 2.46.0,
Swift 6.4 RELEASE, Python 3.12.14, zsh 5.9, SQLite 3.46.1, zlib 1.3.1,
Rust and Cargo 1.96.1. Cached SwiftPM and Cargo dependencies allowed offline
checks. A Linux adaptation of XcodeGen 2.46.0 checked project generation
only. Recheck each host using the [development guide](../Development.md#portable-checks).

Authorized GitHub access covered private source and review refs. Drive
metadata supported the source comparison. The private Library holds
signing handoffs. None supplies the Mac's current filesystem, Xcode, Apple
SDKs, a logged-in Mac accessibility session, signing identities or physical
PXE clients. No Mac automation or native build connector was available.
The [project skills](../../SKILLS.md) guide the work without providing those
capabilities. Historical team prompts, test-readiness notes and R0 packets
do not establish today's installed state.

## Reproduce software checks

Follow [Development](../Development.md#portable-checks) for the Linux or macOS
domain, journal, view-state, bootstrap and packaging fixtures. They use
temporary directories without starting a boot service. The CAB reader tests
cover synthetic archives. They do not prove integration into a Windows
servicing workflow.

Run `make check-portable-source` with inert fixtures first. The source
review does not qualify the real runtime. Finish the [trusted WinPE rebuild
and private scan](../Development.md#review-the-winpe-bootstrap) before
accepting `make check-portable` with the actual pinned inputs.

For the full native gate, use a Mac with macOS 26 or later, a compatible
Xcode 27 toolchain with Apple Swift 6.4, XcodeGen, Python, zsh and Cargo.
Record exact tool versions. The historical `Scripts/qualify-swift64.sh`
campaign pins Xcode 27.0 build `27A5252f` and Apple Swift
`6.4.0.33.1` with clang `2100.3.33.1`. A different toolchain requires
separate evidence. Keep the production storage reserve and allow space
for the verified runtime, build products and temporary staging.

On the reconciled source, check inputs before downloading anything.

```sh
xcode-select -p
xcodebuild -version
xcrun swift --version
xcodegen --version
./Scripts/fetch-local-model.sh --check
```

The cloud snapshot excludes the 1,834,426,016-byte Qwen3-1.7B Q8_0 file and
`Packages/PXELlama/Artifacts/llama.xcframework`. If inputs are missing, use
the reviewed `./Scripts/fetch-local-model.sh` on the Mac, then repeat the
read-only check. Investigate mismatched existing inputs before proceeding.
Cache the locked Cargo dependencies and run the combined gate.

```sh
cargo fetch --locked --manifest-path Tools/WinPEBootstrap/Cargo.toml
swift package resolve
xcodegen generate --spec project.yml
git diff -- PXEStudio.xcodeproj
make check
```

Record the complete exit status, compiler, test counts, skips and Xcode results.
Check that the app, tests, local supervisor and CAB sources compile. Retest
the corrected service fixtures and the affected UI cases. A focused test pass
does not close the unfinished combined run.

## Verify catalog upgrades

Run the prepared native test package with disposable data on each supported
Mac configuration. Record the exact toolchain, linked SQLite build, source
tree, console output and both XML reports if SwiftPM splits the results.
Keep the test attachments with those reports.

```sh
reports="$(mktemp -d "$TMPDIR/ipxease-catalog.XXXXXXXX")" || exit 1
mkdir "$reports/attachments" || exit 1
swift test --no-parallel \
  --attachments-path "$reports/attachments" \
  --filter 'SQLiteCatalogRoundTrip|catalogSchema(TwoMigrates|TenMigration|TwentyFourMigration)|CatalogMigrationTests|UserTrustedDownloadSourceTests|unendedClientSessionOutsideHistory' \
  --xunit-output "$reports/catalog.xml"
```

Check the executed test names. Require the fresh round trip, the historical
v2 upgrade, both v24 lineages in `SourceWatchCatalogMigrationTests`, the
reader 28 migration and a trusted source restart. Verify the predecessor
backup, all rows, rejection of unreviewed objects, rollback and retry.
Confirm `inactiveProviderRoundTrip` executes. It saves a provider without
activating it, reopens the database, verifies the canonical bytes against
the reviewed manifest, then activates the provider and reopens it again.
Include the v10 trust and job fixture and the v24 rollback case. An empty
filtered run supplies no evidence.

On Linux, schema 19 previously dropped a table while its deletion triggers
still referenced it. The repair removes and restores both triggers inside
the transaction and checks relationships before commit. Test deletion of
either parent after rollback and after retry.

**Schema 24 remains a separate gate.** The Swift store on SQLite 3.46.1
rejected both the fresh and historical v2 inventories. Replaying the
same SQL with Python's SQLite 3.53.1 and the Swift manifest encoding
matched both existing fingerprints. Of 995 records per lineage, only
the auxiliary `name` column of `sqlite_autoindex_image_tag_1` differed.
The older engine reported `BINARY`, the newer one `NOCASE`. The unique
name key was `NOCASE` on both.

A separate Linux fixture then ran the Swift store through the public
extension API of that embedded SQLite 3.53.1 engine. The historical v2
fixture reached reader 28. Two provider probes and five selected manager
methods reached an invalid active manifest. The inactive-provider test
reproduced the same failure before activation. The insert now binds Swift
`Data` in the scope where SQLite copies its bytes. All 56 methods in the
expanded fixture passed together, including the new test and 23 scripted
manager tests. The fixture used a read-only library substitute for catalog
snapshots. It excluded automatic ISO import and duplicate reuse. The
adapter stays outside the product. These results cover two specific
engines and leave Mac upgrade qualification open.

On the same 3.53.1 fixture, 21 methods in the four migration suites
passed with the original app reader declaration and synthetic versions
24 through 27. The tests cover preservation, interrupted migrations,
unexpected layouts and repeat opens. They exercise the current reader
against earlier layouts. Verify frozen readers separately.

Two further selections ran 37 complete methods from
`CatalogStoreTests.swift` with their supporting declarations. The
open-session test initially tried to create a catalog at revision zero.
With the required first revision, it found an open session beyond the
256 most recent rows and confirmed its later closure. Repeat this check
before accepting the installed maintenance flow.

On 28 December, seven current catalog tests passed on Linux with SQLite
3.46.1, including both unexpected index variants. The positive source
watch upgrade still failed at v24 for **both** fresh and historical v2
fixtures. All 28 methods across five migration suites passed on SQLite
3.53.1 through its public extension API. The `schema-24-image-tag.tsv`
attachments confirmed the auxiliary collation difference above. Compare
them with the target Mac's attachment, then test both positive upgrades
and recovery on the actual linked reader. Neither Linux run changes the
approved inventory list.

If a disposable fixture stops at v24, retain the exact refusal and compare
the following read-only results using the **same** SQLite build as the test.
Preserve the approved fingerprints. Never edit the live catalog to fit them.

```sql
SELECT sqlite_version(), sqlite_source_id();
SELECT i.name, i.origin, x.seqno, x.cid, x.name, x."desc", x.coll, x.key
FROM pragma_index_list('image_tag') AS i, pragma_index_xinfo(i.name) AS x
WHERE x.name = 'name'
ORDER BY i.name, x.seqno;
```

## Mac acceptance checklist

- Review the selected build number against the installed pair and supported
  catalog reader. Preserve a compatible backup of the app, helper and data
  before upgrading a reader-26 catalog to reader 28. Do not reopen upgraded
  data with an older reader. Verify both architecture slices, signed entitlements, staged
  payload and licence hashes, pair manifest, installer receipt and protected
  migration evidence. Inspect a disposable upgrade and compatible recovery.
  Preserve edits made after migration.
- Run `swift test --no-parallel --filter 'StudioAppInstanceLockTests|QualificationCaptureLifecycleTests|InProcessStudioServiceTests.miniTFTPEvidence'`.
  With disposable support data, verify second-instance refusal, relaunch and
  owner-only lock permissions. Exercise both startup paths using the stub.
  Stop, simulate a fresh ordinary Online observation and check that no old
  capture survives. At the separately authorized capture gate, retain exactly
  one manifest and XPC receipt. Keep all real listeners off during source checks.
- Run `swift test --no-parallel --filter 'StudioCatalogPresentationCacheTests|CatalogOperationsRefreshTests'`.
  With a disposable legacy cache and delayed service stub, check the saved
  labels in Image Library and Boot Profiles. Failed, expired or future-dated
  reads must leave editing, Windows reinspection, driver removal and Guided
  Setup progress pending. Retry by keyboard. Check VoiceOver labels and
  compact layout. Verify a fresh same-ID draft uses current arguments,
  profile links return and only display fields reach disk. Keep old caches
  and support data private.
  In a disposable Mac account, test an ordinary cache, a linked app
  directory and a group-writable entry. Verify safe fallback, an unchanged
  link target and mode `0600` after a successful save in repaired storage.
  Check effective ACLs and record cold and warm launch times.
- In Profiles, edit a Ready profile containing historical notes. Confirm that
  the notes survive Save without becoming current blockers. Choose Boot Menu,
  then Details for the same row and reveal it through the command palette.
  Repeat in the compact sheet and in a wide inspector.
- Check the generated boot menu and driver delivery with disposable fixtures
  before using real media. Verify that a returning child script exits its
  route, a legacy capture rejects a UEFI-only default and a case-sensitive
  recipe uses the exact source path. Test direct INF copies and renamed
  sources in both section orders. Remove the source while retaining the
  destination name and confirm that the import fails safely.
  Test a quoted comma and semicolon, an empty reference and an unterminated
  quote. Check that the flat importer rejects unsupported filenames even
  when a file with the truncated name exists.
- Run `swift test --no-parallel --filter 'WindowsDriverPayloadImporterTests|QualificationEvidenceAuthorityTests'`
  on the Mac. Confirm that incompatible historical firmware records remain
  readable for audit and cannot authorize publication. Retest the native
  file permissions, exclusive publication and durability checks.
- Run `swift test --no-parallel --filter 'AutomatedInstallModelTests|UnattendedInstallTests|StudioWindowsSetupSelectionTests|ProfileWorkflowPresentationTests|StudioProfileDraftRulesTests|ManagedWindowsReinspectionPresentationTests|ImageLibraryPresentationTests'`.
  Confirm all seven suites ran. In a disposable library, inspect a
  comma-containing name, a long list and an older image. Check the
  edition menu and language button with keyboard and VoiceOver. Try
  replacing the image and changing the draft while the menu is open.
  Inspect the saved synthetic XML locally. Manual must leave edition and
  disk choice to the operator and retain the selected display language.
  A stale reply cannot confirm a refresh. A confirmed older Setup version
  can complete a refresh without making the image eligible for drivers.
- Run `swift test --no-parallel --filter 'ProfileDriverAdmissionTests|WindowsSetupDriverCapabilityTests|WindowsDriverProfileSaveTests|WindowsDriverPublicationCapabilityTests'`.
  Confirm the four suites actually ran. Choose a package and change the
  image or source settings before Save. Try both editor entry points.
  With a disposable catalog, remove the executing version after review
  or corrupt the inspection record. Verify refusal before the previous
  default or revision changes. Check an inventory-only selection, a
  disabled draft and a repaired package separately. Verify publication
  rechecks the actual source and package before serving any files.
- Run the Start and diagnostics checks with service doubles before any
  approved client test.

  ```sh
  swift test --no-parallel \
    --filter 'HealthTelemetryPresentationTests|StudioLoadableStateTests|QualificationCaptureLifecycleTests' \
    --xunit-output "$TMPDIR/ipxease-preflight-$(uuidgen).xml"
  ```

  Try Start from the keyboard, change the network and switch back before
  dispatch. Repeat with sleep, a replaced service and a delayed diagnostic
  reply. A retired, queued Start must never reach the helper. A failed check
  stays visible until a valid retry or a new configuration. Confirm that
  Diagnostics waits for Start or Stop and its help explains the delay.
  In the PC installation flow, an expired candidate or missing runner
  observation must leave the single-use SMB token available. Confirm a
  fresh heartbeat with equivalent checks preserves the original deadline.
  Keep Stop accessible when the service degrades.

  Delay an already dispatched Start or Stop across sleep and wake, then
  across app termination. Cover a higher-revision old reply, an old error
  and a delayed or failed wake read. Check that the interrupted request
  shows **Unconfirmed** in Operations and Overview. Keep newer evidence
  intact. **Refresh** in Network & Services must read status without
  repeating the command. Check the actual service state before retrying.
- In Diagnostics, compare stale, unavailable, running and current results with
  VoiceOver. Check that each Copy action names its check. Exercise Account,
  onboarding and settings restoration. Test all nine routes and sheets at
  900×620 and 1440×900 or larger, both appearances, keyboard-only navigation,
  focus order, increased contrast and reduced motion.
- At the 720×468 minimum Settings size, verify Advanced, onboarding, both
  report actions and keyboard focus. With synthetic private names and paths,
  confirm the support summary excludes free text. Check that detailed reports
  warn before sharing and that VoiceOver announces copy success or failure.
  Use a diagnostic with a suggested fix and two events in one second.
  Repeat across a daylight saving time change using test dates. Check
  Copy Event, Copy Report and the detailed Settings copy for matching
  UTC milliseconds, severity and order. A time outside the supported
  range must read as unavailable. Keep event text out of the summary.
  Pause Activity, filter out every row and copy the report. Confirm it
  contains the paused events. Resume after a refresh and check Follow Newest.
  Keep a diagnostic menu open across a changed result and verify the older
  selection copies with a stale warning.
- With disposable fixtures, verify two custom download sources have
  independently reachable controls and reopen with the approved metadata.
  Retry a cancelled job while a removal is pending. The old confirmation
  must leave the newly retained ISO intact. Simulate an older catalog reply
  and check that Downloads and Operations retain the last listing with a warning.
  With VoiceOver, confirm both views wait for the last byte before announcing
  100 percent and show verification separately from transfer progress.
- Check destructive confirmations with synthetic profiles, grants and
  disposable images. Start with the focused app tests.

  ```sh
  swift test --no-parallel \
    --filter 'ImageLocationPresentationTests|ImagePreparationPresentationTests|ProfileMutationTests|ProfileWorkflowPresentationTests|SourceRefreshTests|StudioControlContractTests' \
    --xunit-output "$TMPDIR/ipxease-confirmations-$(uuidgen).xml"
  ```

  In Image Locations, review a referenced ISO, then replace the folder
  grant, revision, observation or location list before confirming. Check
  both dismissal orders, Retry and a second review. A retired confirmation
  or cancellation before dispatch must leave the descriptor unopened.
  When the helper has committed, interrupt the following read. Check that
  **Refresh Status** retrieves readiness without repeating preparation.
  A stale or empty unavailable catalog cannot settle the result. Verify
  current Ready and Action Required messages with VoiceOver for both
  in-place preparation and managed Windows reinspection.

  Cover Delete Profile, Remove ISO Folder, release of folder access and
  Detach Reference. Exercise Escape, click-away, VoiceOver, keyboard approval,
  explicit Cancel, closing the window and opening a new review for the same
  item. Confirm that an old callback cannot dismiss the new review or act
  on a changed grant. Check both dismissal orders with a delayed reply.
  For full image removal and managed copies, change the catalog during
  preparation. Verify the actual target, expiry, remaining locations and
  active menu separately. A closed review must stay closed.
  Check both removal adapters with synthetic catalog responses first.
  Return pending work for a managed copy and for a complete image. Fail
  the next refresh. Verify that the original warning survives a retry
  without repeating the removal, naming a path or copying audit text.
  Check the 16-notice limit within 512 Activity rows. Verify that a
  journal reset leaves these local warnings intact, that VoiceOver
  describes their lifetime and that relaunch clears them. Recheck the
  actual operation state separately.
  Repeat with an error message that includes a test path. Check both
  local warnings and service events in Copy Report. Set a test clock
  backward between two removals and verify Follow Newest still selects
  the more recent operation. If refresh fails, the next accepted snapshot
  should include the warning.
- Run the full transfer tests in disposable directories. Keep the scripted
  URL protocol and synthetic providers in place.

  ```sh
  swift test --no-parallel \
    --filter 'DownloadManagerTests|DownloadTransportTests|DownloadCheckpointTests|DownloadDestinationTests|DownloadValidatorTests|DownloadRedirectMetadataTests' \
    --xunit-output "$TMPDIR/ipxease-downloads-$(uuidgen).xml"
  ```

  Start with no saved validator. Pause or cancel with retention between
  progress reports. Resume only the same direct source with an exact
  strong validator and matching length. A changed representation must
  restart at zero. A delayed failure must leave the next attempt alone.
  Check cleanup after cancellation, restart during verification, concurrent
  first reads and a replacement file at the old path. Confirm the private
  staging directory and the final size and SHA-256 checks before import.
  Run automatic import, duplicate reuse and the full SQLite catalog on
  macOS. The Linux fault simulations use a substitute ledger. Separate
  tests use a temporary SQLite catalog and scripted transfers. Neither
  exercises the installed library writer.
- In the same disposable fixtures, run the maintenance and update tests.

  ```sh
  swift test --no-parallel \
    --filter 'maintenanceWaitsForDownloads|maintenanceDuringRetirement|unconfirmedQueueHistory|StudioUpdateControllerTests' \
    --xunit-output "$TMPDIR/ipxease-maintenance-$(uuidgen).xml"
  ```

  Hold a transfer open, pause it and delay its final reply. Maintenance
  must wait for the worker to exit. Check that ordinary Stop and Cancel
  remain available after a refused reservation. A queued job with missing
  or inconsistent history must wait for explicit control. Pause and Resume
  should queue a fresh attempt. Verify the hosted app and remote helper
  separately. With no prior listing, open Downloads settings during an
  update check. Dismiss the update while the pane is visible and again
  after closing it. Only the visible pane should load. Separately test
  ordinary Quit during automatic import and inspect recovery on relaunch.
  Run `swift test --no-parallel --filter DownloadManagerTests` with
  disposable inputs. Replace a staged file while import is waiting. Also
  change bytes in place without changing the size. Inspect the row with
  the keyboard and VoiceOver. Confirm the replacement survives Retry,
  Remove History and relaunch. Move it aside and retry. Check a matching
  managed copy, a missing file, a link and a stale catalog entry. Confirm
  that an occupied destination retains its own bytes and a bad copy
  cannot commit an image. Verify cleanup and publication through the
  authenticated pair. Retain separate evidence for interruption before
  the failure record becomes durable.
  Exercise both current and legacy download directories. Replace a private
  parent and check that cleanup refuses the replacement. Pause a new job
  before any transfer, leave an unrelated file at its staging path, and
  try Resume, Cancel and Remove History. Verify the file survives. Fail
  cleanup once, retry with the original file and repeat with a substitute.
  Reopen the catalog after cancellation and confirm a file with no retained
  transfer evidence is left for review. Replace a completed ISO with a
  same-size file of different content. Require refusal and retained history.
  Check large-file hashing, descriptor use and interruption on the Mac.
  Reopen a disposable catalog with a cross-job path, wrong filename,
  embedded NUL or invalid text. Confirm rejection before any cleanup.
  Keep the original bytes for inspection. Run the full
  `DownloadProviderCatalogTests` and `DaemonXPCV2Tests` suites on the Mac.
  Check a full 32-job listing and the existing Finder reveal safeguards.
  Force a first listing failure in Downloads settings. Check that no
  placeholder zeros appear, Retry is keyboard and VoiceOver accessible,
  and Open Downloads reuses the main window. After a failed refresh, keep
  the last known counts marked as stale until a current result arrives.
- Exercise sleep and wake during a delayed refresh. An old reply must not
  change the selected interface, revive owner controls, clear current work
  or request Stop. Confirm that a fresh observation restores access and
  that deliberate Stop still works. Use injected clocks to test stale and
  future observations without changing the system clock.
- Run `swift test --no-parallel --filter 'StudioStatusReadOrderTests|SourceRefreshTests|HeartbeatMonitoringTests|InProcessStudioServiceTests'`.
  Delay a snapshot and a heartbeat on one connection, then with a new
  helper connection. Release an old success and an old failure after
  the new result. Check both runner rows, timestamps and history.
  Repeat during profile and activity reads. A retired request cannot
  clear the replacement or increment its failure count. Confirm a real
  interruption retries the heartbeat once and a business error never
  retries. Check that a completed command returns its own result.
- After a failed heartbeat, confirm that a fresh, accepted Offline
  snapshot with both runner rows stopped stays current. Expired,
  missing or residual runner evidence cannot confirm shutdown. Outside
  the startup grace period three consecutive failed observations must
  report the helper unavailable.
- Run `swift test --no-parallel --filter 'StudioUpdatePolicyTests|StudioUpdateControllerTests|HelperLifecycleTests'`.
  Check the 30-second callback limit with elapsed time. A fresh observation
  cannot extend that window. Exercise active work and stale responses.
  Sleep before a queued repair begins and while waiting for a maintenance
  Stop. After wake, neither old request may unregister the helper or resume
  installation. Retry explicitly and require fresh evidence of both lanes
  stopping with zero active work and sessions. Exercise a slow runner reply.
  At 30 seconds the maintenance reservation expires even if a new snapshot
  appears current. A rejected request must leave a capture timer armed.
- Run the Stop regressions with isolated test roots and synthetic runners.

  ```sh
  swift test --no-parallel \
    --filter 'ServiceSessionInventoryTests|HelperMaintenanceWindowTests|unendedClientSessionOutsideHistory|restartScrubsPreexistingPersistedFailureInsight|maintenanceReservesHostedWork|helperMaintenanceReservationBlocksNewWork|stopConfirmsBothLanesWithoutClear|maintenanceUsesOrdinaryRunnerStop|installationPreparationRequiresZeroSessionEvidence' \
    --xunit-output "$TMPDIR/ipxease-stop-$(uuidgen).xml"
  ```

  Confirm every selected method executed. On a fresh startup and after
  monitored sessions end, only an explicit, clean Stop can supply the
  terminal count. Later reads keep unavailable or stale history. Check
  refusal for missing components, an open record outside the newest 256,
  uncommitted closure and lost observations. Verify direct inventory,
  recipe, folder and servicing writes stay blocked during the reservation.
  An authorized scan abort and normal emergency Stop must still work.
- Run the runner lifecycle suite with its synthetic drivers and isolated
  storage. These tests exercise the app and service code without issuing
  boot requests.

  ```sh
  swift test --no-parallel \
    --filter 'PrivilegedRunnerLifecycleTests|runnerElapsedLease|runnerBridgeExpiry|runnerLeaseIdentity|retiredHeartbeatRequiresIdleEvidence|diagnosticsRequireRunnerEvidence|invalidRunnerEvidence|combinedReadinessRequiresAllDataPlaneRoles' \
    --xunit-output "$TMPDIR/ipxease-runner-$(uuidgen).xml"
  ```

  Check both XML reports. Repeat Stop during launch and payload replacement.
  Expect busy while the driver drains. A delayed reply must never claim or
  stop a replacement. Check that a cleanup error retains the authorized
  retry. Cross the lease deadline during a read with and without renewal.
  A stale or missing runner report must leave local diagnostics readable
  and Stop available. Verify the same behavior on the installed pair before
  accepting the change.
- Reopen a disposable history in Devices with more than 32 sessions.
  Within the 256 most recent starts, give an earlier session the latest
  end time or retained event. Check that it appears on the first page
  with a stale observation at that time. Keep event details out of the
  status reply. A live observation must still control the displayed time.
- Run `swift test --no-parallel --filter 'ActiveMenuPresentationTests|StudioShellStatusTests|TestBootOperationTests'`.
  With a stub server, keep the connection fresh and expire the menu, then
  reverse the dates. Try a clock rollback, a current empty publication and
  a disconnected view. Compare Overview, Boot Profiles and Devices at narrow
  widths and with VoiceOver. Only a current publication can show the active
  default, generation and cache. Confirm the correct route failure appears
  and stale evidence never enables the simulated launcher.
  Include `ActionCapabilityTests`. Use a service double to change firmware,
  address, interface or generation while the request is queued. Keep the
  menu fresh while expiring just the HTTP row. Verify zero obsolete launches.
  Cancel before dispatch, delay Stop and check the cancellation history.
  After a cleanup failure, Stop must remain available for retry.
- Run `swift test --no-parallel --filter NativeAccountOAuthClientTests`
  with the injected transport and temporary repository. Retire a held
  response before success, a transport failure and an oversize response.
  Confirm request admission stays closed until drain. A cancelled task
  should report cancellation, a retired context should report supersession
  and a current request should preserve its actual error. Leave account
  access disabled. Live service approval remains separate.
- Run `swift test --no-parallel --filter 'StudioProtectedWindowsSMBTests|HealthTelemetryPresentationTests|StudioShellStatusTests|InProcessStudioServiceTests'`.
  Use injected service snapshots. Change only the published generation,
  expire just the SMB observation and switch the selected interface.
  Check the transfer metric, the service inspector and Network together.
  Confirm that duplicate roles cannot claim readiness and that a retained
  cleanup failure stays visible. Check Starting, Stopping, Offline and a
  runner failure with a still-current share. Leave the listeners off.
- With synthetic fixtures only, run
  `swift test --no-parallel --filter 'UnattendedSessionOwnershipTests|UnattendedSessionManagerTests|HTTPAnswerCacheTests|GenerationTransferResourceTests|looseAnswerIsNotPublished|ubuntuAutomatedProfilePublishesNoCloudRoutes'`.
  Check file modes and inherited ACLs on APFS. Verify that a loose answer
  never replaces a rejected publication. Confirm the typed transfer IDs
  and anonymous NoCloud records. Keep live HTTP and client tests separate.
  Inspect response headers without retaining private bodies. Account for
  older cached copies and interrupted local sessions separately.
- Check Windows session recovery with disposable provider doubles first.

  ```sh
  swift test --no-parallel \
    --filter 'elapsedAdmissionBudget|lateAdmissionRollback|lateProviderCleanupFailure|foreignAdmissionCannotBeRevoked|providerCleanupWithProof|savedWindowsAdmission|unreadableWindowsRecovery|retainedWindowsPreparationStop|supervisedWindowsCleanup|liveWindowsCleanup|supersededHealthRead|retainedWindowsDetach|scheduledWindowsCleanup|idleShareCleanup|staleReceiptCannotRevokeReplacement|stopDuringStartup|SupervisorObservationTests|durableAdmissionReconcilesAfterRestart|windowsFirstReply|unconfirmedWindowsStop|detailedSettingsReport' \
    --xunit-output "$TMPDIR/ipxease-cleanup-$(uuidgen).xml"
  ```

  Test an authorized Stop with a delayed provider, partial revocation,
  renewed client identity and a replaced ledger. Confirm retries serialize
  and only the exact admitted records can retire. Check invalid or unreadable
  evidence followed by a missing file or an empty list. Status must retain
  the warning, with Start and installation blocked. This protection after
  an unreadable first observation lasts for the process. Verify actual
  protected helper startup recovery separately across a restart. Preserve
  the original ledger and withhold acceptance if cleanup remains uncertain.
  With two saved sessions, fail one cleanup and confirm that Stop fails.
  Retry only the remaining session. Separately fail one session's detach
  while a second remains active. Pause and release the retry. Verify that
  the second share's endpoints remain visible and the warning lasts until
  exact retirement. Overview, Network Services, Diagnostics, Settings and
  VoiceOver must agree on uncertain cleanup and the next action. A passing
  Preflight must not erase the warning. Check expiry with both providers.
  Hold an older status reply across cleanup, retry, Stop and restart.
  It must not restore a stale PID or share, hide a failure or stop the new
  run. Repeated supersession should show unavailable SMB status while a
  running supervisor retains its lease. Refresh to confirm the binding.
  Stop and Stop & Quit can interrupt other installations. Check for that
  warning before confirmation. If the app exits before cleanup is confirmed,
  reopen it and verify the result.
  Interrupt startup at the command boundary during preflight and child
  launch. The ordinary toggle can be disabled during startup. An authorized
  emergency Stop must wait for the outstanding step and all cleanup.
  Require an idle result with no lease or child before a fresh Start.
  Verify pending cleanup blocks Start even without a lease. Exercise the
  two-second Stop retry and 30-second session retry. Replace a session for
  the same image and verify its predecessor’s timer cannot withdraw it.
  Require separate evidence for restart and interrupted writes.
- Suspend update preparation, abort, then retry. Verify that only the live request
  resumes. Check whether Sparkle 2.9.5 can deliver overlapping postponements.
  A direct double callback in a synthetic harness needs confirmation against
  the framework. Verify expired or superseded Stop results cannot remove the
  helper or resume installation. Quit must still finish with honest status.
  Use the pinned Sparkle generator on a reviewed Mac. Compare the generated
  version, build, URL and length and verify the signature over the selected ZIP.
  Record real upgrade and safe interruption results separately.
  Run `python3 -B Scripts/test-update-publication.py ReleaseBuildTests` and
  `python3 -B Scripts/test-installer-upgrade.py`. On macOS, run
  `swift test --no-parallel --filter 'StudioUpdatePolicyTests|ReleaseToolingTests|DistributionScriptContractTests'`
  in a disposable checkout with the required tools. For a reviewed public
  archive compare the version, build, both channel fields, feed and public
  key using native `plutil`. Check that a private archive has an explicit
  empty feed. For that private build, verify the qualification bundle
  against the actual archive commit before signing. Keep the 17-row
  checksum list and exact identity with the review. Confirm the 11 shell
  launchers are executable without executing them. On a disposable copy,
  try a different service source with new checksums, a missing row and
  a linked entry. All must fail before signing. Confirm the archive and
  payload permission passes leave symbolic links and their external
  targets untouched. Exercise Apple’s XML and binary plist readers, including
  malformed metadata. Confirm the component expands to
  `/Applications/IPXease.app`. Verify any custom Sparkle selection using an
  approved offline fixture. A channel label alone proves no feed isolation.
  With a non-text current channel and a valid legacy value, confirm that
  About and Updates show Invalid and no update can start. Test whitespace
  and an invalid port in the feed without contacting a remote endpoint.
- Run `swift test --no-parallel --filter InstalledProductLookupTests`.
  In a disposable Mac fixture test a root-owned Applications directory
  with admin group 80 and mode 0775. Check the private pair and Developer
  ID paths, including the previous app name. Repeat with interrupted
  metadata and link scans, an unreadable ACL and a long ACL listing.
  An incomplete check must stop selection before launch or replacement.
- Use a logged-in authorized desktop for UI Automation, Accessibility and
  genuine captures. The [archived September Pass 11 attempt](https://github.com/T-J-X/iPXEase/blob/39e5497a5aa30637e6a37435652bf94d28700b6c/Docs/validation/PASS11_RESULT_2026-09-08.md)
  stopped before app launch. It yielded zero fresh UI methods.
- Verify the private installer, mounted disk image and uninstall refusals in
  a disposable macOS environment. Confirm what happens when an installer-managed
  helper remains registered. The script refuses removal in that state. The
  in-app removal option is available only for app-managed registration.
  Test refusal of a public replacement with a retained private pairing
  record, a global runner plist, either dangling link or an active app
  registration. Check repair after authorized removal and a same-build
  repair with an obsolete receipt alone. Preserve managed data throughout.
  Run `python3 -B Scripts/test-package-publication-exit-cleanup.py --require-complete`
  as a regular Mac user. Root can read the intentionally unreadable fixture.
  Require every case to execute. Verify that failed file identification
  preserves uncertain paths and still attempts independent cleanup. Run
  the native migration tests for mixed catalog readers and a pending WAL
  with operator edits before accepting rollback.
  Use a disposable paired installation. Interrupt rollback during
  preservation, restoration and helper registration. Attempt replacement
  with and without the legacy app path. Require an unresolved journal to
  block both installer lanes before quiesce. Preserve both bundles, the
  catalog, pairing record and protected journal. Verify terminal upgrade
  and rollback states against the saved team and actual on-disk paths.
  Check a failed process query, an unreadable ledger and an incomplete
  directory scan. Require refusal, then complete recovery and retry.
  A read-only preflight precedes quiesce and preparation rechecks the
  journal under its lock. Test concurrent interruption separately because
  that lock ends before package replacement.
- In Activity, exercise overlapping refreshes, a full 4,096-event window
  with a moving tail, retention loss and a journal reset. Verify that stale
  replies and failures cannot rewind the view. Keep paused and filtered
  displays distinct from the latest service state.
  Start two refreshes at the same cursor. Allow the earlier request to
  deliver a replacement journal, then fail the later fetch at its old
  cursor. Check that the new history remains visible. Fail a request
  for the current cursor and verify its normal recovery behavior.
  Replace a full journal after one page and again after 127 pages. The
  next refresh must continue from the replacement cursor without hiding
  valid events. Delay a completion by more than 15 seconds, deliver an
  older reply after a newer one, then test a future timestamp. Confirm
  that the rate follows the worker observation and totals count each
  accepted completion. A slow transfer or a missing work count must not
  read as idle.
- Keep the Sparkle feed unset until the release owner confirms the endpoint
  and existing key. A dry run emits a plan only. Public publication requires
  separate authorization, valid signing identities, notary acceptance, a
  checked update feed, authentic release artifacts and a tested upgrade path.

## Later qualification

Continue software work first under the [October order](SOFTWARE_COMPLETION_WORKBOARD_2026-10-10.md).
Measured performance, installed lifecycle, recognition quality, connected
account and licence integration, native Windows worker behavior, authorized
network tests, physical clients, the full Secure Boot chain, an immutable
24-hour soak, a fresh clone and the final audit remain separate gates.
Keep physical installation campaigns deferred until the owner resumes them.
Historical Pass 09 records concern the UI. They establish no physical result.

Keep `Scripts/run-q0-product-transaction.sh` with its Build 116 evidence.
It expects the legacy executable and matches the former protected-share
wording. Its predicate rejected a synthetic healthy current event and
accepted the same fixture with the historical spelling. Before a new Q0
run, review the installed app identity, launcher and typed service evidence
together. A matching message alone accepted an unrelated event kind,
absent active generation or mismatched SMB and broker addresses in
synthetic controls. Check typed evidence, generation and both endpoints.
The frozen startup interval accepts 10–300 seconds. The current app
accepts 0–120 seconds. Preserve each historical result with its own inputs.
Do not qualify this candidate by substituting strings in a historical run.

After software closure and explicit approval, use one spare wired x64 client.
Stop at disk visibility before any partitioning or installation. Record the
image, client, firmware and disk observation. Obtain separate approval for
installation. Verify local reboot, cleanup, Secure Boot and rollback with
separate evidence.
