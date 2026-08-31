import "server-only";

import type { GetBillingHistoryInput, GetBillingHistoryResult } from "./get-billing-history";
import type { BillingSummary } from "./get-billing-summary";
import { requireBillingApplication } from "../server/runtime";

export interface OrganisationBillingProjection {
  /** Application organisation resolved once from the authenticated principal. */
  readonly organisationId: string;
  readonly summary: BillingSummary;
  readonly history: GetBillingHistoryResult;
}

export type GetOrganisationBillingProjectionResult =
  | ({ state: "ready" } & OrganisationBillingProjection)
  | ({
      state: "manual_review";
      supportReference: string;
    } & OrganisationBillingProjection)
  | { state: "degraded"; retryable: boolean; supportReference: string };

export type GetOrganisationBillingProjection = (
  input?: GetBillingHistoryInput,
) => Promise<GetOrganisationBillingProjectionResult>;

/**
 * Resolves and authorises one organisation context for the complete read batch.
 * No owner, account, customer, subscription, transaction, or amount input is accepted.
 */
export const getOrganisationBillingProjection: GetOrganisationBillingProjection = async (
  input = {},
) => requireBillingApplication().getOrganisationBillingProjection(input);
