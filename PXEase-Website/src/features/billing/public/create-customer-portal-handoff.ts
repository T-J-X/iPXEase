import "server-only";

import { requireBillingApplication } from "../server/runtime";

export type CreateCustomerPortalHandoffResult =
  | { state: "ready"; url: string; expiresAt: string | null }
  | { state: "not_available" }
  | { state: "degraded"; retryable: boolean; supportReference: string }
  | { state: "manual_review"; supportReference: string };

export type CreateCustomerPortalHandoff =
  () => Promise<CreateCustomerPortalHandoffResult>;

export const createCustomerPortalHandoff: CreateCustomerPortalHandoff =
  async () => requireBillingApplication().createCustomerPortalHandoff();
