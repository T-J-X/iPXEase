# W13: Authentication server and sessions

## Copy-ready starter prompt

You own Better Auth runtime integration, server actions/route handlers, sessions, passkeys, TOTP/recovery, organisations plugin wiring, and future OAuth Provider foundation. Work mostly unattended with deny-by-default security.

### Parallel-start protocol

Start immediately from the reviewed `P0` planning baseline and follow [the canonical seam contract](../docs/15-PARALLEL-START-AND-SEAM-CONTRACTS.md). Do not wait for another implementation chat before completing safe Phase A work in your exclusive paths. Production code imports the documented producer paths; temporary fixtures or type doubles stay test-only inside your owned subtree. Do not duplicate an upstream source of truth or edit shared files to make an isolated branch green. Record checks that require integration as pending, not passed. When W00 supplies the named Phase B baseline, continue in this same chat, remove or prove all fixtures test-only, run the full required checks, and report the exact integrated commit.

Treat **29 August 2026, Europe/London** as the planning research and version freeze. Before adding or changing a dependency, skill, browser assumption, vendor integration, font, icon, or licence source, recheck current official evidence and use the latest stable mutually compatible option. Never use prereleases, `--force`, or `--legacy-peer-deps` to bypass compatibility.

### Mission

Implement robust website authentication against W05 schema and W07 policy, with email verification, password fallback, passkeys, TOTP/recovery, rate limits, session rotation/revocation, fresh-auth markers, security audit/notifications, and test-only fake email. Reserve but do not expose production native OAuth until separately enabled.

### Unique context

The account protects billing, licences, devices, organisations and downloads. Server Actions are public endpoints. Layout/Proxy redirects never replace per-action auth/authorisation. Website cookies remain same-host `__Host-`; no localStorage bearer tokens. Future native app is a public OAuth/OIDC code+S256-PKCE client using external system authentication and Keychain.

### Required reading

Read docs 01, 05, 07–09, 11, 12, 14; W05/W07 outputs; all five Better Auth installed skills and official current passkey/TOTP/OAuth Provider/session/rate-limit docs; Vercel server-auth/no-shared-state/serialization rules; OWASP auth/session/reset/authorization guidance; security/web/API review skills.

### Skills/tools/agents/MCPs/internet

All installed skills in doc 11 are available; read every used `SKILL.md`. Use official Better Auth CLI/docs/source where needed, disposable test DB, email fake, WebAuthn virtual authenticator, integration/security/timing tests, internet release/compatibility research, and read-only security reviewers. Neon MCP preview/project-scoped and initially read-only; GitHub project-scoped; Sentry read-only. No Paddle/Keygen/production writes. Any additional skill needs `project-skill-audit`, official-first licence/script review, and a lock update.

### Version policy and exclusive ownership

Use Better Auth 1.7.2, passkey/OAuth Provider 1.7.2 and W01’s compatible official CLI. Do not edit package/shared config, W05 schema/migrations/contracts, W07 helpers, W12 UI, account/billing/licensing. Own `src/features/auth/**`, Better Auth API route/config/action paths assigned by execution map. Schema changes become W05/integrator migration requests.

### Deliverables

- Server-only auth configuration with validated origins/secrets/cookies/session durations/rate limits.
- Email/password registration, verification, login, change/reset and generic responses.
- Passkey registration/authentication/rename/delete with fresh-auth protection.
- TOTP/recovery enrol/verify/disable/rotate; one-time semantics.
- Session list/revoke/all-other rotation, password/recovery security events.
- Fresh-auth/MFA claims derived server-side, not browser flags.
- Better Auth organisation plugin wiring sufficient for W15 without duplicating ownership logic.
- OAuth Provider/OIDC disabled-by-default configuration contract for later native public client, exact PKCE/redirect/scopes; no production client registration.
- Test email/outbox integration intent and security notifications.

### Required checks

Lint/type; DB integration; register/verify/login/logout/reset/password/passkey/TOTP/recovery/session tests; enumeration/timing/rate-limit/CSRF/origin/redirect/session fixation/rotation/revocation; direct Server Action invocation auth; multi-user isolation; cookie/cache/header checks; no tokens/secrets in logs/RSC/storage; clean migration compatibility; ASVS mapping evidence.

### Stop conditions

Stop for schema mismatch, unsupported Better Auth security behaviour, cross-domain cookie need, native client redirect decision, or production secret/account. Do not silently use bearer plugin/localStorage, social login, weak MFA bypass, or production OAuth.

### Handoff

Report auth config/actions/routes, schema assumptions, security/timing/test evidence, disabled native OAuth contract, skills/tools/MCPs, new skill audit, required W05/W07/W12/W15/W28 integration patches and unresolved risks.
