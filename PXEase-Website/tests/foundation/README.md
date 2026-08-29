# IPXEase test, CI, and preview harness

Status: `phase_b_complete_awaiting_C1`. Phase B was validated in a disposable
overlay rooted at exact F1 commit
`e9031ea1312fd70b9793f7593cedbed5b1b570b9`, including the accepted W05
producer at `2e668903593c6bfe299a196ed9bd445ef78bbd87`; the W06 implementation
branch remains rooted at planning baseline
`275b000c155a097966ef8503d9f633d9c84f308a`.

This subtree is credential-free and test-only. It does not implement a product
route, vendor adapter, database contract, or migration. Temporary W05 seam
doubles carry `integration-seam` comments and must be replaced with, or proven
assignable to, the canonical contracts at C1.

## Locked runtime and pending foundation seam

The owner-mandated W01 lock is Node.js 26.8.1, npm 12.0.2, Next.js 16.3.3,
React and React DOM 19.2.8, Tailwind CSS 4.3.3, TypeScript 7.0.2, oxlint
1.80.0, oxlint-tsgolint 7.0.2001, Better Auth and auth 1.7.2, and react-email
6.9.3, with server-only 0.0.1.
ESLint, eslint-config-next, typescript-eslint, and direct `@typescript-eslint/*`
packages are intentionally absent. W01 remains the only package/shared-config
writer. W01 froze this lock at `fdd2744acad4ef48983089aa6a5b0e9b795065c2`,
and W00 supplied combined F1
`e9031ea1312fd70b9793f7593cedbed5b1b570b9` for Phase B validation. The
official Node 26.8.1 distribution contains npm 11.19.0, so every dependency-
installing workflow bootstraps exact npm 12.0.2 without lifecycle scripts and
asserts the active version before `npm ci`.

W06 consumes the exact W01 entries Vitest/coverage-v8 4.1.11, Testing Library
React 16.3.3, jest-dom 7.0.1, jsdom 30.0.1, Playwright 1.62.1, axe Playwright
4.13.0, MSW 2.15.0, Lighthouse CI 0.15.1, markdownlint-cli2 0.23.2, cspell
10.1.1, CycloneDX npm 6.0.1, and Prettier 3.9.6. If any is absent from the
W01 F1 lock, that exact compatible entry is the integrator request; W06 does
not mutate package files.

The W06 configs are intentionally self-contained:

- `config/vitest.config.ts`: unit, integration, and contract projects;
- `config/vitest.coverage.config.ts`: the same projects with V8 coverage and
  85% global thresholds;
- `config/playwright.config.ts`: engine/device/theme/motion/contrast/no-JS
  projects and deterministic artifact paths;
- `config/lighthouserc.cjs`: three-run mobile lab budgets;
- `config/quality-budgets.json`: field objectives, lab targets, and bundle
  budgets from docs/09.

## F1 Phase B evidence

The credential-free F1 overlay passed clean install, formatting, Markdown,
spelling, exact Oxlint/tsgolint, TypeScript 7, production build, W01 foundation
tests, the W06 unit/integration/contract projects, three browser engines, the
complete responsive/motion/contrast/touch/no-JavaScript matrix, axe, Lighthouse
collection, links, secrets, SCA, deterministic SBOM generation, report
redaction, workflow policy, and actionlint. Deliberately bad Node and browser
fixtures were rejected.

The authoritative W05 producer's exact F1 repeat passed its shared unit command
(14 files, 23 tests) and regenerated a 58-table Drizzle schema without drift.
It adds forward migration `drizzle/0002_contract_reliability_hardening.sql`.
Its migration and synthetic-seed commands fail closed without the required
environment and disclose no connection details; the canonical synthetic
fixture, adversarial event, and seed exports are unchanged.
The combined TypeScript check remains integration-pending on W05 imports from
feature/security producer paths that are not present in F1.

The following remain explicit integration or approval gates:

- W06 whole-`src` 85% coverage remains red until producer tests exercise the
  integrated runtime; F1's package-level coverage command passes independently.
- Missing or changed visual baselines remain red until snapshots from a named
  integrated Linux CI candidate receive human review.
- Applying W05 migrations and synthetic seed to a real database remains
  pending an authorised credential-free disposable database; command guards,
  redaction, exports, fixtures, and migration invariants are green.
- Real Neon/Vercel lifecycle, protected preview, VoiceOver, and physical-device
  evidence remain pending authorised environments; fake Neon lifecycle coverage
  is green and performs no vendor writes.
- The route-budget consumer passes valid and deliberately invalid synthetic
  contracts; an actual per-route bundle report remains pending its producer.

## Commands available on P0

These do not require the npm dependency graph. All except actionlint use only
Node built-ins (plus Ruby Psych when available for an independent YAML parse):

```sh
node --test tests/foundation/node/*.test.mjs
node scripts/quality/check-links.mjs --path .
node scripts/quality/scan-secrets.mjs --path .
node scripts/quality/validate-workflows.mjs --path .github/workflows
node scripts/quality/run-actionlint.mjs
node scripts/quality/prove-node-gates-fail.mjs
```

`validate-workflows.mjs` uses Ruby Psych for a local syntax parse when Ruby is
available, then independently enforces pinned actions, explicit permissions,
timeouts, concurrency cancellation, safe checkout credentials, and
`pull_request_target` isolation. `run-actionlint.mjs` downloads actionlint
1.7.12 from its official release, verifies the platform archive against the
official SHA-256, runs it, and removes the temporary binary.

## Package-backed commands after F1

Run from the website repository root with the exact W01 lock:

```sh
npm ci
npm run format:check
npm run lint:markdown
npm run lint:spelling
npm run lint
npm run typecheck
npm run build
npm run security:sca
npm run security:secrets
npm run security:sbom
npx --no-install vitest --config tests/foundation/config/vitest.config.ts --project=unit --run
npx --no-install vitest --config tests/foundation/config/vitest.config.ts --project=integration --run
npx --no-install vitest --config tests/foundation/config/vitest.config.ts --project=contract --run
npx --no-install vitest --config tests/foundation/config/vitest.coverage.config.ts --run
npx --no-install playwright install chromium firefox webkit
npm run test:e2e
npm run test:axe
npm run test:lighthouse
node scripts/quality/run-sca.mjs --path . --output /tmp/ipxease-quality/security/npm-audit.json
npx --no-install cyclonedx-npm --output-file /tmp/ipxease-quality/security/sbom.cdx.json --output-format JSON --output-reproducible --spec-version 1.6 --validate
node scripts/quality/verify-sbom.mjs --sbom /tmp/ipxease-quality/security/sbom.cdx.json
node scripts/quality/prove-browser-gates-fail.mjs
```

W01 also exposes `test:unit`, `test:integration`, `test:contract`, and
`test:coverage`; W06 keeps the explicit config commands above until the
integrator binds those shared scripts to the W06 project configs after I1.
W01's working manifest already binds `test:axe` to
`tests/foundation/playwright/accessibility.spec.ts`; that binding must remain in
the committed F1 lock.

Use `/tmp/ipxease-quality` or set `IPXEASE_TEST_REPORT_DIR`. Generated reports do
not belong in Git. W01/W00 must add the agreed ignore if their final report
path differs.

## Playwright coverage

Configured projects cover:

- Chromium, Firefox, and WebKit desktop;
- Chromium and WebKit touch/no-hover mobile;
- Chromium tablet;
- light and dark colour schemes;
- reduced motion;
- forced colours and increased contrast;
- JavaScript-disabled fallback;
- a dedicated Chromium project that runs all eleven docs/09 viewport sizes,
  200/400% reflow equivalents, and text-only zoom.

The default server is the synthetic fixture in `fixtures/site/server.mjs`. It
proves harness and browser installation only. For an already-running integrated
candidate:

```sh
PLAYWRIGHT_BASE_URL=https://protected-preview.example.invalid \
  npx --no-install playwright test \
  --config tests/foundation/config/playwright.config.ts \
  --project=chromium-desktop-light
```

Never point this at production or a preview containing real customer data.
Visual snapshots are accepted only when generated from a named integrated
commit and reviewed; missing or changed snapshots fail rather than auto-update.

## Accessibility and manual evidence

Axe blocks every violation in the selected WCAG 2.0/2.2 A/AA tags but is not a
WCAG conformance claim.
Complete the templates under `manual/` for keyboard, VoiceOver, browser zoom,
forced colours, motion, and real hardware. Emulation does not satisfy the
real-device gate. Evidence must use synthetic accounts and masked licence
material.

## Lighthouse and performance evidence

The CI profile runs three equivalent mobile navigations. Lighthouse values are
lab diagnostics, not CrUX p75 or first-party RUM. Keep field and lab evidence
separate. Marketing LCP is capped at 1.8 seconds, account LCP at 2.2 seconds,
CLS at 0.05, and TBT at 150 milliseconds. INP remains a field/interaction-trace
gate; TBT is not relabelled as INP.
The credential-free fixture deliberately emits `noindex`, so its SEO score is
diagnostic. SEO becomes blocking whenever `LHCI_BASE_URL` selects an integrated
candidate.

To audit account routes, set `LHCI_ROUTE_CLASS=account` and provide comma-
separated `LHCI_ROUTES`. To use a running candidate, set `LHCI_BASE_URL`.

## Neon preview lifecycle

`.github/workflows/preview-database.yml` creates a root schema-only Neon branch
named `ipxease-preview-pr-N`, adds a small scale-to-zero compute, sets a seven-day
TTL, applies forward migrations, seeds synthetic data, and runs integration
tests. Schema-only branching is a Neon Beta and copies no source rows. The
cleanup workflow responds to PR closure, checks out only the trusted base SHA,
and soft-deletes only the exact managed, unprotected, non-default branch.

Required protected environment values:

- secret `NEON_API_KEY`, scoped to the disposable preview project;
- secret `NEON_PROJECT_ID`;
- secret `NEON_SCHEMA_SOURCE_BRANCH_ID`;
- variable `NEON_DATABASE_NAME`;
- variable `NEON_ROLE_NAME`.

The API key exists only in the trusted lifecycle step. Provisioning, metadata
redaction, and metadata retention finish before any pull-request dependency or
script executes. Pull-request code sees only isolated branch connection strings.
Connection strings are masked, passed through `GITHUB_ENV`, never emitted as
outputs/artifacts, and rejected by the report-redaction gate. Fork and Dependabot
PRs receive no preview credentials.

W05 has frozen package scripts named `db:migrate` and `db:seed:synthetic` and
the seed fails closed unless `IPXEASE_DATA_CLASSIFICATION=synthetic-only`.
W01's F1 manifest exposes those shared entries. W05's accepted producer
implements `runMigrationCommand`, `runSyntheticSeedCommand`, and
`seedSyntheticDatabase`; W06 validated their fail-closed guards and canonical
synthetic exports without a vendor or database write. Applying them remains a
disposable-preview integration gate.
Vercel preview environment injection is also pending a project-scoped,
owner-authorised integration; this packet does not mutate Vercel.

## CI policy

| Workflow                       | Trigger                                 | Secrets           | Retention                     |
| ------------------------------ | --------------------------------------- | ----------------- | ----------------------------- |
| `ci-fast.yml`                  | PR, main push, manual                   | none              | 7 days; supply chain 14       |
| `ci-full.yml`                  | reusable/manual                         | none              | 14 days; visual/Lighthouse 30 |
| `ci-release.yml`               | manual main only, protected environment | none required     | 90 days                       |
| `preview-database.yml`         | internal PR open/update                 | preview Neon only | 7 days                        |
| `preview-database-cleanup.yml` | trusted PR-close context                | preview Neon only | 7 days                        |

All actions are pinned to immutable commits, checkout credentials do not
persist, top-level permissions are read-only, jobs have timeouts, and concurrent
superseded runs cancel. Text reports are scanned after failures as well as
successes, and artifact upload is skipped unless that redaction check succeeds.
CI disables trace/video capture, and the redaction gate rejects diagnostic
archives if one is introduced; local-only traces are never retained by these
workflows.
Production deployment, vendor writes, and branch-protection changes are outside
these workflows.

## Flake policy

The default retry count is zero. `PW_INFRA_RETRIES=1` may be used once only to
diagnose a documented browser/runner infrastructure incident. The original
failure remains in the report, the incident gets an owner, and repeated product
failures stay red. Tests are never silently quarantined, conditionally skipped,
or retried into a green release.

## Instructions for Wave 2 workers

1. Put unit/integration/contract tests in the configured canonical test folders
   or use the matching `*.unit.test.*`, `*.integration.test.*`, and
   `*.contract.test.*` suffixes inside your owned source subtree.
2. Use the deterministic `Clock`, `IdGenerator`, and event-delivery helpers;
   never read wall time or generate random IDs in assertions.
3. Add route journeys to your owned test path and run the relevant Vitest
   project plus Chromium smoke before handoff.
4. Record Firefox/WebKit, visual, axe, Lighthouse, sandbox, and real-device work
   as pending until the named integrated baseline is available.
5. Emit evidence matching `reports/schemas/quality-evidence.schema.json` and run
   `verify-report-redaction.mjs` before attaching it.

## Instructions for W21–W28

- Run all three engines plus `chromium-viewport-matrix` against the exact I1/RC1
  preview.
- Use the manual templates and finding schema without changing severity or
  evidence from another audit.
- Use `route-bundle-report.schema.json` for W01's route report and
  `verify-route-budgets.mjs` for resource budgets.
- Run Lighthouse three times under recorded conditions and report median/range;
  do not compare a single lab run directly with field p75.
- Re-run every affected scope after a material fix and bind the new evidence to
  the new commit.
