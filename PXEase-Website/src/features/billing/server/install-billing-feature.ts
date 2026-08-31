import { createBillingApplication } from "../application/create-billing-application";
import type { BillingDependencies } from "../application/ports";
import {
  installBillingApplication,
  installBillingHttpSecurity,
  type BillingHttpSecurity,
} from "./runtime";
import { installBillingDependencies } from "./server-dependencies";

/** Exact W00 composition entry point; call once in the server-only bootstrap. */
export function installBillingFeature(input: {
  dependencies: BillingDependencies;
  httpSecurity: BillingHttpSecurity;
}): void {
  installBillingDependencies(input.dependencies);
  installBillingApplication(createBillingApplication(input.dependencies));
  installBillingHttpSecurity(input.httpSecurity);
}
