import type { ReactNode } from "react";

import { Container } from "@/components/ui/Container";
import { NearBlackScene } from "@/components/ui/editorial/Scene";

import { CommercialFaq } from "./CommercialFaq";
import { CommercialTerms } from "./CommercialTerms";
import { PlanSelection } from "./PlanSelection";
import { PricePreviewLoading, PricePreviewStatus } from "./PricePreviewStatus";
import type { PricingPageViewModel } from "./pricing-view-model";
import styles from "./commercial-experience.module.css";

function PricingScenes({
  preview,
  viewModel,
}: {
  preview: ReactNode;
  viewModel: PricingPageViewModel;
}) {
  const availabilityDescriptionId = "commercial-register-availability";

  return (
    <>
      <NearBlackScene
        aria-labelledby="commercial-register-title"
        className={styles.decisionScene}
        purpose="decision"
      >
        <Container size="wide">
          <header className={styles.registerHeader}>
            <div>
              <p className={styles.eyebrow}>Commercial register</p>
              <h2 className={styles.sectionTitle} id="commercial-register-title">
                {viewModel.content.comparison.title}
              </h2>
              <p className={styles.sectionIntroduction}>
                {viewModel.content.comparison.introduction}
              </p>
            </div>
            <p className={styles.availabilityGate} id={availabilityDescriptionId}>
              <span className={styles.dataLabel}>Availability</span>
              {viewModel.content.commerceUnavailableReason}
            </p>
          </header>

          {preview}

          <PlanSelection
            availabilityDescriptionId={availabilityDescriptionId}
            viewModel={viewModel}
          />
        </Container>

        <section
          aria-labelledby="commercial-terms-title"
          className={styles.authorityScene}
          data-purpose="authority"
        >
          <Container size="wide">
            <CommercialTerms terms={viewModel.content.terms} />
            <CommercialFaq faq={viewModel.content.faq} headingId="pricing-faq-title" />
          </Container>
        </section>
      </NearBlackScene>
    </>
  );
}

export function PricingExperience({ viewModel }: { viewModel: PricingPageViewModel }) {
  return (
    <PricingScenes
      preview={<PricePreviewStatus preview={viewModel.preview} />}
      viewModel={viewModel}
    />
  );
}

export function PricingExperienceLoading({ viewModel }: { viewModel: PricingPageViewModel }) {
  return (
    <PricingScenes
      preview={
        <PricePreviewLoading
          message={viewModel.content.previewMessages.loading}
          taxDisclosure={viewModel.content.fallbackTaxDisclosure}
        />
      }
      viewModel={viewModel}
    />
  );
}
