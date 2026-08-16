# Change Phase L1 — Heartbeat warmup grace (P1)

- Commit: `8b1608e`
- Date: 2026-08-16
- Program: PXEase in-app architecture (design 13c/13d)
- Preceded by: phase K (failure diagnosis wiring)
- Evidence: `PXE-Evidence/2026-08-16/p1-heartbeat-warmup-grace-*/`

## Why

Operator report: the "The helper heartbeat was interrupted. PXEase is
reconnecting…" banner appears instantly on every launch. Root cause
(confirmed): `StudioAppModel.startHeartbeatLoop` runs its first supervision
tick immediately, before the daemon connection/lease settles after launch.
The FIRST failure set `presentedError` (`heartbeatFailureCount == 1`), and
three failures raised "could not be reached after three consecutive
observations". The daemon log proved the reconnect always succeeds within
seconds — the banner was a startup race, not a dead helper.

## What shipped

1. **Silent warmup grace** in `StudioAppModel`:
   - `heartbeatConnectionEstablishedOnce` (set on the first successful
     heartbeat/refresh, and at loop start when the snapshot already carries
     availability evidence) and a 15 s deadline from `startHeartbeatLoop()`
     (`heartbeatWarmupGrace`).
   - While the connection has never been evidenced and the deadline has not
     passed, observation failures neither increment `heartbeatFailureCount`,
     nor mark the snapshot stale/unavailable, nor set the banner. The
     bounded backoff still paces retries, so the first success lands as soon
     as the helper answers and ends the grace.
   - After the grace (or once availability has been evidenced), the existing
     escalation is byte-for-byte unchanged: count 1 → banner, count 3 →
     unavailable.

2. **Regression tests** (HeartbeatMonitoringTests, now 9/9):
   - `warmupGraceSilencesStartupRace`: fresh launch state (no availability
     evidence), first heartbeats fail → no banner, no stale mutation; the
     first success establishes the connection and clears the state.
   - `warmupGraceExpirySurfacesBanner`: with an injected clock, failures
     inside the grace stay silent; after the 15 s deadline passes the next
     failure surfaces the interruption banner.
   - All 7 pre-existing heartbeat tests stay green (they pre-set
     `connectionState = .available`, so the grace is off for them).

## Verification

- Heartbeat monitoring: 9/9 (2 new).
- PXEStudioAppTests: 215 tests, 32 suites — only the documented
  pre-existing failures remain (ProductionComposition, HelperLifecycle,
  QualificationCaptureLaunch; environment-dependent, untouched by this
  change).

## Human gate / follow-ups

1. The next installer build carries this fix; after the install gate the
   operator launches the app and confirms the banner no longer appears
   while the helper reconnects.
2. Follow-ups from the session: P2 schema-13 referenced-card claims,
   P3 failure-insight producer, P4 data-root ownership.

**Operator confirmation (2026-08-16, after the RB7-HG-HELPER-ADMIN gate)**:
the new pair (`3fd56a17…`/`2cce4430…`) is installed and the operator
confirmed it is working — "all working" — including the post-gate live
checks (app launch, catalog load, no PXE server/QEMU running). The
launch-banner observation is covered by that confirmation; if the banner
ever reappears on a future launch, reopen with the heartbeat grace
details above.
