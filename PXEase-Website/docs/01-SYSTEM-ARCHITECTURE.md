# System architecture

## Architecture decision

Use a single **Next.js 16.3.3 App Router** application with React Server Components and narrowly scoped client islands.

The public website can be statically generated or cached aggressively. Authenticated routes, security-sensitive actions, and webhook handlers run dynamically on the Node.js runtime. This is a better fit than a static-only framework now that the scope includes account identity, licences, devices, organisations, billing, and a future native OAuth client. It also removes the need for a separate backend project before the native app exists.

AdonisJS is intentionally out of scope because the browser-hosted application was removed from the product scope. Reintroducing it would create two server frameworks and duplicate identity, data, and operational work.

## Context diagram

```mermaid
flowchart LR
    Visitor[Public visitor] --> Web[PXEase Next.js website]
    Customer[Authenticated customer] --> Web
    Native[Future PXEase native app] --> OAuth[OAuth 2.1 / OIDC + PKCE boundary]
    OAuth --> Web

    Web --> Auth[Better Auth]
    Web --> DB[(Neon PostgreSQL 18)]
    Web --> Paddle[Paddle Billing]
    Web --> Keygen[Keygen licensing]
    Web --> Email[Resend]
    Web --> Artifacts[Signed artifact storage/CDN]
    Web --> Obs[Sentry + privacy-preserving analytics]

    Paddle -- verified webhooks --> Web
    Keygen -- verified webhooks --> Web
    Native --> Keygen
    Native --> Artifacts
```

## Authority map

| Domain                                                  | System of record                                       | Website responsibility                                            |
| ------------------------------------------------------- | ------------------------------------------------------ | ----------------------------------------------------------------- |
| User identity and sessions                              | Better Auth + PostgreSQL                               | authenticate, recover, step up, authorise                         |
| Organisations and membership                            | Better Auth organisation plugin + PostgreSQL           | roles, invitations, active organisation                           |
| Products, prices, transactions, subscriptions           | Paddle                                                 | render previews; receive and project verified events              |
| Entitlement projection                                  | PostgreSQL                                             | join customer, purchase, plan, and licence state for UI/audit     |
| Licence keys, policy, machines, signed licence material | Keygen                                                 | provision through server-only adapter; show authorised projection |
| Native release artifacts                                | signed/notarised release pipeline + object storage/CDN | publish a verified manifest and short-lived customer links        |
| Public product claims                                   | typed claims ledger backed by native evidence          | publish only accepted `verified` entries                          |

No browser redirect, client form field, or local database row can overrule Paddle payment truth or Keygen licence truth.

## Runtime zones

### Public marketing zone

- Routes are pre-rendered or cached when the security-header strategy permits.
- Content comes from typed local content and reviewed MDX release notes.
- No session-specific payload is serialised into marketing pages.
- GSAP is dynamically imported only by the signature narrative.
- Third-party analytics and error reporting are deferred and disabled on sensitive routes.

### Authentication zone

- Dynamic, `no-store`, enumeration-resistant responses.
- Better Auth route handler is the only generic auth endpoint.
- Passkey, password, email verification, TOTP, recovery-code, and reset flows have explicit rate limits.
- Forms remain usable without decorative client JavaScript where practical.

### Account zone

- Dynamic, authenticated, `Cache-Control: private, no-store`.
- Authoritative authentication and object-level authorisation occur inside every loader, route handler, and Server Action.
- Full licence-key reveal, key rotation, device deactivation, email change, MFA changes, and billing transitions require a fresh step-up session.
- Client components receive minimum display DTOs, never raw database/vendor objects.

### Integration zone

- `/api/webhooks/paddle` and `/api/webhooks/keygen` read raw bodies, verify signatures before parsing trusted fields, persist unique events, and acknowledge quickly.
- Public native endpoints use OAuth access tokens, narrow scopes, explicit audience, and object-level authorisation.
- Server-only adapters contain vendor tokens; modules import `server-only`.
- Webhook and fulfilment work is idempotent, retryable, observable, and reconcilable.

## Proposed repository shape

```text
PXEase-Website/
├── src/
│   ├── app/
│   │   ├── (marketing)/
│   │   ├── (auth)/
│   │   ├── account/
│   │   ├── api/
│   │   ├── global-error.tsx
│   │   ├── layout.tsx
│   │   ├── not-found.tsx
│   │   └── globals.css
│   ├── components/
│   │   ├── account/
│   │   ├── auth/
│   │   ├── brand/
│   │   ├── marketing/
│   │   ├── motion/
│   │   └── ui/
│   ├── content/
│   ├── contracts/
│   ├── db/
│   ├── features/
│   │   ├── auth/
│   │   ├── billing/
│   │   ├── email/
│   │   ├── licensing/
│   │   ├── organisations/
│   │   ├── releases/
│   │   └── support/
│   └── lib/
│       ├── observability/
│       ├── security/
│       └── validation/
├── content/
├── drizzle/
├── emails/
├── public/
├── tests/
│   ├── contract/
│   ├── e2e/
│   ├── integration/
│   ├── security/
│   ├── unit/
│   └── visual/
└── scripts/
```

The foundation task creates this runtime shape. Planning documents and workstream prompts already in this folder remain in place.

## Route groups and rendering

| Route family                                                              | Rendering/cache                           | Authentication                                |
| ------------------------------------------------------------------------- | ----------------------------------------- | --------------------------------------------- |
| `/`, `/product`, `/workflow`, `/pricing`, `/business`, `/security`        | static/cacheable                          | optional session-aware CTA fetched separately |
| `/download`, `/release-notes/*`, `/support/*`, legal                      | static with release-manifest revalidation | optional                                      |
| `/login`, `/register`, `/forgot-password`, `/verify-email`, `/two-factor` | dynamic, no-store                         | auth flow                                     |
| `/account/*`                                                              | dynamic, private no-store                 | required plus per-object authorisation        |
| `/api/auth/*`                                                             | dynamic                                   | Better Auth                                   |
| `/api/webhooks/*`                                                         | dynamic raw request                       | vendor signature, no browser session          |
| `/api/native/v1/*`                                                        | dynamic                                   | OAuth access token and scope                  |
| `/api/internal/jobs/*`                                                    | dynamic                                   | signed scheduler request plus service auth    |

Do not use Proxy/middleware as the authorisation boundary. It may redirect obvious unauthenticated navigation and attach security headers, but every data access and mutation must verify identity, role, ownership, state, and fresh-auth requirements again.

## Rendering and cache contract

- Default to Server Components.
- Add `'use client'` at the smallest interaction boundary.
- Never keep request/user data in mutable module scope.
- Fetch independent server data in parallel and stream bounded regions through Suspense where it improves perceived speed.
- Account queries return purpose-built DTOs and minimal serialised fields.
- Licence keys and tokens are never included in RSC payloads until an authorised reveal response; that response is no-store and never prefetched.
- Marketing content may use Next Cache Components only after explicit cache keys and invalidation are documented.
- Price display comes from Paddle price preview data or a reviewed cached projection; do not calculate tax or localisation in the browser.

## Security-header strategy decision

Nonce-based CSP in Next.js requires dynamic rendering. Implement the decision in two stages:

1. Start with a strict report-only policy, first-party scripts/fonts, no tag manager, and separate route matchers.
2. Enforce nonce-based CSP for auth/account routes. For static marketing pages, validate Next.js Subresource Integrity support in the chosen bundler before choosing SRI; if it is not production-ready, accept dynamic rendering for those pages rather than weakening `script-src` without a documented security review.

Never add broad third-party script domains merely to satisfy a widget. Paddle checkout is isolated to the pricing/checkout path and its required origins are documented exactly.

## Native app identity boundary

The website is designed now so the later macOS app can authenticate without sharing browser cookies or embedding a client secret:

- Better Auth OAuth Provider exposes OAuth 2.1/OIDC authorization-code flow.
- The native app is a registered **public native client** with exact redirect URIs and S256 PKCE.
- Login opens an external system authentication session; credentials are never collected inside an embedded web view.
- Access tokens are short-lived, audience/scope limited, and sent as `Authorization: Bearer` only.
- Refresh material is rotation-aware and stored in the macOS Keychain.
- Native APIs authorise the current user/organisation and requested licence/device independently of the token’s existence.
- Device Authorization is reserved for constrained/headless use, not the default Mac UX.

This contract is specified now but implemented only when the native app integration work is authorised.

## Dependency injection and vendor isolation

Every external service sits behind a typed server-side interface:

- `BillingGateway` for Paddle;
- `LicensingGateway` for Keygen;
- `ArtifactStore` for object storage;
- `EmailGateway` for Resend;
- `Clock`, `IdGenerator`, and `AuditSink` for deterministic tests.

Production and fake adapters implement the same contracts. UI components consume application DTOs, not vendor SDK types. This allows local implementation and tests to progress without credentials and makes vendor replacement possible without rewriting routes.

## Docker decision

Do not add Docker to normal development or production:

- Vercel, Neon branches, Paddle/Keygen sandboxes, and local fakes already isolate the relevant systems.
- A container would not accurately emulate Vercel runtime behaviour and would add a second environment to maintain.
- The existing machine does not currently have Docker installed.

Use a disposable container only if a later test demonstrably needs a local service that cannot be represented by a Neon branch or test double. That exception requires a small scoped compose file, pinned images, health checks, and no production secrets.

## Architectural invariants

1. A successful checkout redirect never grants access.
2. Every mutation authenticates and authorises inside the mutation.
3. Full keys, vendor tokens, signing keys, and raw payment details never enter public/client bundles.
4. Every external event is verified, unique, idempotent, ordered by vendor occurrence where required, and replayable.
5. Existing legitimate customers retain a bounded, documented grace path during vendor outages; new privilege elevation fails closed.
6. No current native feature is inferred from a mock-up or old screenshot.
7. No implementation work may silently edit files owned by another parallel packet.
