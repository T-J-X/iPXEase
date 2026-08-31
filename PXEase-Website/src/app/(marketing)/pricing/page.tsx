import type { Metadata } from "next";
import { Suspense } from "react";

import { PricingExperienceLoading } from "@/components/marketing/pricing/PricingExperience";
import { PricingPageShell } from "@/components/marketing/pricing/PricingPageShell";
import { PricingProjection } from "@/components/marketing/pricing/PricingProjection";
import { pricingPageContent } from "@/components/marketing/pricing/commercial-content";
import {
  buildPricingPageViewModel,
  parseBillingTerm,
} from "@/components/marketing/pricing/pricing-view-model";

export const metadata: Metadata = pricingPageContent.metadata;

export default async function PricingPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const params = await searchParams;
  const billingTerm = parseBillingTerm(params.billing);
  const fallbackViewModel = buildPricingPageViewModel(
    pricingPageContent,
    { checkoutMode: "disabled", state: "fallback" },
    billingTerm,
  );

  return (
    <PricingPageShell content={pricingPageContent}>
      <Suspense fallback={<PricingExperienceLoading viewModel={fallbackViewModel} />}>
        <PricingProjection billingTerm={billingTerm} content={pricingPageContent} />
      </Suspense>
    </PricingPageShell>
  );
}
