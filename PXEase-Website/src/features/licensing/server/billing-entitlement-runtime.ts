import { enforceLicensingServerOnly } from "./only";
enforceLicensingServerOnly();

import {
  processBillingEntitlementEvent,
  type BillingEntitlementDependencies,
  type ProcessBillingEntitlementResult,
} from "../application/process-billing-entitlement";

let dependencies: BillingEntitlementDependencies | null = null;

export function installBillingEntitlementConsumer(
  nextDependencies: BillingEntitlementDependencies,
): void {
  if (dependencies !== null && dependencies !== nextDependencies) {
    throw new Error("The billing entitlement consumer is already installed");
  }
  dependencies = nextDependencies;
}

export function consumeInstalledBillingEntitlementEvent(
  input: unknown,
): Promise<ProcessBillingEntitlementResult> {
  if (dependencies === null) {
    throw new Error("The billing entitlement consumer is not installed");
  }
  return processBillingEntitlementEvent(dependencies, input);
}
