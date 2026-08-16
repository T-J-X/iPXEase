# Change Phase D2 — Sealed mini-TFTP payload on the privileged runner

- Commit: (this phase — see git log)
- Date: 2026-08-16
- Program: PXEase in-app architecture; handover section 4.D (Phase C of the design)
- Preceded by: `5c54ef9` (D1 mini-TFTP core)

## What shipped

The sealed mini-TFTP payload now runs for real: the app stages the bootstrap
files into its TFTP root, builds the hash-bound manifest, and hands them to
the **privileged runner** (`installMiniTFTPPayload` on the runner surface),
which verifies every byte against the manifest and serves them read-only on
UDP 69 via the D1 server. The in-process lane's Start was also rewired: the
hosted runtime now owns the user-level data plane (dnsmasq proxyDHCP + HTTP
in-process as the user) and only the privileged surface (QEMU test client,
mini-TFTP payload) still goes over XPC to the daemon.

## Files

- `Sources/PXECore/MiniTFTPPayloadManifest.swift` — added
  `MiniTFTPPayloadInstallResult` (bound port, entry count, total bytes).
- `Sources/PXEServiceKit/DaemonXPC.swift` — new kinds
  `installMiniTFTPPayload` / `clearMiniTFTPPayload` (+ payloads, validation,
  120s default timeout, mutation work class).
- `Sources/PXEServiceKit/RunnerSurface.swift` — the two kinds are
  runner-owned.
- `Sources/PXEServiceKit/DaemonServiceRuntime.swift` —
  - `DaemonMiniTFTPPayloadInstall` (manifest + absolute payload root,
    ≤ 64MB sealed limit),
  - `installMiniTFTPPayload` (verify → stop previous → bind and serve;
    `miniTFTPPort` init seam, default 69),
  - `.stop` and `.clearMiniTFTPPayload` stop the server,
  - `consumeMiniTFTPServeError()` diagnostics seam.
- `Sources/PXEServiceKit/MiniTFTP.swift` —
  - the dispatch loop runs on a **plain GCD queue thread** (a blocking
    recvfrom on the actor or on a Swift-concurrency detached task can wedge
    the executor; see the known issue below),
  - `stop()` uses `shutdown()` + the loop owns the descriptor close,
  - per-request serving hops to the actor; dispatch failures are recorded.
- `Sources/PXEStudioDaemon/PXEStudioDaemonMain.swift` — the new kinds are
  rejected on the read-only file-handle route (exhaustive switch).
- `Sources/PXEStudioApp/StudioService.swift` — XPC-lane
  `installMiniTFTPPayload` / `clearMiniTFTPPayload`.
- `Sources/PXEStudioApp/InProcessStudioService.swift` —
  - `start` routes to the hosted runtime (`executeInProcess(.start)`), then
    stages the bootstraps the runtime placed in `TFTP/` into a manifest and
    installs it on the runner; a TFTP install failure stops the plane and
    fails Start (fail-closed),
  - `stop` stops the hosted runtime + clears the runner payload,
  - resolves the HTTP helper from `Contents/Library/LaunchServices/PXEHTTPServer`.

## Tests

- `RunnerSurfaceTests` — the new kinds are runner-owned.
- `MiniTFTPRunnerInstallTests` (new suite, 3 tests) — install/serve/
  replace/clear through the runtime (ephemeral port seam), tampered payload
  fails closed, envelope validation.
- `MiniTFTPTests` — `dispatchLoopReceives` (retransmitting client; the
  beta-loopback known issue below), start/stop, tamper refusal.

## Known issue (test environment only)

The macOS 27 beta loopback kernel can drop datagrams sent to freshly started
server sockets **inside the swift-testing runner** (the identical code works
in standalone processes and in most test configurations). Real TFTP clients
retransmit, so the production path is unaffected; the tests mirror the
retransmit beat and record the drop as a `withKnownIssue` when it occurs.

## Build

`./Scripts/build-local-helper-installer.sh` — completed. Candidate
`PXEStudio-local-helper-0.1.0-1-20260816T100732Z.pkg`; app CDHash
`58cf37b578c184e7fa85a4c0922c914424a2bc4f`, helper CDHash
`29f0b6509148b78d1832e7e1b87fde27923a4d28`.

## Post-install hotfix (live Start failure)

The operator's first live Start failed: `NSCocoaErrorDomain Code=513 "You don't
have permission to save the file undionly.kpxe in the folder TFTP"` — the
bootstrap staging re-copied and `replaceItemAt`-renamed over the ALREADY
SEALED (0440) files on every Start, and the rename-over-sealed-file fails
with EACCES under the app sandbox.

Fix: idempotent staging — a sealed destination whose SHA-256 matches the
verified bundled component is skipped entirely; a genuinely changed component
is replaced via remove-then-move (not rename-over). Rebuilt candidate below;
live Start re-verification is the operator's post-install step.

## Next (D3)

- Delete the peer-pair / management-owner / `_pxestudio` / sealed-root
  machinery; onboarding gates → skippable + add-ISO first-class.
