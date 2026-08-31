import "server-only";

import { requireBillingApplication } from "../server/runtime";

export interface GetBillingHistoryInput {
  cursor?: string;
}

export interface PublicBillingHistoryItem {
  reference: string;
  occurredAt: string;
  description: string;
  status: "paid" | "completed" | "refunded" | "partially_refunded" | "disputed";
  formattedTotal: string;
  invoiceAvailable: boolean;
}

export type GetBillingHistoryResult =
  | {
      state: "ready";
      source: "paddle" | "projection";
      items: readonly PublicBillingHistoryItem[];
      nextCursor: string | null;
    }
  | { state: "degraded"; retryable: boolean; supportReference: string };

export type GetBillingHistory = (
  input?: GetBillingHistoryInput,
) => Promise<GetBillingHistoryResult>;

export const getBillingHistory: GetBillingHistory = async (input = {}) =>
  requireBillingApplication().getBillingHistory(input);
