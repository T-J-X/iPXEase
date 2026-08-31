import type { Metadata } from "next";
import { Suspense } from "react";

import { BusinessPageShell } from "@/components/marketing/business/BusinessPageShell";
import { BusinessPriceLoading } from "@/components/marketing/business/BusinessPrice";
import { BusinessPricingProjection } from "@/components/marketing/business/BusinessPricingProjection";
import {
  businessPageContent,
  pricingPageContent,
} from "@/components/marketing/pricing/commercial-content";
import { buildPricingPageViewModel } from "@/components/marketing/pricing/pricing-view-model";

export const metadata: Metadata = businessPageContent.metadata;

export default function BusinessPage() {
  const fallbackViewModel = buildPricingPageViewModel(
    pricingPageContent,
    { checkoutMode: "disabled", state: "fallback" },
    "annual",
  );

  return (
    <BusinessPageShell content={businessPageContent}>
      <Suspense
        fallback={
          <BusinessPriceLoading
            businessContent={businessPageContent}
            pricingContent={pricingPageContent}
            viewModel={fallbackViewModel}
          />
        }
      >
        <BusinessPricingProjection
          businessContent={businessPageContent}
          pricingContent={pricingPageContent}
        />
      </Suspense>
    </BusinessPageShell>
  );
}
