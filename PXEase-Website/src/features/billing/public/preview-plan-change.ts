import "server-only";

import type { BillingTerm, PublicOfferKey } from "./offer-selection";
import { requireBillingApplication } from "../server/runtime";

export interface PreviewPlanChangeInput {
  offerKey: PublicOfferKey;
  billingTerm: BillingTerm;
}

export type PreviewPlanChangeResult =
  | {
      state: "ready";
      previewToken: string;
      target: {
        offerKey: PublicOfferKey;
        billingTerm: BillingTerm;
        displayName: string;
      };
      chargeNow: { formattedTotal: string; taxDisclosure: string } | null;
      nextCharge: {
        formattedTotal: string;
        at: string;
        taxDisclosure: string;
      } | null;
      effectiveAt: string;
      expiresAt: string;
    }
  | {
      state: "not_available";
      reason: "no_subscription" | "same_plan" | "unsupported_change";
    }
  | { state: "degraded"; retryable: boolean; supportReference: string }
  | { state: "manual_review"; supportReference: string };

export type PreviewPlanChange = (
  input: PreviewPlanChangeInput,
) => Promise<PreviewPlanChangeResult>;

export const previewPlanChange: PreviewPlanChange = async (input) =>
  requireBillingApplication().previewPlanChange(input);
