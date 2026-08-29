import { createHash } from "node:crypto";

import { BillingError } from "../domain/errors";
import type {
  BillingEnvironment,
  MoneyAmount,
  NormalizedPaddleEvent,
  NormalizedPaddleResource,
  PaddleResourceKind,
} from "../domain/types";

type UnknownRecord = Record<string, unknown>;

function isUnknownRecord(value: unknown): value is UnknownRecord {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function record(value: unknown): UnknownRecord {
  return isUnknownRecord(value) ? value : {};
}

function text(value: unknown, maxLength = 200): string | null {
  return typeof value === "string" && value.length > 0 && value.length <= maxLength ? value : null;
}

function requiredText(value: unknown, field: string, maxLength = 200): string {
  const result = text(value, maxLength);
  if (result === null) {
    throw new BillingError("webhook_invalid", `Paddle event omitted ${field}`, {
      httpStatus: 400,
    });
  }
  return result;
}

function resourceKind(eventType: string): PaddleResourceKind {
  if (eventType.startsWith("transaction.")) return "transaction";
  if (eventType.startsWith("subscription.")) return "subscription";
  if (eventType.startsWith("adjustment.")) return "adjustment";
  return "unknown";
}

function stringArray(value: unknown): readonly UnknownRecord[] {
  return Array.isArray(value) ? value.map(record).slice(0, 100) : [];
}

function priceIds(data: UnknownRecord): readonly string[] {
  const ids = new Set<string>();
  for (const item of stringArray(data.items)) {
    const price = record(item.price);
    const id = text(price.id);
    if (id !== null) ids.add(id);
  }
  return [...ids];
}

function correlationId(data: UnknownRecord): string | null {
  const customData = record(data.customData);
  return text(
    customData.ipxease_checkout_correlation_id ?? customData.ipxeaseCheckoutCorrelationId,
    200,
  );
}

function money(data: UnknownRecord): MoneyAmount | null {
  const details = record(data.details);
  const totals = record(details.totals);
  const adjustmentTotals = record(data.totals);
  const amount = text(totals.total ?? adjustmentTotals.total, 40);
  const currencyCode = text(data.currencyCode, 3);
  return amount === null || currencyCode === null ? null : { amount, currencyCode };
}

function normalizedResource(eventType: string, data: UnknownRecord): NormalizedPaddleResource {
  const kind = resourceKind(eventType);
  const currentPeriod = record(data.currentBillingPeriod);
  const scheduledChange = record(data.scheduledChange);
  const resourceId = requiredText(data.id, "data.id");

  return {
    kind,
    id: resourceId,
    updatedAt: text(data.updatedAt),
    status: text(data.status, 80),
    customerId: text(data.customerId),
    subscriptionId: kind === "subscription" ? resourceId : text(data.subscriptionId),
    transactionId: kind === "transaction" ? resourceId : text(data.transactionId),
    priceIds: priceIds(data),
    nextBilledAt: text(data.nextBilledAt),
    currentPeriodEndsAt: text(currentPeriod.endsAt),
    scheduledChangeAction: text(scheduledChange.action, 80),
    scheduledChangeEffectiveAt: text(scheduledChange.effectiveAt),
    adjustmentAction: text(data.action, 80),
    adjustmentType: text(data.type, 80),
    amount: money(data),
    correlationId: correlationId(data),
  };
}

/**
 * Produces the minimum durable projection input. Email, address, payment method,
 * and the raw webhook body are deliberately excluded (ASVS V8.3/V14.2).
 */
export function normalizePaddleEvent(input: {
  event: unknown;
  rawBody: string;
  environment: BillingEnvironment;
}): NormalizedPaddleEvent {
  const candidate = record(input.event);
  const eventId = requiredText(candidate.eventId, "event_id");
  const eventType = requiredText(candidate.eventType, "event_type", 120);
  const occurredAt = requiredText(candidate.occurredAt, "occurred_at");
  if (!Number.isFinite(Date.parse(occurredAt))) {
    throw new BillingError("webhook_invalid", "Paddle event has an invalid occurrence time", {
      httpStatus: 400,
    });
  }

  return {
    provider: "paddle",
    environment: input.environment,
    eventId,
    eventType,
    occurredAt,
    notificationId: text(candidate.notificationId),
    bodyDigest: createHash("sha256").update(input.rawBody, "utf8").digest("hex"),
    resource: normalizedResource(eventType, record(candidate.data)),
  };
}
