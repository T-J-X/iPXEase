# Authentication incident

## Signal

Use the aggregate failure ratio and reason codes. Never inspect or attach email addresses, session tokens, IP addresses, passkeys, recovery codes, or request bodies.

## First safe actions

1. Confirm the alert spans enough attempts to rule out a single user or synthetic check.
2. Compare password, passkey, callback, session-store, and rate-limit reason-code aggregates.
3. Preserve fail-closed behaviour for new sessions and protected actions. Do not weaken enumeration-safe responses.
4. If a provider is degraded, publish the generic degraded state and keep account mutations unavailable.

## Recovery and evidence

Verify sign-in, sign-out, session revocation, step-up authentication, and rate limiting with synthetic accounts. Record UTC times, release identity, safe request IDs, aggregate counters, mitigation owner, and rollback result. Escalate suspected credential or secret exposure to `secrets-and-dependencies.md`.
