# Webhook backlog

## Signal

Use pending count, oldest pending age, lease age, retry class, and provider event family. Never expose webhook bodies, signatures, customer identifiers, payment data, or licence material.

## First safe actions

1. Confirm database readiness and whether durable leases are expiring normally.
2. Verify signature failures, duplicate rates, and provider availability as separate aggregates.
3. Trigger the signed drain endpoint once. A `202 accepted` response is not completion proof.
4. Keep checkout and entitlement elevation disabled if durable truth cannot be reconciled safely.

## Recovery and evidence

Observe the oldest-item age fall, reconcile a synthetic event end to end, and prove duplicate delivery remains idempotent. Record safe event-family counts, request IDs, lease outcomes, UTC times, and the final durable state.
