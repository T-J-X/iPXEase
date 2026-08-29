# Identity, account, and security

## Security target

Use **OWASP ASVS 5 Level 2** as the minimum verification baseline because the website holds authenticated identities, billing relationships, organisation roles, device records, downloads, and bearer-like licence secrets. Admin, signing, licence issuance, and recovery paths adopt selected Level 3-style controls where practical.

Security is a product property, not an audit performed after the UI is complete.

## Identity architecture

Use Better Auth 1.7.2 with the PostgreSQL adapter and these capabilities:

- verified email and password fallback;
- WebAuthn passkeys;
- TOTP two-factor authentication and single-use recovery codes;
- organisations, roles, invitations, and active-organisation context;
- session listing and revocation;
- OAuth Provider/OIDC capability reserved for the future native client;
- database-backed rate limits and explicit abuse controls.

Do not enable social login at launch. It adds account-linking and provider-dependency complexity without solving a demonstrated PXEase requirement.

## Authentication hierarchy

1. Passkey is the recommended sign-in after account enrolment.
2. Email + long password is the interoperable fallback.
3. TOTP is the second factor when policy or risk requires it.
4. Recovery codes are generated once, shown once, and can be rotated.
5. Support-assisted recovery is exceptional, audited, delayed, and cannot bypass ownership proof casually.

Business owners/admins must enrol MFA before performing organisation administration or revealing full licence material. Individual users must step up with MFA before the first full key reveal; if they have not enrolled, the flow enrols MFA rather than weakening the gate.

## Account lifecycle

### Registration

1. Accept email and password or begin passkey-capable enrolment.
2. Return a generic response regardless of whether the email is known where enumeration matters.
3. Send a short-lived, single-use verification link through an outbox.
4. Verify email before trial activation, checkout ownership, organisation invitations, or key access.
5. Offer passkey enrolment and recovery-code creation after verification.
6. Record consent versions separately from identity data.

### Login

- Email-first lookup may tailor passkey/password options only without revealing account existence to untrusted clients.
- Rate-limit by account, IP/network signal, and global abuse state; never rely on IP alone.
- Introduce Turnstile or another challenge only after suspicious thresholds, not on every first attempt.
- Generic failure text; detailed reason is server-side audit only.
- Password managers, paste, autofill, and passkey conditional UI are supported.

### Password policy

- Minimum 12 characters; permit at least 64 and all Unicode/space input.
- No composition theatre such as mandatory symbol/uppercase rules.
- Screen new/changed passwords against known breached-password data using a privacy-preserving service or approved local corpus.
- Password hashing uses the framework’s current recommended algorithm/parameters; configuration is reviewed against OWASP guidance at implementation time.
- Password change requires current credential or fresh passkey/MFA and revokes other sessions by default.

### Reset and recovery

- Reset tokens are random, single-use, purpose-bound, and expire in 15–30 minutes.
- Request response is generic and near-constant enough not to enumerate accounts.
- Successful reset rotates sessions and relevant tokens and sends an account-security notification.
- Recovery-code use invalidates that code and prompts replacement.
- Email change uses fresh auth, confirmation to old and new addresses, delay/reversal where appropriate, and does not silently move licence ownership.

### Account deletion

- Requires fresh auth and explicit consequences.
- Cancels/reconciles active services according to terms; does not falsify legally required transaction records.
- Revokes sessions, OAuth grants, invitations, and licence access as policy requires.
- Separates deletable profile data from retained financial/audit records with documented retention and legal basis.
- Sends completion evidence without including secrets.

## Session contract

- Cookies use `__Host-` prefix where supported, `Secure`, `HttpOnly`, `Path=/`, and appropriate `SameSite`.
- Keep website identity on one registrable host/path rather than sharing a broad cookie across subdomains.
- Normal authenticated session: proposed maximum 7 days with rolling/idle controls; exact values require usability/security testing.
- Fresh-auth window for high-risk actions: 15 minutes, shorter after a risk event.
- Rotate session/token identifiers after authentication, privilege change, password/MFA change, and recovery.
- Users can see device/browser, approximate location, first/last seen, and revoke sessions.
- Revocation and password reset are effective server-side, not dependent on deleting a browser cookie.
- Never store session tokens, refresh tokens, licence keys, or sensitive account data in `localStorage`.

## Authorisation model

### Organisation roles

| Action                                   |           Owner |                Admin | Billing |                  Member |
| ---------------------------------------- | --------------: | -------------------: | ------: | ----------------------: |
| View organisation and entitled downloads |             yes |                  yes |     yes |                     yes |
| Invite/remove members                    |             yes |                  yes |      no |                      no |
| Change member roles                      |             yes | bounded; never owner |      no |                      no |
| View billing/invoices                    |             yes |      optional policy |     yes |                      no |
| Change/cancel plan                       |             yes |        no by default |     yes |                      no |
| Reveal organisation licence              |             yes |      yes with policy |      no | bounded assignment only |
| Deactivate assigned device               |             yes |                  yes |      no |     own assignment only |
| Transfer ownership/delete organisation   | yes + fresh MFA |                   no |      no |                      no |

Roles are coarse labels over server-side permissions. Every query scopes by the current user plus active organisation/ownership; client-supplied `userId`, `organisationId`, `licenceId`, or `paddleCustomerId` never establishes authority.

## Step-up matrix

| Action                              | Fresh auth |                          MFA | Notification/audit             |
| ----------------------------------- | ---------: | ---------------------------: | ------------------------------ |
| Reveal full licence key             |        yes |                          yes | audit; optional security email |
| Rotate/revoke key                   |        yes |                          yes | email + audit                  |
| Deactivate a device                 |        yes | for suspicious/admin actions | audit                          |
| Change email/password/passkeys/TOTP |        yes |            yes when enrolled | security email + audit         |
| Generate new recovery codes         |        yes |                          yes | security email + audit         |
| Cancel/change subscription          |        yes |               risk-based MFA | confirmation + audit           |
| Transfer organisation ownership     |        yes |                          yes | both parties + audit/delay     |
| Export/delete account               |        yes |                          yes | email + audit                  |

## Licence-key presentation

- Display masked form by default, for example `PXE-••••-••••-7K4M`.
- Full reveal is a dedicated no-store response after object authorisation and step-up.
- No key in URLs, query strings, page metadata, RSC prefetch payloads, HTML comments, browser storage, analytics, logs, screenshots, support forms, or error traces.
- Copy is an explicit user action with an accessible confirmation; the page warns that the key grants access.
- Prefer retrieving the full key from Keygen only when authorised. The local database stores external ID and a safe masked suffix, not a duplicate raw key.
- If a future requirement forces recoverable local storage, use envelope encryption with managed KMS and a separate key-rotation plan; hashing alone cannot support reveal.

## Native app OAuth contract

The future macOS integration uses OAuth 2.1/OIDC authorization code with S256 PKCE:

- public native client, no embedded client secret;
- exact universal-link or claimed custom-scheme redirect with state and PKCE verification;
- external `ASWebAuthenticationSession`, never an embedded credential web view;
- short access token, rotating refresh token, narrow scopes such as `account:read`, `licence:validate`, `device:manage`;
- tokens stored in Keychain with the narrowest accessibility class that preserves required background behaviour;
- server checks audience, issuer, expiry, scopes, user status, organisation, object ownership, and entitlement state;
- logout/revocation reaches server grants and local Keychain state.

The website must not ship the native token flow until its threat model, redirect ownership, refresh rotation, account linking, and app-side secure storage are tested together.

## Threat model

Minimum abuse cases:

- credential stuffing, password spraying, passkey downgrade, MFA fatigue/recovery abuse;
- account/email enumeration and reset-link theft;
- session fixation, replay, CSRF, XSS, clickjacking, cache leakage;
- IDOR/BOLA across licences, devices, invoices, organisations, invitations, and downloads;
- leaked licence keys, key sharing, machine-fingerprint spoofing, clock tampering;
- forged, replayed, duplicated, delayed, or out-of-order Paddle/Keygen webhooks;
- refund/chargeback racing with entitlement issuance;
- poisoned release metadata or substituted download artifacts;
- malicious MDX/content, dependency compromise, typosquatted skills/packages;
- secrets in logs, source maps, preview deployments, screenshots, analytics, or agent transcripts;
- privileged support/admin misuse and unsafe MCP write tools.

Each implementation workstream maps applicable threats to tests and controls.

## Web security controls

- Strict CSP rollout described in the system architecture.
- HSTS after all subdomains are HTTPS-ready; evaluate preload separately.
- `frame-ancestors 'none'`, `object-src 'none'`, restrictive `base-uri`, `form-action`, `connect-src`, `img-src`, and `font-src`.
- Referrer policy, permissions policy, MIME sniffing protection, cross-origin policies where compatible.
- Same-origin checks and framework CSRF protection for cookie-authenticated mutations.
- Zod validation at every external boundary with size/depth limits.
- Parameterised queries through Drizzle; no user-influenced SQL fragments.
- Safe output encoding and strict MDX component allowlist.
- Rate limits, bounded retries, timeouts, circuit breaking, and no detailed vendor errors to users.
- Secrets in managed environment stores only, separated per environment and rotated; `.env.example` contains names, never values.
- Signed commits/provenance/SBOM and dependency/secret scans in CI.

## Privacy and logging

Collect only what the account/licensing purpose needs. Avoid raw hardware serials and MAC addresses. Store a vendor machine ID or keyed pseudonymous fingerprint plus a customer-editable label.

Never log:

- passwords, passkey assertions, TOTP/recovery codes;
- session/access/refresh/reset/verification tokens;
- full licence keys or Keygen/Paddle/Resend credentials;
- raw machine fingerprints;
- full webhook bodies after the bounded encrypted retention period;
- invoice addresses/payment data beyond the minimal Paddle reference required for support.

Audit logs capture actor, action, target type/opaque ID, result, reason code, timestamp, request ID, and coarse security context. Customer-visible logs avoid exposing internal identifiers or other members’ sensitive data.

## Security completion gate

- ASVS Level 2 control mapping has evidence or an explicit accepted exception.
- No high/critical findings from web/API security review, SCA, secret scan, and dependency audit.
- Object-authorisation matrix passes with multiple users/organisations.
- Auth enumeration/timing, session rotation/revocation, MFA recovery, step-up, CSRF, and cache-header tests pass.
- Vendor webhook signature/replay/out-of-order tests pass.
- Full-key handling is verified in DOM, RSC payload, network logs, caching, analytics, Sentry, and browser history.
- At least one independent reviewer performs a manual abuse-case pass after all fixes.
