# Provisioning reconciliation

## Signal

Use aggregate age and stage for paid orders waiting on licence provisioning. Never use purchaser identity, transaction IDs, keys, activation fingerprints, or payment fields as metric labels.

## First safe actions

1. Confirm the durable commerce event exists and was verified before changing any entitlement.
2. Check licensing-provider health and retry classification without replaying a non-idempotent call.
3. Keep the user state at “Payment is confirmed; licence setup is still reconciling.” Do not ask the customer to pay again.
4. Disable new checkout or licence elevation independently if reconciliation cannot be bounded.

## Recovery and evidence

Reconcile a synthetic order, verify exactly one entitlement, confirm customer-visible state, and drain the oldest age to its normal range. Record opaque safe references, UTC times, switch state, and durable audit outcomes.
