import { PricingExperience } from "./PricingExperience";
import { loadPublicPricingProjection } from "./load-public-pricing";
import { buildPricingPageViewModel } from "./pricing-view-model";
import type { BillingTerm, PricingPageContent } from "./pricing-view-model";

export async function PricingProjection({
  billingTerm,
  content,
}: {
  billingTerm: BillingTerm;
  content: PricingPageContent;
}) {
  const projection = await loadPublicPricingProjection(content);
  const viewModel = buildPricingPageViewModel(content, projection, billingTerm);

  return <PricingExperience viewModel={viewModel} />;
}
