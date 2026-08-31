import "server-only";

// cspell:words dtos

import {
  captureBillingInterruption,
  type BillingResultWithInterruption,
} from "@/features/billing/public/billing-interruption";
import {
  getAccountEntitlementOverview,
  type GetAccountEntitlementOverviewResult,
} from "@/features/billing/public/get-account-entitlement-overview";
import {
  getBillingHistory,
  type GetBillingHistoryResult,
} from "@/features/billing/public/get-billing-history";
import {
  getBillingSummary,
  type GetBillingSummaryResult,
} from "@/features/billing/public/get-billing-summary";
import {
  getPublicPricing,
  type GetPublicPricingResult,
} from "@/features/billing/public/get-public-pricing";
import { getMaskedLicenceSummary } from "@/features/licensing/public/get-masked-licence-summary";
import {
  type LicenceDeviceListResult,
  type MaskedLicenceSummaryResult,
} from "@/features/licensing/public/licensing-dtos";
import { listLicenceDevices } from "@/features/licensing/public/list-licence-devices";
import { createRequestId } from "@/lib/observability/request-id";
import {
  mapSecurityFailure,
  problemActionResult,
  type SecurityActionResult,
} from "@/lib/security/safe-problem";

type MaskedLicenceData = Extract<MaskedLicenceSummaryResult, { state: "success" }>["data"];
type LicenceDeviceListData = Extract<LicenceDeviceListResult, { state: "success" }>["data"];

type BillingDependencyFailure = Readonly<{
  state: "degraded";
  retryable: true;
  supportReference: string;
}>;

function billingDependencyFailure(): BillingDependencyFailure {
  return Object.freeze({
    state: "degraded",
    retryable: true,
    supportReference: createRequestId(),
  });
}

function licensingDependencyFailure<Data>(): SecurityActionResult<Data> {
  const requestId = createRequestId();
  return problemActionResult<Data>(mapSecurityFailure("dependency_unavailable", requestId));
}

export async function readAccountEntitlementOverview(): Promise<
  BillingResultWithInterruption<GetAccountEntitlementOverviewResult>
> {
  try {
    return await captureBillingInterruption(() => getAccountEntitlementOverview());
  } catch {
    return billingDependencyFailure();
  }
}

export async function readBillingSummary(): Promise<
  BillingResultWithInterruption<GetBillingSummaryResult>
> {
  try {
    return await captureBillingInterruption(() => getBillingSummary());
  } catch {
    return billingDependencyFailure();
  }
}

export async function readBillingHistory(): Promise<
  BillingResultWithInterruption<GetBillingHistoryResult>
> {
  try {
    return await captureBillingInterruption(() => getBillingHistory());
  } catch {
    return billingDependencyFailure();
  }
}

export async function readPublicPricing(locale: string): Promise<GetPublicPricingResult> {
  try {
    return await getPublicPricing({ locale });
  } catch {
    return {
      state: "error",
      retryable: true,
      supportReference: createRequestId(),
    };
  }
}

export async function readMaskedLicenceSummary(): Promise<MaskedLicenceSummaryResult> {
  try {
    return await getMaskedLicenceSummary();
  } catch {
    return licensingDependencyFailure<MaskedLicenceData>();
  }
}

export async function readLicenceDevices(): Promise<LicenceDeviceListResult> {
  try {
    return await listLicenceDevices();
  } catch {
    return licensingDependencyFailure<LicenceDeviceListData>();
  }
}
