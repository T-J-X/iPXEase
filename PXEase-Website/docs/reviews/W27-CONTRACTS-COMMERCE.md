# W27 IPXEase contracts, auth, commerce, and licensing audit

<!-- cspell:words arm64 BOLA Darwin dedupe HMAC IPXEASE ipxease Keygen liveness macOS noindex nonblocking nosniff outbox Paddle pcre PostgreSQL pseudonymisation pxease SQLSTATE tsgolint WebAuthn -->

> **Phase status:** `phase_b_complete_candidate_blocked`
> **Candidate verdict:** **NOT READY**; four high-severity launch blockers
> **Common assembly:** report ready as blocking A1 input; candidate A1 remains unset
> **Exclusive writable path:** `PXEase-Website/docs/reviews/W27-CONTRACTS-COMMERCE.md`

## Candidate and audit boundary

| Field                                     | Exact value                                                                                                                             |
| ----------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------- |
| Planning baseline (`P0`)                  | `275b000c155a097966ef8503d9f633d9c84f308a`                                                                                              |
| Integrated candidate (`I1`)               | `6570e80a1aa471feca71cd2551d391c11934be38`                                                                                              |
| Candidate tree                            | `dc66f99a492dd24e9c742614b54ff9e533ce45ee`                                                                                              |
| Candidate parent                          | `f6231209451e0e00113f434c49472feb3f79bdac`                                                                                              |
| Candidate subject/time                    | `fix: degrade unavailable account dependencies`; `2026-08-29T14:32:34+01:00`                                                            |
| Candidate checkout                        | fresh detached disposable worktree at `/tmp/ipxease-w27-i1.a5ViqA/PXE`; never merged or rebased into W27                                |
| W27 branch and pre-report parent          | `codex/website-w27-contracts-commerce`; `d21e8e9bb61b60db9ae332b7838f06f1f28949a7`                                                      |
| Host                                      | macOS 27.0 build `26A5421a`, Darwin `27.0.0`, arm64                                                                                     |
| Runtime                                   | exact Node.js `26.8.1`; exact npm `12.0.2`                                                                                              |
| Vendor/environment binding                | `IPXEASE_VENDOR_MODE=fake`; no database, vendor, email, deployment, or production credentials                                           |
| Preview identity                          | local immutable production build served on `127.0.0.1:4197`; no deployed preview                                                        |
| Package manifest SHA-256                  | `2b5377668257113015ed203e9fc1b3d12b76e64285630c89a0a3034953b9a12d`                                                                      |
| Lockfile SHA-256                          | `0790d4280a5532b01ba58a66608334b5195e61ea710259bd9a98c83c19e564a1`                                                                      |
| Migration head                            | `0002_contract_reliability_hardening`                                                                                                   |
| Migration journal / head snapshot SHA-256 | `c0287c86dca18689c09f81abee89262e0e3ce83edf362fa53d45f05cce9fcfbb` / `cf763b400640a561cf7d2ad0146e978a871df958c6a0779be6931d483b25f47a` |
| Evidence window                           | 29 August 2026, Europe/London; final binding check `2026-08-29T14:08:24Z`                                                               |
| Production/live activity                  | none; prohibited                                                                                                                        |

I1 remained detached and clean throughout. W27 wrote no candidate code, schema,
configuration, package, snapshot, fixture, vendor data, or evidence file. All
commands used the exact cached npm 12.0.2 CLI because the ambient host npm was
not authoritative. The local server and temporary diagnostics used only the
disposable checkout.

### Exact integrated stack

The candidate matches the owner/W01 lock: Node.js 26.8.1, npm 12.0.2, Next.js
16.3.3, React/React DOM 19.2.8, Tailwind CSS 4.3.3, TypeScript 7.0.2,
`oxlint@1.80.0`, `oxlint-tsgolint@7.0.2001`, `better-auth@1.7.2`,
`auth@1.7.2`, `@better-auth/passkey@1.7.2`,
`@better-auth/oauth-provider@1.7.2`, `react-email@6.9.3`, and
`server-only@0.0.1`. ESLint, `eslint-config-next`, `typescript-eslint`, and
direct `@typescript-eslint/*` packages are absent as required. Relevant locked
commerce/data versions are `postgres@3.4.9`, `drizzle-orm@0.45.2`,
`drizzle-kit@0.31.10`, Paddle Node SDK 3.10.0, Paddle.js 1.6.5, and
Resend 6.25.0.

Official-registry checks on 29 August 2026 found no relevant dependency drift
for the locked Better Auth packages, PostgreSQL/Drizzle clients, Paddle SDKs,
Next.js, React, Resend, or React Email. Keygen is deliberately integrated with
typed HTTP adapters rather than an unapproved registry SDK.

## Material read and review method

Docs 01, 05–09, 11–13, and 15 were read in full before Phase A, followed by the
W05/W07/W13–W21 handoffs, integration notes, contracts, migrations, and tests on
the exact I1 tree. W24 was used only to avoid duplicate security/UI findings;
the findings below are state, authority, migration, or cross-feature contract
consequences.

The complete selected procedures were read before acting: all five Better Auth
skills, four Neon/PostgreSQL skills and routed references, all ten Paddle
skills, the OWASP API/web/security/SCA/secrets procedures, the seven relevant
Vercel server/auth/parallel/state/serialization rules, `webapp-testing`,
`review-swarm`, and `migrate-oxlint`. The local OWASP package omitted its linked
play files, so the same procedures were read from official
`OWASP/secure-agent-playbook` commit
`79fea6b9115b55687818f8c4073844ee9ba907a6`. Its linked ASVS per-chapter files
were absent both locally and at that pinned upstream commit; the official ASVS
5.0 release was used instead. No skill was installed or changed.

The frozen methodology was executed through four local review lenses:
intent/regression, security/privacy, performance/reliability, and
contracts/coverage. This runtime exposed no independent sub-agent launcher, so
independent reviewer corroboration remains a stated limitation rather than a
fabricated swarm result.

## Authority and architecture checked

| Domain                                  | Authority                                                   | I1 mapping and result                                                                                                                                                  |
| --------------------------------------- | ----------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Identity, session, organisations        | Better Auth plus direct server authorisation                | Policy/application code is extensive, but both production application and HTTP providers return no runtime; **FAIL H1**                                                |
| Money, tax, transactions, subscriptions | Paddle verified state                                       | Catalogue, gateway, normalisation, state machine, and fixture tests exist; no production `BillingStore` or installer caller; **FAIL H1**                               |
| Entitlement projection                  | PostgreSQL projection sourced from verified event order     | Canonical schema/contracts and isolated state tests exist; no durable W16 adapter, dispatcher, or reconciliation composition; **FAIL H1**                              |
| Licence, machine, activation            | Keygen                                                      | Typed gateway, policy validation, signed webhook, and isolated replay logic exist; runtime/installers are absent and Trial expiry contracts contradict; **FAIL H1/H2** |
| Release eligibility and bytes           | signed native pipeline artifact plus approved release state | Public prelaunch state fails safe; configured repository/grant/artifact runtime returns null; **PASS prelaunch / FAIL launch H1**                                      |
| Email intent                            | local transaction/outbox; provider owns delivery            | Organisation transactions persist deduped intents and Resend uses provider idempotency, but no durable worker adapter/dispatcher is installed; **FAIL H1**             |
| Durable jobs                            | PostgreSQL claim/lease/retry/reconciliation                 | Interfaces and scheduler verification exist; scheduler dependencies are hard-coded null and no repository/drainer exists; **FAIL H1**                                  |
| Native OAuth/API                        | Better Auth OAuth/OIDC plus endpoint scopes when enabled    | Provider is not mounted and native licensing endpoints return private no-store 404; **PASS disabled**                                                                  |

### Checked authority flow

```mermaid
flowchart LR
    Browser[Browser request] --> Auth[Better Auth and fresh principal]
    Auth --> Billing[Server catalogue and billing application]
    Billing --> Paddle[Paddle]
    Paddle --> Receipt[(verified durable receipt)]
    Receipt --> Projection[(ordered PostgreSQL projection)]
    Projection --> Outbox[(audit and outbox)]
    Outbox --> Worker[leased durable worker]
    Worker --> Keygen[Keygen licence and machine]
    Projection --> Account[principal-scoped account]
    Projection --> Release[approved release and bounded grant]
    Release --> Artifact[signed artifact bytes]

    Auth -. absent .-> Blocked1[H1]
    Billing -. not installed .-> Blocked2[H1]
    Outbox -. no drainer .-> Blocked3[H1]
    Worker -. no licensing/release composition .-> Blocked4[H1]
```

The intended contract is sound at its isolated boundaries: redirects and
client identifiers do not grant, raw-body vendor signatures precede trust,
events carry stable identity and order, sensitive actions re-authorise, and new
privilege fails closed. I1 does not connect those boundaries into a runnable
system.

## Route and contract matrix

`PASS (isolated)` means both positive and negative logic ran against fakes, not
that the integrated vendor/database path passed. `OPEN` requires an unavailable
external or durable environment. `FAIL` is an I1 defect.

| ID  | Surface                                          | Evidence and result                                                                                                                                                                                                            | Status                                      |
| --- | ------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------- |
| R01 | Better Auth catch-all/config/plugins             | deny-by-default policy and cookie/origin tests pass; allowed passkey endpoint is 503 because both providers return null; permanent production origin/RP ID unresolved                                                          | **FAIL H1/H3**                              |
| R02 | registration/verification/password/reset/change  | forms return generic unavailable state with no mutation; durable action-grant, identity/audit/outbox transaction is unimplemented, and audited session deletion contradicts append-only audit storage                          | **FAIL H1/H4; OPEN PostgreSQL**             |
| R03 | passkey/TOTP/recovery/fresh auth                 | isolated replay, cookie, CSRF, and step-up tests pass; no integrated provider or PostgreSQL CAS; audited session revocation cannot satisfy current FK/trigger policy                                                           | **FAIL H1/H4; OPEN manual/DB**              |
| R04 | `/account/**` queries/actions                    | pages render honest degraded/no-entitlement states; principal provider is unavailable                                                                                                                                          | **FAIL H1**                                 |
| R05 | organisations/invitations/roles                  | W05 transaction locks org rows, binds recipient/member limits, protects owner, and co-commits audit/email/outbox; auth actor is unavailable, hard deletion conflicts with audit FK/trigger policy, and live races were not run | **FAIL H1/H4; PASS isolated; OPEN DB race** |
| R06 | pricing/checkout/portal                          | server offer allowlist and Paddle price authority pass isolated tests; all production endpoints are 503 and capability switch is unreachable                                                                                   | **FAIL H1**                                 |
| R07 | Paddle webhook/projection                        | bounded raw body, signature, duplicate/conflict, order, and terminal guards pass isolated tests; webhook endpoint is 503 before verification because billing is uninstalled                                                    | **FAIL H1; PASS isolated**                  |
| R08 | renewal/past due/change/cancel/refund/chargeback | policy and shuffled/replayed fixture tests pass, including manual review; no persistent store/reconciliation worker                                                                                                            | **FAIL H1; PASS isolated**                  |
| R09 | Keygen webhook/provision                         | signed webhook fails safe with 503/Retry-After; policy/idempotency fixtures pass; no store/runtime and Trial expiry is contradictory                                                                                           | **FAIL H1/H2**                              |
| R10 | reveal/rotate/revoke/summary                     | BOLA/fresh-MFA/masking tests pass; reveal route returns an untyped 500 without no-store when runtime is absent                                                                                                                 | **FAIL H1/M1**                              |
| R11 | activation/deactivation/transfer                 | durable activation-receipt adapter and outage fixtures exist; no installed application and Trial first-success transaction is absent                                                                                           | **FAIL H1/H2; OPEN Keygen/DB**              |
| R12 | public release/current/publish                   | public current route returns `200 {"state":"prelaunch"}`; publication/signature/recall tests pass isolated; configured runtime is null                                                                                         | **PASS prelaunch / FAIL launch H1**         |
| R13 | download issuance/artifact                       | entitlement/grant/range/substitution/recall tests pass isolated; both configured endpoints return private no-store 503                                                                                                         | **FAIL H1; PASS isolated**                  |
| R14 | email-intent producers                           | organisation writes are atomic in code; auth and general email worker composition are absent                                                                                                                                   | **FAIL H1; OPEN DB/provider**               |
| R15 | jobs/reconciliation                              | signed request, nonce, lease and deadline logic pass isolated tests; route returns 503 because dependencies are null                                                                                                           | **FAIL H1**                                 |
| R16 | native `/me`                                     | no route/provider is mounted                                                                                                                                                                                                   | **PASS disabled**                           |
| R17 | native licence                                   | private no-store 404                                                                                                                                                                                                           | **PASS disabled**                           |
| R18 | native activation                                | private no-store 404                                                                                                                                                                                                           | **PASS disabled**                           |
| R19 | native deactivation                              | private no-store 404                                                                                                                                                                                                           | **PASS disabled**                           |

## Scenario matrix

| Scenario                                                         | Result                                                                                                                                                                                 | Evidence classification                          |
| ---------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------ |
| Registration, verification, password and session lifecycle       | generic fail-closed UI/action results; no positive integrated lifecycle; audited sign-out/revocation contradicts audit storage                                                         | **FAIL H1/H4; OPEN DB/mail/browser**             |
| Passkey, TOTP, recovery and fresh-auth lifecycle                 | isolated policies pass; production provider absent; origin decision and real Safari rehearsal open                                                                                     | **FAIL H1/H3; OPEN**                             |
| Invitations, roles, active organisation and last owner           | synthetic BOLA/role/replay tests pass; W05 transaction and deferred exactly-one-owner trigger are present; live concurrent transaction proof absent                                    | **PASS isolated; FAIL reachability H1; OPEN DB** |
| Trial eligibility/start/expiry/conversion/reinstall/clock/outage | no durable first-success transition; provisioner deliberately sends null expiry into a schema that requires Trial licence expiry                                                       | **FAIL H2**                                      |
| Personal checkout to entitlement/licence/account/download        | one-time/current-major policy and event fixtures pass; no production store or composition                                                                                              | **FAIL H1**                                      |
| Pro monthly/annual renewal/past due/cancel/change                | server catalogue and transition tests pass; no persistent projection/reconciliation                                                                                                    | **FAIL H1**                                      |
| Business checkout/organisation ownership/limits                  | 5-member/10-Mac policy and owner-kind guards pass isolated tests; no production store/composition                                                                                      | **FAIL H1**                                      |
| Duplicate/out-of-order/delayed Paddle and Keygen events          | duplicate, stale, shuffled, terminal, and ambiguous fixtures pass                                                                                                                      | **PASS isolated; OPEN durable/sandbox**          |
| Ambiguous vendor timeout                                         | deterministic keys and reconciliation candidates pass isolated tests                                                                                                                   | **PASS isolated; FAIL worker H1; OPEN sandbox**  |
| Refund/chargeback/manual review                                  | full refund, chargeback hold, terminal guards, and reconciliation repair pass isolated tests                                                                                           | **PASS isolated; FAIL runtime H1**               |
| Key reveal/rotation/revoke                                       | object/fresh-MFA and no-raw-persistence tests pass; missing-runtime reveal response violates its failure contract                                                                      | **FAIL H1/M1**                                   |
| Activation limit/deactivation/transfer                           | Keygen remains limit authority and outage fixtures are safe; live race and Trial transition absent                                                                                     | **FAIL H1/H2; OPEN sandbox/DB**                  |
| Release available/paused/recalled/download expiry/substitution   | manifest, publication, recall, grant, range, and object metadata tests pass; actual release remains intentionally prelaunch                                                            | **PASS isolated/prelaunch; OPEN signed staging** |
| Outbox lease/retry/dead letter/reconciliation/provider outage    | interfaces and isolated scheduler/email retry logic exist; no durable repository, drainer, or dispatcher                                                                               | **FAIL H1**                                      |
| Email exactly-once-enough and secret-free                        | Resend uses stable idempotency; content/security tests pass; no W05 email-state adapter/worker                                                                                         | **FAIL H1; PASS isolated**                       |
| Schema migration/backward compatibility/constraints/indexes      | static schema/migration tests pass; live migration/roles/plans unavailable; append-only audit conflicts with FK deletion and nine FK groups lack a sufficient leading supporting index | **FAIL H4/M2; OPEN DB**                          |
| Native public client/PKCE/scopes                                 | all native provider/API capability is disabled                                                                                                                                         | **PASS disabled**                                |

## State, replay, and race evidence

| Test                                              | Result                                                                                                                               |
| ------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------ |
| Direct protected action without page navigation   | safe degraded/denied state; no privilege; positive integrated path unavailable                                                       |
| Reused request key with changed payload           | isolated billing/licensing receipt tests reject or retain original result; durable DB proof open                                     |
| Concurrent duplicate provider event               | unique schema indexes and fixture dedupe pass; live PostgreSQL contention open                                                       |
| Newer event then older event                      | per-resource cursor and semantic terminal guards pass shuffled fixture tests                                                         |
| Terminal refund/chargeback around provision       | fixture state remains refund/hold/revoked unless explicit reconciliation evidence repairs it                                         |
| Vendor accepts then response is lost              | fixture retrieves by deterministic key or queues reconciliation; sandbox proof open                                                  |
| Two workers claim one job                         | scheduler port requires atomic lease, but no implementation exists; **FAIL H1**                                                      |
| Worker dies after external call                   | idempotency design exists, but no integrated durable dispatcher; **FAIL H1**                                                         |
| Two first Trial activations race                  | no transaction can establish Trial timestamps/expiry; **FAIL H2**                                                                    |
| Two last-owner changes race                       | org row lock, expected versions, owner guard, and deferred trigger exist; live PostgreSQL barrier test open                          |
| Active organisation switches during stale request | request-bound synthetic tests deny cross-tenant objects; integrated auth/runtime unavailable                                         |
| Recall between eligibility and artifact use       | every isolated artifact request re-resolves principal, entitlement, release state, grant, and S3 metadata; signed staging proof open |
| Duplicate email intent/provider timeout           | unique digest plus Resend idempotency pass fakes; durable claim/lease adapter absent                                                 |
| Serialization/deadlock retry                      | release runbook requires bounded `40001` retry; no live database evidence                                                            |

Evidence IDs: `W27-6570e80a-PAD-REPLAY-010-TEST`,
`W27-6570e80a-KEY-REPLAY-011-TEST`,
`W27-6570e80a-ORG-OWNER-RACE-012-CODE`, and
`W27-6570e80a-JOB-LEASE-013-CODE`.

## Schema and migration review

The Drizzle schema exposes 58 named tables. Static tests materialise every table
callback and assert selected ownership, event identity, append-only, release
approval, and activation-claim constraints. Migrations are forward-only:
`0000` creates the full contract schema, `0001` adds append-only/release/owner
hardening, and `0002` adds payload-bound activation claims, Keygen retry-token
uniqueness, operation-keyed email intent linkage, and current-major projection.

| Area                                                 | Result                                                                                                                                                         |
| ---------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Better Auth identity/plugin schema                   | official 1.7.2-compatible shape and named indexes present; real adapter/migration test open                                                                    |
| Exactly-one licence/entitlement owner                | schema checks present and static tests pass                                                                                                                    |
| Paddle/Keygen external identity and event uniqueness | provider/environment/event and Keygen idempotency unique indexes present                                                                                       |
| Entitlement/catalogue lineage                        | source event/provider/version, limits, windows, and owner/source checks present                                                                                |
| Outbox/idempotency/email intent                      | due/lease/attempt/digest constraints and claim indexes present; implementations absent                                                                         |
| Audit and release history                            | append-only triggers present, but audit FK `SET NULL` actions require forbidden child updates; **FAIL H4**                                                     |
| Release publication                                  | manifest digest, complete evidence, two distinct approvals, monotonic head, and rollback checks present                                                        |
| Time/money types                                     | `timestamptz`, integer minor units, uppercase currency, non-negative limits present                                                                            |
| Trial lifecycle                                      | contradictory licence-expiry and activation transition contracts; **FAIL H2**                                                                                  |
| Foreign-key index coverage                           | nine local FK groups have no sufficient index with the FK columns as a leading prefix; **FAIL M2**                                                             |
| Roles/TLS/pools/query plans                          | recommended roles and bounded pools documented; no live grants or `EXPLAIN` evidence                                                                           |
| Empty/prior migration and phased rollout             | not run without a disposable PostgreSQL service; `0002` intentionally stops for pre-contract receipts or duplicate Keygen digests and requires reviewed repair |

`drizzle-kit check --config drizzle.config.ts` could not run because I1 contains
no Drizzle configuration file. Existing tests compare selected SQL strings and
schema metadata but do not provide a generated-schema drift gate. This is
missing coverage, not evidence that drift exists.

## Commands and results

All project commands below used
`node /Users/terry/.npm/_npx/92aea20eff85f4be/node_modules/npm/bin/npm-cli.js`
to bind npm 12.0.2.

| Command/check                                             | Result                                                                                                                               |
| --------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------ |
| candidate SHA/tree/status/diff check                      | exact I1 and tree above; detached clean; P0-to-I1 `git diff --check` passed                                                          |
| `IPXEASE_VENDOR_MODE=fake npm ci`                         | PASS; 1,284 packages; zero audit vulnerabilities                                                                                     |
| `npm run check:static`                                    | PASS: Prettier, 92 Markdown files, 1,036 spelling files, type-aware Oxlint with zero warnings, and TypeScript 7.0.2                  |
| `npm run test:unit`                                       | PASS: 205 files plus 1 intentional skip; 2,199 tests plus 1 skip                                                                     |
| `npm run test:integration`                                | PASS: 4 files, 12/12                                                                                                                 |
| `npm run test:contract`                                   | PASS: 3 files, 7/7                                                                                                                   |
| `npm run test:foundation`                                 | PASS: 5/5                                                                                                                            |
| `npm run test:coverage`                                   | PASS: 212 files plus 1 skip; 2,218 tests plus 1 skip; 91.54% statements, 87.84% branches, 96.53% functions, 93.35% lines             |
| W00 integrated coverage evidence                          | 91.53% statements, 87.84% branches, 96.49% functions, 93.35% lines; small reporting difference retained separately                   |
| focused org/DB/email batch                                | PASS: 8 files, 132/132                                                                                                               |
| focused billing/licensing/release batch                   | PASS: 18 files, 291/291                                                                                                              |
| `npm run build`                                           | PASS: Next.js 16.3.3 production build, 30 static pages                                                                               |
| `npm run bundle:assert`                                   | PASS: 473 JavaScript files, 10,696,111 bytes; route-aware isolation accepted                                                         |
| `npm run security:sca`                                    | PASS: zero vulnerabilities                                                                                                           |
| source/build secret scans                                 | PASS: 1,055 source text files and 1,307 build text files; no finding printed                                                         |
| SBOM                                                      | generated outside tracked evidence: 1,417 components; candidate remained clean                                                       |
| `npm run test:browser:foundation`                         | PASS at 320 px and 1,440 px; framework not-found returned 404                                                                        |
| full fixture `test:e2e`                                   | 76 passed, 216 skipped, 5 failed only because disposable checkout lacked Darwin visual baselines; no snapshot was created or updated |
| W00 browser gate                                          | supplied integrated evidence: Axe/keyboard 21 pass and 1 expected no-JavaScript skip                                                 |
| `npm run db:migrate` / synthetic seed without credentials | expected guard exit 1 with generic secret-free message; live migration remains OPEN                                                  |
| Drizzle migration consistency command                     | OPEN: no `drizzle.config.ts`; command exited without changing the tree                                                               |
| official package/version research                         | PASS: no relevant lock drift on 29 August 2026                                                                                       |

The local coverage rerun is authoritative for W27's checkout and differs only
slightly from the W00 aggregate supplied with I1. Neither aggregate coverage nor
the green build changes the runtime-composition findings.

### Direct immutable production-server evidence

Requests used synthetic bodies and same-origin headers. No vendor call, email,
database write, token, or user account was involved.

| Request                                                              | Observed status/state                 | Cache/recovery observation                 |
| -------------------------------------------------------------------- | ------------------------------------- | ------------------------------------------ |
| allowed Better Auth passkey options endpoint                         | 503 typed `temporarily_unavailable`   | private/CDN no-store                       |
| `GET /api/public/pricing`                                            | 503 billing unavailable               | private no-store                           |
| checkout and portal POST                                             | 503 billing unavailable               | private no-store                           |
| Paddle webhook POST                                                  | 503 billing unavailable               | private no-store; no acknowledgement claim |
| Keygen webhook POST                                                  | 503 empty                             | no-store; `Retry-After: 5`                 |
| `GET /api/public/releases/current`                                   | 200 `prelaunch`                       | public revalidate; honest state            |
| download issuance and artifact read                                  | 503 typed unavailable                 | private no-store                           |
| scheduler drain POST                                                 | 503 `unavailable`                     | no-store                                   |
| native licence/activation/deactivation                               | 404 empty                             | private no-store                           |
| licence reveal POST with valid same-origin mutation headers and `{}` | 500 empty                             | **no Cache-Control**; M1                   |
| liveness / readiness                                                 | 200 alive / 503 not ready             | no-store                                   |
| account, billing, licence, device, download pages                    | 200 honest degraded/no-entitlement UI | no authority inferred; no secret observed  |

The runtime matrix is
`W27-6570e80a-OBS-RUNTIME-001-HTTP`. The registration/login browser forms also
settled from pending into generic `temporarily_unavailable`; pricing checkout
remained disabled. No RSC payload, browser storage, URL, console output, or
response exposed a licence key, session, vendor identifier, or internal error.

## Findings

### Critical

None.

### High

#### W27-H1 — Integrated auth/commerce/licensing/release/job runtime composition is absent

- **Contract/symbols:**
  `src/features/auth/server/application-provider.ts:8-17,23-68`;
  `src/features/auth/server/better-auth-http-provider.ts:15-21`;
  `src/features/billing/server/install-billing-feature.ts:10-18`;
  `src/features/billing/server/server-dependencies.ts:18-23`;
  `src/features/billing/server/runtime.ts:28-49`;
  `src/features/licensing/server/licensing-runtime.ts:12-25`;
  `src/features/licensing/server/licensing-http-runtime.ts:12-24`;
  `src/features/licensing/server/billing-entitlement-runtime.ts:12-27`;
  `src/features/licensing/server/keygen-webhook-runtime.ts:12-40`;
  `src/features/releases/server/release-runtime.ts:45-55`;
  `src/lib/observability/scheduler-dependencies.server.ts:3-6`;
  `src/lib/observability/capability-switches.ts:1-40`; and
  `src/lib/observability/readiness-checks.server.ts:30-42`.
- **Sequence/reproduction:** build and start exact I1 in fake mode, then invoke
  the direct routes in the HTTP matrix. Auth, pricing, checkout, portal, both
  vendor webhooks, account entitlement/licensing, download, and scheduler paths
  cannot reach a positive application. Source-wide caller search finds no
  non-test caller for the billing/licensing installers, no release runtime, and
  no scheduler dependency implementation. The three capability switches are
  referenced only by their own tests/integration note, not by mutation routes.
- **Expected versus observed:** I1 should compose principal/auth transactions,
  durable billing/event stores, licensing/Keygen stores, release/grant/artifact
  repositories, email delivery state, and scheduler/outbox claims. Instead,
  providers return null, installers are never called, or getters throw. The
  only readiness probe is the database, so adding a reachable database alone
  could produce a false-green readiness response while the feature graph
  remains unavailable.
- **Contract consequence:** no registration-to-session path, checkout-to-money
  receipt, entitlement projection, licence issuance/activation, customer
  download, email delivery, or reconciliation can complete. This is distinct
  from sound fail-closed handling: most routes correctly deny/503/404 and do not
  grant or leak, but a safely unavailable application is not ready for launch.
- **Smallest safe remediation/test:** W28 must add one environment-bound,
  server-only composition root following the graph below. Fake mode may bind
  explicit test fakes for local integrated rehearsal; production must bind the
  canonical PostgreSQL/vendor repositories and must never fall back to
  process-local authority. Make installer/capability/readiness reachability a
  contract test, exercise one Personal/Pro/Business flow, webhook replay,
  worker recovery, and release recall through public routes, and prove missing
  required composition keeps readiness non-ready.
- **Evidence:** `W27-6570e80a-AUTH-COMPOSITION-001-CODE`,
  `W27-6570e80a-PAD-COMPOSITION-002-CODE`,
  `W27-6570e80a-KEY-COMPOSITION-003-CODE`,
  `W27-6570e80a-REL-COMPOSITION-004-CODE`,
  `W27-6570e80a-JOB-COMPOSITION-005-CODE`, and
  `W27-6570e80a-OBS-RUNTIME-001-HTTP`.
- **Confidence:** high.
- **W24 relationship:** distinct cross-feature authority/recovery consequence.
- **Launch treatment:** blocker.

W05's organisation composition is a positive exception:
`src/server/composition/organisations.ts:41-58` binds the shared database,
transaction gateway, audit sink, and atomic rate-limit store. It still cannot
resolve an actor because the auth provider is unavailable, and it does not
supply the missing commerce/licensing/release/job stores.

#### W27-H2 — Trial first-success activation has contradictory durable expiry contracts

- **Contract/tables/symbols:** `StartTrialCommand` exists only as a contract at
  `src/contracts/billing.ts:126-131`; canonical Trial semantics require
  `expiresAt` at `src/contracts/licensing.ts:53-61`; `trials` records
  `first_activation_at`, `starts_at`, and `ends_at` at
  `src/db/schema/commerce.ts:177-220`; Trial licences require non-null
  `expires_at` at `src/db/schema/licensing.ts:112-115` and
  `drizzle/0000_wave1_data_contracts.sql:685`; Keygen policy validation requires
  1,209,600 seconds, one machine, and `FROM_FIRST_ACTIVATION` at
  `src/features/licensing/server/keygen/policy-validation.ts:35-40`.
- **Sequence/reproduction:** provisioning deliberately maps Trial to
  `expiresAt: null` at
  `src/features/licensing/application/provision-entitlement.ts:354-357`, and
  `src/features/licensing/__tests__/provisioning.test.ts:121-132` freezes that
  behaviour. On successful activation,
  `src/db/licensing.ts:325-464` writes the activation, label, activation count,
  and operation receipt but never locks/updates the Trial row or licence expiry.
  No `StartTrial` or `expire_trial` implementation exists.
- **Contradictory invariants:** before first activation, Keygen correctly needs
  no fixed calendar expiry because the clock starts on first success; after
  first success, canonical DTOs and PostgreSQL require a concrete expiry. I1
  implements neither the atomic boundary that changes null-to-concrete nor the
  Trial row transition that makes `first_activation_at = starts_at` and
  `ends_at = starts_at + 14 days`.
- **Impact:** Trial eligibility, first start, expiry, conversion, reinstall,
  concurrent activation, clock rollback, and provider-outage recovery cannot
  converge. A future store obeying the current schema cannot persist the
  provisioner's null Trial expiry, while weakening the schema would permit
  unbounded Trial access. Current uninstalled/fail-closed runtime contains the
  impact; it does not resolve the defect.
- **Smallest safe remediation/test:** define one W05-owned atomic PostgreSQL
  first-success activation/replay transaction. Under row locks and a stable
  operation receipt it must establish exactly once: Trial
  `first_activation_at`, `starts_at`, `ends_at`, entitlement validity, and local
  licence expiry consistent with the successful Keygen activation/policy. A
  replay returns the same timestamps; a concurrent loser cannot move them;
  provider ambiguity queues reconciliation without starting from a failed
  activation; reinstall and wall-clock changes cannot extend the window. Do not
  make canonical expiry nullable and do not use in-memory time authority. Add
  concurrent/replay/clock/reinstall PostgreSQL tests and a Keygen sandbox proof
  that `FROM_FIRST_ACTIVATION` and local expiry converge.
- **Evidence:** `W27-6570e80a-ENT-TRIAL-006-CODE`,
  `W27-6570e80a-DB-TRIAL-007-SQL`, and
  `W27-6570e80a-KEY-TRIAL-008-TEST`.
- **Confidence:** high.
- **W24 relationship:** distinct lifecycle/atomicity consequence.
- **Launch treatment:** blocker.

#### W27-H3 — Production origin, WebAuthn RP ID, SEO, and API problem namespaces are not one approved contract

- **Contract/symbols:** `src/features/auth/server/config.ts:56-85,140-159`
  hard-requires production Better Auth URL and RP ID `pxease.com`;
  `src/content/seo.ts:9` makes the same host the SEO canonical. W07's frozen
  `https://pxease.com/problems/*` namespace at
  `src/lib/security/safe-problem.ts:81-82,142` has an explicit owner/W00 narrow
  infrastructure exception and is not a branding defect. In conflict,
  `src/features/billing/server/http.ts:82,98,108` emits
  `https://ipxease.app/problems/*`, although the programme has no evidence that
  `ipxease.app` is owner-controlled or approved.
- **Sequence/reproduction:** call an uninstalled auth/release endpoint and a
  billing endpoint. Exact I1 emits the frozen `pxease.com` Problem Details type
  for shared security failures and an `ipxease.app` type for billing failures.
  Configure production auth with any host other than `pxease.com`; validation
  rejects it. No owner-approved permanent SEO/auth/WebAuthn production origin
  is recorded.
- **Impact:** API consumers cannot depend on one problem-type namespace, and a
  public deployment cannot safely choose an origin. Passkeys are RP-ID-bound;
  enrolment before the permanent controlled origin is approved can strand
  credentials or force account recovery after migration. SEO and email-link
  origin decisions must also agree. The approved Problem Details host exception
  does not approve a public product origin and does not approve `ipxease.app`.
- **Smallest safe remediation/test:** block public publication and new passkey
  enrolment. Obtain owner evidence for one controlled permanent production
  origin and separately preserve or explicitly supersede the frozen shared
  Problem Details namespace. Then migrate Better Auth URL/trusted origins/RP
  ID, SEO/email-link origins, billing/shared problem types, deployment settings,
  and tests atomically. Add a cross-feature contract test asserting the two
  deliberately distinct concepts: approved application origin and approved
  Problem Details base.
- **Evidence:** `W27-6570e80a-AUTH-ORIGIN-009-CODE` and
  `W27-6570e80a-CACHE-PROBLEM-TYPE-010-HTTP`.
- **Confidence:** high.
- **W24 relationship:** distinct durable identity/API contract consequence.
- **Launch treatment:** blocker.

#### W27-H4 — Append-only audit rows block audited revocation and deletion

- **Contract/table/endpoint/symbol:** `audit_events.actor_user_id`,
  `actor_session_id`, and `actor_organization_id` use `ON DELETE SET NULL` at
  `src/db/schema/operations.ts:191-199`; the user-actor shape requires a
  non-null user ID at lines 221-225. The unconditional
  `audit_events_append_only` trigger rejects every update or delete with
  SQLSTATE 55000 at `drizzle/0001_runtime_hardening.sql:50-64`. The application
  reaches Better Auth sign-out at
  `src/features/auth/server/better-auth-identity-gateway.ts:388-399`.
- **Sequence/reproduction:** persist an audit row for an authenticated session,
  then sign out. Better Auth 1.7.2 calls `deleteSession` at
  `node_modules/better-auth/dist/api/routes/sign-out.mjs:42-54`. PostgreSQL must
  implement the session FK's `SET NULL` by updating the child audit row; the
  append-only trigger raises 55000 and aborts the session delete. Sign-out
  catches that error and clears the client cookie, so it can report success
  while the server-side token remains. The same physical-delete path is used
  for revoke-one/all/other at
  `node_modules/better-auth/dist/api/routes/session.mjs:397-470`, expired-session
  cleanup at lines 146-157, password-reset revocation at
  `node_modules/better-auth/dist/api/routes/password.mjs:164-174`, account
  deletion at `node_modules/better-auth/dist/api/routes/update-user.mjs:340-396`,
  and organisation deletion at
  `node_modules/better-auth/dist/plugins/organization/routes/crud-org.mjs:276-290`.
  User deletion would additionally contradict the user-actor shape after
  setting `actor_user_id` to null even if the broad trigger were removed.
- **Impact:** once an actor-linked audit row exists, audited sign-out,
  revoke-other/all, password-reset revocation, expired-session cleanup,
  organisation deletion, and account deletion can fail or become misleading.
  That breaks the security promise that revocation takes effect while immutable
  evidence remains available. H1's absent auth composition contains the I1
  runtime impact; it does not make the PostgreSQL contract coherent.
- **Smallest safe remediation/test:** keep audit rows immutable and replace
  mutable actor FKs with a reviewed retention design, such as immutable
  pseudonymous actor IDs plus append-time snapshots, or durable tombstone
  identities whose lifecycle cannot rewrite audit history. Do not weaken the
  append-only trigger broadly and do not substitute in-memory evidence. Minimum
  acceptance must use real PostgreSQL and prove audited sign-out, revoke-other,
  password reset, expired-session cleanup, organisation deletion, and account
  deletion while the original audit rows remain byte-for-byte immutable and
  queryable. Include rollback/error assertions and proof that revoked tokens no
  longer authenticate.
- **Evidence:** `W27-6570e80a-DB-AUDIT-DELETE-014-SQL` and
  `W27-6570e80a-AUTH-SESSION-DELETE-015-CODE`.
- **Confidence:** high.
- **W24 relationship:** distinct cross-table retention/revocation consequence.
- **Launch treatment:** blocker.

### Medium

#### W27-M1 — Missing licensing runtime escapes the typed private no-store reveal contract

- **Contract/endpoint/symbol:** `POST /api/licensing/reveal`;
  `src/features/licensing/server/licensing-http-runtime.ts:22-24` throws when
  uninstalled, and `src/features/licensing/server/licence-reveal-route.ts:21-23`
  calls it before any problem mapping. The intended sensitive response policy is
  applied only later at lines 42-63 and 98-127.
- **Sequence/reproduction:** POST `{}` with exact same-origin Fetch Metadata and
  `x-ipxease-mutation: v1` to the immutable production server. Response is empty
  HTTP 500 with no `Cache-Control`, CDN no-store, typed state, or request ID.
  Other missing-runtime sensitive routes return a generic private no-store 503.
- **Impact:** no raw key leaked, so failure remains fail-closed, but a sensitive
  route violates its declared cache/error contract and cannot be reliably
  distinguished from an application crash. Intermediaries receive no explicit
  prohibition, monitoring loses correlation, and the isolated reveal tests do
  not cover uninstalled dependencies.
- **Smallest safe remediation/test:** resolve the runtime inside a closed error
  boundary and map absence to the same private/CDN no-store typed 503 policy as
  other licensing routes. Add an uninstalled-runtime route test asserting
  status, body, request ID, no-store headers, no CORS, and no key/service call.
- **Evidence:** `W27-6570e80a-KEY-REVEAL-011-HTTP` and
  `W27-6570e80a-CACHE-REVEAL-012-CODE`.
- **Confidence:** high.
- **W24 relationship:** distinct cache/typed-state consequence.
- **Launch treatment:** pre-launch.

#### W27-M2 — Nine foreign-key groups lack the required leading supporting index

- **Contract/schema:** doc 07 line 64 requires an appropriate index for every FK
  used in joins/deletes. Static inspection of
  `drizzle/meta/0002_snapshot.json` compared every FK column list against the
  leading columns of indexes, unique constraints, and primary keys.
- **Observed groups:**
  `auth_ceremonies(source_token_id)`,
  `auth_security_events(session_id)`,
  `auth_totp_replay_guards(session_id)`,
  `audit_events(actor_session_id)`,
  `security_notifications(email_intent_id)`,
  `download_grants(artifact_id)`,
  `download_grants(active_organization_id)`,
  `download_grants(session_id)`,
  `releases(predecessor_release_id)`.
  `release_catalogue_heads(channel, revision)` is deliberately excluded: its
  primary key on `channel` limits the child side to one row per channel and is
  sufficient for the parent-operation lookup.
- **Exact symbols:** representative definitions are
  `src/db/schema/auth-security.ts:102-220`,
  `src/db/schema/operations.ts:183-227,324-351`, and
  `src/db/schema/releases.ts:49-72,374-448`.
- **Impact:** parent restrict/cascade/set-null operations and security/session,
  release, or download joins can scan child tables and hold locks longer as
  history grows. The most direct security consequence is slower session/org
  revocation cleanup against replay guards, audit history, and download grants.
  Missing runtime currently contains traffic, and no live query plan was
  available to quantify cost.
- **Smallest safe remediation/test:** add reviewed leading indexes only for the
  actual join/delete paths, using safe concurrent/forward migration strategy
  where required. Add an automated FK-index audit and disposable PostgreSQL
  `EXPLAIN` plus parent delete/revocation tests at representative volume; retain
  append-only/no-delete decisions where they intentionally remove the need.
- **Evidence:** `W27-6570e80a-DB-FK-INDEX-013-SQL`.
- **Confidence:** high for the missing leading indexes; medium for production
  impact until query plans exist.
- **W24 relationship:** distinct migration/recovery consequence.
- **Launch treatment:** pre-launch database gate.

### Low

None.

## Minimum safe composition graph

```mermaid
flowchart TD
    Base[Validated server env, clock, IDs, request context] --> DB[(one shared PostgreSQL pool)]
    DB --> AuthUow[Auth security unit of work: identity + grants + audit + email intent]
    AuthUow --> BetterAuth[Better Auth 1.7.2 and HTTP adapter]
    BetterAuth --> Principal[Fresh principal, session, organisation membership]
    DB --> Org[Existing W05 organisation transactions]
    Principal --> Org

    Principal --> Billing[W16 application + W07 HTTP security]
    DB --> BillingStore[Canonical persistent BillingStore/webhook/idempotency adapter]
    BillingStore --> Billing
    Billing --> Paddle[Paddle gateway]
    Paddle --> BillingStore

    BillingStore --> Outbox[Canonical outbox/reconciliation rows]
    Org --> Outbox
    AuthUow --> Outbox
    Outbox --> Scheduler[Durable nonce + global lease + SKIP LOCKED drainer]
    Scheduler --> Email[W19 durable email state + Resend/fake transport]
    Scheduler --> Licensing[W17 provisioning, terminal, rotation, revocation, read stores]
    Licensing --> Keygen[Keygen gateway + webhook receipt/reconciliation]
    Keygen --> Licensing

    Principal --> Release[W18 release/catalogue/grant runtime]
    Licensing --> Release
    DB --> Release
    Release --> Artifact[Versioned signed artifact store]

    Switches[checkout/licensing/download switches] --> Billing
    Switches --> Licensing
    Switches --> Release
    Ready[Readiness: required composition + DB; advisory queue/vendor health] --> Base
    Ready --> Billing
    Ready --> Scheduler
    Ready --> Licensing
    Ready --> Release
```

Three classes must stay separate:

1. **Sound fail-closed behaviour already present:** unavailable auth/commerce,
   Keygen, download, and scheduler routes deny or 503; public release state is
   prelaunch; native API is 404; no redirect/client ID grants; no raw key leak.
2. **Missing local/fake composition W28 can implement:** one bootstrap invoking
   existing installers, explicit fake-mode adapters, capability switches,
   scheduler dispatch, and composition-aware readiness. Fake authority must be
   impossible outside the exact fake/test environment.
3. **Real gates that cannot be fabricated:** PostgreSQL migration/roles/locking
   and auth atomicity; Paddle/Keygen sandbox identity, signature, timeout, and
   reconciliation; owner-controlled origin/RP ID; Resend-approved delivery;
   signed/notarised release manifests and versioned object storage; deployment
   secrets, legal/provider approval, and operator rehearsal.

W28 must not bypass W13/W05 atomic auth, invitation, or recovery requirements,
open production with in-memory stores, treat readiness as a database-only
probe, or convert a missing external gate into a positive launch claim.

## Missing test coverage and observability

- No positive public-route integration test proves that the production/fake
  composition root is loaded once and every required installer is reachable.
- No disposable PostgreSQL suite applies migrations from empty and supported
  prior state, validates roles/grants, runs FK query plans, or barrier-tests
  recovery-code, TOTP, session, invitation, last-owner, activation, outbox, and
  serialization races.
- No real-PostgreSQL suite proves that audited sign-out, revoke-other, password
  reset, expired-session cleanup, organisation deletion, and account deletion
  complete while their audit rows remain immutable and revoked tokens stop
  authenticating.
- No test establishes the atomic Trial first-success timestamps and licence
  expiry, including replay, concurrent first activation, outage, reinstall,
  clock rollback, and `expire_trial` recovery.
- No uninstalled-runtime reveal-route test asserts typed private no-store 503.
- No cross-feature test separates and validates canonical app origin, WebAuthn
  RP ID, SEO/email origins, and the approved Problem Details host.
- No generated schema-drift command or automated FK-index check exists.
- Paddle/Keygen duplicate, shuffle, terminal, and ambiguous tests use strong
  recorded fakes, but no sandbox webhook or accepted-then-timeout rehearsal
  proves vendor identity and retrieval semantics.
- Email processor tests cover retry, expiry, suppression, provider idempotency,
  and PII rejection, but no durable lease adapter exists and no post-send crash
  recovery test spans PostgreSQL plus provider.
- Scheduler tests cover HMAC, nonce result handling, deadline, and finish
  failures only through fakes. There is no durable nonce/lease implementation,
  dispatcher, backlog age, dead-letter replay, or reconciliation completion
  evidence.
- Readiness checks only the database. Required composition/config probes and
  advisory webhook/outbox/email/reconciliation backlog probes are absent.
- Alert definitions and runbooks are proposals; no deployed safe metric source,
  threshold, routing, or tabletop evidence exists.
- Aggregate coverage is high, but it includes intentionally unavailable
  branches and cannot substitute for end-to-end state transition evidence.

## Passed invariants

These passes are limited to the evidence level stated; none overrides H1–H4.

- I1 identity, tree, lock, toolchain, build, static gates, tests, bundle
  isolation, secret scans, and SCA are reproducible and clean.
- Missing auth/commerce/licensing/release/job dependencies generally fail
  closed; pages do not infer owner, entitlement, payment, licence, or release
  authority from client state.
- Better Auth's catch-all is deny-by-default, native OAuth provider remains
  disabled, and native licence/activation endpoints are private no-store 404.
- Organisation synthetic tests enforce active-org binding, BOLA denial,
  invitation recipient/expiry/replay, permissions, last-owner policy, and
  licensing consequences. W05 code co-commits member changes, audit, email
  intents, and outbox jobs in one transaction.
- Billing fixtures source checkout offers server-side, keep Paddle IDs out of
  public DTOs, treat redirects as pending, use stable idempotency distinct from
  request IDs, verify raw webhook signatures, and guard duplicate/stale/terminal
  event order.
- Refund and chargeback states cannot be restored by ordinary later events;
  only explicit reconciliation evidence may repair provider truth.
- Personal is one-time/current-major/two devices, Pro is monthly/annual/five
  devices, and Business is annual/five members/ten devices in the isolated
  catalogue and licensing policy tests.
- Licensing tests re-authorise object ownership, fresh auth and MFA; raw keys
  are not durably stored; rotation/revocation/activation use deterministic
  operation identity and fail closed on ambiguous provider outcomes.
- Keygen webhook handling verifies bounded raw bytes, signature, environment,
  event identity, and idempotency before acceptance when installed.
- Release fixtures require canonical manifest digest, evidence, two distinct
  approvals, entitlement/grant binding, request/byte/expiry budgets, S3 metadata
  match, range bounds, and fresh release-state checks; public I1 honestly says
  `prelaunch`.
- Resend uses a stable provider idempotency key and tests reject secret/PII
  presentation, unsafe links, invalid headers, suppression, and unbounded
  retry.
- No relevant package vulnerability or version drift was found.

## Sandbox and manual limitations

| Requirement                   | Result / remaining gate                                                                                                                      |
| ----------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------- |
| Disposable PostgreSQL/Neon    | absent; migrations, constraints, roles, locks, race barriers, query plans, and old/new compatibility OPEN                                    |
| Paddle sandbox                | no credentials/webhook endpoint; catalogue, checkout, event signature/order, adjustment, timeout, portal and reconciliation rehearsal OPEN   |
| Keygen sandbox                | no credentials/environment; policy snapshot, issue/activate/deactivate/rotate/revoke, signed webhook, Trial basis, and timeout recovery OPEN |
| Email sandbox/fake inbox      | fake tests only; no approved sender/domain/recipient rehearsal or durable worker                                                             |
| Signed release/object staging | no real signed/notarised manifest or versioned object; pause/recall/range/substitution staging OPEN                                          |
| Production origin/passkey     | owner-controlled permanent origin and RP ID not approved; real Safari/macOS passkey OPEN and enrolment blocked                               |
| Native OAuth                  | disabled-state accepted; if enabled later, real external-user-agent S256 PKCE/scopes/refresh/revocation rehearsal required                   |
| Full browser matrix           | W00 gate supplied; W27 real-app smoke and direct requests passed, but disposable fixture lacked five Darwin visual baselines                 |
| Independent review swarm      | four lenses applied locally; no independent sub-agent execution facility exposed                                                             |
| Legal/provider/deployment     | owner approvals, credentials, secret rotation, alert routing, data residency, and production rehearsal OPEN                                  |

No sandbox credential absence was converted into a failure of isolated logic or
a pass of live integration. Production mutation is not an acceptable way to
close any gate.

## Launch blockers and W28 handoff

Launch blockers, in order:

1. **H1:** no runnable integrated auth-to-download/job composition; readiness is
   not composition-aware.
2. **H2:** no coherent atomic Trial first-success activation/expiry transition.
3. **H3:** no owner-approved permanent production origin/RP ID and conflicting
   billing/shared Problem Details namespaces; no public passkey enrolment.
4. **H4:** audit immutability conflicts with actor FK deletion, blocking audited
   revocation, cleanup, organisation deletion, and account deletion.
5. Required durable auth transactions and PostgreSQL concurrency/migration/role
   evidence remain external gates; they must not be bypassed to close H1.
6. Paddle/Keygen sandbox, signed release staging, durable email/job recovery,
   deployment, and legal/provider rehearsals remain launch gates.

W28 should implement only the H1 composition/bootstrap and the accepted fixes
through the owning seams, then add the tests named under each finding. H2 must
be resolved at the W05/W17 durable boundary, H3 only after owner origin
approval, H4 through an immutable PostgreSQL actor-retention design, M1 at the
licensing HTTP boundary, and M2 through reviewed forward migration/index
evidence. W27 made no implementation fix.

Handoff summary:

- candidate: `6570e80a1aa471feca71cd2551d391c11934be38`;
- report path: `PXEase-Website/docs/reviews/W27-CONTRACTS-COMMERCE.md`;
- coverage: auth/principal, organisations, catalogue/checkout/Paddle,
  entitlement, Keygen/licensing/devices, releases/downloads, email,
  scheduler/outbox/reconciliation, schema/migrations, cache/RSC/browser,
  native disabled state, SCA/secrets/version drift;
- verified findings: 0 critical, 4 high, 2 medium, 0 low;
- report ready for common A1 assembly: **yes, as immutable blocking evidence**;
- candidate ready for A1/launch: **no; A1 remains unset**.

## Ownership and naming check

The report uses canonical product/app name `IPXEase`. Intentional old-name
matches are limited to immutable filesystem/project paths and the explicitly
approved `https://pxease.com/problems/*` infrastructure namespace or exact
origin evidence in H3. The lowercase branch prefix is coordination metadata,
not shipped product material. Candidate cross-owner source was not edited.

Exact owned-scope command:

```text
rg -n -i --pcre2 '(?<!i)pxease|codex' docs/reviews/W27-CONTRACTS-COMMERCE.md
```

Result: exit 0 with ten traceability-only lines: the command and result
literals, two immutable project/report paths, one coordination branch, and five
approved exception or exact H3 origin-evidence references. No product-brand or
shipped `Codex` occurrence remains in W27-owned content.
