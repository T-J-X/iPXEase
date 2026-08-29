import "server-only";

import type { BillingActionOutcome } from "./outcomes";
import { requireBillingApplication } from "../server/runtime";

export interface CancelSubscriptionInput {
  /** Opaque, short-lived, account-bound token returned by previewCancellation. */
  previewToken: string;
}

export type CancelSubscriptionResult =
  BillingActionOutcome | { state: "preview_expired" };

export type CancelSubscription = (
  input: CancelSubscriptionInput,
) => Promise<CancelSubscriptionResult>;

export const cancelSubscription: CancelSubscription = async (input) =>
  requireBillingApplication().cancelSubscription(input);
