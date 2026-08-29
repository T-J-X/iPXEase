import "server-only";

import type { BillingTerm, PublicOfferKey } from "./offer-selection";
import { requireBillingApplication } from "../server/runtime";

export interface PublicPricingOffer {
  offerKey: PublicOfferKey;
  billingTerm: BillingTerm;
  displayName: string;
  formattedTotal: string;
  priceQualifier: "exact" | "from";
  currencyCode: string;
  cadence: "once" | "month" | "year";
  taxDisclosure: {
    label: string;
    inclusive: boolean | null;
  };
  annualComparison: {
    formattedAnnualisedMonthly: string;
    formattedSavings: string;
  } | null;
  availability: "available" | "contact_sales" | "prelaunch_disabled";
}

export interface GetPublicPricingInput {
  locale: string;
}

export type GetPublicPricingResult =
  | { state: "loading"; locale: string }
  | {
      state: "success";
      source: "paddle";
      locale: string;
      offers: readonly PublicPricingOffer[];
      generatedAt: string;
    }
  | {
      state: "fallback";
      source: "catalogue";
      locale: string;
      offers: readonly PublicPricingOffer[];
      retryAfterSeconds: number;
    }
  | {
      state: "unsupported_locale";
      requestedLocale: string;
      supportedLocales: readonly string[];
    }
  | { state: "error"; retryable: boolean; supportReference: string };

export type GetPublicPricing = (
  input: GetPublicPricingInput,
) => Promise<GetPublicPricingResult>;

export const getPublicPricing: GetPublicPricing = async (input) =>
  requireBillingApplication().getPublicPricing(input);
