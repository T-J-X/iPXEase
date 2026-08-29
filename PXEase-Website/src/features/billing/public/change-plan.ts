import "server-only";

import type { BillingActionOutcome } from "./outcomes";
import { requireBillingApplication } from "../server/runtime";

export interface ChangePlanInput {
  /** Opaque, short-lived, account-bound token returned by previewPlanChange. */
  previewToken: string;
}

export type ChangePlanResult =
  BillingActionOutcome | { state: "preview_expired" };

export type ChangePlan = (input: ChangePlanInput) => Promise<ChangePlanResult>;

export const changePlan: ChangePlan = async (input) =>
  requireBillingApplication().changePlan(input);
