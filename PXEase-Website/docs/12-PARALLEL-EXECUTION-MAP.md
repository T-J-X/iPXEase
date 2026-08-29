# Parallel execution map

## Goal

Maximise useful concurrency without creating conflicting branches, inconsistent contracts, or false integrated evidence. All W00–W28 chats start from `P0`; one writer owns each path, and merge/test gates converge the parallel work. The exact import/fixture protocol is in [Parallel-start and seam contracts](15-PARALLEL-START-AND-SEAM-CONTRACTS.md).

## Branch/worktree convention

- Each worker starts from the reviewed `P0` planning baseline in a separate Codex worktree.
- Branch name: `codex/website-wNN-short-name`.
- Begin Phase A immediately against the seam contract, even when producer code is not merged.
- Do not merge or rebase another worker’s branch inside a packet.
- Worker commits are narrow and include their packet ID.
- W00 supplies accepted Phase B baselines; the integrator reviews and merges in the order shown.

## Waves

### Wave 0: coordination and foundation (1 implementation writer)

| Packet | Purpose                                                           | Dependencies |
| ------ | ----------------------------------------------------------------- | ------------ |
| W00    | programme coordinator/integrator tracking; no feature edits       | plan pack    |
| W01    | scaffold, exact dependencies, shared config, baseline app/test/CI | plan pack    |

W01 is the first merge gate, not a start gate. W02–W28 perform their allowed Phase A work while W01 creates `F1`.

### Wave 1: contracts (6 parallel writers)

| Packet | Exclusive ownership                                                                | Output                                                            |
| ------ | ---------------------------------------------------------------------------------- | ----------------------------------------------------------------- |
| W02    | `public/brand/**`, `src/components/brand/**`, brand decision record                | mark/wordmark/topology assets and brand rules                     |
| W03    | `src/content/**`, `content/**`                                                     | typed claims, pricing, routes, FAQ, media/release content schemas |
| W04    | `src/styles/**`, `src/components/ui/**`, component-catalog route                   | tokens, layout/forms/status primitives                            |
| W05    | `src/contracts/**`, `src/db/**`, `drizzle/**`                                      | frozen app/vendor contracts, schema, migrations, fixtures         |
| W06    | `tests/foundation/**`, test config, `.github/**`, quality scripts not owned by W01 | test harness, CI matrices, preview DB workflow                    |
| W07    | `src/lib/security/**`, auth/security ADR/config schema only                        | security headers, permission/fresh-auth/rate-limit contracts      |

W02–W07 start with W01. Merge order after `F1`: W02 → W03 → W04 → W05 → W07 → W06, resolving only through the integrator. Run the full baseline and record `C1`.

### Wave 2: product implementation (14 parallel writers)

| Packet | Exclusive ownership                                                                                                                                            | Dependencies  |
| ------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------- |
| W08    | home route and `components/marketing/home/**`                                                                                                                  | W02–W07       |
| W09    | product/workflow routes and components                                                                                                                         | W02–W07       |
| W10    | pricing/business routes and components                                                                                                                         | W02–W07       |
| W11    | `components/motion/**` and motion tests                                                                                                                        | W02, W04      |
| W12    | auth route UI and `components/auth/**`                                                                                                                         | W04, W07      |
| W13    | `features/auth/**`, Better Auth route/config/actions                                                                                                           | W05, W07      |
| W14    | individual account route UI, including `/account/downloads`, and `components/account/**` except organisations                                                  | W04, W05, W07 |
| W15    | `features/organisations/**` and organisation account subtree                                                                                                   | W05, W07      |
| W16    | `features/billing/**`, Paddle webhook/checkout API paths                                                                                                       | W05, W07      |
| W17    | `features/licensing/**`, Keygen webhook/licence API paths                                                                                                      | W05, W07      |
| W18    | `features/releases/**`, public `/download` and `/release-notes/**`, release/artifact APIs and adapter; no account-route UI                                     | W03, W05, W07 |
| W19    | `features/email/**`, `emails/**`                                                                                                                               | W03, W05, W07 |
| W20    | `lib/observability/**`, health/jobs APIs, shared error-state components, root `not-found.tsx`/`global-error.tsx`; no route-local files owned by another packet | W04–W07       |
| W21    | public `/security`, `/support/**`, `/legal/**`, trust/support/legal components, and `features/support/**`                                                      | W02–W07       |

Shared navigation/layout imports are left as declared integration hooks; Wave 2 workers do not edit root layout, global CSS, package files, or frozen contracts. W00/W28 wires hooks after merges.

Suggested merge order: W13, W15, W16, W17, W18, W19, W12, W14, W11, W08, W09, W10, W21, W20. Run integration after every risk cluster rather than waiting for all fourteen.

### Wave 3: read-only specialist audits (6 parallel reviewers)

Audit chats prepare methodology and matrices from `P0`. They execute findings only after all Wave 2 branches form a green `I1` candidate:

| Packet | Review role                                               | Only writable path                            |
| ------ | --------------------------------------------------------- | --------------------------------------------- |
| W22    | responsive, cross-browser, and visual-brand audit         | `docs/reviews/W22-RESPONSIVE-VISUAL.md`       |
| W23    | accessibility and assistive-technology audit              | `docs/reviews/W23-ACCESSIBILITY.md`           |
| W24    | web/API security and privacy audit                        | `docs/reviews/W24-SECURITY-PRIVACY.md`        |
| W25    | performance, reliability, and operational audit           | `docs/reviews/W25-PERFORMANCE-RELIABILITY.md` |
| W26    | SEO, content, claims, pricing, and legal-readiness audit  | `docs/reviews/W26-CONTENT-SEO.md`             |
| W27    | data, auth, Paddle, Keygen, event/contract coverage audit | `docs/reviews/W27-CONTRACTS-COMMERCE.md`      |

Reviewers do not edit implementation. Each finding includes file/line or symbol, category, severity, impact, evidence/reproduction, recommended fix, and confidence. No style nits without material user/product impact.

### Wave 4: remediation and launch candidate (1 writer)

| Packet | Purpose                                                                                         | Dependencies    |
| ------ | ----------------------------------------------------------------------------------------------- | --------------- |
| W28    | deduplicate/prioritise findings, apply fixes, run all repeated gates, prepare release candidate | W22–W27 reports |

W28 prepares its ledger from `P0` and becomes the only implementation writer during remediation after `A1`. If fixes are too large, it creates a new dependency wave with newly exclusive paths; it does not send six reviewers back to edit overlapping code.

## Maximum practical concurrency

- Parallel start: 29 chats, W00–W28.
- Phase A code/content writers: W01–W21, 21 disjoint writers.
- Concurrent audit preparation: W22–W27, 6 read-only reviewers.
- Coordination/remediation preparation: W00 and W28.
- Wave 1: 6 implementation chats.
- Wave 2: 14 implementation chats.
- Wave 3: 6 audit chats.

All 29 chats can make progress at once, but only named owners write implementation paths. Additional read-only researchers can work inside a packet and report to that owner.

## Frozen/shared files

After W01, only the integrator may edit:

- `package.json`, `package-lock.json`;
- Node/npm/version files;
- `next.config.*`, TypeScript, ESLint, Prettier, Tailwind/PostCSS config;
- root `src/app/layout.tsx` and `src/app/globals.css`;
- global navigation/route registry;
- CI workflow files after W06 merges;
- frozen `src/contracts/**` and database migrations after W05, except through a new explicit migration packet.

A worker that needs a shared change records an exact patch request in its handoff and continues with an adapter/fixture where possible.

## Work-packet contract

Every prompt includes:

- `id`, objective, mode, owner type;
- immediate Phase A work, canonical seams, and the named Phase B convergence gate;
- owned files and forbidden files;
- dependencies and baseline verification;
- product/security invariants;
- task-specific context and non-goals;
- required skills/tools/MCP mode;
- research/version policy;
- deliverables and required checks;
- integration notes and done criteria;
- unattended operating/stop rules;
- structured handoff.

## Unattended operating rules

Workers proceed through reasonable local decisions without waiting for stylistic confirmation. They stop only for:

- missing dependency/baseline or dirty/overlapping ownership that risks data loss;
- a product, price, legal, vendor, privacy, or trust-boundary choice outside the plan;
- production credentials/write approval or a paid commitment;
- destructive migration/deletion or secret exposure;
- contradictory native evidence that changes public truth;
- required test impossible without external hardware/account, after fakes and safe alternatives are exhausted.

When blocked, leave the branch safe, run all unaffected checks, and report one precise decision request with options/evidence.

## Handoff format

```text
Packet: WNN
Status: complete | blocked | partial
Baseline commit:
Branch/commit(s):
Files changed:
What was delivered:
Decisions made (within authority):
Skills/tools/MCPs used:
New skill/dependency audit (if any):
Commands/checks and exact results:
Security/privacy/claims evidence:
Known risks or follow-up:
Shared-file requests for integrator:
Merge order/notes:
```

## Integrator merge gate

Before accepting a packet:

- ownership respected and unrelated changes absent;
- dependencies/baseline correct;
- no package/shared config drift;
- required checks genuinely ran and outputs are credible;
- accessibility/security/performance/claims obligations addressed;
- code uses frozen contracts and fake adapters where credentials are absent;
- handoff is complete;
- integration tests still pass after merge.
