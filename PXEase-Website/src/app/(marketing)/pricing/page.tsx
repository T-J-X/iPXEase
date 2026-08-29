import type { Metadata } from "next";
import { Suspense } from "react";

import { PricingPageShell } from "@/components/marketing/pricing/PricingPageShell";
import { PricingProjection } from "@/components/marketing/pricing/PricingProjection";
import { PricePreviewLoading } from "@/components/marketing/pricing/PricePreviewStatus";
import { pricingPageContent } from "@/components/marketing/pricing/commercial-content";
import { parseBillingTerm } from "@/components/marketing/pricing/pricing-view-model";

export const metadata: Metadata = pricingPageContent.metadata;

export default async function PricingPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const params = await searchParams;
  const billingTerm = parseBillingTerm(params.billing);

  return (
    <PricingPageShell billingTerm={billingTerm} content={pricingPageContent}>
      <Suspense
        fallback={
          <PricePreviewLoading
            message={pricingPageContent.previewMessages.loading}
            taxDisclosure={pricingPageContent.fallbackTaxDisclosure}
          />
        }
      >
        <PricingProjection
          billingTerm={billingTerm}
          content={pricingPageContent}
        />
      </Suspense>
    </PricingPageShell>
  );
}
