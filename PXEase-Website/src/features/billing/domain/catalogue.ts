import {
  BILLING_TERMS,
  PUBLIC_OFFER_KEYS,
  type BillingTerm,
  type LaunchOffer,
  type LaunchOfferCode,
  type PublicOfferKey,
} from "./types";

export const LAUNCH_OFFER_CODES = [
  "personal:one_time",
  "pro:monthly",
  "pro:annual",
  "business:annual",
] as const satisfies readonly LaunchOfferCode[];

export function isLaunchOfferCode(value: unknown): value is LaunchOfferCode {
  return typeof value === "string" && LAUNCH_OFFER_CODES.some((candidate) => candidate === value);
}

export function toLaunchOfferCode(
  offerKey: PublicOfferKey,
  billingTerm: BillingTerm,
): LaunchOfferCode | null {
  const candidate = `${offerKey}:${billingTerm}`;
  return isLaunchOfferCode(candidate) ? candidate : null;
}

export function parseLaunchOfferCode(
  value: unknown,
): { offerKey: PublicOfferKey; billingTerm: BillingTerm } | null {
  if (!isLaunchOfferCode(value)) return null;
  switch (value) {
    case "personal:one_time":
      return { offerKey: "personal", billingTerm: "one_time" };
    case "pro:monthly":
      return { offerKey: "pro", billingTerm: "monthly" };
    case "pro:annual":
      return { offerKey: "pro", billingTerm: "annual" };
    case "business:annual":
      return { offerKey: "business", billingTerm: "annual" };
    default:
      return null;
  }
}

export function isPublicOfferKey(value: unknown): value is PublicOfferKey {
  return typeof value === "string" && PUBLIC_OFFER_KEYS.some((candidate) => candidate === value);
}

export function isBillingTerm(value: unknown): value is BillingTerm {
  return typeof value === "string" && BILLING_TERMS.some((candidate) => candidate === value);
}

export type CatalogueValidationIssue =
  | { code: "missing_offer"; offerCode: LaunchOfferCode }
  | { code: "duplicate_offer"; offerCode: LaunchOfferCode }
  | { code: "duplicate_vendor_price"; vendorPriceId: string }
  | { code: "unexpected_offer"; offerCode: string }
  | { code: "empty_vendor_price"; offerCode: LaunchOfferCode }
  | { code: "offer_identity_mismatch"; offerCode: LaunchOfferCode }
  | { code: "entitlement_policy_mismatch"; offerCode: LaunchOfferCode }
  | { code: "invalid_expected_price"; offerCode: LaunchOfferCode };

export interface CatalogueValidationResult {
  valid: boolean;
  issues: readonly CatalogueValidationIssue[];
}

function offerIdentityMatches(offer: LaunchOffer): boolean {
  return toLaunchOfferCode(offer.offerKey, offer.billingTerm) === offer.code;
}

function entitlementPolicyMatches(offer: LaunchOffer): boolean {
  const policy = offer.entitlementPolicy;
  switch (offer.offerKey) {
    case "personal":
      return (
        policy.offlineEntitlement === "not_allowed" &&
        policy.maxDevices === 2 &&
        Number.isSafeInteger(policy.currentMajorVersion) &&
        (policy.currentMajorVersion ?? 0) > 0
      );
    case "pro":
      return (
        policy.offlineEntitlement === "not_allowed" &&
        policy.maxDevices === 5 &&
        policy.currentMajorVersion === null
      );
    case "business":
      return policy.maxDevices === 10 && policy.currentMajorVersion === null;
    default:
      return false;
  }
}

function expectedPriceIsValid(offer: LaunchOffer): boolean {
  return (
    /^\d{1,18}$/.test(offer.expectedBasePrice.amount) &&
    BigInt(offer.expectedBasePrice.amount) > 0n &&
    /^[A-Z]{3}$/.test(offer.expectedBasePrice.currencyCode)
  );
}

/**
 * Validates shape and uniqueness only. Price/tax values remain in the W03
 * catalogue and Paddle; this feature does not duplicate either source of truth.
 */
export function validateLaunchCatalogue(offers: readonly LaunchOffer[]): CatalogueValidationResult {
  const issues: CatalogueValidationIssue[] = [];
  const counts = new Map<string, number>();
  const priceOwners = new Map<string, LaunchOfferCode>();

  for (const offer of offers) {
    counts.set(offer.code, (counts.get(offer.code) ?? 0) + 1);

    if (!LAUNCH_OFFER_CODES.includes(offer.code)) {
      issues.push({ code: "unexpected_offer", offerCode: offer.code });
      continue;
    }

    if (offer.vendorPriceId.trim().length === 0) {
      issues.push({ code: "empty_vendor_price", offerCode: offer.code });
      continue;
    }

    if (!offerIdentityMatches(offer)) {
      issues.push({ code: "offer_identity_mismatch", offerCode: offer.code });
    }
    if (!entitlementPolicyMatches(offer)) {
      issues.push({
        code: "entitlement_policy_mismatch",
        offerCode: offer.code,
      });
    }
    if (!expectedPriceIsValid(offer)) {
      issues.push({ code: "invalid_expected_price", offerCode: offer.code });
    }

    const owner = priceOwners.get(offer.vendorPriceId);
    if (owner !== undefined && owner !== offer.code) {
      issues.push({
        code: "duplicate_vendor_price",
        vendorPriceId: offer.vendorPriceId,
      });
    } else {
      priceOwners.set(offer.vendorPriceId, offer.code);
    }
  }

  for (const offerCode of LAUNCH_OFFER_CODES) {
    const count = counts.get(offerCode) ?? 0;
    if (count === 0) issues.push({ code: "missing_offer", offerCode });
    if (count > 1) issues.push({ code: "duplicate_offer", offerCode });
  }

  return { valid: issues.length === 0, issues };
}

export function findLaunchOffer(
  offers: readonly LaunchOffer[],
  offerKey: PublicOfferKey,
  billingTerm: BillingTerm,
): LaunchOffer | null {
  const code = toLaunchOfferCode(offerKey, billingTerm);
  if (code === null) return null;
  return offers.find((offer) => offer.code === code) ?? null;
}
