# Session 4 — P1–P4, build lane, install gate (2026-08-16)

- Runbook: `QWEN_DEEPSEEK_R0_RUNBOOK_V7_4`; model `deepseek-v4-flash`,
  effort max, approval default, sandbox disabled (env override).
- Started from: `HANDOVER_FOR_NEW_CHAT_2026-08-16_SESSION_3.md` +
  `STARTER_PROMPT_FOR_NEW_CHAT.md` (P1 heartbeat warmup grace, P2 schema-13
  referenced-card claims, P3 failure-insight producer, P4 data-root
  ownership — each ONE committed unit with regression tests, then the build
  lane and the RB7-HG-HELPER-ADMIN install gate).
- Evidence: `PXE-Evidence/2026-08-16/` (one validated manifest per unit,
  `validate_evidence_manifest.py --verify-artifacts` +
  `--verify-authority --repo-root /Users/terry/Documents/PXE`).

## Pre-mutable verification (recorded before touching anything)

- Committed HEAD `58c6625` (handover lineage 97d0874 → b70a9e9 → 58c6625);
  working-tree fingerprint `c8c1f8d2…` (only the pre-existing
  `.qwen/settings.json` modification + untracked `changes.zip`).
- Installed pair matched the handover baseline: app CDHash
  `c75236ec…` (T204023Z), helper `99e233f7…`.
- Qwen R0 controls verified disabled at project + user scope; runtime
  INTERACTIVE_FOREGROUND; no delegation/Agent Team/Arena, no LSP, no agents
  dirs, managed memory absent (fingerprinted MISSING); execution-context
  fingerprint `a5a76a7f…` (p0 baseline, MATCH_BASELINE through the session).
- No PXE server/QEMU/dnsmasq; no listeners on 67/69/4011/8080/9090; parked
  harness chains (q0-capture wrappers, `PXEStudioDaemon --runner-only`,
  log stream watcher) never killed.

## Units shipped (each: one code+tests commit + one docs commit, pushed)

| Unit | Code commit | Doc commit | Evidence manifest | Result |
|---|---|---|---|---|
| P1 heartbeat warmup grace | `8b1608e` | `bb42b14` | `p1-heartbeat-warmup-grace-20260816T211522Z` | PASS |
| P2 schema-13 referenced-card claims | `99c9e05` | `6d0cbdc` | `p2-schema13-claims-20260816T213255Z` | PASS |
| P3 failure-insight producer | `6455ca1` | `4ccc694` | `p3-failure-insight-20260816T215241Z` | PASS |
| P4 data-root ownership | `385393f` | `9f4ba45` | `p4-data-root-ownership-20260816T220524Z` | PASS |
| Build lane | — (no xcodeproj churn) | — | `build-local-helper-20260816T221117Z` | PASS |
| Install gate | — | — | `install-gate-20260816T221223Z` (+ candidate-freeze.json) | PASS |

Phase docs: `2026-08-16_L1_HeartbeatWarmupGrace.md`,
`2026-08-16_L2_Schema13ReferencedCardClaims.md`,
`2026-08-16_L3_FailureInsightProducer.md`,
`2026-08-16_L4_DataRootOwnership.md`.

## What shipped (one line each)

- **P1**: the first supervision tick no longer surfaces the interruption
  banner before the daemon connection settles — silent warmup grace
  (connection never evidenced + 15 s from loop start); first success ends
  the grace; escalation unchanged once availability is evidenced.
- **P2**: referenced-card admissions persist only reference + display name
  (claims withheld until the identity-backed verification upgrade); the
  catalog validator self-heals orphaned claims to the legal minimal shape
  instead of bricking loads with `catalogCorrupt`; the operator's live
  catalog was repaired (3 named cards cleared, 0-byte stub removed).
- **P3**: the daemon session lifecycle calls `interpretSessionFailure` on
  transfer aborts and session ends without completion and records the
  structured verdict (failure code + message) on the session; durable via
  schema v19→v20 (`client_session.failure_insight`).
- **P4**: the daemon adopts the data root it creates to the operator account
  (in-session `prepareRoots` + the one-shot migration lane) — fixes the
  EACCES "You don't have permission to save the file PXEase…" foot-gun.
- **Build + gate**: `dist/local-helper/PXEStudio-local-helper-0.1.0-1-20260816T220842Z.pkg`
  (app `3fd56a17…`, helper `2cce4430…`); operator installed it via the
  RB7-HG-HELPER-ADMIN gate and confirmed the live pair; the installed
  candidate is frozen in `candidate-freeze.json` (freeze_id
  `PXE-CANDIDATE-20260816T221223Z`; rollback = T204023Z pair).

## Engineering facts (do not rediscover)

- **Live-catalog violation mechanism (P2)**: the daemon admission path
  persists identity rows in the same transaction as the card; REMOVING a
  library source cascades `library_source` → `discovered_library_image`
  (ON DELETE CASCADE) → `source_observation_identity`, orphaning the card's
  persisted claims → next load threw catalogCorrupt.
- **EACCES mechanism (P4)**: `migrateDataRoot` created the operator's data
  root with `createDirectory(withIntermediateDirectories: true)` as the
  daemon user and only adopted the copied FILES — the created root + State
  stayed daemon-owned.
- **Warmup-grace subtlety (P1)**: the availability gate must be captured at
  loop start, not re-evaluated mid-grace — the first counted failure itself
  mutates `connectionState` to stale, which would activate the grace *after*
  the damage. Gating on `connectionEstablishedOnce` (seeded from the
  snapshot at loop start + set on first success) keeps the pre-existing
  `.available`-preset tests byte-for-byte unchanged.
- **Schema 20 (P3)**: additive `client_session.failure_insight` migration
  with rollback injection + pre-migration backup; upsert/read round-trip.
- **Test flakes (not regressions)**: MiniTFTP "stopping a server frees its
  port for an immediate rebind" and the dnsmasq supervisor subprocess tests
  (diagnostic-tail, lease-path) are intermittent under parallel suites and
  pass in isolation. LocalHelperPackaging (2 issues) is a documented
  pre-existing failure.
- Full-suite status: PXEServiceKitTests 531 tests — only the documented
  pre-existing failures remain; the app target keeps its documented
  pre-existing set (ProductionComposition, HelperLifecycle,
  QualificationCaptureLaunch).
- The build lane produced NO xcodeproj churn this pass (project in sync);
  the churn commit step was vacuous.

## Follow-ups (next chat candidates)

1. **Operator confirmation (2026-08-16, after the RB7-HG-HELPER-ADMIN
   gate)**: the new pair (`3fd56a17…`/`2cce4430…`) is installed and the
   operator confirmed it is working — "all working" — including the
   post-gate live checks (app launch, catalog load, no PXE server/QEMU
   running). The remaining unit-specific observations are opportunistic,
   not blocking: a real failed client session rendering the Gemma
   diagnosis block (P3) and the optional fresh-root save test after
   deleting `PXEase` (P4).
2. The in-process lane (`InProcessStudioService`) constructs the daemon
   runtime without a `failureInsightSource` (deterministic-only); wiring the
   app's own classifier there would produce insights in the default lane.
3. `changes/README.md` indexing and any canonical-runbook next steps beyond
   the engineering lanes are outside this session's scope.
