import "server-only";

import type { BillingTerm, LaunchOfferCode, PublicOfferKey } from "./offer-selection";
import { requireBillingApplication } from "../server/runtime";

export interface BillingSummary {
  plan: {
    offerKey: PublicOfferKey;
    billingTerm: BillingTerm;
    displayName: string;
  } | null;
  subscriptionStatus:
    "none" | "trialing" | "active" | "past_due" | "paused" | "canceled" | "manual_review";
  recurringTotal: {
    formattedTotal: string;
    cadence: "month" | "year";
    taxDisclosure: string;
  } | null;
  nextBilledAt: string | null;
  currentPeriodEndsAt: string | null;
  cancellationEffectiveAt: string | null;
  lastReconciledAt: string | null;
  capabilities: {
    canOpenCustomerPortal: boolean;
    canPreviewPlanChange: boolean;
    allowedPlanChangeOfferCodes: readonly LaunchOfferCode[];
    canPreviewCancellation: boolean;
  };
}

export type GetBillingSummaryResult =
  | { state: "ready"; summary: BillingSummary }
  | { state: "degraded"; retryable: boolean; supportReference: string }
  | {
      state: "manual_review";
      summary: BillingSummary;
      supportReference: string;
    };

export type GetBillingSummary = () => Promise<GetBillingSummaryResult>;

export const getBillingSummary: GetBillingSummary = async () =>
  requireBillingApplication().getBillingSummary();
