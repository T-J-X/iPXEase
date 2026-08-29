import "server-only";

import { requireBillingApplication } from "../server/runtime";

declare const customerPortalHandoffUrlBrand: unique symbol;

/** Minted only after W07 accepts the exact Paddle portal handoff policy. */
export type CustomerPortalHandoffUrl = string & {
  readonly [customerPortalHandoffUrlBrand]: "paddle.portal";
};

export type CreateCustomerPortalHandoffResult =
  | {
      state: "ready";
      url: CustomerPortalHandoffUrl;
      expiresAt: string | null;
    }
  | { state: "not_available" }
  | { state: "degraded"; retryable: boolean; supportReference: string }
  | { state: "manual_review"; supportReference: string };

export type CreateCustomerPortalHandoff = () => Promise<CreateCustomerPortalHandoffResult>;

export const createCustomerPortalHandoff: CreateCustomerPortalHandoff = async () =>
  requireBillingApplication().createCustomerPortalHandoff();
