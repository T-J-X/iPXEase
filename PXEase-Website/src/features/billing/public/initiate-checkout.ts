import "server-only";

import type { BillingTerm, PublicOfferKey } from "./offer-selection";
import { requireBillingApplication } from "../server/runtime";

export interface InitiateCheckoutInput {
  offerKey: PublicOfferKey;
  billingTerm: BillingTerm;
}

export type InitiateCheckoutResult =
  | {
      state: "ready";
      checkoutUrl: string;
      correlationId: string;
      completionState: "pending_webhook";
    }
  | {
      state: "pending_reconciliation";
      correlationId: string;
      retryAfterSeconds: number;
    }
  | { state: "prelaunch_disabled" }
  | { state: "unavailable"; retryable: boolean; supportReference: string };

export type InitiateCheckout = (
  input: InitiateCheckoutInput,
) => Promise<InitiateCheckoutResult>;

export const initiateCheckout: InitiateCheckout = async (input) =>
  requireBillingApplication().initiateCheckout(input);
