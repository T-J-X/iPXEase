import "server-only";

// cspell:words dtos

import type { ProfileResult } from "@/features/auth/public/contracts";
import type {
  AccountEntitlementOverview,
  GetAccountEntitlementOverviewResult,
} from "@/features/billing/public/get-account-entitlement-overview";
import type { MaskedLicenceSummaryResult } from "@/features/licensing/public/licensing-dtos";
import type { AccountDownloadDTO } from "@/features/releases/public/account-downloads";
import { createRequestId } from "@/lib/observability/request-id";
import { resolveRequestId } from "@/lib/security/safe-problem";

import type { AccountAccessState } from "../access-state";
import type {
  AccountEntitlementState,
  AccountOverviewViewModel,
  CompactReleaseViewModel,
  EntitlementViewModel,
  SafeProblemViewModel,
} from "../types";
import { toProfilePageModel } from "./auth-results";
import { toLicencePageModel } from "./licensing-presentation";

export type OverviewPageResult =
  | Readonly<{ state: "ready"; model: AccountOverviewViewModel }>
  | Readonly<{ state: "access"; access: AccountAccessState }>;

function billingProblem(supportReference: string, retryable: boolean): SafeProblemViewModel {
  return {
    detail: "Live entitlement state could not be checked. No access decision was inferred.",
    requestId: resolveRequestId(supportReference, createRequestId, "trusted"),
    retryable,
    title: retryable ? "Entitlement is temporarily unavailable" : "Entitlement needs review",
  };
}

export function authoritativePresentationState(
  overview: AccountEntitlementOverview,
  isTrial: boolean,
): AccountEntitlementState | null {
  if (overview.entitlementState === null) {
    return null;
  }

  return overview.entitlementState === "active" && isTrial ? "trial" : overview.entitlementState;
}

function entitlementModel(
  result: GetAccountEntitlementOverviewResult,
  licence: ReturnType<typeof toLicencePageModel>,
  licenceResult: MaskedLicenceSummaryResult,
): Readonly<{
  entitlement: EntitlementViewModel | null;
  problem: SafeProblemViewModel | null;
}> {
  if (result.state === "degraded") {
    return {
      entitlement: null,
      problem: billingProblem(result.supportReference, result.retryable),
    };
  }

  if (result.state === "manual_review") {
    const state =
      result.overview.entitlementState === "chargeback_hold" ? "chargeback_hold" : "manual_review";
    return {
      entitlement: {
        accessEndsAt: result.overview.accessEndsAt,
        accessStartsAt: null,
        activationLimit: null,
        activeActivations: null,
        commercialUseLabel: "Use rights are paused pending account review",
        planName: result.overview.plan?.displayName ?? "Plan unavailable",
        state,
        updatesThrough: null,
      },
      problem: billingProblem(result.supportReference, false),
    };
  }

  const licenceModel = licence.state === "ready" ? licence.model : null;
  const isTrial =
    licenceResult.state === "success" &&
    licenceResult.data.summary !== null &&
    licenceResult.data.summary.plan === "trial" &&
    licenceResult.data.summary.state === "active";
  const state = authoritativePresentationState(result.overview, isTrial);
  if (state === null) {
    if (result.overview.entitlement.state === "degraded") {
      return {
        entitlement: null,
        problem: billingProblem(
          result.overview.entitlement.supportReference,
          result.overview.entitlement.retryable,
        ),
      };
    }

    if (result.overview.entitlement.state === "manual_review") {
      return {
        entitlement: null,
        problem: billingProblem(result.overview.entitlement.supportReference, false),
      };
    }

    return { entitlement: null, problem: null };
  }

  const projectionProblem =
    result.overview.entitlement.state === "manual_review"
      ? billingProblem(result.overview.entitlement.supportReference, false)
      : null;

  return {
    entitlement: {
      accessEndsAt: result.overview.accessEndsAt,
      accessStartsAt: null,
      activationLimit: licenceModel?.activationLimit ?? null,
      activeActivations: licenceModel?.activeActivations ?? null,
      commercialUseLabel: "See the current licence policy for use rights",
      planName: result.overview.plan?.displayName ?? "Plan unavailable",
      state,
      updatesThrough: licenceModel?.updatesThrough ?? null,
    },
    problem: projectionProblem,
  };
}

function compactRelease(source: AccountDownloadDTO): CompactReleaseViewModel {
  switch (source.state) {
    case "available":
      return {
        availability: "available",
        publishedAt: source.release.publishedAt,
        version: source.release.version,
      };
    case "paused":
      return {
        availability: "paused",
        publishedAt: source.release.publishedAt,
        version: source.release.version,
      };
    case "recalled":
      return {
        availability: "recalled",
        publishedAt: source.release.publishedAt,
        version: source.release.version,
      };
    case "no-compatible":
      return {
        availability: "no_compatible_release",
        publishedAt: source.currentRelease?.publishedAt ?? null,
        version: source.currentRelease?.version ?? null,
      };
    case "ineligible":
      return {
        availability: "ineligible",
        publishedAt: null,
        version: null,
      };
    case "degraded":
      return {
        availability: "degraded",
        publishedAt: null,
        version: null,
      };
    default:
      return unreachable(source);
  }
}

function unreachable(value: never): never {
  throw new Error(`Unsupported account overview source: ${String(value)}`);
}

export function toOverviewPageModel(
  profileResult: ProfileResult,
  entitlementResult: GetAccountEntitlementOverviewResult,
  licenceResult: MaskedLicenceSummaryResult,
  downloadResult: AccountDownloadDTO,
): OverviewPageResult {
  const profile = toProfilePageModel(profileResult, "/account");
  if (profile.state === "access") {
    return profile;
  }

  const licence = toLicencePageModel(licenceResult, "/account");
  if (licence.state === "access") {
    return licence;
  }

  const entitlement = entitlementModel(entitlementResult, licence, licenceResult);
  const licenceModel = licence.model;
  const problem = profile.model.problem ?? entitlement.problem ?? licenceModel.problem;
  const degraded =
    profile.model.availability !== "ready" ||
    entitlement.problem !== null ||
    licenceModel.availability !== "ready" ||
    downloadResult.state === "degraded";

  return {
    model: {
      availability: degraded ? "degraded" : "ready",
      displayName: profile.model.displayName,
      entitlement: entitlement.entitlement,
      licence:
        licenceModel.state === "unavailable"
          ? null
          : {
              maskedKey: licenceModel.maskedKey,
              policyLabel: licenceModel.policyLabel,
              state: licenceModel.state,
            },
      maskedEmail: profile.model.maskedEmail,
      problem,
      release: compactRelease(downloadResult),
    },
    state: "ready",
  };
}
