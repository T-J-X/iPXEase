"use server";

import { redirect } from "next/navigation";

import {
  captureBillingInterruption,
  type BillingInterruption,
  type BillingResultWithInterruption,
} from "@/features/billing/public/billing-interruption";
import {
  cancelSubscription,
  type CancelSubscriptionResult,
} from "@/features/billing/public/cancel-subscription";
import { changePlan, type ChangePlanResult } from "@/features/billing/public/change-plan";
import {
  createCustomerPortalHandoff,
  type CreateCustomerPortalHandoffResult,
} from "@/features/billing/public/create-customer-portal-handoff";
import { parseLaunchOfferCode, toLaunchOfferCode } from "@/features/billing/public/offer-selection";
import {
  previewCancellation,
  type PreviewCancellationResult,
} from "@/features/billing/public/preview-cancellation";
import {
  previewPlanChange,
  type PreviewPlanChangeResult,
} from "@/features/billing/public/preview-plan-change";
import { createRequestId } from "@/lib/observability/request-id";
import {
  mapSecurityFailure,
  problemActionResult,
  resolveRequestId,
  successActionResult,
  validationActionResult,
  type SafeFieldErrorCode,
} from "@/lib/security/safe-problem";

import type {
  AccountActionResult,
  AccountFormAction,
  CancellationPreviewViewModel,
  PlanChangePreviewViewModel,
} from "../types";
import { containsAsciiControlCharacter } from "../presentation";
import { refreshAccountPaths } from "./account-revalidation";

const BILLING_PROJECTION_PATHS = ["/account/billing", "/account"] as const;
const INVALID_OPTIONAL_VALUE = Symbol("invalid-optional-value");

type ReadyPlanPreview = Extract<PreviewPlanChangeResult, { state: "ready" }>;
type ReadyCancellationPreview = Extract<PreviewCancellationResult, { state: "ready" }>;

interface ExpectedPlanReview {
  readonly targetOffer: string;
  readonly targetLabel: string;
  readonly chargeNow: string | null;
  readonly chargeNowTaxDisclosure: string | null;
  readonly nextCharge: string | null;
  readonly nextChargeAt: string | null;
  readonly nextChargeTaxDisclosure: string | null;
  readonly effectiveAt: string;
}

interface ExpectedCancellationReview {
  readonly accessEndsAt: string;
  readonly effectiveAt: string;
}

function problemResult<Data = never>(
  failure: Parameters<typeof mapSecurityFailure>[0],
  options: Readonly<{
    supportReference?: string;
    retryAfterSeconds?: number;
  }> = {},
): AccountActionResult<Data> {
  const requestId =
    options.supportReference === undefined
      ? createRequestId()
      : resolveRequestId(options.supportReference, createRequestId, "trusted");
  const problem = mapSecurityFailure(
    failure,
    requestId,
    options.retryAfterSeconds === undefined ? {} : { retryAfterSeconds: options.retryAfterSeconds },
  );

  return problemActionResult<Data>(problem);
}

function interruptionResult<Data = never>(
  interruption: BillingInterruption,
): AccountActionResult<Data> {
  return problemResult<Data>(interruption.failure);
}

function validationResult<Data = never>(
  fieldErrors: Readonly<Record<string, readonly SafeFieldErrorCode[] | undefined>>,
): AccountActionResult<Data> {
  const requestId = createRequestId();
  return validationActionResult(mapSecurityFailure("validation_failed", requestId), fieldErrors);
}

function formText(formData: FormData, name: string, maximumLength = 512): string | null {
  const value = formData.get(name);
  if (
    typeof value !== "string" ||
    value.length === 0 ||
    value.length > maximumLength ||
    containsAsciiControlCharacter(value)
  ) {
    return null;
  }

  return value;
}

function optionalFormText(
  formData: FormData,
  name: string,
  maximumLength = 512,
): string | null | typeof INVALID_OPTIONAL_VALUE {
  const value = formData.get(name);
  if (
    typeof value !== "string" ||
    value.length > maximumLength ||
    containsAsciiControlCharacter(value)
  ) {
    return INVALID_OPTIONAL_VALUE;
  }

  return value === "" ? null : value;
}

function safeDisplayText(value: string, maximumLength = 512): string | null {
  return value.length > 0 && value.length <= maximumLength && !containsAsciiControlCharacter(value)
    ? value
    : null;
}

function safePreviewToken(value: string): string | null {
  return value.length > 0 && value.length <= 512 && !containsAsciiControlCharacter(value)
    ? value
    : null;
}

function validIsoDate(value: string): boolean {
  return (
    value.length > 0 &&
    value.length <= 64 &&
    !containsAsciiControlCharacter(value) &&
    Number.isFinite(Date.parse(value))
  );
}

function validPreviewExpiry(value: string): boolean {
  if (!validIsoDate(value)) {
    return false;
  }

  const expiresAt = Date.parse(value);
  const remaining = expiresAt - Date.now();
  return Number.isFinite(expiresAt) && remaining > 0 && remaining <= 20 * 60_000;
}

function toPlanPreviewViewModel(
  result: ReadyPlanPreview,
  targetOffer: string,
): PlanChangePreviewViewModel | null {
  const previewToken = safePreviewToken(result.previewToken);
  const targetLabel = safeDisplayText(result.target.displayName, 200);
  const chargeNow =
    result.chargeNow === null ? null : safeDisplayText(result.chargeNow.formattedTotal);
  const chargeNowTaxDisclosure =
    result.chargeNow === null ? null : safeDisplayText(result.chargeNow.taxDisclosure);
  const nextCharge =
    result.nextCharge === null ? null : safeDisplayText(result.nextCharge.formattedTotal);
  const nextChargeTaxDisclosure =
    result.nextCharge === null ? null : safeDisplayText(result.nextCharge.taxDisclosure);

  if (
    previewToken === null ||
    targetLabel === null ||
    (result.chargeNow !== null && (chargeNow === null || chargeNowTaxDisclosure === null)) ||
    (result.nextCharge !== null && (nextCharge === null || nextChargeTaxDisclosure === null)) ||
    !validIsoDate(result.effectiveAt) ||
    !validPreviewExpiry(result.expiresAt) ||
    (result.nextCharge !== null && !validIsoDate(result.nextCharge.at))
  ) {
    return null;
  }

  return {
    chargeNow,
    chargeNowTaxDisclosure,
    effectiveAt: result.effectiveAt,
    expiresAt: result.expiresAt,
    nextCharge,
    nextChargeAt: result.nextCharge?.at ?? null,
    nextChargeTaxDisclosure,
    targetLabel,
    targetOffer,
  };
}

function toCancellationPreviewViewModel(
  result: ReadyCancellationPreview,
): CancellationPreviewViewModel | null {
  if (
    safePreviewToken(result.previewToken) === null ||
    !validIsoDate(result.accessEndsAt) ||
    !validIsoDate(result.effectiveAt) ||
    !validPreviewExpiry(result.expiresAt)
  ) {
    return null;
  }

  return {
    accessEndsAt: result.accessEndsAt,
    effectiveAt: result.effectiveAt,
    expiresAt: result.expiresAt,
  };
}

function readExpectedPlanReview(
  formData: FormData,
  targetOffer: string,
): ExpectedPlanReview | null {
  const chargeNow = optionalFormText(formData, "expectedChargeNow");
  const targetLabel = formText(formData, "expectedTargetLabel", 200);
  const chargeNowTaxDisclosure = optionalFormText(formData, "expectedChargeNowTaxDisclosure");
  const nextCharge = optionalFormText(formData, "expectedNextCharge");
  const nextChargeAt = optionalFormText(formData, "expectedNextChargeAt", 64);
  const nextChargeTaxDisclosure = optionalFormText(formData, "expectedNextChargeTaxDisclosure");
  const effectiveAt = formText(formData, "expectedEffectiveAt", 64);
  const expiresAt = formText(formData, "expectedExpiresAt", 64);

  if (
    chargeNow === INVALID_OPTIONAL_VALUE ||
    targetLabel === null ||
    chargeNowTaxDisclosure === INVALID_OPTIONAL_VALUE ||
    nextCharge === INVALID_OPTIONAL_VALUE ||
    nextChargeAt === INVALID_OPTIONAL_VALUE ||
    nextChargeTaxDisclosure === INVALID_OPTIONAL_VALUE ||
    effectiveAt === null ||
    expiresAt === null ||
    !validIsoDate(effectiveAt) ||
    (nextChargeAt !== null && !validIsoDate(nextChargeAt)) ||
    !validPreviewExpiry(expiresAt)
  ) {
    return null;
  }

  return {
    chargeNow,
    chargeNowTaxDisclosure,
    effectiveAt,
    nextCharge,
    nextChargeAt,
    nextChargeTaxDisclosure,
    targetLabel,
    targetOffer,
  };
}

function readExpectedCancellationReview(formData: FormData): ExpectedCancellationReview | null {
  const accessEndsAt = formText(formData, "expectedAccessEndsAt", 64);
  const effectiveAt = formText(formData, "expectedEffectiveAt", 64);
  const expiresAt = formText(formData, "expectedExpiresAt", 64);

  if (
    accessEndsAt === null ||
    effectiveAt === null ||
    expiresAt === null ||
    !validIsoDate(accessEndsAt) ||
    !validIsoDate(effectiveAt) ||
    !validPreviewExpiry(expiresAt)
  ) {
    return null;
  }

  return { accessEndsAt, effectiveAt };
}

function planReviewStillMatches(
  expected: ExpectedPlanReview,
  current: PlanChangePreviewViewModel,
): boolean {
  return (
    expected.targetOffer === current.targetOffer &&
    expected.targetLabel === current.targetLabel &&
    expected.chargeNow === current.chargeNow &&
    expected.chargeNowTaxDisclosure === current.chargeNowTaxDisclosure &&
    expected.nextCharge === current.nextCharge &&
    expected.nextChargeAt === current.nextChargeAt &&
    expected.nextChargeTaxDisclosure === current.nextChargeTaxDisclosure &&
    expected.effectiveAt === current.effectiveAt
  );
}

function cancellationReviewStillMatches(
  expected: ExpectedCancellationReview,
  current: CancellationPreviewViewModel,
): boolean {
  return (
    expected.accessEndsAt === current.accessEndsAt && expected.effectiveAt === current.effectiveAt
  );
}

function completedBillingMutation(): AccountActionResult {
  refreshAccountPaths(BILLING_PROJECTION_PATHS);
  return successActionResult({ completed: true, refresh: "required" }, createRequestId());
}

export const openAccountCustomerPortalAction: AccountFormAction = async () => {
  let result: BillingResultWithInterruption<CreateCustomerPortalHandoffResult>;
  try {
    result = await captureBillingInterruption(() => createCustomerPortalHandoff());
  } catch {
    return problemResult("internal");
  }

  switch (result.state) {
    case "interrupted":
      return interruptionResult(result);
    case "ready":
      // The purpose-specific W16 facade validates the exact configured portal
      // origin/path. W14 must not replace it with a broader hostname policy.
      return redirect(result.url);
    case "not_available":
      return problemResult("conflict");
    case "degraded":
      return problemResult("dependency_unavailable", {
        supportReference: result.supportReference,
      });
    case "manual_review":
      return problemResult("conflict", {
        supportReference: result.supportReference,
      });
    default:
      return unreachable(result);
  }
};

export const previewAccountPlanChangeAction: AccountFormAction<PlanChangePreviewViewModel> = async (
  _previousState,
  formData,
) => {
  const selection = parseLaunchOfferCode(formData.get("targetOffer"));
  const targetOffer =
    selection === null ? null : toLaunchOfferCode(selection.offerKey, selection.billingTerm);
  if (selection === null || targetOffer === null) {
    return validationResult({ targetOffer: ["invalid"] });
  }

  let result: BillingResultWithInterruption<PreviewPlanChangeResult>;
  try {
    result = await captureBillingInterruption(() => previewPlanChange(selection));
  } catch {
    return problemResult("internal");
  }

  switch (result.state) {
    case "interrupted":
      return interruptionResult(result);
    case "ready": {
      const preview = toPlanPreviewViewModel(result, targetOffer);
      if (preview === null) {
        return problemResult("internal");
      }

      return successActionResult(preview, createRequestId());
    }
    case "not_available":
      return problemResult("conflict");
    case "degraded":
      return problemResult("dependency_unavailable", {
        supportReference: result.supportReference,
      });
    case "manual_review":
      return problemResult("conflict", {
        supportReference: result.supportReference,
      });
    default:
      return unreachable(result);
  }
};

export const applyAccountPlanChangeAction: AccountFormAction = async (_previousState, formData) => {
  const selection = parseLaunchOfferCode(formData.get("targetOffer"));
  const targetOffer =
    selection === null ? null : toLaunchOfferCode(selection.offerKey, selection.billingTerm);
  if (selection === null || targetOffer === null) {
    return validationResult({ targetOffer: ["invalid"] });
  }
  const expected = readExpectedPlanReview(formData, targetOffer);
  if (expected === null) {
    return validationResult({ confirmation: ["invalid"] });
  }

  let latestPreview: BillingResultWithInterruption<PreviewPlanChangeResult>;
  try {
    latestPreview = await captureBillingInterruption(() => previewPlanChange(selection));
  } catch {
    return problemResult("internal");
  }

  switch (latestPreview.state) {
    case "interrupted":
      return interruptionResult(latestPreview);
    case "not_available":
      return problemResult("conflict");
    case "degraded":
      return problemResult("dependency_unavailable", {
        supportReference: latestPreview.supportReference,
      });
    case "manual_review":
      return problemResult("conflict", {
        supportReference: latestPreview.supportReference,
      });
    case "ready": {
      const current = toPlanPreviewViewModel(latestPreview, targetOffer);
      const previewToken = safePreviewToken(latestPreview.previewToken);
      if (current === null || previewToken === null || !planReviewStillMatches(expected, current)) {
        return problemResult(current === null ? "internal" : "conflict");
      }

      let applied: BillingResultWithInterruption<ChangePlanResult>;
      try {
        applied = await captureBillingInterruption(() => changePlan({ previewToken }));
      } catch {
        return problemResult("internal");
      }

      switch (applied.state) {
        case "interrupted":
          return interruptionResult(applied);
        case "applied":
          return completedBillingMutation();
        case "preview_expired":
          return problemResult("conflict");
        case "pending":
          refreshAccountPaths(BILLING_PROJECTION_PATHS);
          return problemResult("dependency_unavailable", {
            retryAfterSeconds: applied.retryAfterSeconds,
            supportReference: applied.supportReference,
          });
        case "degraded":
          return problemResult("dependency_unavailable", {
            supportReference: applied.supportReference,
          });
        case "manual_review":
          return problemResult("conflict", {
            supportReference: applied.supportReference,
          });
        default:
          return unreachable(applied);
      }
    }
    default:
      return unreachable(latestPreview);
  }
};

export const previewAccountCancellationAction: AccountFormAction<
  CancellationPreviewViewModel
> = async () => {
  let result: BillingResultWithInterruption<PreviewCancellationResult>;
  try {
    result = await captureBillingInterruption(() => previewCancellation());
  } catch {
    return problemResult("internal");
  }

  switch (result.state) {
    case "interrupted":
      return interruptionResult(result);
    case "ready": {
      const preview = toCancellationPreviewViewModel(result);
      if (preview === null) {
        return problemResult("internal");
      }

      return successActionResult(preview, createRequestId());
    }
    case "not_available":
      return problemResult("conflict");
    case "degraded":
      return problemResult("dependency_unavailable", {
        supportReference: result.supportReference,
      });
    case "manual_review":
      return problemResult("conflict", {
        supportReference: result.supportReference,
      });
    default:
      return unreachable(result);
  }
};

export const applyAccountCancellationAction: AccountFormAction = async (
  _previousState,
  formData,
) => {
  const expected = readExpectedCancellationReview(formData);
  if (expected === null) {
    return validationResult({ confirmation: ["invalid"] });
  }

  let latestPreview: BillingResultWithInterruption<PreviewCancellationResult>;
  try {
    latestPreview = await captureBillingInterruption(() => previewCancellation());
  } catch {
    return problemResult("internal");
  }

  switch (latestPreview.state) {
    case "interrupted":
      return interruptionResult(latestPreview);
    case "not_available":
      return problemResult("conflict");
    case "degraded":
      return problemResult("dependency_unavailable", {
        supportReference: latestPreview.supportReference,
      });
    case "manual_review":
      return problemResult("conflict", {
        supportReference: latestPreview.supportReference,
      });
    case "ready": {
      const current = toCancellationPreviewViewModel(latestPreview);
      const previewToken = safePreviewToken(latestPreview.previewToken);
      if (
        current === null ||
        previewToken === null ||
        !cancellationReviewStillMatches(expected, current)
      ) {
        return problemResult(current === null ? "internal" : "conflict");
      }

      let applied: BillingResultWithInterruption<CancelSubscriptionResult>;
      try {
        applied = await captureBillingInterruption(() => cancelSubscription({ previewToken }));
      } catch {
        return problemResult("internal");
      }

      switch (applied.state) {
        case "interrupted":
          return interruptionResult(applied);
        case "applied":
          return completedBillingMutation();
        case "preview_expired":
          return problemResult("conflict");
        case "pending":
          refreshAccountPaths(BILLING_PROJECTION_PATHS);
          return problemResult("dependency_unavailable", {
            retryAfterSeconds: applied.retryAfterSeconds,
            supportReference: applied.supportReference,
          });
        case "degraded":
          return problemResult("dependency_unavailable", {
            supportReference: applied.supportReference,
          });
        case "manual_review":
          return problemResult("conflict", {
            supportReference: applied.supportReference,
          });
        default:
          return unreachable(applied);
      }
    }
    default:
      return unreachable(latestPreview);
  }
};

function unreachable(value: never): never {
  throw new Error(`Unsupported account billing outcome: ${String(value)}`);
}
