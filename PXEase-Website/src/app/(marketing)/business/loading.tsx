import { BusinessPageShell } from "@/components/marketing/business/BusinessPageShell";
import { BusinessPriceLoading } from "@/components/marketing/business/BusinessPrice";
import {
  businessPageContent,
  pricingPageContent,
} from "@/components/marketing/pricing/commercial-content";
import { buildPricingPageViewModel } from "@/components/marketing/pricing/pricing-view-model";

export default function BusinessLoading() {
  const fallbackViewModel = buildPricingPageViewModel(
    pricingPageContent,
    { checkoutMode: "disabled", state: "fallback" },
    "annual",
  );

  return (
    <BusinessPageShell content={businessPageContent}>
      <BusinessPriceLoading
        businessContent={businessPageContent}
        pricingContent={pricingPageContent}
        viewModel={fallbackViewModel}
      />
    </BusinessPageShell>
  );
}
