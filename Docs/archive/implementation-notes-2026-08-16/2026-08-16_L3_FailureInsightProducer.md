# Change Phase L3 — Failure-insight producer (P3)

- Commit: `6455ca1`
- Date: 2026-08-16
- Program: PXEase in-app architecture (design 13c/13d)
- Preceded by: phase L2 (schema-13 referenced-card claims)
- Evidence: `PXE-Evidence/2026-08-16/p3-failure-insight-*/`

## Why

Phase K shipped the boot-failure diagnosis **pipeline** (engine entry,
transport, presentation) but deliberately left the **producer** detached:
"nothing in the daemon's session lifecycle calls `interpretSessionFailure`
and stores the result on `ClientSession.failureInsight`." P3 closes that
documented follow-up: the daemon's session lifecycle now produces the
structured insight when a client session fails.

## What shipped

1. **Insight source seam**: `DaemonServiceRuntime` takes an injectable
   `failureInsightSource: (any GemmaEvidenceClassifying)?` (nil = the
   deterministic-only tier). The daemon main wires
   `CoreMLGemmaEvidenceClassifier(locator: GemmaModelLocator(bundle: .main))`
   — payload absent → nil verdicts, honest no-op.

2. **Producer call sites** (`attachFailureInsightIfNeeded`):
   - **Transfer abort**: an HTTP `.failed` observation interprets the failure
     evidence (`stageReached`, `errorDescriptions`) and records the verdict;
     the stage is not flipped so a retry can still complete the session.
   - **Session end without completion** (shutdown, inactivity expiry,
     capacity rotation): a boot attempt (TFTP bootstrap or later) that never
     completed gets the verdict + a failed-stage timeline event; the stage
     flips to `.failed`. Discovered/offered-only sessions and completed
     sessions produce nothing; a nil source or verdict leaves the session
     untouched.
   - The verdict is recorded with a timeline event:
     `Boot-failure diagnosis: <failureClass> — <probableCause>.` and the
     session's `errorDescription` when empty; the event also lands in the
     service-event history.

3. **Durability (schema v19 → v20)**: `client_session.failure_insight`
   (JSON-encoded `GemmaFailureVerdict`) — additive migration with the
   established rollback injection + pre-migration backup; upsert/read
   round-trip; schema-13 column check updated. A failed session's diagnosis
   survives daemon restarts and reaches the app's inspector.

## Verification

- ServiceTelemetryTests: 13/13 — new: transfer-abort insight (+ diagnosis
  service event), session-end insight, nil-source no-op, durable round-trip.
- CatalogStoreTests: 52/52 — new: schema-20 migration rollback-safe,
  reopenable, insight round-trip.
- PXEServiceKitTests: 528 tests — only the documented pre-existing failures
  remain (LocalHelperPackaging, MiniTFTP rebind flake + known issue).

## Human gate / follow-ups

1. The next installer build carries the producer; after the install gate the
   operator can observe a failed client session rendering the Gemma
   diagnosis block in Devices & Sessions.
2. Follow-ups: P4 data-root ownership, then the build lane + install gate.

**Operator confirmation (2026-08-16, after the RB7-HG-HELPER-ADMIN gate)**:
the new pair (`3fd56a17…`/`2cce4430…`) is installed and the operator
confirmed it is working — "all working" — including the post-gate live
checks (app launch, catalog load, no PXE server/QEMU running). The
diagnosis-block rendering still needs a real failed client session to
observe; the producer + schema-20 persistence are live in the installed
pair and covered by the service-telemetry tests.
