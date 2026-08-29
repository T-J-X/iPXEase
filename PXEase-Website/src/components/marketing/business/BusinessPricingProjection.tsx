import { loadPublicPricingProjection } from "../pricing/load-public-pricing";
import {
  buildPricingPageViewModel,
  type BusinessPageContent,
  type PricingPageContent,
} from "../pricing/pricing-view-model";
import { BusinessPrice } from "./BusinessPrice";

export async function BusinessPricingProjection({
  businessContent,
  pricingContent,
}: {
  businessContent: BusinessPageContent;
  pricingContent: PricingPageContent;
}) {
  const projection = await loadPublicPricingProjection(pricingContent);
  const viewModel = buildPricingPageViewModel(
    pricingContent,
    projection,
    "annual",
  );

  return (
    <BusinessPrice
      businessContent={businessContent}
      pricingContent={pricingContent}
      viewModel={viewModel}
    />
  );
}
