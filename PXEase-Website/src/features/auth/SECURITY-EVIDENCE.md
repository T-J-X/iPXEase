# Authentication security evidence

<!-- cspell:words HMAC -->

Evidence date: 29 August 2026 (Europe/London). Version under review:
Better Auth 1.7.2 with the official passkey plugin 1.7.2. This file records
implemented Phase A controls separately from checks that require the integrated
PostgreSQL and Next.js baseline.

## Security boundary

- Browser identity uses database-backed, host-only `__Host-ipxease.*` cookies.
  Session and ceremony cookies are Secure and HttpOnly, have no Domain
  attribute, and are never converted to browser bearer tokens.
- Every mutation adapter verifies an exact trusted Origin, same-origin Fetch
  Metadata, and a reviewed CSRF mechanism before rate limiting, session
  acquisition, authorization, step-up evaluation, mutation, audit, and safe
  error mapping.
- Server Actions are treated as public endpoints. Every action independently
  resolves the session and any active organisation membership. No layout,
  redirect, role field, browser timestamp, or serialized principal is authority.
- Raw verification, reset, TOTP, recovery, session, and passkey secrets do not
  cross React Server Component or action-result boundaries. The recovery-code
  reveal is a one-time same-origin POST with the complete private no-store
  response policy and no automatic retry.
- Principal-scoped reads and one-time action-reference routes reject detected
  prefetches before session acquisition or grant consumption. Route exceptions
  are collapsed behind the same private no-store policy.
- The Better Auth catch-all is deny-by-default. Only the four reviewed passkey
  protocol endpoints are reachable; raw identity, session, organisation, and
  OAuth Provider endpoints are denied.
- Native OAuth/OIDC is a disabled configuration contract only. It reserves a
  public authorization-code client with S256 PKCE and exact redirect/scopes,
  but mounts no provider plugin and registers no production client.

## OWASP ASVS 5.0.0 mapping

The requirement text is from the official
[OWASP ASVS 5.0.0 English release](https://github.com/OWASP/ASVS/tree/v5.0.0/5.0/docs_en).
“Isolated” means exercised by the W13 Phase A suite. “Integration pending” is
not a pass.

| ASVS requirement                        | W13 control and evidence                                                                                                    | Status                                                          |
| --------------------------------------- | --------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------- |
| V3.3.2, V3.3.4                          | Purpose-specific SameSite cookies; session and ceremony values are Secure, HttpOnly, host-only, and reviewed before writing | Isolated                                                        |
| V3.5.1                                  | Exact Origin, `Sec-Fetch-Site: same-origin`, W07 custom-header or signed double-submit CSRF checks                          | Isolated                                                        |
| V3.7.2                                  | Every `returnTo` is reprocessed by W07 `sanitizeAuthReturnPath`; hashes and external origins are discarded                  | Isolated                                                        |
| V6.1.1, V6.3.1                          | W07 atomic multi-dimensional limits are called even for direct server-side Better Auth API flows                            | Isolated policy; distributed store pending                      |
| V6.2.1, V6.2.4, V6.2.5, V6.2.8, V6.2.12 | Opaque Unicode passwords, 12–128 character input, no composition rules, and fail-closed breached-password checking          | Isolated adapter mapping; live breach-service behaviour pending |
| V6.3.8                                  | Duplicate registration, verification resend, and reset requests use generic results and a common monotonic timing floor     | Isolated                                                        |
| V6.4.3                                  | Purpose-bound one-time reset reference is exchanged for an HttpOnly browser ceremony before a clean reset URL is shown      | Isolated contract; database CAS pending                         |
| V6.5.1                                  | Exact accepted TOTP timestep is reserved once; recovery success requires one-time replacement handling                      | TOTP isolated; PostgreSQL and recovery concurrency pending      |
| V6.5.5, V6.5.8                          | Six-digit, 30-second TOTP configuration; verification time comes only from the server                                       | Isolated configuration                                          |
| V7.2.1, V7.2.4                          | Sessions are verified on the backend; new authentication and sensitive changes require rotation/fixation checks             | Isolated orchestration; DB integration pending                  |
| V7.4.1, V7.4.3                          | Logout, targeted revocation, revoke-others, and post-factor-change rotation contracts                                       | Isolated multi-user boundary; DB integration pending            |
| V7.5.1, V7.5.2                          | W07 15-minute (5-minute elevated-risk) step-up gates protect factors, profile security changes, and session management      | Isolated                                                        |
| V8 authorization                        | W07 function/object authorization consumes only freshly resolved personal ownership or organisation membership facts        | Typed seam; end-to-end tenant DB tests pending                  |
| V10.4.1, V10.4.6                        | Exact pre-registered redirect and mandatory S256 PKCE are frozen in the disabled OAuth Provider contract                    | Disabled by default; enablement is blocked                      |
| V14.2.1, V14.2.2, V14.3.2, V14.3.3      | Secrets stay out of URLs/storage and recovery responses require private browser/CDN no-store headers                        | Isolated                                                        |
| V16.2.5, V16.3.1–V16.3.4                | Closed audit events use pseudonymous network keys and exclude email, tokens, keys, user-agent text, and vendor payloads     | Isolated sink calls; atomic persistence pending                 |
| V16.5.1–V16.5.3                         | Only closed safe problems and allowlisted field codes escape; missing production adapters fail closed                       | Isolated                                                        |

## One-time recovery-code evidence

Better Auth 1.7.2's `verify-backup-code` implementation reads the encrypted code
set, removes the matching code, and calls the adapter's `incrementOne` with both
the row ID and previous encrypted `backupCodes` value in the predicate. A loser
receives a conflict. The official Drizzle PostgreSQL adapter exposes this as one
guarded update statement.

This is strong source-level compare-and-swap intent, but the Phase B overlay had
no disposable PostgreSQL service or database credentials and could not run two
simultaneous requests against W05's real PostgreSQL adapter. Therefore atomic
recovery-code consumption is **integration pending**, not passed. C1 must run a
barrier-synchronised two-request test and prove exactly one success, one generic
failure, one persisted code removal, and no second session/cookie issuance. A
failure is a release blocker; W13 must not replace the plugin with an in-memory
or parallel browser ceremony.

W05 successor `e3c653060d9871ee2fca2a2218e6387445153af5` adds the durable,
digest-only recovery reveal operation used by W13's browser protocol. The
operation is bound to the current user, session, purpose, and ceremony. W13
claims once, completes through W05's supplied Drizzle transaction, keeps the
resulting codes request-local, and exposes only `not_started`, `pending`,
`completed_secret_lost`, `failed`, `expired`, or `not_found` through a
CSRF-protected private/no-store status route. An abort before fetch dispatch is
retryable; any timeout, backgrounding, or transport ambiguity after dispatch is
`outcome_unknown` and never automatically retries the mutation.

The transaction coordinator and fake transaction-native mutation pass focused
tests. Production proof remains open: no integrated adapter yet rotates Better
Auth 1.7.2 recovery codes or consumes the verified TOTP enrolment on W05's
received transaction. Calling `auth.api` from that callback would be a separate
transaction and is explicitly non-conforming. Live PostgreSQL completion,
lease-boundary, process-interruption, and secret-loss status tests remain a
release gate.

## Recovery-reveal successor overlay evidence

The final detached overlay used W00 candidate
`5057abb09d3abbcfe358a6ea71d911d8aa524ed5`, which integrates authoritative W05
`e3c653060d9871ee2fca2a2218e6387445153af5`. It composed W12
`57d1cb7e877827f082eb0052ef1a96219621b686` and W14
`7059a0fc4d14893a42eec18124cc779f6b70c5b9` without editing either consumer
packet. Exact Node.js 26.8.1/npm 12.0.2 checks produced:

- full static check, including Prettier 3.9.6, Markdown, spelling, type-aware
  Oxlint, and strict TypeScript 7.0.2: passed;
- stock unit: 207 files and 2,280 tests passed, with one file/test skipped;
- stock integration: 4 files and 12 tests passed;
- stock contract: 3 files and 7 tests passed;
- stock coverage: 214 files and 2,299 tests passed, with one file/test skipped;
- global coverage: statements 91.52%, branches 87.68%, functions 96.45%, and
  lines 93.30%;
- W13-owned auth/API coverage: statements 90.29% (1,935/2,143), branches 85.58%
  (1,365/1,595), functions 97.26% (426/438), and lines 94.21%
  (1,740/1,847);
- Next.js 16.3.3 production build and route-manifest-aware bundle assertion:
  passed; both recovery reveal endpoints were dynamic;
- source/build secret scans and dependency audit: passed with zero known
  vulnerabilities.

These checks prove the coordinator, browser protocol, private response policy,
secret-free status mapping, pre-claim purpose mismatch/zero-claim invariant,
and consumer integration against fakes. They do not prove that Better Auth's
real mutation joins W05's transaction or that PostgreSQL enforces the complete
operation under concurrency.

## Phase B corrected-C1 overlay evidence

The authoritative detached overlay used corrected C1
`1667ab5e0487c37d177c448f242a78618298e310`, which includes W05
`1fbb779795cb711f2ca323749014e1d4777abd94`. It overlaid W12
`5161a6be5d5269122278ce9e60030da2660de4f3`, W15
`92ae057813cb005a86f3d7bd14c2d6f855b21f13`, W19
`58388c99384c4dcfa0372d5703d460c341f68421`, and W20
`a4d8f7f9f3b8cdb972236d2b55f35eaf6ce57944`. Corrected C1's W04 and W07
owned trees were byte-equivalent to frozen heads
`8f8602a34e5cd497b76e2bd8bc5092d565c69ac9` and
`31df33ffc14d06c9b4808cc6715a7ed0eafaa4e5`. Producer files were used only in
the disposable overlay and were not copied into W13.

Checks used official Node.js 26.8.1 after verifying the release archive against
Node's published SHA-256 manifest, npm 12.0.2, TypeScript 7.0.2, Oxlint 1.80.0,
and Next.js 16.3.3. Results:

- strict `tsc --noEmit`: passed;
- type-aware Oxlint for W12/W13 auth routes, components, public modules, server
  adapters, and the W05 limiter correction: passed with no warnings;
- W13 plus W12 focused unit/security suite: 13 files and 87 tests passed;
- W05 invitation-reference limiter regression: 2 tests passed with zero
  invitation reads before rate limiting;
- production build: passed; every account and authentication route was dynamic;
- W13 Prettier, spelling, Markdown, source-secret, build-secret, branding, and
  diff checks: passed;
- corrected-C1 stock unit suite: 44 files/249 tests passed with one file/test
  skipped; stock integration: 2 files/5 tests passed; stock contract: 2 files/3
  tests passed.

The superseded `2a6b329fe30aaf936bbaf95a5ad070064c8e7d27` overlay exposed the
missing shared Vitest alias, W05 limiter, and producer-format issues. It is
retained only as historical diagnostic evidence and is not an integration
baseline. Corrected C1 fixed the shared alias and limiter. Full-root format and
type-aware lint passed after composing the exact frozen W15 policy and W20
request-ID producers; strict TypeScript, stock tests, and the production build
also passed on that composition.

W07's `https://pxease.com/problems/*` namespace is an accepted controlled
external-infrastructure host under W00's naming split. It is not product
branding, and no URN migration is requested.

## Required integrated checks

- Compose W05 `e3c653060d9871ee2fca2a2218e6387445153af5`, W07 policy,
  W19's transaction-scoped email outbox, and W20 request IDs without mutable
  module state. W13 must consume W00's synchronous frozen
  `getOrganisationInfrastructure()` instance and its `database`; it must not
  create another database client, read database/HMAC configuration, or retain
  request facts in the composition root.
- Run disposable PostgreSQL concurrency tests for single-use action grants,
  accepted-skew TOTP replay, recovery codes, session rotation/revocation, and
  organisation invitation acceptance/member limits.
- Prove Better Auth identity mutation, security audit, and notification outbox
  commit atomically. Stock Better Auth callbacks do not currently provide that
  transaction boundary, so security-event-producing identity mutations remain
  fail-closed until the integrated adapter supplies it.
- Run the exact Node.js 26.8.1/npm 12.0.2 root type, type-aware lint, unit,
  integration, build, browser, WebAuthn virtual-authenticator, cache/header,
  timing, and secret/log scans.
- Before OAuth Provider enablement, freeze the native redirect URI and prove
  exact redirect matching, code single-use, S256 PKCE, scope/audience checks,
  refresh rotation/revocation, consent, and external-system-browser behaviour.

## Phase B stop conditions

- Better Auth 1.7.2 requires the account password for TOTP disable and backup
  code regeneration whenever a password credential exists, even after W07 has
  accepted a fresh passkey/MFA step-up. W13 will not retain a raw password or
  bypass this check. A reviewed transaction adapter that consumes the
  server-issued fresh-auth proof is required before these operations can be
  enabled for password-bearing accounts.
- Better Auth's email-change confirmation is a two-address lifecycle. The
  current Phase A grant store reserves `confirm_email_change`, but the old-email
  confirmation, new-email verification, delay/reversal policy, audit, session
  rotation, and W19 notifications cannot yet commit as one W05 transaction.
  Email-change completion remains disabled until that adapter and route policy
  are frozen.
- Better Auth invitation acceptance cannot atomically join W05's verified
  recipient binding, member-limit lock, audit, and outbox transaction. Browser
  organisation endpoints remain denied and the W13 gateway fails closed until
  the shared W00/W05 infrastructure supplies that boundary.
- W05 now stores the digest-only recovery-reveal operation and bounded lease,
  but the real Better Auth transaction-native mutation adapter is absent. W13
  will not place codes in browser persistence, create a parallel schema, or
  invoke `auth.api` from the W05 callback; production reveal remains fail-closed
  until that adapter and live PostgreSQL proof exist.
- C1 has no integrated auth composition adapter that binds Better Auth's
  identity write to W05 assurance/grant state, W07 audit, and W19's outbox in
  one local transaction. W13 does not open a second database pool or read
  database/HMAC environment values directly.
