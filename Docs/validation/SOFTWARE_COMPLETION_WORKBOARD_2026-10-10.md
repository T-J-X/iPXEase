# IPXease software completion — 10 October 2026

Owner direction: finish the program first; physical testing is last. Do not
start a new PXE, QEMU installation or physical qualification campaign during
software closure. Keep compile, focused regression and native application
checks relevant to implementation. Physical acceptance remains deferred and
unproved; source success does not qualify firmware or installation outcomes.

Starting source: `3f7d87c605923217e0ab647e7310e0b2f33f818b`, master.
Pre-existing dirty file: current completion runbook (retained October 3 installed123
results). Installed123 is an accepted earlier software checkpoint; new changes
need their own candidate. Root owns shared builds, generated project, desktop,
packaging and integration. Preserve current data, media and historical evidence.

| Work | Owner | State |
| --- | --- | --- |
| Full current-goal reconciliation; separate software/external/physical gaps | windows_inspector | SOURCE_REVIEW_COMPLETE |
| Profile readiness truth, enable/edit next action, driver discoverability | physical_boot_path + root | SOURCE_COMPLETE; build/UI pending |
| Driver details, linked profiles, safe inventory removal, payload count admission | windows_http_bootstrap | SOURCE_COMPLETE; build/UI pending |
| Optional advice cancellation and local recognition cancellation admission | windows_readiness + root | SOURCE_COMPLETE; validation pending |
| Offline onboarding, safe restored step, guided setup, Operations refresh | installer_resume | SOURCE_COMPLETE; build/UI pending |
| Setup engine version bound to driver delivery capability | windows_inspector | SOURCE_COMPLETE; validation pending |
| Ready Windows metadata refresh preserving source, boot assets and profile links | windows_readiness | SOURCE_COMPLETE; validation pending |
| Source-bound Windows inspection facts in optional local recognition | physical_boot_path | SOURCE_COMPLETE; validation pending |
| OAuth credential-storage failure state | wim_review | SOURCE_COMPLETE; regression pending |
| Integration, current documentation, branding, build and focused checks | root | IN_PROGRESS |
| Physical ASUS / Secure Boot / target installation | deferred by owner | NOT_RUN |

## Integrated source checkpoint

All implementation lanes in this pass are now frozen for root integration.
The full native check was started with `BUILD_NUMBER=124`, using the selected
Xcode beta 2 / Swift 6.4 toolchain and existing external build cache.
Evidence root: `/Users/terry/Documents/PXE-Evidence/2026-10-10/software-completion`.
`source-before-check.json` and the accompanying diff/new-file copies bind the
starting dirty source. `native-check-01.log` retains the actual gate output.
No Build 124 installation or hardware result is claimed at this checkpoint.

The in-place Windows refresh preserves original assets and rehashes the mounted
boot WIM rather than comparing a missing descriptor hash with its extracted
file hash. Its journal cannot own existing assets as cleanup targets. Local
recognition includes verified Windows inspection facts, and Apple advice keeps
provider admission across sheet dismissal/reopening until the old call returns.
Remaining current-provider errors and generated Windows diagnostic banners now
use IPXease/AI recognition wording; compatibility paths and wire identifiers
remain unchanged.

SW05 was separately investigated without starting a VM or server. The current
client-only Test Boot still needs a real software implementation: an unprivileged
app-owned QEMU client, native helper-owned network bridge, owner/lease/interface/
generation-bound grant, and honest client identity in normal lazy selection.
Installed Homebrew QEMU and firmware assets alone do not provide this route.
The existing helper deliberately rejects the launcher. This remains `OPEN`
source work, distinct from deferred physical proof; no feature was silently
enabled and no user-owned QEMU binary was run as root.

Known independent dependencies: native accounts have reviewed foundation code,
but no registered production OAuth client/callback and deployed licence/key
contract. No fake account or licence success will stand in for that service.
Windows worker-based offline servicing and full signed package verification are
separate from already implemented profile package delivery and Setup driver
loading. The gap report records actual implementation boundaries.

No new build, installed replacement or finished-program claim at this opening
checkpoint. Append exact outcomes and remaining work as implementation closes.

The completed opening reconciliation is
[`SOFTWARE_COMPLETION_GAPS_2026-10-10.md`](SOFTWARE_COMPLETION_GAPS_2026-10-10.md).
Its SW01–SW10 rows describe the Build 123 baseline, not subsequent closure.
Source-complete rows above remain `NOT_RUN` for the new candidate until root
records actual validation. The in-progress recognition change intentionally
updates provider evidence/grounding identity while retaining existing Qwen
weights, llama.cpp runtime, framing and sampling; actual useful-output results
remain separate from parser and grounding regressions.

## Integration check 1 and focused recovery

`native-check-01.log`: **PASS** production SwiftPM compile (274.53 seconds),
pinned payload/identity checks and native installer regressions. **FAIL** test
compilation: fourteen new recovery-test calls referenced a fileprivate identity
capture method. No test execution or Xcode application result was reached.

The test-only repair uses `LibraryOperationTarget.capture(...).identity`, the
existing public API. Production access and identity comparisons are unchanged.
The coordinator is running the affected suites in
`focused-regressions-01.log`; full-gate retry and packaging follow a passing
result. This failed attempt remains retained, not replaced with later success.

## Follow-on implementation findings

Read-only follow-on reports are retained under the evidence root:

- `sw05-implementation-contract.md`: proposed app-owned QEMU/helper-owned native
  bridge, bounded lifecycle and genuine client identity. Neither launcher nor
  bridge is implemented by this candidate.
- `sw06-readiness-review.md`: the retained condition is authenticated readable
  protected content with exact verification cleanup. No reviewed timing evidence
  establishes a minimum 90-second sleep. A replacement still needs typed native
  errors, bounded cleaned retries and installed timing evidence; current behavior
  remains unchanged in this candidate.
- `sw08-recipe-review.md`: local Ed25519 authoring and scoped trust are implementable
  without an external signing account. Missing source also includes signed
  predecessor references for updates, current-trust/revocation admission and an
  exact custom-recipe qualification route. Key creation/trust must be explicit
  operator actions. This corrects an overly broad reading of the opening
  signing-input dependency; SW08 remains OPEN software work.


`focused-regressions-01.log`: **PASS** complete SwiftPM/test compilation
(594.15 seconds). **FAIL** focused execution: 137 of 138 reported tests passed;
the supported-driver publication fixture failed physical no-follow path
validation (`Not a directory`). Application lifecycle/presentation (50), local
model protocol (24), and the other 63 service regressions passed. The fixture
owner is checking its temporary-root alias; production path checks remain
unchanged. This is a newly retained failure, not a physical boot result.

## Integration check 2 and driver timestamp repair

The publication fixture now uses a physical cache path that remains unchanged
by Foundation URL standardization. Its supported-driver case passed in
`native-check-02.log`; production no-follow path protections are unchanged.

Check 2: **PASS** production compilation (118.01 seconds), test compilation
(336.20 seconds), installer regressions and pinned component checks. **FAIL**
Swift execution: 2,105 of 2,106 reported tests passed. Application tests (526),
core tests (213) and integration tests (47) passed. One of 1,320 service tests
failed while reloading a driver inventory record. The Xcode application phase
was not reached, and Build 123 remains installed.

The failure exposed a production defect: independently evaluated default dates
could make driver creation later than inspection. Swift validation accepted
that order while the stricter SQL reader rejected it as corrupt inventory.
Both the direct record initializer and inspection review now resolve omitted
timestamps from one captured inspection time. Explicit dates remain unchanged;
validation rejects creation-after-inspection and inspection-after-update before
persistence. Stored fields and revision semantics are unchanged. Regressions
exercise default construction through both routes, catalog reload, valid
explicit dates and invalid chronology without catalog mutation. The removal
fixture also uses fixed dates for deterministic reference checks.

`focused-regressions-02.log` records the targeted recovery check. The full gate
will be repeated after that result. Failed logs remain retained. Follow-on
SW05/SW06/SW08 proposals are being prepared outside the checkout and are not
part of this frozen Build 124 source or any claimed verification.

Read-only installed-state check: the single existing Build 123 driver record
has valid chronological timestamps (`installed123-driver-chronology.json`).
Before replacement, the app was confirmed closed and a consistent private
SQLite backup plus preference copy was captured in
`installed123-before-upgrade/`. SQLite quick-check returned `ok`; its snapshot
records schema 26, 37 tables, row hashes, image/profile/driver identities and
installed executable hashes. This establishes a comparison baseline, not an
upgrade result. User-owned ISO and driver files were not changed.

`focused-regressions-02.log`: **PASS**, compilation (824.04 seconds) and all
10 reported tests in the two driver-record/removal suites (6.586 seconds).
This includes both default construction routes, invalid explicit chronology,
all three reference/payload removal cases and preservation of source files.
Exit status is 0. Root regenerated and reviewed the application project for
the five new production Swift files; the added file, group and build entries
are the only generated-project changes. The subsequent full native check is
retained separately as `native-check-03.log`.

## Integration check 3 and deterministic wait repair

`native-check-03.log`: **PASS** production compilation (60.20 seconds), test
compilation (79.05 seconds), integration (47), application (526), and core (213)
tests. **FAIL** service tests: 1,321 of 1,322 reported tests passed. The only
failure was `expiryRetiresExactPreparedGeneration` in the lazy publication
lifecycle suite. Its wait helper exhausted 1,000 scheduler yields in 0.110
seconds; expiry itself already uses an injected clock. The test-only repair
uses a bounded monotonic deadline and suspending poll interval, with owned
gate/task cleanup on thrown assertions. Production lifetime rules are unchanged.
The Xcode phase was not reached. Build 123 remains installed.

Current source checkpoint before this test-only repair:
`9ce82b82a729403a9a77c300dfce3536a08edcd4`. The existing dirty runbook was
preserved outside that commit. The full gate will bind the subsequent repair
and record its own result; previous failures remain retained.

Follow-on proposals are outside the checkout. SW06 and SW08 now have frozen
source artifacts and independent source reviews. A missing switch brace in a
new SW06 regression has a separately hashed correction overlay; original
proposal bytes remain unchanged. SW05 Test Boot and SW07 Windows servicing
are still being implemented. None of these proposals is compiled, installed,
or qualified by Build 124 results.

## Final software integration — 10 October, evening

The Build 124 checkpoint passed all 2,108 reported Swift tests. The universal
Xcode build has compiled and linked both architectures; its final signing and
artifact checks are still running. No final gate, installation or hardware PASS
is claimed yet. Logs remain in `native-check-04.log`.

Root has combined 147 follow-on source paths outside the checkout, with exact
proposal/base hashes and preserved shared-file deltas. The final source includes
SW05 supervised Local Test Client, SW06 bounded protected-share readiness, SW07
signed Windows servicing and CAB/ZIP extraction with reviewed package handoff,
explicit unqualified derived-image capture, app worker export, and SW08 local
recipe signing and separately approved scoped trust. All 122 affected Swift
files passed syntax parsing only. Typechecking, regression execution and the
combined application gate remain pending. The finite Windows kit's portable
compiler/pure checks and disposable app-resource staging checks passed; actual
Windows execution is NOT_RUN.

The superseded Build 124 checkpoint will not produce an intermediate installer.
Build 125 is the next combined candidate; one paired replacement installation
is planned after the combined checks. Its disposable Xcode cache will use
internal storage to avoid observed slow external-drive reads. Final archives
and installer output remain on removable storage. Production storage reserves
and user-owned source media are unchanged.

Source receipts: `followon-materialization-progress.json`,
`followon-staging-inputs.json`, `followon-source-syntax-final.json`,
`worker-resource-staging-smoke.json` and the frozen per-lane manifests. The
current native check binds cf5d74c6; prepared follow-ons do not inherit that
checkpoint's test results. Installed app/helper remain Build 123, reader26.

Remaining independent dependencies are unchanged: real registered production
OAuth/licensing services, actual Windows worker provisioning/execution, physical
ASUS/Secure Boot/install acceptance, applicable soak/fresh-clone/release gates.
Physical campaigns remain deferred by owner direction.

### Checkpoint closed; combined source compiled

`native-check-04.log`: **PASS**, exit0, 2,108 reported Swift tests and the
universal arm64+x86_64 Xcode Debug application, signatures, bundled-content/model
checks and Q2 scaffold checks. The Q2 scaffold does not qualify a client or
installation. This result belongs to the cf5d74c6 Build124 compiler snapshot.
After its compilers completed, root applied the reviewed combined source while
its unchanged scripts finished verification of the already-built artifact.
The binding and application timestamps are retained separately; no Build125
behavior inherits that earlier result.

`followon-main-application.json` records148 applied paths and every original and
combined file hash, preserving the prior runbook edits. The generated Xcode
project was regenerated and reviewed. Combined compiles01–06 exposed and fixed
throw propagation, unavailable imported C macro expressions, explicit Void
continuation types, shadowed Darwin functions, a missing module import and two
actual service API names. The recipe version presentation now uses its readable
semantic version. No authentication, cleanup, publication or storage check was
removed to obtain a compile.

`combined-compile-07.log`: **PASS**, full production SwiftPM compile in27.47s
(28.70s wrapper), using the internal disposable cache. The remaining existing
weak-capture compiler warning is recorded. `combined-focused-01.log` is the
next focused software regression run; test compilation/execution, the final
combined native gate and paired Build125 installation remain pending.

### Focused workflow regression repairs

`combined-focused-05.log`: **PASS** complete test compilation (49.93s),
**FAIL** execution: app83 tests/68 issues, service186 tests/64 issues; core18
tests passed. The original failure log is retained. Most failures occurred
before the asserted behavior because Foundation normalized physical macOS
temporary paths back to symlink aliases rejected by descriptor no-follow checks.
Root integrated fixture-only physical-path corrections, a seeded catalog-revision
fixture repair and the missing immutable stage-root mode in derivative fixtures.
Production source, authorization and trust guards were not weakened for fixtures.

The Local Test Client additionally exposed an actual production defect: existing
physical `/private/tmp` paths can be normalized to `/tmp`, preventing its short
socket/resources path from being admitted. A narrowly scoped successor is under
review. Recipe archive install failures are separately confirmed as fixture
ancestry failures; approval validation itself succeeded. Focused rerun and the
combined native gate remain **NOT_RUN** for these repairs. Build123 is still
installed; physical testing remains deferred.

`combined-focused-06.log`: **PASS**, exit0. This bounded run covers the
repaired recipe, Windows servicing/archive, extracted package, protected-share
readiness/recovery and worker-export suites: app80, service138 and core16 tests
(234 total), with no failures. Complete test compilation took40.46s; wrapper
elapsed74.09s. Local Test Client suites were deliberately excluded while their
production path repair was prepared outside the checkout; they remain pending.

Packaging source review confirms reader28 and exact Windows worker manifest/file
pins. Root added the supervisor to both ordinary Xcode embedded-tool signing
branches, matching the existing paired-installer and release packaging identity.
Generated-project regeneration and artifact verification follow integration.

### Physical-path integration and process fixture correction

`combined-xcode-preflight-01.log`: **PASS**, universal Debug assembly in109.50s
for the pre-successor source snapshot. Its app seal and both supervisor signing
identities passed strict verification. The explicit source binding prevents
attributing that earlier build to the later path successor.

Root integrated the reviewed Local Test Client lexical-path validation and
descriptor-relative no-follow directory creation/reopen/cleanup. The real
physical `/private/tmp` socket/resource regression and alias-ancestor no-write
case now pass. `combined-focused-07.log`: compilation **PASS** (106.70s);
Swift Testing app3/core2 passed, service49 of51 passed. Only the two native
version-inspection fixtures failed (five issues): macOS `/bin/sh` dispatched
to `/bin/bash`, correctly tripping the retained executable identity guard.
Root confirmed and stopped exactly the two owned fixture births; the identity
and exit receipt is retained in `combined-focused-07-owned-fixture-cleanup.json`.
The fixture now invokes Bash directly and has a ten-second builtin-only escape
deadline; production process identity and reaping checks are unchanged.

XCTest in focused07 passed12 guardian core/metadata cases but **SKIPPED** six
inert process cases because the fixture assumed `.build/debug`. Root corrected
lookup to the actual test bundle's sibling products directory, retaining its
explicit executable override. Focused08 runs those six native inert cases,
the two corrected lifecycle fixtures and the previously unexecuted new SMB
verification suites. No VM, PXE server or Windows worker is started by them.

### Focused software closure and combined gate

`combined-focused-08.log`: corrected provider process timeout/cancellation
**PASS**. Five of six native guardian process cases passed; FIFO fixture argument
normalization prevented its intended check. New SMB cases exposed two invalid
fixture share-name constructors. These test-only repairs preserve all real
identity, FIFO rejection, share-name and signed-worker checks.

`combined-focused-09.log`: **PASS**, exit0; all six native inert guardian cases
execute with no skips/failures (2.643s), and all14 fresh-credential/signed-worker
Swift tests pass. Compilation11.19s, wrapper20.10s. These results resolve every
known focused06–09 failure; original failed logs and their identities remain
retained. The generated application project includes the new physical-path
helper and both supervisor signing branches. Root is committing the reviewed
combined implementation before the full Build125 native gate. No Build125
installation or client/physical outcome is claimed.

### Combined full-gate fixture corrections

Combined implementation is committed at `11f934a7530a4ba0469c49210ce7fa6dd8830392`.
`combined-native-check-01.log`: **FAIL**, exit1, 320.88s wrapper. Complete
compilation passed; XCTest18, integration47, app610 and core221 passed. Service
execution reported1518 tests with six issues in five tests. Xcode/package phases
were not reached. Three pre-existing fixture assumptions caused those failures:
its default daemon runtime tried writing an authorization audit into protected
system storage; its explicit runner-kind expectation omitted the five implemented
bridge requests; its migration backup expected26-to-27 while the incoming reader
is28. Root isolated the runtime in a disposable directory and strengthened the
connection-generation cache assertion, explicitly added the supported bridge
kinds, and corrected only the migration backup target. All row/DDL/bookmark and
injected version27 rollback assertions remain intact. Production code is unchanged.

`combined-focused-10.log`: **PASS**, exit0, all seven targeted tests (3.984s),
compile13.85s, wrapper24.92s. Original failed logs and exact patch/application
receipts are retained. The corrected source proceeds to full combined native
gate02; Build123 remains installed, catalog schema26 is unchanged, and physical
PXE/installation testing remains **DEFERRED** by the owner's software-first order.

## Current native queue

Reviewed 28 December 2026 after source integration. Keep this section current
and retain the dated records above. Use the [native handoff](CLOUD_NATIVE_HANDOFF_2026-12-26.md)
for exact prerequisites and the Mac acceptance checklist. The restored October
[gap report](SOFTWARE_COMPLETION_GAPS_2026-10-10.md) records the Build 123
baseline. Check the later results above and current code before treating
an older task or assignment as open.

| Owner and state | Next action and evidence required |
| --- | --- |
| Integration · SOURCE_CHECKPOINT_MERGED | [PR #9](https://github.com/T-J-X/iPXEase/pull/9) integrated reviews 15–38. [PR #10](https://github.com/T-J-X/iPXEase/pull/10) integrated the exact review 39 tree at [`bca39c5`](https://github.com/T-J-X/iPXEase/tree/bca39c5166eb53523788526ff8a0c7806a7f9a22). [PR #11](https://github.com/T-J-X/iPXEase/pull/11) integrated Qualification 40 at owner-signed `e50bdcdea3bf61417e6e29f18c0b448b7a1647e2`, tree `87ee6a6674db2771c6ff8c055f7b3cc5ba676ad8`. Later documentation-only cleanup preserves that source. Keep non-release tags `archive/ipxease-recovery-20261227` and `archive/ipxease-q39-owner-20261228`. Compare newer Mac source, including tracked and untracked edits and the recalled S3 fix, non-destructively before installation. |
| Source and independent reviewer · ONGOING | Run [portable checks](../Development.md#portable-checks) on each candidate. Exercise ordering, loss, update cancellation and cleanup with inert inputs. Retain executed counts, skips, tool versions and tree ID. Source checks cannot authorize a boot. |
| Signing owner · REVIEW 40 INTEGRATED | PR #10's [signed review](https://github.com/T-J-X/iPXEase/commit/97859534e84f156d70545b18952afe0755e0eeaa) and unsigned integration share a parent and tree; the signed review remains in `archive/ipxease-q39-owner-20261228`. PR #11 is directly owner-signed on master. Do not reapply Qualification 40 or earlier integrated changes. For later reviews verify the live parent, trusted signature, patch digest and result tree in an isolated checkout. Obtain the owner's local GPG signature before a review push. |
| Runtime and native build owner · BLOCKED | Review and rebuild the [excluded WinPE input](../Development.md#review-the-winpe-bootstrap), privately scan it and check all nine pins. Verify the local model and XCFramework. Run `make check-portable`, regenerate the project and complete `make check` on macOS. Keep any failing output. |
| Mac app and installer owner · NOT_RUN | Check the paired upgrade and rollback against reader 28, then exercise the installed nine routes, sheets, keyboard, VoiceOver and interrupted updates. Record actual identities and results. Confirm no listeners start on launch. |
| Qualification owner · DEFERRED | After software closure and explicit resumption, retain separate measurements and results for authorized wired clients, protected shares, Secure Boot, cleanup and immutable soak. Account, servicing and release gates stay open independently. |

### Portable review evidence

Each row identifies a tested tree. Add ten offline Linux Rust tests to the
Swift and Python counts. Review 01 began on 26 December 2026 UTC, reviews
02–14 on 27 December and the post-integration reviews on 28 December.
See the private review manifest for the time, skips and exact input tree.
Record the owner's signed commit separately.

| Git tree | Scope | Swift | Python | Skipped |
| --- | --- | ---: | ---: | ---: |
| `95adbdd44df36e2eba151c0cb44b033095076ecf` | Runtime pins, update identity and telemetry | 421 | 103 | 2 |
| `530d9b386b165c17342cace1b7a07e2df6c6b21d` | Replay, update cancellation and installer cleanup | 431 | 112 | 9 |
| `b809a418f5f0ff11fe02311ac612743e0ed7d88c` | README and two historical July captures | 431 | 112 | 9 |
| `91df65c109217fe5a4547ee94b11781c439eed21` | Activity, report context, Operations and download history | 440 | 112 | 9 |
| `7af7589ef6b6f14c0a77b0d733966e20cb8f0086` | Custom source identity, control labels and wake observations | 444 | 112 | 9 |
| `0d344be62537358f69e2ee5ce2e5c97dee812750` | README artwork and responsive layouts | 444 | 112 | 9 |
| `fa636b6f3667978597289f778e0f99ea75e79bdb` | Schema 19 triggers, attachment integrity and rollback | 448 | 112 | 9 |
| `dd186bfd9a7bead4d6bee0bef011b29328ea1574` | Transfer files, validators and verification labels | 461 | 112 | 9 |
| `7723b06123c6cfcec3b717abe3ae802846be9a15` | Elapsed update deadline and suspended helper maintenance | 462 | 112 | 9 |
| `db53e403029ea5ffcb33c3a25c819e4ac281b1de` | Terminal session evidence, Stop and maintenance holds | 473 | 112 | 9 |
| `081f9cc1ebcbec602c9e3cf516763d0391b5ce5c` | Runner leases, delayed launches and truthful idle status | 481 | 112 | 9 |
| `57d766fa99fa2bac0a4b93de38e36e4d831dc88e` | Download checkpoints, controls and recovery | 487 | 112 | 9 |
| `0268742fe343df39b97fb5240c1ea2ad28be85a9` | Start eligibility, diagnostics and PC installation preflight | 487 | 112 | 9 |
| `5b37ef7a6eaf590153c0c35a4aef24cc37d659db` | Provider byte lifetime and session-history fixture; Qualification 14 merged source | 487 | 112 | 9 |
| `fd48740fcd1bfe4e5fe986c0a935cdc5ee703780` | Post-integration download retirement and maintenance | 487 | 114 | 9 |
| `01da0a1e5f68402a0f5b97d548ac6e9fe91d5776` | Bundled model files and release build numbers | 487 | 118 | 9 |
| `cf87a4cf971ea5cc07534062d9fdf75a87cb815d` | Activity rollover, transfer timing and Downloads settings | 491 | 118 | 9 |
| `bd49268168454ae93670bfe207c9c5060797a2bc` | Client selection, driver sources and firmware evidence | 513 | 118 | 9 |
| `5ea62f3ba9c070f5fe737e8182cfd5ed190d0503` | Verified downloads, managed copy reuse and recovery guidance | 514 | 118 | 9 |
| `b18814638c01a3a44b3254219f9ec3004cdca846` | Download history paths, migration compatibility and quoted driver filenames | 518 | 118 | 9 |
| `c5a84fda937ce134daac197f4bf336a604042d8f` | Windows share recovery, restored sessions and detailed reports | 519 | 118 | 9 |
| `c835799f447ad3f33cd38611ee2797d8715b819f` | Image, folder and profile confirmations | 519 | 118 | 9 |
| `a44e0aa2f44ba8675d33466a4fc3b436dd295d42` | Installer migration journal and offline checks | 519 | 123 | 9 |
| `932ed12ac33c66c3c090093dcbba0fca4fa9ab60` | Download ownership checks and restored October gap report | 519 | 123 | 9 |
| `033e136e9902281d8db540270f42c3c69ed06bfd` | Session warnings and overlapping Activity refreshes | 522 | 123 | 9 |
| `1ca38deb3740a43fefcecab7a8d6c9dba6c26041` | Windows driver profile admission | 525 | 123 | 9 |
| `bf931173f88d62a5d771e9032ed8dd2d01496548` | Boot menu evidence, Windows cleanup and service lifecycle | 533 | 123 | 9 |
| `76033ea07fdffe1c5caeeea46bda796cac34e94c` | Installer ownership, archive metadata and update channels | 534 | 132 | 9 |
| `5eabbf637063bf904fef5fd3c6b822737b21f503` | Heartbeat retries and status ordering after reconnect | 542 | 132 | 9 |
| `97f53a90e3e41e26b2fc3e4ea6690919c4c9258a` | Installed app checks, release metadata and UTC report times | 545 | 133 | 9 |
| `45473c0f32bef9a383b85b0c5851cadd7f2f76c3` | Windows edition choices, draft limits and Setup refresh | 563 | 133 | 9 |
| `4feb5fd7d9ee96988a879f2eba6c41600a4777be` | Current SMB readiness and duplicate component recovery | 569 | 133 | 9 |
| `812a3778442c708af4898a85ae757197c4b06661` | Manifest bound answers, private files and on-demand transfer history | 579 | 133 | 9 |
| `0560d8de9fdc637bd2e6103b27c273c4e84ef97c` | Explicit launch logging, instance lock ownership and October source comparison | 586 | 133 | 9 |
| `eb4b0418cfc7682d69273304896717a51a717560` | Display-only startup catalog, current editing and Setup eligibility | 595 | 133 | 9 |
| `deb818ccd43a7a2427880e8d6cf0edb8e539a1ab` | Schema 24 refusal evidence and reporting for skipped required tests | 595 | 134 | 9 |
| `9a1ef4433db2c8d037606fc1784e093c2df9d6cb` | Reviewed ISO confirmation, wake status and unconfirmed server history | 596 | 134 | 9 |
| `3ac4ee92ff58f15371d645b3086a5e894409741f` | Bind the private qualification bundle to its source commit and verify its layout | 596 | 136 | 9 |
| `a13015f2e8bd7bf2354e3663723dec978e19aba5` | Guard catalog storage and recover a complete display snapshot | 599 | 136 | 9 |
| `87ee6a6674db2771c6ff8c055f7b3cc5ba676ad8` | Qualification 40: revalidate Test Boot admission and retire stale account responses | 599 | 136 | 9 |

Review 39 and Qualification 40 have separate historical exact-tree cloud receipts, both 599 Swift + 136 Python + 10 Rust passes (745 total) and nine skips. Qualification 40's cloud source gate ran 28 December 2026, 05:00:38-05:03:51 UTC, and the imported patch was independently replayed to its exact tested tree. No independent full test rerun was performed during signing or the later documentation-only changes; this is not native Mac qualification.

Two file operations require macOS. From the second run, the installer
publication suite ran three portable cases and skipped seven Darwin cases.
Its strict invocation failed on Linux as expected. The real-input gate
still stopped at the excluded WinPE executable and the full gate stopped
at the missing Xcode toolchain. Neither produced an installer.

Local light and dark README layouts passed at 12 widths with the gallery
open and closed. Check the signed revision on GitHub and keep the historical
captures out of public materials. Verify VoiceOver on the installed pair.

**Catalog upgrade · Mac verification open.** Three positive probes on
SQLite 3.46.1 still stop at schema 24. The separate 3.53.1 Linux run
reached schema 28 and exposed a provider byte-lifetime defect. After the
repair, 51 repository tests and five synthetic store probes passed together.
These overlap the regular gate and stay outside its totals. Qualification 14
then passed 114 supported methods on the synthetic SQLite 3.53.1 setup.
The initial 116-method run retained two failures (automatic import and
duplicate reuse) because the substitute deliberately refuses those writes.
Qualification 14 recorded 609 passes and nine skips. Review 15 exercised
117 methods in a separate run on the same engine. Neither run established
Xcode compilation or actual automatic import. Follow the
[engine comparison and native checks](CLOUD_NATIVE_HANDOFF_2026-12-26.md#verify-catalog-upgrades)
before testing an installed upgrade. Preserve both approved fingerprints.
