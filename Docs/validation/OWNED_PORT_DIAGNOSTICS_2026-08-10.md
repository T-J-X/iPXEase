# Online diagnostics owned-port correction — 2026-08-10

The online PXEase diagnostics path now distinguishes a listener owned by the
supervised PXE service stack from an unrelated process occupying the same
port. While the coordinator reports a service as running, its declared TCP or
UDP bind endpoint is represented as an informational, healthy diagnostic with
the detail `PXEase owns this port for the running service.` Offline preflight
still performs the normal listener probe and continues to report conflicts.

## Source and regression

- `DiagnosticConfiguration.ownedPorts` carries only endpoints observed from the
  live coordinator snapshot; the UI cannot mark arbitrary ports healthy.
- `DaemonServiceRuntime.runDiagnostics()` reconciles child health before
  deriving those owned endpoints, so a stopped or failed child is not exempted.
- `BackendLogicTests/diagnostics treats PXEase-owned listeners as healthy while
  online` covers TCP 8080 and UDP 67 and asserts the exact informational
  detail.

The direct Xcode 27 arm64 `PXEServiceKitTests` run passed all 373 tests. The
canonical `ARCHS=arm64 ./Scripts/check.sh` run is retained at
`.build/validation/check-arm64-owned-ports-20260810.log`; its SwiftPM test
summaries are 20 + 169 + 373 + 79 = 641 tests, and the arm64 Debug build,
production fixture guard, and Q2 compatibility workflow smoke all passed.

## Live boundary

The installed local helper and current PXEase session were already serving
the host network during this correction. The observed 6/10 diagnostics state
was therefore a false negative caused by self-owned listeners and is corrected
in source. The installed package predates this source change; rebuilding the
package is required before that binary displays the correction. This evidence
does not qualify Ubuntu, Windows, Secure Boot, unattended installation, or
physical PXE boot, and does not turn the Q2 scaffold smoke into client evidence.
