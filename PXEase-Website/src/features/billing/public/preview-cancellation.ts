import "server-only";

import { requireBillingApplication } from "../server/runtime";

export type PreviewCancellationResult =
  | {
      state: "ready";
      previewToken: string;
      accessEndsAt: string;
      effectiveAt: string;
      expiresAt: string;
      effect: "cancel_at_period_end";
    }
  | { state: "not_available"; reason: "no_subscription" | "already_scheduled" }
  | { state: "degraded"; retryable: boolean; supportReference: string }
  | { state: "manual_review"; supportReference: string };

export type PreviewCancellation = () => Promise<PreviewCancellationResult>;

export const previewCancellation: PreviewCancellation = async () =>
  requireBillingApplication().previewCancellation();
