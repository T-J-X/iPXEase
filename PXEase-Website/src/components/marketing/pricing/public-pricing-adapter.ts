import type {
  GetPublicPricingResult,
  PublicPricingOffer,
} from "@/features/billing/public/get-public-pricing";

import type {
  PriceKey,
  PriceQuote,
  PricingPageContent,
  PublicPricingProjection,
} from "./pricing-view-model";

function offerPriceKey(offer: PublicPricingOffer): PriceKey | null {
  if (offer.offerKey === "personal" && offer.billingTerm === "one_time") {
    return "personal";
  }

  if (offer.offerKey === "pro" && offer.billingTerm === "monthly") {
    return "pro-monthly";
  }

  if (offer.offerKey === "pro" && offer.billingTerm === "annual") {
    return "pro-annual";
  }

  if (offer.offerKey === "business" && offer.billingTerm === "annual") {
    return "business";
  }

  return null;
}

function quoteFromOffer(
  offer: PublicPricingOffer,
  key: PriceKey,
  content: PricingPageContent,
): PriceQuote {
  const catalogueCopy = content.fallbackPrices[key];

  return {
    cadence: catalogueCopy.cadence,
    formattedTotal: offer.formattedTotal,
    ...(offer.priceQualifier === "from" ? { qualifier: "from" } : {}),
    taxDisclosure: offer.taxDisclosure.label,
  };
}

/**
 * Adapts W16's vendor-safe query DTO to this route's presentation model.
 * Formatted totals and tax labels are copied verbatim; no amount arithmetic,
 * currency reconstruction, or ownership/vendor identifiers enter the UI.
 */
export function toPublicPricingProjection(
  result: GetPublicPricingResult,
  content: PricingPageContent,
): PublicPricingProjection {
  if (result.state === "unsupported_locale") {
    return { checkoutMode: "disabled", state: "unsupported-locale" };
  }

  if (result.state === "error") {
    return { checkoutMode: "disabled", state: "error" };
  }

  if (result.state !== "success" || result.source !== "paddle") {
    return { checkoutMode: "disabled", state: "fallback" };
  }

  const prices: Partial<Record<PriceKey, PriceQuote>> = {};
  const availability: Partial<
    Record<PriceKey, PublicPricingOffer["availability"]>
  > = {};

  for (const offer of result.offers) {
    const key = offerPriceKey(offer);

    if (!key || prices[key]) {
      return { checkoutMode: "disabled", state: "error" };
    }

    prices[key] = quoteFromOffer(offer, key, content);
    availability[key] = offer.availability;
  }

  const checkoutMode =
    availability.personal === "available" &&
    availability["pro-monthly"] === "available" &&
    availability["pro-annual"] === "available"
      ? "enabled"
      : "disabled";

  return {
    checkoutMode,
    locale: result.locale,
    prices,
    state: "authoritative",
  };
}
