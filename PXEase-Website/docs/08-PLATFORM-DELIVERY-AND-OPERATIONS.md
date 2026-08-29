# Platform, delivery, and operations

## Recommended platform

| Capability               | Service                                                     | Reason                                                                                   |
| ------------------------ | ----------------------------------------------------------- | ---------------------------------------------------------------------------------------- |
| Next.js runtime/previews | Vercel                                                      | first-party Next support, isolated previews, managed secrets, observability integrations |
| PostgreSQL               | Neon                                                        | managed Postgres, pooled serverless connections, branch-per-preview workflow             |
| Billing/tax              | Paddle Billing                                              | merchant of record, subscriptions, invoices, tax/localised checkout                      |
| Licensing                | Keygen                                                      | policies, activations, entitlements, signatures/offline options                          |
| Binary storage/CDN       | S3-compatible object store such as Cloudflare R2            | immutable signed artifacts and short-lived links without coupling app hosting            |
| Transactional email      | Resend                                                      | API delivery plus React Email templates                                                  |
| Error monitoring         | Sentry                                                      | server/client errors with strict PII scrubbing                                           |
| Product analytics        | Vercel Web Analytics or another approved privacy-first tool | minimal conversion/quality events without session replay                                 |

Vendors remain behind interfaces. Final provider creation and paid commitments require the owner’s accounts/credentials.

## Domain plan

- `pxease.com`: canonical website and account under paths.
- `www.pxease.com`: permanent redirect to canonical.
- `downloads.pxease.com`: optional artifact CDN/custom domain.
- `status.pxease.com`: only if an independently hosted real status service is operated.

Keep login/account on the canonical host to preserve `__Host-` cookies and reduce cross-subdomain trust. Protect preview deployments from indexing and unauthorised access.

## Environments

| Environment | Data/vendors                                                    | Purpose                         |
| ----------- | --------------------------------------------------------------- | ------------------------------- |
| local       | fakes + optional sandbox APIs + developer Neon branch           | implementation/unit/integration |
| preview     | ephemeral Vercel + Neon branch, synthetic data, sandbox vendors | each pull request               |
| staging     | stable isolated database and Paddle/Keygen sandbox              | release rehearsal and E2E       |
| production  | isolated production projects/credentials                        | customers                       |

Never copy production personal data to local/preview. If realistic shape is required, generate or irreversibly anonymise under an approved process.

## Toolchain freeze

- Node.js 24.20.0 LTS (Krypton).
- npm 12.0.2 with committed `package-lock.json` and `packageManager` metadata.
- Exact direct dependency versions; automated update PRs only after CI/security review.
- TypeScript 6.0.3 is an explicit compatibility exception: TypeScript 7.0.2 was newest on the research date, but TypeScript-ESLint 8.68.0 declares `<6.1.0`.
- No `--force`, `--legacy-peer-deps`, unpinned Git URLs, arbitrary postinstall downloads, or prerelease channels.
- Record the source/date/evidence for every compatibility exception.

The complete dependency table is in [Skills, tools, MCPs, and dependencies](11-SKILLS-TOOLS-MCPS-AND-DEPENDENCIES.md).

## CI pipeline

### Fast pull-request gates

1. dependency lock integrity and Node/npm version;
2. format, Markdown lint, spelling, forbidden terms/secrets;
3. ESLint and TypeScript;
4. unit and contract tests;
5. Drizzle migration/schema validation on an ephemeral Neon branch;
6. production build and route/bundle report;
7. targeted Playwright smoke in Chromium;
8. secret scan, SCA/license audit, and SBOM generation.

### Full merge/release gates

- all fast gates;
- Playwright Chromium, Firefox, WebKit;
- visual regression at representative widths/themes/motion modes;
- axe automation plus manual keyboard/VoiceOver evidence for changed flows;
- Lighthouse CI on public/auth/account samples with budgets;
- Paddle and Keygen sandbox fixtures including duplicate/out-of-order/retry cases;
- object-authorisation/security suite;
- email snapshot/link/accessibility tests;
- release artifact manifest/signature/download tests;
- dependency provenance and production configuration checks.

## Deployment

- Pull requests create protected preview deployment and isolated Neon branch.
- Main branch deploys staging automatically after merge gates.
- Production promotion is an explicit approved action from a known staging artifact/commit; do not rebuild different bits during promotion if the platform can preserve them.
- Database migration runs as a separately visible pre-deploy job with advisory locking and timeout.
- Backwards-compatible schema changes precede code that needs them; destructive cleanup occurs in a later release.
- Use feature flags or release-state data for checkout, trial, native OAuth, and downloads. Flags fail closed and have owners/expiry dates.

## Rollback

- Keep the last known-good deployment immediately promotable.
- Prefer roll-forward database repair over unsafe down migrations.
- Checkout/licence issuance can be disabled independently from account read access.
- Release manifest can move to `paused`/`recalled` without deleting evidence.
- Secrets can be rotated without source changes.
- Incident runbooks define how to stop new purchases, pause fulfilment, revoke compromised credentials, and preserve audit evidence.

## Observability

### Signals

- request latency/error by route class;
- auth failure/rate-limit/recovery anomalies without recording credentials;
- webhook receipt age, verification failures, pending/dead-letter jobs;
- entitlement/licence reconciliation drift;
- checkout start/completion and provisioning latency using opaque IDs;
- email delivery failures;
- download success/range errors and manifest mismatch;
- Core Web Vitals by public route/device class;
- deployment, migration, and release-state changes.

### Correlation

Every request receives a safe request ID. Vendor events, jobs, audits, and support-visible errors carry correlation IDs. Never use a full key, email, session token, or payment identifier as a metric label.

### Alerting

Define symptom-based alerts with owner and runbook:

- webhook backlog age/size;
- sustained authentication or API error rate;
- licence provisioning beyond service threshold;
- failed production migration;
- release artifact/hash unavailability;
- CSP violation spike after enforcement;
- secrets/dependency critical finding.

## Scheduled work

Use Vercel Cron or an equivalent signed scheduler only to invoke an authenticated drain/reconciliation endpoint. PostgreSQL outbox rows are durable authority. Jobs use leases, bounded batches, timeouts, jittered retries, and idempotent vendor calls. A schedule trigger is not proof that a job completed.

## Email operations

- Dedicated sending domain/subdomain with SPF, DKIM, DMARC and monitored reports.
- Separate transactional and optional marketing consent/streams.
- Verification/reset/security messages have short-lived links and no sensitive account detail.
- Unsubscribe applies to marketing, not essential security/transaction notices; preferences explain the difference.
- Local/preview captures email to a safe inbox/fake adapter rather than sending to arbitrary addresses.

## Supply-chain controls

- Skills installed project-locally are locked by source/content hash in `../../skills-lock.json`.
- New skills/packages use official-first sources, explicit licence, maintenance/risk review, and no opaque install scripts.
- Dependabot/Renovate update PRs run the full relevant gates; no automatic production merge.
- Generate CycloneDX/SPDX SBOM and preserve build provenance for releases.
- Scan commits and built output for secrets and source-map leakage.
- Vendor MCP write tools use sandbox/read-only/non-destructive scopes by default and never run unattended against production.

## Docker decision

Docker is not part of the baseline. Managed branch databases and platform previews provide more accurate isolation. Introducing Docker requires an ADR showing a concrete test/runtime need, exact pinned images, resource limits, health checks, secret handling, and parity limitations.

## Operational readiness gate

- owners and support paths exist for every vendor;
- production/staging separation is verified;
- backups and a restore drill are evidenced;
- purchase/fulfilment/download disable switches are tested;
- at least one rollback rehearsal succeeds;
- privacy retention/deletion jobs and audit access are tested;
- runbooks exist for account takeover, webhook compromise, vendor outage, signing-key incident, bad release, and data exposure.
