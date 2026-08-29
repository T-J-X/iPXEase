// cspell:words trialing

/** Compile-only W16 public contract doubles. Never imported by production code. */
export interface BillingSummary {
  readonly plan: Readonly<{
    offerKey: "personal" | "pro" | "business";
    billingTerm: "one_time" | "monthly" | "annual";
    displayName: string;
  }> | null;
  readonly subscriptionStatus:
    "none" | "trialing" | "active" | "past_due" | "paused" | "canceled" | "manual_review";
  readonly recurringTotal: Readonly<{
    formattedTotal: string;
    cadence: "month" | "year";
    taxDisclosure: string;
  }> | null;
  readonly nextBilledAt: string | null;
  readonly currentPeriodEndsAt: string | null;
  readonly cancellationEffectiveAt: string | null;
  readonly lastReconciledAt: string | null;
  readonly capabilities: Readonly<{
    canOpenCustomerPortal: boolean;
    canPreviewPlanChange: boolean;
    allowedPlanChangeOfferCodes: readonly string[];
    canPreviewCancellation: boolean;
  }>;
}

export type GetBillingSummaryResult =
  | Readonly<{ state: "ready"; summary: BillingSummary }>
  | Readonly<{
      state: "degraded";
      retryable: boolean;
      supportReference: string;
    }>
  | Readonly<{
      state: "manual_review";
      summary: BillingSummary;
      supportReference: string;
    }>;

export interface GetBillingHistoryInput {
  readonly cursor?: string;
}

export interface PublicBillingHistoryItem {
  readonly reference: string;
  readonly occurredAt: string;
  readonly description: string;
  readonly status: "paid" | "completed" | "refunded" | "partially_refunded" | "disputed";
  readonly formattedTotal: string;
  readonly invoiceAvailable: boolean;
}

export type GetBillingHistoryResult =
  | Readonly<{
      state: "ready";
      source: "paddle" | "projection";
      items: readonly PublicBillingHistoryItem[];
      nextCursor: string | null;
    }>
  | Readonly<{
      state: "degraded";
      retryable: boolean;
      supportReference: string;
    }>;

export interface OrganisationBillingProjection {
  readonly organisationId: string;
  readonly summary: BillingSummary;
  readonly history: GetBillingHistoryResult;
}

export type GetOrganisationBillingProjectionResult =
  | (Readonly<{ state: "ready" }> & OrganisationBillingProjection)
  | (Readonly<{ state: "manual_review"; supportReference: string }> & OrganisationBillingProjection)
  | Readonly<{
      state: "degraded";
      retryable: boolean;
      supportReference: string;
    }>;

export interface GetInvoiceHandoffInput {
  readonly reference: string;
}

export type GetInvoiceHandoffResult =
  | Readonly<{ state: "ready"; url: string; expiresAt: string }>
  | Readonly<{ state: "not_found" }>
  | Readonly<{
      state: "degraded";
      retryable: boolean;
      supportReference: string;
    }>;

declare const customerPortalHandoffUrlBrand: unique symbol;

export type CustomerPortalHandoffUrl = string & {
  readonly [customerPortalHandoffUrlBrand]: "paddle.portal";
};

export type CreateCustomerPortalHandoffResult =
  | Readonly<{ state: "ready"; url: CustomerPortalHandoffUrl; expiresAt: string | null }>
  | Readonly<{ state: "not_available" }>
  | Readonly<{
      state: "degraded";
      retryable: boolean;
      supportReference: string;
    }>
  | Readonly<{ state: "manual_review"; supportReference: string }>;

export type BillingInterruptionFailure =
  | "unauthenticated"
  | "session_expired"
  | "fresh_auth_required"
  | "mfa_required"
  | "forbidden"
  | "object_not_found_or_forbidden"
  | "invalid_request";

export interface BillingInterruption {
  readonly state: "interrupted";
  readonly failure: BillingInterruptionFailure;
}

export type BillingResultWithInterruption<T> = T | BillingInterruption;

export declare function getBillingSummary(): Promise<GetBillingSummaryResult>;

export declare function getBillingHistory(
  input?: GetBillingHistoryInput,
): Promise<GetBillingHistoryResult>;

export declare function getOrganisationBillingProjection(
  input?: GetBillingHistoryInput,
): Promise<GetOrganisationBillingProjectionResult>;

export declare function getInvoiceHandoff(
  input: GetInvoiceHandoffInput,
): Promise<GetInvoiceHandoffResult>;

export declare function createCustomerPortalHandoff(): Promise<CreateCustomerPortalHandoffResult>;

export declare function captureBillingInterruption<T>(
  operation: () => Promise<T>,
): Promise<BillingResultWithInterruption<T>>;
