import type {
  DisplayPrice,
  PreviewMessage,
  PricingPageViewModel,
} from "./pricing-view-model";
import styles from "./commercial-experience.module.css";

interface PricePreviewStatusProps {
  preview: PricingPageViewModel["preview"];
}

interface PriceLineProps {
  price: DisplayPrice;
}

export function PricePreviewStatus({ preview }: PricePreviewStatusProps) {
  return (
    <div className={styles.preview} data-preview-state={preview.state}>
      <p className={styles.statusLabel}>{preview.label}</p>
      <div>
        <p className={styles.previewMessage}>{preview.message}</p>
        <div className={styles.previewMeta}>
          {preview.locale ? (
            <p className={styles.locale}>
              Pricing locale: <bdi translate="no">{preview.locale}</bdi>
            </p>
          ) : null}
          <p className={styles.previewTax}>{preview.taxDisclosure}</p>
        </div>
        <output aria-atomic="true" aria-live="polite" className="ipx-sr-only">
          {preview.announcement}
        </output>
      </div>
    </div>
  );
}

export function PricePreviewLoading({
  message,
  taxDisclosure,
}: {
  message: PreviewMessage;
  taxDisclosure: string;
}) {
  return (
    <div className={styles.preview} data-preview-state="loading">
      <p className={styles.statusLabel}>{message.label}</p>
      <div>
        <p className={styles.previewMessage}>{message.message}</p>
        <p className={styles.previewTax}>{taxDisclosure}</p>
        <output aria-atomic="true" aria-live="polite" className="ipx-sr-only">
          {message.announcement}
        </output>
      </div>
    </div>
  );
}

export function PriceLine({ price }: PriceLineProps) {
  return (
    <p className={styles.priceLine}>
      {price.qualifier ? (
        <span className={styles.priceQualifier}>{price.qualifier}</span>
      ) : null}
      <bdi className={styles.priceAmount} translate="no">
        {price.formattedTotal}
      </bdi>
      <span className={styles.priceCadence}>{price.cadence}</span>
    </p>
  );
}
