import "server-only";

// cspell:words trialing

import type { BillingInterruption } from "@/features/billing/public/billing-interruption";
import type { GetAccountEntitlementOverviewResult } from "@/features/billing/public/get-account-entitlement-overview";
import type {
  GetBillingHistoryResult,
  PublicBillingHistoryItem,
} from "@/features/billing/public/get-billing-history";
import type {
  BillingSummary,
  GetBillingSummaryResult,
} from "@/features/billing/public/get-billing-summary";
import type {
  GetPublicPricingResult,
  PublicPricingOffer,
} from "@/features/billing/public/get-public-pricing";
import { toLaunchOfferCode } from "@/features/billing/public/offer-selection";
import { createRequestId } from "@/lib/observability/request-id";
import { resolveRequestId } from "@/lib/security/safe-problem";

import type { AccountAccessState } from "../access-state";
import type {
  AccountReturnPath,
  BillingHistoryItemViewModel,
  BillingViewModel,
  PlanChangeOptionViewModel,
  SafeProblemViewModel,
} from "../types";

export function toBillingInterruptionAccess(
  interruption: BillingInterruption,
  returnPath: AccountReturnPath,
): AccountAccessState {
  switch (interruption.failure) {
    case "unauthenticated":
    case "session_expired":
      return {
        kind: "session_expired",
        signInPath: `/login?returnTo=${encodeURIComponent(returnPath)}`,
      };
    case "fresh_auth_required":
      return {
        kind: "step_up_required",
        requirement: "fresh_auth",
        returnPath,
      };
    case "mfa_required":
      return { kind: "step_up_required", requirement: "mfa", returnPath };
    case "forbidden":
    case "object_not_found_or_forbidden":
      return { kind: "forbidden", requestId: createRequestId() };
    case "invalid_request":
      return { kind: "error", requestId: createRequestId() };
    default:
      return unreachable(interruption.failure);
  }
}

function unreachable(value: never): never {
  throw new Error(`Unsupported billing interruption: ${String(value)}`);
}

function safeProblem(
  supportReference: string,
  retryable: boolean,
  detail = "Live billing data could not be checked. No portal or subscription change was started.",
): SafeProblemViewModel {
  return {
    detail,
    requestId: resolveRequestId(supportReference, createRequestId, "trusted"),
    retryable,
    title: retryable ? "Billing is temporarily unavailable" : "Billing needs review",
  };
}

function billingStatus(
  summary: BillingSummary,
  entitlement: GetAccountEntitlementOverviewResult,
): BillingViewModel["status"] {
  if (entitlement.state === "manual_review") {
    return "manual_review";
  }

  if (entitlement.state === "ready") {
    switch (entitlement.overview.entitlementState) {
      case "cancel_scheduled":
        return "cancel_scheduled";
      case "refunded":
        return "refunded";
      case "chargeback_hold":
      case "manual_review":
        return "manual_review";
      case "active":
      case "expired":
      case "paid_provisioning":
      case "past_due_grace":
      case "pending_payment":
      case "revoked":
      case null:
        break;
    }
  }

  const statuses = {
    active: "active",
    canceled: "cancelled",
    manual_review: "manual_review",
    none: "none",
    past_due: "past_due",
    paused: "paused",
    trialing: "trial",
  } as const satisfies Readonly<
    Record<BillingSummary["subscriptionStatus"], BillingViewModel["status"]>
  >;

  return statuses[summary.subscriptionStatus];
}

function billingInterval(summary: BillingSummary): string | null {
  if (summary.plan === null) {
    return null;
  }

  const intervals = {
    annual: "Annual",
    monthly: "Monthly",
    one_time: "One-time purchase",
  } as const;

  return intervals[summary.plan.billingTerm];
}

function recurringTotal(summary: BillingSummary): string | null {
  if (summary.recurringTotal === null) {
    return null;
  }

  return `${summary.recurringTotal.formattedTotal} · ${summary.recurringTotal.taxDisclosure}`;
}

function toHistoryItem(item: PublicBillingHistoryItem): BillingHistoryItemViewModel {
  return {
    description: item.description,
    id: item.reference,
    invoiceAvailable: item.invoiceAvailable,
    issuedAt: item.occurredAt,
    reference: item.reference,
    status: item.status,
    total: item.formattedTotal,
  };
}

function optionDescription(offer: PublicPricingOffer, source: "paddle" | "catalogue"): string {
  const cadence = {
    month: "per month",
    once: "one-time",
    year: "per year",
  } as const;
  const qualifier = offer.priceQualifier === "from" ? "From " : "";
  const sourceLabel =
    source === "paddle" ? "Live total" : "Catalogue reference; the preview reloads the live total";

  return `${qualifier}${offer.formattedTotal} ${cadence[offer.cadence]} · ${offer.taxDisclosure.label} · ${sourceLabel}`;
}

function planOptions(
  pricing: GetPublicPricingResult,
  summary: BillingSummary,
): readonly PlanChangeOptionViewModel[] {
  if (pricing.state !== "success" && pricing.state !== "fallback") {
    return [];
  }

  const currentCode =
    summary.plan === null
      ? null
      : toLaunchOfferCode(summary.plan.offerKey, summary.plan.billingTerm);

  return pricing.offers.flatMap((offer) => {
    const code = toLaunchOfferCode(offer.offerKey, offer.billingTerm);
    if (code === null || code === currentCode) {
      return [];
    }

    const allowed =
      summary.capabilities.canPreviewPlanChange &&
      summary.capabilities.allowedPlanChangeOfferCodes.includes(code);

    return [
      {
        description: `${optionDescription(offer, pricing.source)} · ${
          allowed
            ? "The server will recheck eligibility before creating the preview"
            : "This account is not currently eligible to change to this plan"
        }`,
        disabled: !allowed,
        id: code.replace(":", "-"),
        label: offer.displayName,
        value: code,
      },
    ];
  });
}

function unavailableModel(
  status: BillingViewModel["status"],
  problem: SafeProblemViewModel,
): BillingViewModel {
  return {
    accessEndsAt: null,
    availability: "degraded",
    billingInterval: null,
    canCancel: false,
    canChangePlan: false,
    canOpenPortal: false,
    history: [],
    planName: null,
    planChangeOptions: [],
    problem,
    recurringTotal: null,
    renewsAt: null,
    status,
  };
}

/** W16 remains the sole money, ownership, capability and mutation authority. */
export function toBillingViewModel(
  summaryResult: GetBillingSummaryResult,
  historyResult: GetBillingHistoryResult,
  pricingResult: GetPublicPricingResult,
  entitlementResult: GetAccountEntitlementOverviewResult,
): BillingViewModel {
  if (summaryResult.state === "degraded") {
    return unavailableModel(
      "unavailable",
      safeProblem(summaryResult.supportReference, summaryResult.retryable),
    );
  }

  const summary = summaryResult.summary;
  const manualReviewProblem =
    summaryResult.state === "manual_review"
      ? safeProblem(summaryResult.supportReference, false)
      : null;
  const history = historyResult.state === "ready" ? historyResult.items.map(toHistoryItem) : [];
  const historyProblem =
    historyResult.state === "degraded"
      ? safeProblem(historyResult.supportReference, historyResult.retryable)
      : null;
  const pricingProblem =
    pricingResult.state === "error"
      ? safeProblem(
          pricingResult.supportReference,
          pricingResult.retryable,
          "Live plan choices could not be checked. No plan preview was started.",
        )
      : null;
  const options = planOptions(pricingResult, summary);
  const mutationsAvailable = summaryResult.state === "ready";

  return {
    accessEndsAt: summary.cancellationEffectiveAt,
    availability: mutationsAvailable ? "ready" : "degraded",
    billingInterval: billingInterval(summary),
    canCancel: mutationsAvailable && summary.capabilities.canPreviewCancellation,
    canChangePlan:
      mutationsAvailable &&
      summary.capabilities.canPreviewPlanChange &&
      options.some((option) => !option.disabled),
    canOpenPortal: mutationsAvailable && summary.capabilities.canOpenCustomerPortal,
    history,
    planName: summary.plan?.displayName ?? null,
    planChangeOptions: options,
    problem: manualReviewProblem ?? historyProblem ?? pricingProblem,
    recurringTotal: recurringTotal(summary),
    renewsAt: summary.nextBilledAt,
    status: billingStatus(summary, entitlementResult),
  };
}
