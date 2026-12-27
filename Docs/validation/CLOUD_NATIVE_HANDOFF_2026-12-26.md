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
metadata. [Draft recovery PR #4](https://github.com/T-J-X/iPXEase/pull/4)
has an owner-signed checkpoint at `24b60e17e8646216f034d93c13e07ba46b2d5049`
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

The [current native queue](SOFTWARE_COMPLETION_WORKBOARD_2026-10-10.md#current-native-queue)
starts from that recovered source. Reconcile any newer Mac changes before
installation, including the owner's still-unverified S3 report. For new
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
The saved event model, journal and journal tests matched the September
versions before the cloud changes. The latest files found in the selected
Drive source and test folders on October 20 concern CAB handling. This
comparison cannot identify a different local fix referred to as S3. Confirm its intended behavior against the working Mac before replacing
any related code.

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
tree and both XML reports if SwiftPM splits the results.

```sh
swift test --no-parallel \
  --filter 'SQLiteCatalogRoundTrip|catalogSchema(TwoMigrates|TenMigration|TwentyFourMigration)|CatalogMigrationTests|UserTrustedDownloadSourceTests|unendedClientSessionOutsideHistory' \
  --xunit-output "$TMPDIR/ipxease-catalog-$(uuidgen).xml"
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
- In Profiles, edit a Ready profile containing historical notes. Confirm that
  the notes survive Save without becoming current blockers. Choose Boot Menu,
  then Details for the same row and reveal it through the command palette.
  Repeat in the compact sheet and in a wide inspector.
- Run the Start and diagnostics checks with service doubles before any
  approved client test.

  ```sh
  swift test --no-parallel \
    --filter 'HealthTelemetryPresentationTests|QualificationCaptureLifecycleTests' \
    --xunit-output "$TMPDIR/ipxease-preflight-$(uuidgen).xml"
  ```

  Try Start from the keyboard, change the network and switch back before
  dispatch. Repeat with sleep, a replaced service and a delayed diagnostic
  reply. Each retired request must leave the server offline. A failed check
  stays visible until a valid retry or a new configuration. Confirm that
  Diagnostics waits for Start or Stop and its help explains the delay.
  In the PC installation flow, an expired candidate or missing runner
  observation must leave the single-use SMB token available. Confirm a
  fresh heartbeat with equivalent checks preserves the original deadline.
  Keep Stop accessible when the service degrades.
- In Diagnostics, compare stale, unavailable, running and current results with
  VoiceOver. Check that each Copy action names its check. Exercise Account,
  onboarding and settings restoration. Test all nine routes and sheets at
  900×620 and 1440×900 or larger, both appearances, keyboard-only navigation,
  focus order, increased contrast and reduced motion.
- At the 720×468 minimum Settings size, verify Advanced, onboarding, both
  report actions and keyboard focus. With synthetic private names and paths,
  confirm the support summary excludes free text. Check that detailed reports
  warn before sharing and that VoiceOver announces copy success or failure.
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
  macOS. The Linux manager simulations use a substitute ledger and cannot
  establish those results.
- Exercise sleep and wake during a delayed refresh. An old reply must not
  change the selected interface, revive owner controls, clear current work
  or request Stop. Confirm that a fresh observation restores access and
  that deliberate Stop still works. Use injected clocks to test stale and
  future observations without changing the system clock.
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
- Suspend update preparation, abort, then retry. Verify that only the live request
  resumes. Check whether Sparkle 2.9.5 can deliver overlapping postponements.
  A direct double callback in a synthetic harness needs confirmation against
  the framework. Verify expired or superseded Stop results cannot remove the
  helper or resume installation. Quit must still finish with honest status.
  Use the pinned Sparkle generator on a reviewed Mac. Compare the generated
  version, build, URL and length and verify the signature over the selected ZIP.
  Record real upgrade and safe interruption results separately.
- Use a logged-in authorized desktop for UI Automation, Accessibility and
  genuine captures. The [archived September Pass 11 attempt](https://github.com/T-J-X/iPXEase/blob/39e5497a5aa30637e6a37435652bf94d28700b6c/Docs/validation/PASS11_RESULT_2026-09-08.md)
  stopped before app launch. It yielded zero fresh UI methods.
- Verify the private installer, mounted disk image and uninstall refusals in
  a disposable macOS environment. Confirm what happens when an installer-managed
  helper remains registered. The script refuses removal in that state. The
  in-app removal option is available only for app-managed registration.
  Run `python3 -B Scripts/test-package-publication-exit-cleanup.py --require-complete`
  as a regular Mac user. Root can read the intentionally unreadable fixture.
  Require every case to execute. Verify that failed file identification
  preserves uncertain paths and still attempts independent cleanup. Run
  the native migration tests for mixed catalog readers and a pending WAL
  with operator edits before accepting rollback.
- In Activity, exercise overlapping refreshes, a full 4,096-event window
  with a moving tail, retention loss and a journal reset. Verify that stale
  replies and failures cannot rewind the view. Keep paused and filtered
  displays distinct from the latest service state.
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
