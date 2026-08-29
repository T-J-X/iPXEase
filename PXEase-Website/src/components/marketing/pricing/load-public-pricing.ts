import { headers } from "next/headers";

import { getPublicPricing } from "@/features/billing/public/get-public-pricing";

import type {
  PricingPageContent,
  PublicPricingProjection,
} from "./pricing-view-model";
import { toPublicPricingProjection } from "./public-pricing-adapter";
import { requestedPricingLocale } from "./requested-locale";

export async function loadPublicPricingProjection(
  content: PricingPageContent,
): Promise<PublicPricingProjection> {
  try {
    const requestHeaders = await headers();
    const locale = requestedPricingLocale(
      requestHeaders.get("accept-language"),
    );
    const result = await getPublicPricing({ locale });

    return toPublicPricingProjection(result, content);
  } catch {
    // ASVS 16.5.2/16.5.3: fail closed without exposing vendor or server detail.
    return { checkoutMode: "disabled", state: "error" };
  }
}
