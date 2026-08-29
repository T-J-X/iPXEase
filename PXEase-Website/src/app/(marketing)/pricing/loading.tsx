import { PricePreviewLoading } from "@/components/marketing/pricing/PricePreviewStatus";
import { PricingPageShell } from "@/components/marketing/pricing/PricingPageShell";
import { pricingPageContent } from "@/components/marketing/pricing/commercial-content";

export default function PricingLoading() {
  return (
    <PricingPageShell billingTerm="annual" content={pricingPageContent}>
      <PricePreviewLoading
        message={pricingPageContent.previewMessages.loading}
        taxDisclosure={pricingPageContent.fallbackTaxDisclosure}
      />
    </PricingPageShell>
  );
}
