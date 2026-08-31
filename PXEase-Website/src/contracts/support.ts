import type { CurrentPrincipal } from "./auth";
import type { ActionResult } from "./problem";
import type { IsoDateTime, LocaleCode, OpaqueReference, RequestId, UUID } from "./shared";

export type SupportRequestId = UUID & { readonly __supportRequestId: true };

export const SUPPORT_CATEGORIES = [
  "pre_sales",
  "account",
  "billing",
  "licensing",
  "download",
  "technical",
  "security",
  "privacy",
  "other",
] as const;
export type SupportCategory = (typeof SUPPORT_CATEGORIES)[number];

export const SUPPORT_REQUEST_STATES = [
  "received",
  "triaged",
  "awaiting_customer",
  "in_progress",
  "resolved",
  "closed",
  "deletion_pending",
  "deleted",
] as const;
export type SupportRequestState = (typeof SUPPORT_REQUEST_STATES)[number];

export interface SubmitSupportRequestCommand {
  readonly principal: CurrentPrincipal;
  readonly requestId: RequestId;
  /** Client-generated opaque nonce. Persistence stores only its digest. */
  readonly idempotencyKey: OpaqueReference;
  readonly category: SupportCategory;
  readonly contactEmail: string;
  readonly displayName?: string;
  readonly subject: string;
  readonly message: string;
  readonly locale: LocaleCode;
  readonly consentToReply: true;
}

export interface SupportRequestReceiptDto {
  readonly reference: string;
  readonly disposition: "created" | "duplicate";
  readonly state: "received";
  readonly submittedAt: IsoDateTime;
  readonly responseExpectedBy?: IsoDateTime;
}

export type SubmitSupportRequestResult = ActionResult<SupportRequestReceiptDto>;

export interface PersistedSupportRequest {
  readonly id: SupportRequestId;
  readonly reference: string;
  readonly state: SupportRequestState;
  readonly createdAt: IsoDateTime;
  readonly retentionExpiresAt: IsoDateTime;
}
