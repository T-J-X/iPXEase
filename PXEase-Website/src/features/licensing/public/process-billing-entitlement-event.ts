import { enforceLicensingServerOnly } from "../server/only";
enforceLicensingServerOnly();

import type { ProcessBillingEntitlementResult } from "../application/process-billing-entitlement";
import { consumeInstalledBillingEntitlementEvent } from "../server/billing-entitlement-runtime";

/** Principal-free durable worker seam; W16 payload parsing happens internally. */
export function processBillingEntitlementEvent(
  input: unknown,
): Promise<ProcessBillingEntitlementResult> {
  return consumeInstalledBillingEntitlementEvent(input);
}

export type { ProcessBillingEntitlementResult };
