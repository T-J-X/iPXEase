import { CommercialFaq } from "./CommercialFaq";
import { CommercialTerms } from "./CommercialTerms";
import { PlanComparison } from "./PlanComparison";
import { PlanSelection } from "./PlanSelection";
import { PricePreviewStatus } from "./PricePreviewStatus";
import type {
  PlanId,
  PricingPageContent,
  PricingPageViewModel,
} from "./pricing-view-model";

function planNames(
  content: PricingPageContent,
): Readonly<Record<PlanId, string>> {
  const names: Record<PlanId, string> = {
    business: "",
    personal: "",
    pro: "",
    trial: "",
  };

  for (const plan of content.plans) {
    names[plan.id] = plan.name;
  }

  return names;
}

export function PricingExperience({
  viewModel,
}: {
  viewModel: PricingPageViewModel;
}) {
  return (
    <>
      <PricePreviewStatus preview={viewModel.preview} />
      <PlanSelection viewModel={viewModel} />
      <PlanComparison
        comparison={viewModel.content.comparison}
        planNames={planNames(viewModel.content)}
      />
      <CommercialTerms terms={viewModel.content.terms} />
      <CommercialFaq
        faq={viewModel.content.faq}
        headingId="pricing-faq-title"
      />
    </>
  );
}
