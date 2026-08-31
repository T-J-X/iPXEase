import { deterministicShuffle } from "./deterministic";

/*
 * integration-seam: W05 owns canonical billing/licensing event contracts under
 * @/contracts/billing and @/contracts/licensing. These event envelopes are
 * deliberately minimal transport fixtures and never enter production code.
 */

export type SyntheticVendor = "paddle" | "keygen";

export interface SyntheticVendorEvent {
  readonly provider: SyntheticVendor;
  readonly environment: "sandbox";
  readonly eventId: string;
  readonly eventType: string;
  readonly occurredAt: string;
  readonly safeObjectId: string;
}

export interface Delivery<T> {
  readonly deliveryId: string;
  readonly event: T;
  readonly delayMilliseconds: number;
  readonly duplicateOf?: string;
}

export const orderedVendorEvents = [
  {
    provider: "paddle",
    environment: "sandbox",
    eventId: "evt-synthetic-paddle-0001",
    eventType: "transaction.completed",
    occurredAt: "2026-08-29T09:00:01.000Z",
    safeObjectId: "txn-synthetic-0001",
  },
  {
    provider: "keygen",
    environment: "sandbox",
    eventId: "evt-synthetic-keygen-0001",
    eventType: "license.created",
    occurredAt: "2026-08-29T09:00:02.000Z",
    safeObjectId: "lic-synthetic-0001",
  },
  {
    provider: "paddle",
    environment: "sandbox",
    eventId: "evt-synthetic-paddle-0002",
    eventType: "subscription.updated",
    occurredAt: "2026-08-29T09:05:00.000Z",
    safeObjectId: "sub-synthetic-0001",
  },
] as const satisfies readonly SyntheticVendorEvent[];

export function buildAdversarialDeliveries<T extends { readonly eventId: string }>(
  events: readonly T[],
  options: {
    readonly seed?: number;
    readonly duplicateEventIds?: readonly string[];
    readonly delayStepMilliseconds?: number;
  } = {},
): Delivery<T>[] {
  const seed = options.seed ?? 20_260_829;
  const duplicateIds = new Set(options.duplicateEventIds ?? []);
  const delayStep = options.delayStepMilliseconds ?? 125;
  const deliveries: Delivery<T>[] = [];

  for (const event of events) {
    const deliveryId = `delivery-${event.eventId}`;
    deliveries.push({ deliveryId, event, delayMilliseconds: 0 });
    if (duplicateIds.has(event.eventId)) {
      deliveries.push({
        deliveryId: `${deliveryId}-duplicate`,
        event,
        delayMilliseconds: delayStep,
        duplicateOf: deliveryId,
      });
    }
  }

  return deterministicShuffle(deliveries, seed).map((delivery, index) => ({
    ...delivery,
    delayMilliseconds: delivery.delayMilliseconds + index * delayStep,
  }));
}
