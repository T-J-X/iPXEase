# Development guide

## Repository layout

- `Sources/PXECore`: domain types, DTOs, recipes, renderers, safe paths, and lifecycle state.
- `Sources/PXEServiceKit`: catalog, import helpers, diagnostics, XPC, service coordination, process supervision, SMB management, and HTTP implementation.
- `Sources/PXEStudioApp`: native SwiftUI product, app-hosted control plane and authenticated privileged-runner adapter.
- `Sources/PXEStudioDaemon`: authenticated launch-daemon and explicit engineering entry points.
- `Sources/PXEHTTPServer`: standalone HTTP child entry point.
- `Sources/PXELocalModelRunner`: owned, unprivileged local recognition child; the app and service framework do not link its inference runtime.
- `Sources/IPXeaseLocalTestSupervisor`: follow-on native unprivileged Local Test Boot supervisor; the optional reviewed QEMU provider is external.
- `Scripts/WindowsServicingWorker.*`: separately deployed Windows endpoint and inert regression fixtures; macOS checks do not prove Windows servicing.
- `Packages/PXELlama`: local package for the exact verified upstream universal XCFramework.
- `Resources/App/ThirdParty`: pinned runtime payload, manifest, notices, and exact license texts.
- `Tests`: Swift Testing suites.
- `project.yml`: XcodeGen source of truth for the application/archive project.

Start with the [current native queue](validation/SOFTWARE_COMPLETION_WORKBOARD_2026-10-10.md#current-native-queue)
and [source comparison](validation/CLOUD_NATIVE_HANDOFF_2026-12-26.md).
For campaign evidence read the
[September 30 project completion runbook](validation/PROJECT_COMPLETION_RUNBOOK_2026-09-30.md)
and [`native redesign validation`](validation/UI_MODERNIZATION_2026-09-30.md).
The broader acceptance plan is
[`PXEASE_CANONICAL_COMPLETION_ARCHITECTURE_AND_GOAL_PLAN_2026-08-11.md`](PXEASE_CANONICAL_COMPLETION_ARCHITECTURE_AND_GOAL_PLAN_2026-08-11.md).
Historical frozen scopes, the V14 packet and
[archived R0 execution ledger](https://github.com/T-J-X/iPXEase/blob/39e5497a5aa30637e6a37435652bf94d28700b6c/Docs/validation/R0_EXECUTION_LEDGER_2026-08-11.md)
retain their exact candidate boundaries. Newly authorized source improvements
need fresh evidence; a Build 116 qualification result does not validate Build 117.

## Portable checks

Use `make check-portable-source` for a source review without the boot binaries.
The Python and Swift packaging verifiers run against inert files in disposable
directories. Metadata tests check all nine recorded payload bindings. Native
manifest tests also check component versions, trust and provenance fields.
The command never supplies a missing production input. It cannot qualify
boot payloads, signing, installation or a network route.

Run `make check-portable` to also verify the real runtime files against the
checked-in manifest. It stops if any required payload is missing or damaged.
Keep `make check` as the full macOS gate. Never fill in a missing executable
from an old build or a quarantined copy.

Both portable commands require Swift 6.4, Git, Python 3.9 or later,
`/bin/zsh`, `/usr/bin/shasum` and the standard build toolchain. Linux needs
`pkg-config` and the development headers for SQLite and zlib.
On Debian the extra packages are `pkg-config`, `libsqlite3-dev`, `zlib1g-dev`,
`zsh` and `libdigest-sha-perl`.

Check the active checkout and toolchain before using a shared build directory.

```sh
git status --short --branch
git rev-parse HEAD 'HEAD^{tree}'
swift --version
python3 --version
/bin/zsh --version
command -v make git /usr/bin/shasum
if [ "$(uname -s)" = Linux ]; then pkg-config --modversion sqlite3 zlib; fi
make check-portable-source
```

The script copies complete files into a temporary package and checks Swift
Testing reports for executed tests. If a required regression is missing or
skipped, the gate names it and stops. Keep `REQUIRED_CASES` in
`Scripts/check-portable.py` aligned with deliberate test renames.
Linux uses the pinned Apple swift-crypto
and swift-asn1 dependencies, the system SQLite library and a test-only POSIX
adapter. The first run needs access to the pinned dependencies or a populated
cache. The product keeps its own dependency graph and signing settings.

The portable service target compiles the production catalog and exercises
schema 19 rollback, retry, attachment deletion and rejection of broken
relationships on disposable databases. It also checks rejection of altered
schema 24 inventories and mismatched provider proofs. Two unexpected index
collations must produce distinct refusal fingerprints. Each fingerprint
must be stable on repeat open, with schema 24 intact and no new backup.
The test records the SQLite build and the key and auxiliary collations in
`schema-24-image-tag.tsv`. Those refusals cannot establish a successful
upgrade to reader 28. Run the
[catalog upgrade checks](validation/CLOUD_NATIVE_HANDOFF_2026-12-26.md#verify-catalog-upgrades)
on the target Mac before replacing the installed pair.

For required Swift tests, inspect the emitted xUnit reports for skips.
An overload can share its reported name with a passing case. The portable
gate rejects that combination. Keep the console output as well, since
the parser cannot detect skips the producer omits entirely.

Coverage includes PXECore, migration contracts, the service event journal,
overlapping polls, transfer rates, clock corrections and bundle metadata.
The client menu tests vary connection state, reply time and menu observation
time independently. They check the displayed count, default and generation.
The gate checks the Windows Setup version independently of the installation image,
including older metadata with no boot version. Profile saves that need a
current catalog remain a separate [Mac check](validation/CLOUD_NATIVE_HANDOFF_2026-12-26.md#mac-acceptance-checklist).
The operation tracker must preserve an unconfirmed request when a later
Start or Stop takes the same slot. The portable test covers the tracker.
Run the native preflight and image preparation suites for the app callbacks.
The lease tests use simulated time. The session inventory and maintenance
tests use inert clients. The complete privileged runner still needs the
[Mac lifecycle tests](validation/CLOUD_NATIVE_HANDOFF_2026-12-26.md).

The gate checks generated iPXE routes, recipe path case, extracted driver
inventories and the qualification store against disposable files. Linux
exercises the store's `fsync` path. macOS still tries `F_FULLFSYNC` first.
A synthetic INF or matching campaign is insufficient evidence of driver
delivery, firmware compatibility or a successful client boot.

Service checks verify the lease visible after heartbeat, reclaim and
release, including a rejected release from an older run. They check how
the supervisor reports unavailable SMB evidence while a lease remains
valid. An incomplete reading calls for a refresh. A confirmed failure
during Windows cleanup needs a separate recovery check.

The portable Windows checks exercise edition boundaries, draft choices
and the real answer-file serializer. Inspect `windows.editions` together
with `windows.editionUTF8Lengths` in the app's in-process snapshot. The
second field marks the UTF-8 byte length of each inspected name and
keeps embedded commas intact. Missing, ambiguous or inconsistent data
must never supply an edition menu. Preserve the legacy XPC response
size and catalog schema. A saved profile still needs normal validation.
Use synthetic account values and keep generated answer files private.

**SwiftPM compatibility.** `UnattendedSessionManager.registerSession`
provides temporary local storage only. The HTTP router no longer serves
loose files under `Unattended/`. Publish the complete NoCloud pair through
the normal generation builder. Both the lookup and streaming paths
require the admitted manifest. Scripts, Windows session files and NoCloud
answers request `no-store`. Ordinary media retains its existing policy.
The portable checks cover local ownership, expiry, cache policy and
on-demand wire identities. The full publication fixture still needs macOS.

`StudioStatusReadOrderTests` run the app's passive status ordering and
retry code with in-memory connection objects. An older success or error
cannot overwrite a newer settled read. Cancellation alone does not retire
another caller. Only a current heartbeat transport failure can request
one reconnect. Profiles and activity use the connection that delivered
the snapshot. A failure there must not cause a second heartbeat. The
XPC connection and installed helper still require Mac tests.

`StudioCatalogPresentationCacheTests` runs against the complete native
catalog models using disposable property lists. Explicit schema 2 fields
also decode legacy rows. Omitted data includes unattended settings,
commands, answer references, customization, metadata, source filenames,
notes and local assessments. Operator-entered labels and display names
can still identify media. Reading does not rewrite an older file. The
next successful save replaces it at `catalog-presentation-v1.plist`.
Keep the catalog display projection separate from service authority.

Use a disposable cache when testing storage. A linked app directory,
a linked or shared-writable file, or a directory writable by another
account must leave the first frame empty. System-managed links above
the app directory can remain. The cache accepts owner-controlled legacy
files, limits reads to 8 MiB and publishes new records at mode `0600`
by atomic rename. An unchanged heartbeat can skip a write for 24 hours
even after external cache removal. Check repair with a new cache instance
or a changed catalog.

`StudioAppInstanceLockTests` uses private temporary directories. The app
retains the legacy `PXE Studio/app-instance.lock` path across upgrades. It
checks the parent directory, file ownership and link count, then acquires
the lock before restricting permissions. Only the explicitly parsed
`-PXEaseQualificationCapture` launch enables detailed qualification output.
Keep that task context through the async Start call. A bounded GUI start
uses the same service without requesting evidence. Always validate the
runner receipt, even when no record is written.

The app checks cover pause and follow behavior, support summaries, retained
diagnostic context, custom source identity, download confirmations, update
policy, guided setup, operation history and feature loading. Transfer
fixtures build requests without sending them. They check byte ranges,
validators, file identity and concurrent writes during Pause and Cancel.
Packaging coverage includes local model fixtures, update archive verification,
selected release tests, runtime verifier contracts, licence hashes and disposable
launcher and uninstall checks. The suite does not start the app or a PXE
service. The installer and migration tests run zsh checks with substitute
process, permission and journal results. Reproduce them independently with
`python3 -B Scripts/test-installer-upgrade.py` and
`python3 -B Scripts/test-product-migration-trap-scope.py`.

`python3 -B Scripts/test-operator-entrypoints.py -v InstalledBundleScans`
exercises the installed app lookup against a disposable bundle. It
substitutes the system tools and tests incomplete scans, partial metadata,
a writable ACL and the root-owned, admin-group-writable Applications
folder. Run `InstalledProductLookupTests` on macOS to check native tools.
A lookup failure must leave the selected path empty.
The installer publication cleanup suite reports `PARTIAL` when
Darwin cases are skipped. For a separate receipt, run
`python3 -B Scripts/test-package-publication-exit-cleanup.py --result-json "$evidence/cleanup.json"`
with `evidence` set to an existing private directory and a new filename.
The native gate requires complete coverage under an unprivileged user.
Run bootstrap unit tests separately with the locked crate cache.
Skip the fetch step when cached or offline. Rust 1.96.1 was
used for the cloud run.

```sh
cargo fetch --locked --manifest-path Tools/WinPEBootstrap/Cargo.toml
CARGO_TARGET_DIR="$PWD/.build/winpe-tests" cargo test --locked --offline \
  --manifest-path Tools/WinPEBootstrap/Cargo.toml --bin pxease-winpe-bootstrap
python3 -B Scripts/generate-winpe-third-party-notices.py --check
```

The [native handoff](validation/CLOUD_NATIVE_HANDOFF_2026-12-26.md) lists
the checks that still require macOS. Keep the historical Build 115 entry
points separate. The unattended script requires that exact installed pair
and performs a network transaction. `install-everything.sh` rejects existing
apps, receipts and retained machine support roots. It cannot rule out
user-only data on a manually altered host. Use the current paired installer
for current work.

## Fast development loop

Use Swift Package Manager for the fastest compile/test cycle:

```sh
./Scripts/fetch-local-model.sh
swift package resolve
swift build
swift test
swift run IPXease
```

The explicit preparation step downloads the official model and inference runtime
selected in `Resources/App/ThirdParty/local-model/model-manifest.json`, verifies
their byte counts, hashes and framework tree, and refuses to replace differing
existing inputs. Large model and framework artifacts are ignored by Git; a fresh
clone needs this step before package resolution. `./Scripts/fetch-local-model.sh
--check` verifies prepared inputs without downloading or running inference.
Neither application launch nor passive status invokes this script.

The new recognition provider uses the official Qwen3-1.7B Q8_0 model and llama.cpp
b11146 in a single-purpose child. The wire accepts bounded ISO evidence, not paths,
commands or model choices. The parent holds its admission until the child has
exited, including cancellation and timeout. The model, framing, sampling and
grounding policy are bound to one provider identity. Changing any of them requires
fresh useful-output and lifecycle evidence. Legacy Gemma/Core ML source and tests
remain as historical regression coverage; they do not qualify the replacement.
Consult the current completion runbook for the actual default-provider and
candidate validation status.

The October 10 source adds inspected Windows facts to explicit recognition after
the same read-only ISO descriptor, full digest, size and current catalog evidence
have been verified. A bounded UDF recognition fallback is allowed only with that
verified inspection; other parser failures still reject. Prompt and grounding
versions are now 2, with provider identity
`c551c1880b2ba2f747b1199d1aae6a58227216fb19bcca2f1a196d022975bc6d`.
Weights, runtime, instruction, grammar, framing and sampling pins remain unchanged.
Raw model answers are retained separately from acceptance or abstention. This
source change needs its own useful-output evidence; earlier inference results
do not qualify the revised provider.

Recognition produces review-required suggestions only. A suggested architecture
can describe a boot target without proving the installed operating-system payload
architecture. Shared derivative layouts can require abstention. Preserve actual
failed corpus results when tightening these boundaries; never relabel abstention
as successful identification. Apple Setup Assistant advice remains separate.

All ordinary app launches select `InProcessStudioService`. It hosts
`DaemonServiceRuntime` in the app process, with catalog, profiles, publication
and state under `~/Library/Application Support/PXEase`; it supervises the
user-level HTTP child. Its
`ProductionStudioService(snapshotEnrichmentMode: .runnerSurface)` adapter
uses authenticated XPC for privileged proxyDHCP, sealed mini-TFTP, protected
SMB and one-shot legacy-root migration. The privileged runner rejects general
catalog and import requests. Obsolete demo/service-mode environment variables
cannot select a different composition, and fixtures remain in test targets.
Launching the app alone does not start the data plane. Use Start only on the
controlled test network. See [Architecture](Architecture.md) for the split.

Check `xcode-select -p` and `swift --version` before a build, and retain the
selected toolchain with the resulting candidate. One coordinator owns shared
SwiftPM/Xcode builds, generated projects, packaging, helper changes and GUI
interaction while parallel agents edit agreed files in the saved checkout.

Run the complete repository gate before handing off a change:

```sh
make check
```

For a fresh checkout or after clearing Cargo caches, prepare the WinPE helper's
locked dependency cache while network access is available:

```sh
cargo fetch --locked --manifest-path Tools/WinPEBootstrap/Cargo.toml
./Scripts/generate-winpe-third-party-notices.py --check
```

Use the full fetch without `--target`: the offline, Windows-filtered license
audit still needs metadata for additional dependencies, including `libc`, that
a Windows-only fetch can omit. The audit remains locked and offline; preparation
preserves `Cargo.lock`. Cargo is build-host tooling, not an app runtime dependency.

`make check` validates property lists, parses the runtime JSON manifest, verifies all pinned runtime and license hashes, confirms the dnsmasq slices, runs the SwiftPM build/tests, generates the Xcode project, and requests a locally ad-hoc signed `arm64 x86_64` Debug application. The gate resolves its DerivedData location to a physical path, including when `.build` points to an external cache, and disables the app debug-dylib layout so executable content checks inspect the application code. If the selected beta toolchain cannot link both slices, the gate explicitly reports and validates an `arm64` fallback instead of claiming a universal result. The Xcode product is also checked for its app icon, Sparkle framework, helpers, launch-daemon metadata, and runtime assets. Each helper must finish its bundled-framework `--help` check within 30 seconds; timeout terminates that exact child, attempts a bounded reap, and fails the gate. Local signing does not establish installed-helper pairing, distribution signing or release qualification.

## Source-observation reconciliation development

Source observation and referenced-image preparation use dedicated read-only
file-handle methods on the app-hosted runtime; the restricted privileged runner
admits no file-handle import route.
Tests and adapters must preserve that dedicated boundary instead of routing
descriptor payloads through the ordinary request method. Never elevate an
app-supplied path string into filesystem authority. Preserve the binding among
the saved source-folder bookmark, validated relative path, per-file bookmark,
read-only descriptor and revision-bound `LibrarySourceLease`.

Keep multi-gigabyte hashing outside actor/runtime mutation lanes. Only the
revision- and fingerprint-checked source-observation transaction belongs in the serialized
library mutation section. A missing canonical digest-and-size match must remain
`verifiedUnmatched` for the default verify-only intent. The separate
`addReference` intent may create a referenced-only canonical image only when the
request is bound to the exact prior `verifiedUnmatched` fingerprint, digest, and
byte count and the hosted runtime's descriptor verifier independently revalidates
the current file. That image
must remain unknown, `Action Required`, without a managed ISO path, recipe,
profile, extracted assets, integrity claims, or boot publication. If the digest
already exists, attach the verified reference to that canonical image instead of
creating another one. The explicit metadata-first reference path can instead
create a pending-verification card from the sealed descriptor and observation
metadata; it has no verified digest or boot-readiness authority. Full verification
and preparation remain separate requirements.

Preserve command-bound receipt lookup before descriptor hashing and mutable
source preflight. The final transaction gate must revalidate descriptor authority,
check cancellation/deadline, insert the immutable receipt, and then commit with
completion winning over late cancellation. New receipts use their versioned
payload for exact response timestamps; the indexed decision time remains an
integrity/retention field. The combined source declares SQLite reader 28, which includes the schema 27
Windows media changes. The catalog document uses its own version. Combined migration and paired
installation checks remain pending for that follow-on. Schema-12 receipts
bind request intent and admission evidence within the migration history; legacy
result-only schema-11 receipts remain readable only as explicitly supported
verify-only requests.

Schema 25 adds source reconciliation state and committed scan generations. The
migration verifies the exact supported schema-24 structure before changing it;
cancelled or incomplete generations never replace a completed listing. Folder
watching is an app-side capability and does not change the v23 privileged XPC
contract. FSEvents provides change hints; descriptor-authorized scans remain the
source of file identity and listing content. Stop and Quit must drain owned
scans and release the event stream.

Schema 26 preserves schema-25 tables and operator rows while advancing the
reader capability for the managed Windows reinspection operation. Older
readers must refuse this catalog before reading its new operation kind. An
explicit **Recheck & Prepare Windows ISO** action can inspect an older,
unprepared managed Windows image without replacing its image identity or
profile links. Only newly extracted boot files belong to its cleanup journal;
the existing ISO remains a read-only source throughout preparation and recovery.

Schema 27 also supports an explicit **Refresh Windows Setup Information** for
an already prepared Windows image imported by an earlier app. This is a
metadata refresh, not another import: it revalidates the ISO and existing boot
assets, records the inspected WinPE build, and preserves the image, files and
profile links. Its recovery journal never owns those pre-existing assets as
cleanup targets. Reader 26 must refuse the newer catalog. Installed Build 123
used schema 26. Source migration and installed replacement are separate
checkpoints in the [October 10 workboard](validation/SOFTWARE_COMPLETION_WORKBOARD_2026-10-10.md).

The optional driver-package route requires a Windows 11 install image and a
verified boot WinPE build of at least 26100, plus authenticated network source
access. An install-image build alone cannot establish the executing Setup
capability. Older metadata without boot facts remains usable for its existing
no-driver routes and offers the explicit refresh before driver delivery. The
inventory, sealed flat-package delivery and Windows runtime loading are distinct
from signature/device acceptance or Windows-worker offline DISM servicing.

The incoming application's integer `IPXeaseCatalogSchemaVersion` is also the
installer reader-capability declaration. The authenticated native preflight
checks the existing catalog before installation or rollback proceeds. It must
not restore an older catalog over later operator writes. On the selected host,
Apple SQLite retains empty WAL/SHM files after a successful close; the guard
checks their stable, owned state instead of deleting them or treating their mere
presence as an active writer. Nonempty WAL and recovery journals still refuse.

Useful focused filters while editing this path are:

```sh
swift test --filter SourceObservation
swift test --filter ReadOnlyISODescriptorVerifier
swift test --filter SourceRefreshTests
```

These focused commands do not replace `make check` or the explicit generated-app
build gate before handoff.

## October 10 software follow-ons

The SW05–SW08 layers, CAB/ZIP extraction, exact derived-candidate capture and worker
export are integrated in the current source. Consult the workboard for its exact
revision and dirty changes, combined compiler/test result and installed pair.
The earlier Build 124 source checkpoint does not qualify the combined Build 125
candidate. Combined validation and paired installation remain pending, as do
native Windows and live-workflow results. Written fixtures/read-only review are
not execution proof. Physical PXE and installation campaigns remain deferred
until software completion; source integration closes none of those gates.

### Optional reviewed QEMU provider

Local Test Boot uses an external operator-installed provider, currently restricted
to reviewed QEMU 11.1.2. **Overview → Local test client → Set Up Provider…** inspects
the executable, native code identity, complete linked-library closure and selected
firmware, then requires explicit registration of the review. UEFI CODE/VARS must
come from a reviewed matching package. Registration and passive capability checks
neither install QEMU nor start a client or PXE.

The app rechecks the reviewed menu generation, firmware, current HTTP
observation and selected network before dispatch. A Stop during that
queue must record cancellation without a spurious launch error. Do not
enable another launch until Stop replies. After dispatch the backend
remains responsible for validating current authority and cleanup.

Keep QEMU unprivileged and app-owned. The installed trusted sibling
`Contents/MacOS/IPXeaseLocalTestSupervisor` starts a small pre-exec gate at the
future client PID. The authenticated helper durably registers exact GUI,
supervisor and gate PID/birth identities before execution is released; active
registration rechecks the reviewed provider identity. QEMU begins paused with
`-S` and is released only after registration. The helper supplies the reviewed
network bridge rather than launching QEMU as root. Cancellation, Stop, Quit and
helper recovery retain ownership until exact child exit and bridge cleanup are
proved. Ordinary Local Test Boot must not substitute for Qualification Capture.

### Protected SMB readiness and worker recovery

`StudioProtectedWindowsSMBTests` run without a server. They exercise the
same service rows as the app. The transfer metric and service details
require fresh, consistent observations. A supplied menu must agree with
the generation. A legacy response can omit the menu. A duplicate role
cannot establish readiness or prove cleanup. Keep explicit cleanup
failures visible. These checks affect presentation only.

The readiness follow-on verifies immediately after exact account, ACL and share
admission. Only defined raw authentication/refused/timeout native outcomes may
retry with the same freshly provisioned, unchanged and unissued credential.
The monotonic bound is 135 seconds, at most 12 attempts, with bounded backoff;
security, permission, content and cleanup failures are terminal. No guest,
plaintext, unsigned or credential-rotation fallback is permitted.

A durable attempt marker precedes worker launch; its PID/birth receipt is identity
only, not proof of exit. Unknown ownership on the same kernel boot remains blocked
across helper restarts. The recovery action is to restart the Mac and then finish
normal cleanup; restarting or reinstalling only the helper cannot prove exit.
Startup diagnostics carry that action. Automatic app presentation remains open
while the helper deliberately refuses XPC admission; do not claim installed UI
proof or infer authority from an unauthenticated file. Cold/warm readiness,
physical exit and installed cleanup measurements remain pending.

### Windows worker, archives and derived candidates

The explicit **Drivers → Open Windows Preparation…** workflow enrolls an existing
SSH alias with reviewed host-key bytes, an independently enrolled public signing
key and an actual Windows/ADK/tool compatibility policy. Deploy and configure the
reviewed worker on an approved x64 Windows host first; the app neither installs
remote software nor accepts new host keys automatically. The worker's signing
key and tool configuration are separate from the Mac's local recipe identity.

Preparation binds the current original ISO digest/bytes, profile revision,
boot-WIM identity, complete selected INF/CAT payload and imported target inventory.
Imported hardware facts are review evidence with an expiry, not live inspection.
The reviewed plan precedes source transfer and DISM. Verify the signed result,
current worker/tool facts, returned WIM and signer/OEM/hardware-ID receipts before
retaining the separate unqualified output. Interrupted or uncertain process/mount
cleanup holds the job reservation until authenticated reconciliation succeeds.
The original ISO and existing prepared assets are never cleanup targets.

**Export Windows Worker…** copies eleven verified kit files into a new,
exclusively published local folder, including the source manifest, endpoint code,
guides, fixtures and deliberately incomplete configuration example. The finite
kit is staged by `Scripts/stage-windows-worker.py` and bundled under
`Contents/Resources/WindowsWorker`; its manifest identity and each byte count/hash
are checked before export. Export performs no Windows install, execution, key
creation, tool enrollment or host-key acceptance. Provision the reviewed x64
Windows/ADK/PowerShell endpoint separately using the exported guide.

**Drivers → Extract Driver Archive…** submits a reviewed ZIP or single-cabinet CAB
through the enrolled worker. It preserves the original archive and the 10 GiB
reserve, verifies signed context/inventory and exact downloaded output identities,
and retains separate owned extracted sources. Encrypted/multipart archives,
ZIP64 and executable wrappers are unsupported. **Add to Drivers Inventory…**
only adds the reviewed source record. **Prepare Selected Package** rechecks one
resolved same-folder flat INF/CAT/payload closure (up to 16 files, 16 MiB per file,
32 MiB total); other layouts remain reviewable with an actionable refusal.

**Open Profile for Package Review…** stages the exact receipt/package and saved
profile/image bindings. The editor's **Review Prepared Driver Package** rereads
those bindings and the actual editable draft around the physical import. Applying
it affects the unsaved draft only; Save and Enable remain separate. Changing the
profile/image/draft invalidates stale review. Proprietary vendor EXE extraction
stays external and explicit. Extraction and decoded worker DTOs grant no signature
trust, hardware applicability, servicing acceptance or boot qualification.
Combined validation, export interaction and all native Windows execution remain
pending for this integrated source.

The derived-capture source provides **Test Prepared Copy…** only for the exact
retained output/receipt and current original image/profile. Fresh hardware review,
manual UEFI x64, authenticated network source, normal preflight, operation tokens,
expiry and Stop-first checks still apply. This explicit attended test is separate
from ordinary publication: no automatic import, enable, Ready state, client menu
entry or qualification grant follows servicing. Actual elevated Windows DISM,
archive extraction, derived capture, physical installation and Secure Boot results
remain unproved until their separate candidate checks run.

### Local recipe signing and exact-archive trust

Local signing is an explicit unprivileged Keychain operation in a dedicated
namespace. Opening Settings/editor or reading status must not create/list keys,
sign, approve or activate. Prepare review from the exact materialized draft,
bundled base, same-pack predecessor, selected public identity and fresh catalog/
trust revisions; reread those facts around physical signing. Cancellation keeps
admission until signing actually returns. No private-key export or external
account credential reuse is introduced.

The ordinary signed `.pxerecipepack` archive remains untrusted until **Trust This
Exact Pack** approves its exact archive/manifest digests, version and public-key
fingerprint. **Install Inactive** and **Activate** are separate explicit actions.
Trust/install/activation and relevant rollback require stopped services and fresh
backend revisions. Revocation preserves files/history and blocks fresh serving;
**Review for Trust Again** rechecks the stored original archive without signing or
activating it. Custom recipes remain experimental and cannot bypass media readiness
or physical/Secure Boot qualification. Reader 28 migration, live Keychain and
installed interaction checks remain pending for the combined candidate.

Core local operation remains account-independent. The account foundation does
not establish connected sign-in or entitlement services; those external endpoints
and verified account contracts remain separate dependencies. The retired
website is outside the native build and release path.

## Xcode project and archives

Generate or open the project with:

```sh
xcodegen generate --spec project.yml
open PXEStudio.xcodeproj
```

`Scripts/build-app.sh` is the canonical archive path. It attempts an unsigned
`arm64 x86_64` local build first and falls back to an explicit arm64 archive
when the selected Xcode toolchain cannot link its universal Swift
compatibility libraries. Developer ID signing requires `SIGN_IDENTITY`,
`TEAM_ID`, `SPARKLE_FEED_URL` and `SPARKLE_PUBLIC_ED_KEY`. The builder
retains timestamped archives and preserves the previous app as a backup.
The public publisher requires a universal Release build. Regenerate and
review the project and dependency lockfiles before selecting the release
commit. A change to these inputs stops publication.

The direct builders and publication scripts share a positive decimal
`UInt64` build limit. Before signing, compare the archived marketing
version, build, both release-channel keys, feed and public key with the
requested strings. A failed read or changed value blocks the archive.
Test missing, malformed and conflicting release channels independently.
Only absent or blank current text can fall back to a legacy value.
The app validates the channel alphabet before lowercase conversion.
A raw space in a feed URL is invalid. Use an encoded path if needed.
A custom channel in the app is a client preference. Check the actual
appcast and Sparkle selection separately before relying on channel isolation.

For the private no-team helper lane, use `Scripts/build-local-helper-installer.sh`.
It is intentionally separate from the Developer ID scripts, builds a universal
`arm64 x86_64` app/helper set with the selected supported toolchain, pins the
exact app/helper CDHash for each architecture in a root-owned schema-v2 pairing
manifest, and emits an unsigned package with installation-time ownership checks
that still requires explicit administrator installation. The private package
quiesces its exact launchd runner before replacement and uses an explicit
non-relocatable, strict-identifier, atomic component policy so audited rollback
packages are not skipped merely because their bundle version is lower. The
private lane uses the exact root-owned legacy LaunchDaemon package contract; the
Developer ID lane retains `SMAppService`. The paired builder explicitly
clears the update feed and checks that the archived `SUFeedURL` is an
empty string before signing. Updates to a paired app must keep the
matching helper and pairing record together.

Before signing, the private builder checks the archived qualification
bundle against the selected Git commit. Its checksum list must contain
the 16 tracked inputs and the generated `SOURCE_IDENTITY` in the same
order as the Xcode project. The builder verifies their bytes, directories,
file types and permissions. Owner-writable staging copies are allowed.
Missing, extra or linked entries stop the build. Review any changes to
the listed sources and rebuild from the intended commit. Regenerating
the checksum list alone cannot repair stale source bytes.

Run `python3 -B Scripts/test-installer-upgrade.py -v QualificationBundle`
to exercise only disposable fixtures. This compares a defined source
subset. A complete source review and a Mac archive check are still required.

## Product name upgrade and rollback

The current scheme and executable are `IPXease`; archives contain `IPXease.app`.
`PXEStudio.xcodeproj`, Swift module/target names, `dev.pxestudio.*` signing and
launchd identifiers, existing data locations and preference keys remain stable.
Use `swift run IPXease` in place of `swift run PXEStudio`, or use the explicit
`Scripts/PXEStudio` developer launcher. SwiftPM has one canonical app product;
putting both names on one executable target caused dependency-scan warnings in
the selected Swift 6.4 build system. Operator launchers validate the
fixed modern or previous installed path against the registered helper and
protected private pair, or the matching Developer ID team; an invalid partial
upgrade is a repair state, not an invitation to launch a different peer.

The public installer binds the incoming build into its preinstall script.
It checks the authenticated app on the current or previous path and the
public component receipt before mutating state. Same-build repairs still
need the native catalog check. The private lane retains its separately
reviewed rollback procedure. A retained private pairing record or global
runner plist blocks a public replacement, including dangling links.
A stale private receipt by itself does not establish current ownership.
Repair with the matching installer. Review any switch with an administrator
and preserve the catalog and protected migration journal.

For a private paired upgrade, stop services, quit the app, build the reviewed
local-helper package, then install it explicitly with macOS Installer. Preinstall
refuses active app, HTTP, model or dnsmasq processes and recovery ledgers; it
quiesces the exact runner and records the old bundle identity, pair and launch
manifest before payload replacement. Postinstall verifies the new pair and
bootstrap, then moves only `/Applications/PXE Studio.app` into a root-owned
0700 journal under `/Library/Application Support/PXEase/BrandingMigration`.
It does not move catalogs, preferences or source media. Preferences retain wire
schema 3 with an optional icon field so Build 117 can read the shared settings.
Schema 1/2 migrations remain; interim schema 4 development payloads migrate back
to 3. A Build 117 save omits the unknown icon, so returning to the new app selects
Aurora. Catalog reader compatibility and actual upgrade/rollback qualification
remain independent; retain the separate pre-upgrade user-state backup.
Preparation does not qualify the new candidate.

The unsandboxed app's canonical preferences are in the operator's physical
`~/Library/Preferences/dev.pxestudio.app.plist`. For campaign verification and
restoration, use its explicit absolute path; quit the app before changing it.
On Terry's Mac, `defaults -verbose export dev.pxestudio.app -` instead selects
the retained `~/Library/Containers/dev.pxestudio.app/Data/Library/Preferences/`
store with schema 1. The absolute `/Users/terry/Library/Preferences/dev.pxestudio.app`
export matches the canonical schema 3 file. Verify the backing path, payload
hashes and unchanged fields; do not merge or delete the retained container.

To recover a recorded private rename after stopping and quitting the app, use
the reviewed source checkout:

```sh
sudo ./Scripts/rollback-product-rename.sh
```

An optional `--journal-id migration-ID` selects a protected recorded journal,
never an arbitrary path. Recovery validates saved identities, retains the modern
bundle and pair, restores the exact old bundle/pair/manifest and verifies the old
runner before bootstrap. Incomplete or contradictory records fail with the
artifacts retained. The Developer ID migration preserves the pinned team;
public rollback is not yet qualified and the script refuses it. Hash-bound
Build 115/116 campaign wrappers and attested records keep their historical paths;
do not use them as a current upgrade or rollback installer.

Build intermediates can use explicit absolute `SWIFTPM_SCRATCH_PATH` and
`XCODE_DERIVED_DATA_PATH` overrides with `make check`; the gate records resolved
product paths and stages frameworks from the selected SwiftPM bin path.
`BUILD_NUMBER=119 make check` also checks the actual Debug bundle version.
The private archive builder accepts `XCODE_DERIVED_DATA_PATH` for its Xcode
intermediates while retaining archives and packages under `OUTPUT_ROOT`.
Existing caches, source inputs and evidence are not relocated by these options.

The installer includes an owned universal native migration tool compiled at
build time. Upgrade and rollback do not require Python or Command Line Tools on
the operator's Mac. Each protected journal retains the tool, its source and
signed-byte identities, and the reviewed recovery scripts. The checkout recovery
route above loads that retained tool after the temporary package script directory
is gone. Its immutable journal binds native source and signed bytes;
public package preparation additionally needs a matching Developer ID Application
`SIGN_IDENTITY`, separate from `INSTALLER_SIGN_IDENTITY`.

`Scripts/notarize.sh` accepts only a valid Developer ID Application build. It retains the submitted zip so the exact notarization input can be audited.

## Reproducing boot components

`Scripts/build-dnsmasq.sh` downloads the pinned 2.93 source archive, verifies it, builds both host architectures with the reduced feature set, verifies the output hash, and installs it only after all checks pass. The expected binary pin was produced using Xcode 27 / Apple clang for a macOS 26 deployment target; a toolchain change requires deliberate manifest review.

`Scripts/fetch-boot-assets.sh` downloads the official iPXE 2.0.0 signed bundle and wimboot 2.9.0 release, verifies the release bytes, then verifies each boot-critical artifact before copying it into the runtime directory.

Do not casually update versions or hashes. Inspect upstream release notes, licensing, Secure Boot signatures, and the generated configuration first; then repeat the complete VM and hardware matrix.

### Review the WinPE bootstrap

The [recovery record](import/IMPORT_STATUS_2026-12-26.md) identifies the
excluded executable. Leave it excluded. Review the Rust source, locked
dependencies and notices in a clean, trusted checkout. Run the
[portable checks](#portable-checks) and locked Rust tests first.

On an approved Mac builder, verify Rust 1.96.1 (`31fca3adb`), the installed
`x86_64-pc-windows-gnu` target, Homebrew `mingw-w64 14.0.0_3`, GCC 16.2.0
and an existing Cargo cache for that target. With no concurrent edits, run

```sh
./Scripts/build-winpe-bootstrap.sh --candidate-only
```

Cargo uses the lockfile and builds offline in a new
`build/WinPEBootstrap-review.*` directory. Retain the Git revision, tool versions, input hashes, output size
and SHA-256 with the review. Stop if the tool probes fail, the input inventory
changes or a source path is symbolic. Independently rebuild and compare the
bytes. Scan the candidate with approved private tooling before considering it
for staging. A file type check alone cannot clear the candidate.

**The no-argument script stages a new build and rewrites its manifest pin.**
Use that mode only for approved promotion in a disposable trusted checkout.
Compare the staged SHA-256 to the scanned output before accepting any changes.
If the bytes differ, keep them out of the release and investigate the build
and scan again. Review the digest and notice changes. Require
`make check-portable` against all nine real inputs, then the macOS gate.
Windows and protected-source qualification remain separate.

## Controlled data-plane testing

Before any real PXE test:

1. Use an isolated wired layer-2 test network.
2. Confirm a separate router is the only device issuing DHCP address leases.
3. Record the selected interface, numeric IPv4 address, subnet, and current link state.
4. Run the application's diagnostics and dnsmasq configuration validation.
5. Capture UDP 67/68/69/4011 and TCP 8080 traffic with tcpdump or Wireshark.
6. Prove SeaBIOS and OVMF paths in a VM before attempting physical hardware.
7. Confirm every listener and temporary share disappears on stop and process termination.

The explicit daemon preflight accepts a JSON launch configuration:

```text
PXEStudioDaemon --preflight CONFIG.json
```

Explicit Start coordinates the app-hosted HTTP/publication runtime with the
authenticated privileged runner. dnsmasq supplies proxyDHCP only; the runner's
separate sealed mini-TFTP listener supplies bootstraps on UDP 69. Start failure
must roll back both lanes, and Stop must confirm both local and runner cleanup.
Real network work remains for isolated engineering tests until the hardware
matrix passes. Never use full-DHCP behavior on a normal LAN; v1 does not support it.

## Release acceptance still required

Source-level tests are not evidence that firmware will boot. Retained Q1 Linux
and Q2 Windows protected-SMB attended and unattended QEMU routes now exist.
Product acceptance still needs the remaining
firmware dimensions, OVMF/physical Secure Boot, representative real x86-64
hardware and Ethernet, macOS firewall/lifecycle/address-change/concurrency
coverage, final-candidate repeats, a 24-hour soak, and the final release audit.

Terry's personal R0 additionally requires a reproducible ad-hoc-signed
app/helper set, explicit administrator approval, a declared supported host
architecture, and retained install, replacement, rollback, interruption, and
removal evidence on that supported Mac. Developer ID signing, notarization,
stapling, public Gatekeeper acceptance, and clean macOS 26/27 testing—including
Intel macOS 26—belong to the optional future public-distribution lane.
