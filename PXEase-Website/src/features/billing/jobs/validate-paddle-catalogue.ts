import { validateLaunchCatalogue } from "../domain/catalogue";
import type { BillingTerm, LaunchOfferCode } from "../domain/types";
import type {
  BillingDependencies,
  PaddleCataloguePrice,
} from "../application/ports";

export type PaddleCatalogueDrift =
  | { code: "local_mapping_invalid"; detail: string }
  | { code: "vendor_price_missing"; offerCode: LaunchOfferCode }
  | { code: "vendor_price_archived"; offerCode: LaunchOfferCode }
  | { code: "base_price_mismatch"; offerCode: LaunchOfferCode }
  | { code: "billing_cycle_mismatch"; offerCode: LaunchOfferCode };

function cycleMatches(term: BillingTerm, price: PaddleCataloguePrice): boolean {
  if (term === "one_time") return price.billingCycle === null;
  if (term === "monthly") {
    return (
      price.billingCycle?.interval === "month" &&
      price.billingCycle.frequency === 1
    );
  }
  return (
    price.billingCycle?.interval === "year" &&
    price.billingCycle.frequency === 1
  );
}

/** Read-only validation: this function never creates, updates, or archives Paddle objects. */
export async function validatePaddleCatalogue(
  dependencies: BillingDependencies,
  input: { locale?: string } = {},
): Promise<{ valid: boolean; drift: readonly PaddleCatalogueDrift[] }> {
  const locale =
    input.locale ?? dependencies.catalogue.supportedLocales()[0] ?? "en-GB";
  const offers = await dependencies.catalogue.launchOffers(locale);
  const local = validateLaunchCatalogue(offers);
  if (!local.valid) {
    return {
      valid: false,
      drift: local.issues.map((issue) => ({
        code: "local_mapping_invalid" as const,
        detail: JSON.stringify(issue),
      })),
    };
  }
  const prices = await dependencies.paddle.readCataloguePrices(
    offers.map((offer) => offer.vendorPriceId),
  );
  const byId = new Map(prices.map((price) => [price.vendorPriceId, price]));
  const drift: PaddleCatalogueDrift[] = [];
  for (const offer of offers) {
    const price = byId.get(offer.vendorPriceId);
    if (price === undefined) {
      drift.push({ code: "vendor_price_missing", offerCode: offer.code });
      continue;
    }
    if (price.status !== "active") {
      drift.push({ code: "vendor_price_archived", offerCode: offer.code });
    }
    if (
      price.unitPrice.amount !== offer.expectedBasePrice.amount ||
      price.unitPrice.currencyCode !== offer.expectedBasePrice.currencyCode
    ) {
      drift.push({ code: "base_price_mismatch", offerCode: offer.code });
    }
    if (!cycleMatches(offer.billingTerm, price)) {
      drift.push({ code: "billing_cycle_mismatch", offerCode: offer.code });
    }
  }
  return { valid: drift.length === 0, drift };
}
