# Roadmap and decisions

## Delivery strategy

Build contracts before screens, then run independent implementation lanes, independent read-only audits, and one remediation owner. This prevents parallel tasks from improvising the same shared files.

## Phase 0: owner/vendor/legal readiness

Deliverables:

- domain and product support address decisions;
- font licensing decision or approved open-source fallback;
- Paddle, Keygen, Neon, Vercel, Resend, object storage, and Sentry account/environment ownership;
- production/staging secret custodians and billing limits;
- approved pricing/entitlement definitions;
- draft legal/privacy/refund/EULA review path;
- initial verified claims/evidence set from the native repository;
- explicit release state (`prelaunch` until a real candidate exists).

This phase does not block local fake-adapter work, but it blocks live checkout, licences, email, downloads, and production deployment.

## Phase 1: foundation and frozen contracts

1. Scaffold Next.js from the current locked stack.
2. Establish lint/type/test/build/security/Markdown/CI gates.
3. Land brand assets/tokens, typed content/claims/media schemas, shared UI primitives.
4. Land database schema/migrations and service interfaces/fakes.
5. Land auth/security configuration baseline and route protection helpers.
6. Tag/record an accepted contract baseline for parallel implementation.

Exit: all downstream tasks can work from stable paths/types without editing package/config/shared contracts.

## Phase 2: public product experience

- home and marketing shell;
- product/workflow pages;
- pricing/business pages;
- Boot Signal narrative with reduced-motion fallback;
- security/support/legal/release/download public states;
- metadata, sitemap, robots, structured data and social media assets;
- custom 404 and public error states.

Exit: the public site is truthful, responsive, fast, accessible, and useful in `prelaunch` mode without auth/vendors.

## Phase 3: identity and account

- registration, verification, passkeys, password fallback, TOTP/recovery;
- login, reset, session management, fresh-auth gates;
- account shell, profile, masked licence, device and download projections;
- organisation/member/role/invitation UX;
- security notifications and customer-visible safe audit context.

Exit: multi-user/multi-org auth and object-authorisation tests pass against synthetic data.

## Phase 4: commerce, licensing, release fulfilment

- Paddle catalogue/price preview/checkout/customer portal/webhook projection;
- Keygen policies, licence provisioning, activation projection and signed/offline design;
- outbox workers, retries, reconciliation, dashboards/runbooks;
- release manifest, signed object URLs, recall/pause, download account UX;
- email lifecycle and legal copy integration;
- end-to-end sandbox purchase → licence → account → download.

Exit: no browser redirect grants entitlement; duplicate/out-of-order/refund/chargeback/outage tests converge safely.

## Phase 5: native contract readiness

This website project may define and test, but not silently ship, the native integration:

- OAuth 2.1/OIDC public native client with S256 PKCE;
- scoped native API and problem details;
- Keychain storage/rotation contract;
- licence activation/lease/offline grace contract;
- release/update/download contract with the existing native pipeline.

Exit requires a separate native-app implementation/review task.

## Phase 6: audit, remediation, launch

Run the eight-pass audit sequence in [Quality, responsive, and launch gates](09-QUALITY-RESPONSIVE-AND-LAUNCH-GATES.md), including real devices and a clean release candidate. Launch progressively:

1. protected internal preview;
2. owner/content/security acceptance;
3. public prelaunch pages;
4. private trial with sandbox then controlled live catalogue;
5. public trial after fulfilment/support evidence;
6. paid offers after monitoring and rollback rehearsal.

## Architecture decision log

| ID      | Decision                                     | Status/rationale                                                                              |
| ------- | -------------------------------------------- | --------------------------------------------------------------------------------------------- |
| ADR-W01 | One Next.js app, no Adonis/browser app       | accepted; current scope is marketing + secure account only                                    |
| ADR-W02 | Next.js 16.3.3 App Router                    | accepted; hybrid static/dynamic and first-party hosting path                                  |
| ADR-W03 | Node 24 LTS + npm lock                       | accepted; stable production runtime over local Node 26 current                                |
| ADR-W04 | TypeScript 6.0.3 instead of 7.0.2            | accepted compatibility exception; TypeScript-ESLint declares `<6.1.0`                         |
| ADR-W05 | Bespoke Tailwind/CSS system, no template kit | accepted; unique visual requirement and lower UI lock-in                                      |
| ADR-W06 | GSAP for one narrative, CSS elsewhere        | accepted; controlled bundle/motion surface                                                    |
| ADR-W07 | React ViewTransition Canary excluded         | accepted; optional browser progressive enhancement only                                       |
| ADR-W08 | Better Auth + passkey/TOTP/organisations     | accepted subject to integration spike and threat-model verification                           |
| ADR-W09 | Native auth later via OAuth/OIDC code + PKCE | accepted design contract; deferred implementation                                             |
| ADR-W10 | Neon Postgres + Drizzle                      | accepted; branchable managed data and explicit SQL model                                      |
| ADR-W11 | Paddle merchant of record                    | accepted recommendation; live account/catalogue approval required                             |
| ADR-W12 | Keygen licensing authority                   | provisional accepted recommendation; contract/price/security spike required before commitment |
| ADR-W13 | No home-grown licence crypto                 | accepted invariant                                                                            |
| ADR-W14 | £99 / £15 or £150 / £749 pricing             | owner-authorised recommendation; catalogue/legal validation remains                           |
| ADR-W15 | No Docker baseline                           | accepted; managed preview architecture is closer to production                                |
| ADR-W16 | Local typed content, no CMS launch           | accepted; claims need source review and low attack surface                                    |
| ADR-W17 | CSP security over static-at-all-costs        | accepted; validate SRI or render nonce routes dynamically                                     |
| ADR-W18 | One file owner per execution wave            | accepted; maximises safe parallel work                                                        |

## Critical decisions before public payment

- Keygen hosted versus self-hosted and its commercial/data terms.
- Exact entitlement mapping for current major version and update coverage.
- Offline grace periods and business air-gapped workflow.
- Tax-inclusive catalogue settings and legal/refund language.
- Whether stable updater artifacts are public or authorised while retaining secure signed updates.
- Support response commitments and business procurement process.
- Approved font licences and final wordmark/icon treatment.
- Native release evidence that unlocks each public claim.

## Definition of complete

- All plan routes and required states exist or are explicitly deferred behind release state.
- All direct dependencies match the verified lock or a documented newer same-day correction.
- All work packets and audit findings are integrated with no ownership conflict.
- Required automated and real-device/manual evidence is attached.
- No launch blockers remain.
- Checkout/licensing/download can be paused independently.
- Production rollback, restore, secret rotation, and reconciliation have been rehearsed.
- The owner approves visual distinctiveness, copy, prices, and release truth on the final candidate.
