import "server-only";

import { requireBillingApplication } from "../server/runtime";

export interface GetInvoiceHandoffInput {
  /** Application-owned billing-history reference, never a Paddle transaction id. */
  reference: string;
}

export type GetInvoiceHandoffResult =
  | { state: "ready"; url: string; expiresAt: string }
  | { state: "not_found" }
  | { state: "degraded"; retryable: boolean; supportReference: string };

export type GetInvoiceHandoff = (
  input: GetInvoiceHandoffInput,
) => Promise<GetInvoiceHandoffResult>;

export const getInvoiceHandoff: GetInvoiceHandoff = async (input) =>
  requireBillingApplication().getInvoiceHandoff(input);
