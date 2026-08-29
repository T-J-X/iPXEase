import { createHmac } from "node:crypto";

import { FAKE_WEBHOOK_SECRET, fakeOffers } from "./fake-runtime";

export interface PaddleFixtureOptions {
  eventId?: string;
  eventType?: string;
  occurredAt?: string;
  updatedAt?: string;
  status?: string;
  customerId?: string;
  subscriptionId?: string | null;
  priceId?: string;
  correlationId?: string | null;
  scheduledChange?: { action: string; effectiveAt: string } | null;
  adjustmentAction?: string;
  adjustmentType?: string;
}

export function paddleEventBody(options: PaddleFixtureOptions = {}): string {
  const eventType = options.eventType ?? "subscription.updated";
  const resourceId = eventType.startsWith("transaction.")
    ? "txn_sandbox_fixture_0001"
    : eventType.startsWith("adjustment.")
      ? "adj_sandbox_fixture_0001"
      : (options.subscriptionId ?? "sub_sandbox_fixture_owner");
  return JSON.stringify({
    event_id: options.eventId ?? "evt_sandbox_fixture_0001",
    event_type: eventType,
    occurred_at: options.occurredAt ?? "2026-08-29T12:00:00.000Z",
    notification_id: "ntf_sandbox_fixture_0001",
    data: {
      id: resourceId,
      status: options.status ?? "active",
      customer_id: options.customerId ?? "ctm_sandbox_fixture_owner",
      subscription_id: eventType.startsWith("subscription.")
        ? undefined
        : options.subscriptionId === undefined
          ? "sub_sandbox_fixture_owner"
          : options.subscriptionId,
      transaction_id: eventType.startsWith("adjustment.")
        ? "txn_sandbox_fixture_0001"
        : undefined,
      currency_code: "GBP",
      updated_at:
        options.updatedAt ?? options.occurredAt ?? "2026-08-29T12:00:00.000Z",
      next_billed_at: "2026-09-29T12:00:00.000Z",
      current_billing_period: {
        starts_at: "2026-08-29T12:00:00.000Z",
        ends_at: "2026-09-29T12:00:00.000Z",
      },
      scheduled_change: options.scheduledChange ?? null,
      action: options.adjustmentAction,
      type: options.adjustmentType,
      items: [
        {
          quantity: 1,
          price: { id: options.priceId ?? fakeOffers[1]!.vendorPriceId },
        },
      ],
      custom_data:
        options.correlationId === null
          ? null
          : {
              ipxease_checkout_correlation_id:
                options.correlationId ?? "checkout_000001_fixture_token",
            },
      details: { totals: { total: "1500", tax: "0" } },
      totals: { total: "1500" },
    },
  });
}

export function signedPaddleFixture(
  options: PaddleFixtureOptions & { timestampSeconds?: number } = {},
): { rawBody: string; signature: string; receivedAt: Date } {
  const timestampSeconds = options.timestampSeconds ?? 1_777_464_000;
  const rawBody = paddleEventBody(options);
  const signature = createHmac("sha256", FAKE_WEBHOOK_SECRET)
    .update(`${timestampSeconds}:${rawBody}`, "utf8")
    .digest("hex");
  return {
    rawBody,
    signature: `ts=${timestampSeconds};h1=${signature}`,
    receivedAt: new Date(timestampSeconds * 1_000),
  };
}
