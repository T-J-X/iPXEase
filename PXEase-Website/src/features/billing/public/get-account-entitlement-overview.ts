import "server-only";

import type { BillingTerm, PublicOfferKey } from "./offer-selection";
import type { ProvisioningOutcome } from "./outcomes";
import type { EntitlementState as DomainEntitlementState } from "../domain/types";
import { requireBillingApplication } from "../server/runtime";

export type EntitlementState = DomainEntitlementState;

export interface AccountEntitlementOverview {
  plan: {
    offerKey: PublicOfferKey;
    billingTerm: BillingTerm;
    displayName: string;
  } | null;
  entitlement: ProvisioningOutcome;
  /** Authoritative billing projection; consumers must not infer this from health. */
  entitlementState: EntitlementState | null;
  accessEndsAt: string | null;
  graceEndsAt: string | null;
  cancellationEffectiveAt: string | null;
}

export type GetAccountEntitlementOverviewResult =
  | { state: "ready"; overview: AccountEntitlementOverview }
  | { state: "degraded"; retryable: boolean; supportReference: string }
  | {
      state: "manual_review";
      overview: AccountEntitlementOverview;
      supportReference: string;
    };

export type GetAccountEntitlementOverview =
  () => Promise<GetAccountEntitlementOverviewResult>;

export const getAccountEntitlementOverview: GetAccountEntitlementOverview =
  async () => requireBillingApplication().getAccountEntitlementOverview();
