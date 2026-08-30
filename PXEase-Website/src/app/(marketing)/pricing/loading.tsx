import { PricingExperienceLoading } from "@/components/marketing/pricing/PricingExperience";
import { PricingPageShell } from "@/components/marketing/pricing/PricingPageShell";
import { pricingPageContent } from "@/components/marketing/pricing/commercial-content";
import { buildPricingPageViewModel } from "@/components/marketing/pricing/pricing-view-model";

export default function PricingLoading() {
  const fallbackViewModel = buildPricingPageViewModel(
    pricingPageContent,
    { checkoutMode: "disabled", state: "fallback" },
    "annual",
  );

  return (
    <PricingPageShell content={pricingPageContent}>
      <PricingExperienceLoading viewModel={fallbackViewModel} />
    </PricingPageShell>
  );
}
