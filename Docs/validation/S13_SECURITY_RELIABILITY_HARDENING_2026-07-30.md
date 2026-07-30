# S13 security/reliability hardening — 2026-07-30

## Result

S13 now has concrete hardening evidence and transport-boundary validation additions
in this lane.

The SMB orphan-recovery path in `TemporarySMBShareManager` now has explicit tests for:

- successful replay/remediation of valid ledgered SMB shares after restart;
- atomic SMB orphan ledger recovery when mixed valid/invalid records are present;
- hard rejection of malformed ledger names;
- hard rejection of share paths outside the managed library root.
- stricter download-transfer validation under boundary and malformed-input conditions
  (bad URI schemes/hosts, empty or oversized host allow-lists, invalid resume
  offsets, weak ETags, and out-of-range redirect counts) to strengthen the
  transport-authorization edge, including `DownloadTransferRequest.isStrongETag`.

`swift build` and targeted Swift-testing slices now run reliably on this host only when the
Xcode library runtime shim is applied (to work around the current `xcrun` mismatch).
The same environment is also required for `swift test` in this environment.

```text
DEVELOPER_DIR=/Applications/Xcode-27-beta-3.app/Contents/Developer \
SDKROOT=/Applications/Xcode-27-beta-3.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX27.0.sdk \
DYLD_FRAMEWORK_PATH=/Users/terry/Documents/PXE/.build/out/Products/Debug:/Users/terry/Documents/PXE/.build/out/Products/Debug/PackageFrameworks:/Applications/Xcode-27-beta-3.app/Contents/Developer/Platforms/MacOSX.platform/Developer/Library/Frameworks:/Applications/Xcode-27-beta-3.app/Contents/Developer/usr/lib \
DYLD_LIBRARY_PATH=/Applications/Xcode-27-beta-3.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib:/Applications/Xcode-27-beta-3.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/macosx:/Users/terry/Documents/PXE/.build/out/Products/Debug \
/Applications/Xcode-27-beta-3.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift test --skip-build --parallel
```

The command and wrapper below are retained for reproducibility.

This doc was updated as S13 reliability coverage grows; the latest shimmed run reports:

- 18 tests in 3 suites
- 80 tests in 19 suites
- 234 tests in 17 suites
- 45 tests in 11 suites

## Contract coverage added

- `PXEServiceKit` now exercises `cleanUpOrphans()` recovery behavior with durable,
  expected commands against a seeded listing snapshot.
- Negative recovery controls assert that malformed on-disk SMB ownership metadata never
  mutates live state and fails fast.
- The S13 controls now include explicit startup cleanup tests to support the required
  "SMB ledger recovery" gate noted in `Security.md`.
- App-layer heartbeat monitoring now has new coverage for IPv4/interface transition
  pressure and offline refresh behavior (`HeartbeatMonitoringTests`).
- `IPv4InterfaceResolver` has additional negative tests for malformed netmask and
  non-ethernet bindings (`BackendLogicTests`).
- App lifecycle hardening tests now also cover daemon crash/restart instance recovery
  and disconnected force-quit paths while the helper remains online
  (`SnapshotArbitrationTests`, `HelperLifecycleTests`, and `HeartbeatMonitoringTests`).
- System-power resilience tests now cover `willSleep/didWake` pressure by asserting
  stale-helper observation is detached on sleep and reconciled on wake through
  `SystemPowerEventTests`.
- Lease-state hardening now includes explicit lifecycle edges for expired leases and
  actor-level release/clear transitions in `BackendLogicTests`.
- XPC transport now validates `.start` and `.heartbeat` request payloads with strict
  structural checks (interface, network listener port, process identifier bounds), and
  `.stop` payload limits (finite grace period and bounded reason length), plus tests in
  `DaemonXPCV2Tests`.
- XPC transport now also validates `.importImage` payloads (safe `.iso` filename handling,
  path safety, and preferred display-name limit) and `.diagnostics` payloads (interface
  name regex, IPv4 address parse, and bounded HTTP port), with added regression tests in
  `DaemonXPCV2Tests`.
- `DaemonXPC` transport also validates listing consistency for library-source mutation
  responses (`.librarySourceUpserted`, `.librarySourceRemoved`, `.librarySourceScanCommitted`).
- `ServiceSnapshot.validate()` now runs from snapshot-bearing XPC responses for
  `.snapshot`, `.managementOwnerClaimed`, `.serverStarted`, `.serverStopped`,
  `.heartbeatAccepted`, `.imageImported`, and `.diagnosticsCompleted` with added
  regression coverage in `DaemonXPCV2Tests`.
- `ServiceSnapshot.validate()` now also rejects duplicate service-component kinds, unsupported
  schema versions, invalid timestamps, and malformed telemetry metadata.
- `DaemonXPC` transport and boundary tests now also validate recipe-pack and download
  request boundaries for malformed identifiers, oversize manifests, revision overflow,
  and invalid action combinations in `DaemonXPCV2Tests`.
- `DaemonXPC` transport now validates bulk image metadata mutation requests and
  responses for target-mode consistency, duplicate target rejection, bounded
  membership counts, and strict response ordering in `DaemonXPCV2Tests`.
- `DaemonXPC` response contract validation now also verifies response/request protocol-version
  consistency and rejects unsupported transport protocol versions.
- XPC threat-surface coverage for transport strings now includes fuzz-style invalid
  interface fixtures for `.start` and `.diagnostics` (whitespace, separator injection,
  non-ASCII, and boundary UTF-8 lengths), plus explicit boundary-valid positives for
  `.start` max-length, `.diagnostics` max-length, and punctuation-safe names.
- Boundary regressions also assert accepted edge lengths for `.importImage` and `.diagnostics`
  (boundary filename, display name, interface, and port values) and reject immediate
  overflows.
- Runtime handling now also rejects malformed heartbeat payloads at admission while
  preserving read-only state behavior in `BackendLogicTests`.
- Management-authorization policy checks now include explicit malformed proof-envelope
  fuzz coverage (`ManagementAuthorizationTests`) so truncated, expanded, and otherwise
  invalid-length envelopes are rejected for both `.claimInitialOwner` and
  `.resetOwner` without changing ownership.
- Management-owner claims are also hardened at the runtime XPC boundary (`ManagementAuthorizationTests`);
  malformed claim envelopes return `invalidRequest` and do not alter persisted owner state.
- `ManagementAuthorizationTests` also confirms `.resetOwner` is denied when the
  caller's local account identity cannot be resolved at the time of reset.
- `ManagementAuthorizationTests` now verifies image-removal operations remain owner-gated
  at runtime (`preflightImageRemoval` and `removeImage`) for both unauthenticated
  pre-claim callers and non-owner callers after claim.
- `DaemonXPC` transport and response contract now validates list-library-source request
  limits plus response-source/limit consistency with new boundary tests in
  `DaemonXPCV2Tests`.
- List-library-source response validation now also rejects mismatched source metadata entries
  and image entries for unreported sources, in addition to image-entry mismatches.

## Verification status

- New checks are in place, and a local `swift test --skip-build --parallel` run is
  passing in this environment under the compatibility shim.

- `HeartbeatMonitoringTests` now exercises start/continuity/degradation transitions for
  temporary heartbeat outages, stale-to-recovered recovery, and connection-unavailable
  thresholds after repeated failures.
- `ManagementAuthorizationTests` now includes malformed proof-envelope fuzz coverage
  for `.claimInitialOwner` and `.resetOwner` to assert invalid-length proofs are
  rejected and do not change established ownership, plus a continuity guard that
  denies resets when a local-account binding cannot be verified.
- `ManagementAuthorizationTests` now also confirms malformed `.claimManagementOwner`
  transport requests fail as `invalidRequest` and leave persisted ownership intact.
- `ManagementAuthorizationTests` now confirms runtime image-removal operations are owner-gated via
  both preflight and execute calls (`authorizationRequired` pre-claim, and
  `managementOwnerMismatch` for non-owner post-claim).
- `ManagementAuthorizationTests` now confirms diagnostics requests require a stable management
  owner (`authorizationRequired` before claim, `managementOwnerMismatch` for non-owner, and
  `diagnosticsCompleted` for the claimed owner).
- `DaemonXPCV2Tests` now includes list-library-source request and response validation,
  rejecting zero/overflow image limits, source-entry duplication, and mismatched source filters/metadata source IDs.
- `DaemonXPCV2Tests` now also validates `.upsertLibrarySource`, `.removeLibrarySource`,
  and `.commitLibrarySourceScan` response payload consistency.
- `DaemonXPCV2Tests` also verifies image-removal responses enforce their embedded command ID binding
  to the originating request.
- `DaemonXPCV2Tests` now adds boundary checks for recipe-pack install/activate/remove/rollback and
  download create/control requests.
- `DaemonXPCV2Tests` now also validates request/response protocol-version consistency by
  asserting `unsupportedVersion` when `protocolVersion` differs from the originating request.
- `SnapshotArbitrationTests` and `HeartbeatMonitoringTests` include deterministic crash/restart
  pressure cases where a heartbeat or direct snapshot update receives a new service instance
  with reset revision after a simulated process crash.
- `SystemPowerEventTests` verifies explicit sleep de-stabilization and wake revalidation
  pathways, including explicit interface refresh and snapshot reconciliation.
- `BackendLogicTests` now exercises boundary-locked `ServiceLease` transitions for
  expiry rejection, release, and clear operations.

## Exact tests (local command)

- `swift build`

```text
Built successfully using:
/Applications/Xcode-27-beta-3.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift build
```

- `swift test --parallel` (with the environment shim above)  
  Latest run reports all test slices passing:
  - 18 tests in 3 suites
  - 80 tests in 19 suites
- 234 tests in 17 suites
  - 45 tests in 11 suites

- `swift test --parallel --filter "HeartbeatMonitoringTests"` passes with 6 tests.
- Additional shimmed `DaemonXPCV2Tests` run reports **31 tests in 1 suite**.
  - explicit image-removal preflight/execute request validation,
  - image-removal confirmation token bounds,
  - preflight image-ID binding checks,
  - command-bound image-removal response consistency,
  - recipe-pack request validation with oversized manifests and malformed pack IDs,
  - download request boundaries for invalid identifiers, over-large revisions, and action-flag mismatches,
  - bulk metadata request validation (mode consistency, duplicate/empty IDs, oversized
    target and membership lists), plus response-ordering and response-binding checks,
  - protocol-version mismatch validation against the request before response acceptance.
- `swift test --skip-build --filter "ManagementAuthorizationTests"` reports **20 tests in 1 suite**,
  including the owner-stability diagnostics path.

Evidence:
`/Users/terry/Documents/PXE-Evidence/2026-07-30/s13-xpc-hardening/image-removal-xpc-validation.md`
`/Users/terry/Documents/PXE-Evidence/2026-07-30/s13-xpc-hardening/management-owner-gating-diagnostics.md`

## Negative cases

- `TemporarySMBShareManager.cleanUpOrphans()` with non-hex name entries;
- `TemporarySMBShareManager.cleanUpOrphans()` with out-of-scope paths.
- `.start` and `.diagnostics` interface parsing rejects whitespace injection, separator characters,
  non-ASCII bytes, and out-of-range byte-length payloads.
- `listLibrarySources` response validation now rejects payloads that exceed requested image
  limits, return images outside the requested source ID, return images for unreported sources,
  include duplicated source metadata, or include source metadata for a different source ID.
- Source-mutation responses `.librarySourceUpserted`, `.librarySourceRemoved`, and
  `.librarySourceScanCommitted` are now also validated for source-metadata consistency.
- `imageRemovalPrepared` and `imageRemoved` responses also enforce request-command binding checks.
- Image-removal preflight requests now reject empty/duplicate/oversized target lists, and
  execution requests now reject an all-zero confirmation token before runtime dispatch.
- `ServiceSnapshot` validation now explicitly rejects invalid snapshots embedded in transport
  responses (including duplicated component kinds and schema violations), closing another
  transport-hygiene gap.
- `.claimManagementOwner` requests with malformed proof envelopes are rejected at the XPC transport
  boundary (`invalidRequest`) and do not alter persisted ownership state.
- Bulk metadata transport requests now reject malformed bulk mutation envelopes
  (`categoryMode` without ids, duplicate/empty ids, target-count overflow, and
  missing mutation mode), and bulk response ordering is now required to match request order.

## Current S13 blockers

- Full environment-independent verification still depends on a matched Xcode/runtime
  toolchain for this host.
- `make check` remains blocked on this host by `xcrun` arm64/arm64e mismatch:
  `xcrun: unable to load libxcrun ... incompatible architecture`.
- The remaining S13 roadmap items are now primarily host/toolchain parity and external
  hardening evidence; the XPC transport surface is now fully covered for the validated
  authorization and interface boundary families with injection and overflow tests.
