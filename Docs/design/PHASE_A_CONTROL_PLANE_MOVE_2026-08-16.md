# Phase A — Control-Plane Move Implementation Plan (2026-08-16)

Part of the in-app architecture (Docs/design/IN_APP_ARCHITECTURE_2026-08-16.md).
Goal of Phase A: the control plane (catalog, profiles, publication, supervision,
operations) runs **in the app process**; the privileged component shrinks to a
data-plane runner (dnsmasq/HTTP/TFTP launch + lease + QEMU test client). The app
stays fully usable at every step.

## 1. The seam already exists

`StudioServiceFacade` (Sources/PXEStudioApp/StudioService.swift) is the app's complete
abstraction over the daemon (~50 methods). Today it is implemented by
`ProductionStudioService` (XPC client). Phase A adds a second implementation that
hosts the control plane in-process and talks to a minimal runner for data-plane
calls only. All app-side code and the 741 tests keep working unchanged against the
facade.

`DaemonServiceRuntime` (PXEServiceKit) is already app-independent: it is constructed
with `baseRoot` / `thirdPartyRoot` / `httpExecutableOverride` and contains the whole
control plane (snapshot, catalog, publication, telemetry, operations, diagnostics,
qualification evidence, test-client orchestration). The daemon binary
(Sources/PXEStudioDaemon/PXEStudioDaemonMain.swift) is only its `@main` + XPC shell.
Phase A reuses the runtime unchanged, hosted in the app process.

## 2. Request-kind classification (DaemonXPCRequestPayload, 40 kinds)

| Class | Kinds | Phase A destination |
|---|---|---|
| Control plane (pure logic + SQLite/files) | snapshot, listServiceEvents, listLibrarySources, listRecipePacks, listDownloads, listImageLocations, listCatalogMetadata, mutateCatalogMetadata, bulkMutateImageMetadata, importImage, attachImageLocation, reconcileLibrarySourceObservation, prepareReferencedImage, detachImageLocation, setPrimaryImageLocation, preflightImageRemoval, removeImage, upsert/removeLibrarySource, commitLibrarySourceScan, pruneLibrarySourceDerivedCache, install/activate/rollback/removeRecipePack, install/removeUserTrustedDownloadSource, create/controlDownloadJob, accept/revokeQualificationEvidence, diagnostics | **In-app** (the runtime already implements all of these) |
| Data-plane lifecycle + lease | start, stop, heartbeat | **Runner** (the only privileged lifecycle) |
| QEMU test client | launchTestClient, stopTestClient, testClientStatus | **Runner** (keeps the current privileged VM spawn for Phase A; revisit in Phase C when the runner shrinks) |
| Privileged-boundary machinery | claimManagementOwner | **Deleted** — replaced by local consent; facade stub returns success during the transition, then removed |

Diagnostics note: port probes (67/69/4011/8080) and binary checks are unprivileged;
the runner is not needed for diagnostics. `runDiagnostics` becomes fully in-app.

## 3. The runner surface (new minimal protocol)

A new `DataPlaneRunner` protocol (PXEServiceKit) with exactly:

```
start(configuration) -> ServiceSnapshot        // spawn dnsmasq/HTTP/TFTP, bind, lease
stop() -> ServiceSnapshot
heartbeat(claimedPID) -> ServiceSnapshot
launchTestClient(payload) -> TestClientStatus
stopTestClient() -> TestClientStatus
testClientStatus() -> TestClientStatus
// Phase C adds: installPayload
```

The existing daemon binary is rebuilt to implement ONLY this surface
(`PXEDaemonXPCProtocol` shrinks; every other request kind returns
`invalidConfiguration`). The peer-pair/audit-token validation stays for Phase A
(the runner is still privileged); it is deleted in Phase C.

## 4. Step ordering (each step keeps the product usable)

1. **In-process host** — `InProcessStudioService: StudioServiceFacade` in
   PXEStudioApp: constructs `DaemonServiceRuntime` with the app-owned data root
   (default: `~/Library/Application Support/PXEase`, overridable), and a
   `RunnerDataPlane` facade for the 7 runner calls (XPC to the current daemon,
   which still serves the full protocol during the transition). The control-plane
   facade methods delegate to the hosted runtime directly.
   Verify: the supervision/status suites run against the in-process facade.
2. **Rewire behind a flag** — `StudioServiceEnvironment.makeDefault` returns the
   in-process facade when `PXEASE_IN_PROCESS=1` (env or launch arg), defaulting
   to the XPC path until the data root is migrated. Verify: full manual
   cold-launch chain on both paths; open-time latency target < 1 s to status.
3. **Runner carve-out** — once the in-process path is the default, shrink the
   daemon binary's XPC surface to the 7 runner methods; reject every other kind
   with `invalidConfiguration`. Verify: cold-launch chain + focused tests green;
   runner-boundary tests assert the rejections.
4. **Data root move (Phase B pre-step)** — the hosted runtime's baseRoot points at
   the user-owned root; the catalog v18/management v2/service-events v1 importer
   copies from the old root (old root left read-only until operator confirms).
5. **Supervision integration** — the fixed supervision loop already observes via
   `refreshSnapshot()`; with the in-process facade the snapshot is synchronous-fast;
   no heartbeat while stopped (already the behavior). Verify: open-time latency
   measurements (target: status visible < 1 s from launch).
6. **Transition complete** — flip the default to in-process; the runner keeps only
   the 7 methods; the app's `helperStatus`/registration UI re-points to the runner
   install state (Phase C removes it).

## 5. Test strategy

- The facade keeps all 741 tests meaningful: `StudioServiceStub` stays the unit
  seam; new `InProcessStudioService` tests use the REAL runtime against a temp
  data root (the PXEServiceKit test fixtures already do this).
- New runner-boundary tests: the shrunken protocol rejects every non-runner kind
  (snapshot/import/etc. → invalidConfiguration).
- Regression gates per step: the 6 supervision/layout suites (40 tests) + the
  live cold-launch chain (Offline, catalog via helper, zero listeners).

## 6. Ordering guardrails

- No privileged mutation outside RB7-HG-HELPER-ADMIN installs (unchanged pattern).
- The daemon's control-plane code is NOT edited during Phase A except the surface
  carve-out; the in-process host reuses the same runtime class so behavior is
  identical by construction.
- Each step ends with a green focused suite + a live chain check before the next.
