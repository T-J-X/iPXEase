# IPXEase website security policy

This subtree is W07's framework-agnostic, deny-by-default policy layer. It does not authenticate users, configure Better Auth, access a database, implement Paddle/Keygen clients, or install request middleware. Those integrations must adapt verified runtime facts into these pure contracts on every invocation.

The Phase A version baseline is the immutable P0 commit `275b000c155a097966ef8503d9f633d9c84f308a`. The integration assumptions follow W00/W01's final owner lock: Node.js 26.8.1, npm 12.0.2, Next.js 16.3.3, React/React DOM 19.2.8, Tailwind CSS 4.3.3, TypeScript 7.0.2, Better Auth/auth 1.7.2, React Email 6.9.3, oxlint 1.80.0 and oxlint-tsgolint 7.0.2001. W01 remains the only writer for package, lock, runtime and shared lint/framework configuration.

## Public modules

Use direct imports. There is deliberately no broad security barrel.

| Module                        | Main exports                                                                                                                                                                                                                                                                                   | Purpose                                                                               |
| ----------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------- |
| `@/lib/security/authorize`    | `AuthorizationPrincipal`, `createAuthorizationPrincipal`, `authorizePermission`, `authorizeObject`, `authorizeNativeScope`, `authorizeMemberInvitation`, `authorizeMemberRemoval`, `authorizeRoleAssignment`, `requireAuthorization`, `ROLE_PERMISSION_MATRIX`, `PERSONAL_ACCOUNT_PERMISSIONS` | Function, tenant, personal/object, member/role and native-scope policy                |
| `@/lib/security/fresh-auth`   | `AuthenticationAssurance`, `evaluateStepUp`, `requireStepUp`, `evaluateOrganisationMfaEnrolment`, `STEP_UP_REQUIREMENTS`, `FRESH_AUTH_WINDOW_SECONDS`                                                                                                                                          | Fresh primary-auth, MFA assertion and organisation-admin enrolment policy             |
| `@/lib/security/origin`       | `verifyBrowserMutation`, `verifySameOriginMutationIntent`, `sanitizeAuthReturnPath`, `sanitizeReturnPath`, `validateExternalHandoffUrl`, `validateExternalUrl`, `validateResolvedExternalAddresses`                                                                                            | Origin/CSRF evidence, local redirects, purpose-bound handoffs and outbound SSRF gates |
| `@/lib/security/rate-limit`   | `RATE_LIMIT_POLICIES`, `asOpaqueRateLimitSubject`, `AtomicRateLimitStore`, `consumeRateLimit`, `BetterAuthAtomicRateLimitStorage`                                                                                                                                                              | Distributed anti-automation policy and atomic storage seam                            |
| `@/lib/security/safe-problem` | `SafeProblem`, `SecurityActionResult`, `mapSecurityFailure`, `problemActionResult`, `validationActionResult`, `SafeFieldErrorCode`                                                                                                                                                             | Closed public problems and UI render states                                           |
| `@/lib/security/cache-policy` | `PRIVATE_NO_STORE_HEADERS`, `AUTH_RESPONSE_NO_STORE_POLICY`, `getSensitiveResponsePolicy`, `evaluateSensitiveRequest`                                                                                                                                                                          | Dynamic/no-store/no-prefetch/no-analytics policy                                      |
| `@/lib/security/audit`        | `createAuditContext`, `SecurityAuditSink`, `SECURITY_AUDIT_EVENTS`                                                                                                                                                                                                                             | Bounded security-event context and sink seam                                          |
| `@/lib/security/redact`       | `redactText`, `redactForLogging`, `REDACTION_MARKERS`                                                                                                                                                                                                                                          | Bounded log/error redaction                                                           |
| `@/lib/security/csp`          | `generateCspNonce`, `buildContentSecurityPolicy`, `evaluateContentSecurityPolicy`                                                                                                                                                                                                              | Report-only/enforced CSP and static evaluation                                        |
| `@/lib/security/headers`      | `buildSecurityHeaders`                                                                                                                                                                                                                                                                         | Security, referrer, permissions, cross-origin, HSTS and reporting headers             |

## Mandatory operation order

Every Server Action, route handler and server-side query is its own security boundary. Layout and Proxy checks are user-experience optimisations only.

1. Reject sensitive prefetches and verify the transport channel. Browser cookie mutations call `verifyBrowserMutation`; ordinary JSON fetch routes derive evidence with `verifySameOriginMutationIntent`, while framework/auth routes use their verified mechanism. Native bearer and signed webhooks use their own cryptographic transport guards.
2. Consume the complete distributed rate-limit batch. Better Auth `auth.api` server calls bypass its client-facing limiter.
3. Acquire a verified session/token and build a fresh `AuthorizationPrincipal`. Load the current organisation membership from the canonical store; do not trust active-organisation UI state.
4. Load the target through a tenant-scoped query, then call both the function and object/scope policy. Do not query globally and filter afterward.
5. For sensitive operations, build `AuthenticationAssurance` from server-verified evidence and call `evaluateStepUp`/`requireStepUp`.
6. Execute the mutation with expected-version/idempotency protections where required.
7. Emit the bounded audit event and map only a closed `SecurityFailure` to a public problem.
8. Apply the selected private no-store policy before returning.

Direct invocation must execute the same sequence. Tests must call actions directly rather than relying only on browser navigation or layout redirects.

## Principal and object boundary

`AuthorizationPrincipal` is a normalized policy input, not a replacement for W05 contracts or W13 authentication. The adapter always provides a current subject and session. For an organisation-scoped operation it also provides a freshly loaded `organisationId` and `role`; both are absent for a personal-account operation. A native principal also supplies verified, audience-bound scopes. A caller requiring native access invokes both the domain permission/object check and `authorizeNativeScope`.

Personal-account permissions are a bounded set and still require explicit owner/assignment object context. Cross-organisation checks fail before role-specific object checks. Every `downloads:read` decision requires the server-derived `entitlementAllowsDownload: true`; members and personal users additionally require assignment to the current subject. Owner transitions never use `authorizeRoleAssignment`; they require `organisation:transfer` plus the `organisation.transfer_ownership` fresh-auth/MFA operation.

Missing, cross-tenant and forbidden object outcomes are internal audit distinctions only. Their public result is always `mapSecurityFailure("object_not_found_or_forbidden", requestId)`, which yields `resource_unavailable` and the render state `access_denied`.

Organisation administration also calls `evaluateOrganisationMfaEnrolment` after permission checks. Owner/admin users must enrol a factor before organisation updates, invites, removals or role changes; this enrolment prerequisite is separate from the fresh MFA assertion required for ownership transfer and organisation deletion.

### Organisation permission mapping

- Create an organisation: build a personal principal without organisation or role, authorize `organisation:create`, then consume `organisation.create`.
- Select or read the current organisation: reload membership, build the organisation principal, then authorize `organisation:read` with `organisationId`.
- Update an organisation: authorize `organisation:update` with `organisationId`, then evaluate organisation MFA enrolment.
- Read private members or the invitation list: authorize `members:private:read` with `organisationId`; billing and member roles deny.
- Read an owner/admin invitation record: authorize `invitation:read` with `organisationId`.
- Read or accept an invitation as its recipient: build a personal principal, resolve the verified recipient server-side, authorize `invitation:read` or `invitation:accept` with `invitedSubjectId`, and consume `organisation.invitation.accept` for acceptance.
- Invite, remove, or change a member role: pass a tenant-scoped target to the matching member helper with the freshly loaded `organisationId`, then evaluate organisation MFA enrolment.
- Read or manage billing: authorize `billing:read` or `billing:manage` with `organisationId`; plan mutation also uses the `billing.change_subscription` step-up operation.
- Read licence metadata: authorize `licence:read` with object context; members require `assignedSubjectId`.
- Read or deactivate a device: authorize `device:read` or `device:deactivate` with object context; members require `ownerSubjectId`, and deactivation also uses its step-up operation.
- Transfer or delete an organisation: require the owner-only permission followed by the matching `organisation.transfer_ownership` or `organisation.delete` step-up operation.

Selection is not authority: a client organisation ID only identifies what to reload through a subject-scoped membership query. On missing, tampered or forbidden objects, emit a denied `organisation.*` audit event without protected details, then use `mapSecurityFailure("object_not_found_or_forbidden", requestId)` so public responses do not distinguish existence.

Invitation management consumes `organisation.invitation.manage` with principal, organisation and pseudonymous recipient-resource subjects. Acceptance consumes `organisation.invitation.accept` with network, account, pseudonymous invitation-token resource and global subjects. A token, request email or invitation ID never substitutes for expiry, one-time state and verified recipient identity checks.

## Fresh-auth and action rendering

The normal fresh-auth window is 900 seconds and elevated risk shortens it to 300 seconds. MFA evidence must be server-verified, enrolled, no older than the latest primary authentication, and within the selected window. Better Auth's one-day default is not acceptable; W13 must set `session.freshAge` to 900 and bind fresh-auth evidence to the new/rotated backend session.

`SecurityActionResult` has only these states:

- `success`
- `validation_error`
- `authentication_required`
- `session_expired`
- `fresh_auth_required`
- `mfa_required`
- `access_denied`
- `rate_limited`
- `conflict`
- `error`

Validation results carry only `SafeFieldErrorCode`: `required`, `invalid`, `too_short`, `too_long`, `mismatch`, `already_used`, or `unsupported`. UI code maps those codes to reviewed local copy. It must not render arbitrary exception/vendor text. `SafeProblem.title` and `detail` are fixed fallbacks, not a channel for caller-supplied messages.

W20 remains the canonical request-ID producer. Pass its generator into `resolveRequestId`; W07 validates syntax and trusted-proxy provenance but does not own an ID singleton/source.

Never put a full licence key, recovery code, password, token, signed URL or secret in `SecurityActionResult.data`, a Server Component prop, an RSC payload, a cache key/tag, analytics, or logs. A full-key reveal requires an explicit user-initiated, non-prefetched, private no-store endpoint and ephemeral client state. The server must not persist the raw key.

## Cache, prefetch and telemetry

Authentication, account, licence-secret, authorised-download and security-action responses are dynamic and use `PRIVATE_NO_STORE_HEADERS`. They cannot be prefetched, persisted in browser storage, included in analytics payloads, body-logged, or keyed/tagged by identity or secret data. Public immutable artefacts may have separate content-addressed caching; authorisation decisions and signed download URLs may not.

## Request and module state

All request-specific facts are function arguments or return values. This subtree contains no mutable request/session state, limiter counters, nonce cache, audit buffer or singleton client. Distributed implementations are injected through `AtomicRateLimitStore` and `SecurityAuditSink`. A CSP nonce is generated per request and is never memoized.

## Mandatory consumer notes

- **W12 Authentication experience:** use `sanitizeAuthReturnPath`, `SecurityActionResult`, `SafeFieldErrorCode` and `AUTH_RESPONSE_NO_STORE_POLICY`. Never recreate auth route prefixes or infer account existence from copy/timing.
- **W13 Authentication server:** adapt the canonical session/membership into `AuthorizationPrincipal`; explicitly set Better Auth freshness to 900 seconds; retain Better Auth origin/CSRF checks; call the W07 limiter around direct `auth.api` use; rotate/revoke backend sessions after fresh authentication and security changes.
- **W14 Account/licence experience:** render the closed action states; invoke no sensitive mutation without W13's internal guard; never carry full keys through RSC/prefetch/analytics; use account/licence no-store policy.
- **W15 Organisations/roles:** call function and tenant/object policy for every read/mutation; use `authorizeMemberInvitation`, `authorizeMemberRemoval` or `authorizeRoleAssignment` for the specific target mutation; apply `evaluateOrganisationMfaEnrolment` to member administration; owner transitions use their dedicated permission and required fresh+MFA gate; admins never target or create owners; organisation deletion uses `organisation.delete` in both fresh-auth and rate-limit policy.
- **W16 Paddle commerce:** `billing:read` protects views and `billing:manage` protects checkout/portal/change commands; checkout, portal and plan changes require the `billing.change_subscription` fresh/risk-MFA gate; consume their purpose-specific billing rate operation; validate returned browser URLs with `validateExternalHandoffUrl`; webhooks remain raw-body, signature-authorised and idempotent before business effects.
- **W17 Keygen licensing:** reveal/rotate/revoke/device operations use object checks, typed step-up, rate and audit outcomes; raw keys never enter local persistence or logs; outbound Keygen URLs pass both lexical and post-DNS gates with redirects disabled.
- **W18 Release/downloads:** authenticated downloads require `downloads:read` plus organisation/assignment and `entitlementAllowsDownload` checks; consume `download.issue` for signed-link issuance and `download.artifact_transfer` for every GET/HEAD/Range attempt; the transfer `resource` subject identifies the pseudonymous grant, not the shared artefact; signed URL responses are private no-store and non-prefetched; public artefacts remain immutable/content-addressed.
- **W19 Email lifecycle:** registration/verification/reset/email-change flows use account+network+global limits and enumeration-safe problems; tokens and recipient addresses are redacted from logs.
- **W20 Observability/resilience:** implement `SecurityAuditSink`, preserve request IDs only from a trusted proxy boundary, redact supplemental metadata, monitor limiter/store/audit failures, and own CSP report ingestion/alerting without collecting page secrets.
- **W21 Public trust/support:** support mutations use verified browser origin/CSRF, network+account+global limits, safe problems, private no-store and redacted audit/diagnostics.
- **W24 Security/privacy audit:** verify every consumer imports these paths, test direct invocation and tenant boundaries, inspect built headers/source maps/logs, and treat any local policy copy or bypass as a finding.

See [THREAT-CONTROL-MAP.md](./THREAT-CONTROL-MAP.md) for control evidence and [INTEGRATION.md](./INTEGRATION.md) for exact root/baseline requests.
