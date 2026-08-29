# W07 threat, control and test map

## Trust boundaries and protected assets

The protected assets are account sessions, organisation membership and ownership, billing authority, full licence keys, activation/device state, signed downloads, recovery factors, webhook authenticity, audit evidence and customer PII.

The principal boundaries are:

1. Browser to Next.js over cookie-authenticated requests.
2. Native client to future OAuth bearer endpoints.
3. Paddle/Keygen to public signature-authorised webhook endpoints.
4. Next.js action/route/query to Better Auth, the canonical database and distributed limiter/audit stores.
5. Server outbound traffic to exact Paddle/Keygen/vendor origins after DNS resolution.
6. Dynamic auth/account pages versus static marketing delivery and third-party checkout resources.

Proxy, layout, UI visibility, an active-organisation selector, TypeScript types, Server Action identifiers and client-provided timestamps are not trust boundaries.

## Control map

| ID | Threat / abuse case | Preventive/detective control | Automated evidence | ASVS v5 areas |
| --- | --- | --- | --- | --- |
| W07-C01 | Missing function authorisation or permissive role defaults | Closed roles/permissions and `authorizePermission`; unknown/malformed principals deny | exhaustive role × permission and generated unknown-role tests | V8.1, V8.2, V8.3 |
| W07-C02 | IDOR/BOLA and cross-tenant/personal access | `authorizeObject` distinguishes personal/recipient ownership from organisation context, then checks tenant, invitation recipient, private member data, licence/device relationships, server-derived download entitlement and member assignment/ownership; scoped-query usage rule | personal-owner, invitation-recipient, entitlement, all-role cross-org, private-read, member licence/device/download and direct-action tests | V8.2, V8.4, V15.4 |
| W07-C03 | Admin promotes, invites or removes an owner and bypasses ownership transfer | target-specific invitation/removal/role helpers deny owner and self transitions; dedicated transfer permission and step-up | invitation/removal/admin/owner transition matrix tests | V2.3, V8.1, V8.2 |
| W07-C04 | Native token with wrong scope/audience reaches domain operation | `authorizeNativeScope` is additive to domain/object policy; W13 validates signature/type/audience/time | scope allow/deny tests; W13 integration pending | V9, V10.1–V10.4 |
| W07-C05 | Stolen/stale session performs sensitive action | fixed 900-second window, 300 seconds at elevated risk, backend evidence only | every-operation stale matrix, exact boundary and unknown-risk tests | V6.3, V7.2, V7.5 |
| W07-C06 | MFA downgrade/reuse from older authentication or unprotected organisation administration | immutable operation matrix; MFA after latest primary auth, enrolled and current; separate organisation-admin enrolment gate | required/enrolled/risk/admin matrices and older-MFA regression | V6.4, V6.5, V7.5 |
| W07-C07 | CSRF or cross-site cookie mutation | exact HTTPS origin plus server-verified CSRF mechanism; ordinary JSON routes require the canonical non-simple custom header and no CORS; unsafe methods only | origin/Fetch Metadata/custom-header/CSRF corpus | V3.3, V3.5 |
| W07-C08 | Open redirect or checkout/portal handoff confusion through protocol-relative, slash, backslash, control or encoded payload | `sanitizeReturnPath`; frozen `sanitizeAuthReturnPath`; purpose-bound exact-origin/path handoff policy | malicious/deep-encoded redirect and cross-purpose handoff corpus | V3.7.2, V5.1 |
| W07-C09 | SSRF, DNS rebinding or redirect to internal network | exact HTTPS origins/paths, no credentials/IP literals/fragments; every DNS result classified public; redirects manual | lexical URL and resolved-address tests; connector integration pending | V13.2, V15.3 |
| W07-C10 | Credential stuffing, OTP guessing, distributed support/activation abuse | account/principal/resource + pseudonymous network + global windows | complete policy/key corpus and atomic store decision tests | V2.4, V6.3–V6.5, V11.4 |
| W07-C11 | Limiter race or serverless instance bypass | whole batch `AtomicRateLimitStore.consume`; Better Auth atomic custom-storage seam; no module counters | one-call batch and malformed store tests; distributed adapter pending | V15.4 |
| W07-C12 | Account/object enumeration via status or error content | closed `SecurityFailure`; object missing/forbidden collapse; stable action/field codes | safe-problem mapping and action-state tests | V6.3.8, V8.2, V16.5 |
| W07-C13 | Secret/key/token/PII leakage in logs or hostile error objects | key/content redaction, single-line bounded output, cycles/getters handled | licence/token/webhook/email/JWT/log-forging corpus | V14.2, V16.1, V16.2 |
| W07-C14 | Sensitive response cached, prefetched, indexed, persisted, analysed or body-logged | dynamic private no-store policies, CDN no-store, prefetch rejection, explicit telemetry flags | all response-kind/cache/prefetch tests | V14.2, V14.3 |
| W07-C15 | XSS, framing, unsafe object/base/form loads | nonce CSP for dynamic routes; no unsafe-inline; strict headers and static evaluator | production snapshot, evaluator and configuration-failure tests | V3.4, V3.6, V5.3 |
| W07-C16 | CSP breaks static marketing or silently destroys caching | static enforcement blocked until supported SRI spike/ADR; report-only rollout | explicit static-enforcement failure test | V3.4, V3.6 |
| W07-C17 | Shared nonce/session/request state crosses users or instances | pure functions, per-request CSPRNG nonce, injected stores/sinks, no mutable module request state | source inspection plus concurrency-safe interface tests | V11.1, V15.4 |
| W07-C18 | Audit event leaks raw network/secret data or cannot be correlated | closed event/reason fields, safe IDs, pseudonymous network key, immutable timestamped context | audit immutability and raw-IP rejection tests | V16.1–V16.4 |
| W07-C19 | Public webhook bypasses identity policy | webhook routes explicitly excluded from cookie principal flow; signature verification remains mandatory before idempotent effects | W16/W17 integration pending | V4.1, V9, V15.3 |
| W07-C20 | Dangerous HSTS/COEP rollout causes irreversible or third-party breakage | HTTPS confirmation required, preload blocked pending ADR/domain audit, COEP omitted pending compatibility proof | environment header tests | V3.4, V13.2 |

## Sensitive-operation matrix

| Operation | Fresh primary auth | MFA policy |
| --- | --- | --- |
| Reveal full key | 15 minutes, 5 at elevated risk | required |
| Rotate/revoke key | 15 minutes, 5 at elevated risk | required |
| Deactivate device | 15 minutes, 5 at elevated risk | elevated-risk requirement |
| Change email/password/passkeys/TOTP or manage sessions | 15 minutes, 5 at elevated risk | required when enrolled |
| Generate recovery codes | 15 minutes, 5 at elevated risk | required |
| Change/cancel subscription | 15 minutes, 5 at elevated risk | elevated-risk requirement |
| Transfer organisation ownership | 15 minutes, 5 at elevated risk | required |
| Delete organisation | 15 minutes, 5 at elevated risk | required |
| Export/delete account | 15 minutes, 5 at elevated risk | required |

“Required” means verified second-factor evidence in the current backend session after the latest primary reauthentication. A client claim, UI completion flag or stale cookie cache is insufficient.

## Residual and integration risks

- W05/W13 canonical principal/session contracts are absent from P0. `AuthorizationPrincipal` is a narrow adapter boundary; the integrated baseline must prove current membership and session evidence are loaded per operation.
- A lexical URL check cannot prevent DNS rebinding. Connectors must resolve immediately before connection, validate every A/AAAA result using a reviewed public-address classifier, disable redirects and repeat validation for any approved redirect design.
- Rate thresholds are secure Phase A defaults, not capacity claims. W20 may tune them only with abuse/load evidence and W07/W24 review; no consumer may locally weaken them.
- Audit-store outage semantics and durable append-only protection belong to W20. High-consequence mutation behavior during an audit outage must be agreed before launch and tested.
- Paddle/Keygen webhook signature parsing, replay windows and idempotency belong to W16/W17. Rate limiting is supplementary and never replaces signature verification.
- `Cross-Origin-Opener-Policy: same-origin` and exact Paddle/Keygen CSP sources require real OAuth/checkout compatibility tests. COEP is intentionally absent until compatible isolation is proven.
- Full-key reveal still crosses a response boundary. It must use a dedicated explicit POST/fetch path with private no-store headers, no prefetch/RSC props/analytics/logging, short-lived display state and re-masking.
- Static marketing CSP enforcement is blocked because Next.js 16.3.3 App Router SRI remains experimental/not production-ready. Report-only remains required until an approved supported spike changes the policy.

## Required downstream verification

W12–W21 integration tests must invoke every action/handler directly with missing, expired, cross-tenant, wrong-role, wrong-scope, stale-auth, missing-MFA, cross-origin and rate-limited inputs. W24 must inspect built response headers, RSC/action payloads, static/dynamic output, source maps, logs and analytics; scan CSP in report-only and enforcement environments; and search for local copies of W07 matrices or unsafe bypasses.
