import {
  PriceLine,
  PricePreviewLoading,
  PricePreviewStatus,
} from "../pricing/PricePreviewStatus";
import type {
  BusinessPageContent,
  PricingPageContent,
  PricingPageViewModel,
} from "../pricing/pricing-view-model";
import styles from "../pricing/commercial-experience.module.css";

export function BusinessPrice({
  businessContent,
  pricingContent,
  viewModel,
}: {
  businessContent: BusinessPageContent;
  pricingContent: PricingPageContent;
  viewModel: PricingPageViewModel;
}) {
  const price = viewModel.prices.business;

  return (
    <>
      <PricePreviewStatus
        preview={{
          ...viewModel.preview,
          taxDisclosure: price.taxDisclosure,
        }}
      />
      <div className={styles.businessPrice}>
        <p className={styles.dataLabel}>Business annual</p>
        <PriceLine price={price} />
        <p className={styles.priceSource}>
          {pricingContent.priceSourceLabels[price.source]}
        </p>
        <p>{businessContent.priceContext}</p>
      </div>
    </>
  );
}

export function BusinessPriceLoading({
  businessContent,
  pricingContent,
  viewModel,
}: {
  businessContent: BusinessPageContent;
  pricingContent: PricingPageContent;
  viewModel: PricingPageViewModel;
}) {
  const price = viewModel.prices.business;

  return (
    <>
      <PricePreviewLoading
        message={pricingContent.previewMessages.loading}
        taxDisclosure={price.taxDisclosure}
      />
      <div className={styles.businessPrice}>
        <p className={styles.dataLabel}>Business annual</p>
        <PriceLine price={price} />
        <p className={styles.priceSource}>
          {pricingContent.priceSourceLabels[price.source]}
        </p>
        <p>{businessContent.priceContext}</p>
      </div>
    </>
  );
}
