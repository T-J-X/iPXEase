import { StatusLabel, type StatusState } from "@/components/ui/StatusLabel";
import {
  BoundaryBand,
  BoundaryBandDetail,
  BoundaryBandRow,
  BoundaryBandTerm,
} from "@/components/ui/editorial/BoundaryBand";

import type { DisplayPrice, PreviewMessage, PricingPageViewModel } from "./pricing-view-model";
import styles from "./commercial-experience.module.css";

interface PricePreviewStatusProps {
  preview: PricingPageViewModel["preview"];
}

interface PriceLineProps {
  price: DisplayPrice;
}

const previewStates: Readonly<Record<PricingPageViewModel["preview"]["state"], StatusState>> = {
  authoritative: "qualified",
  error: "failure",
  fallback: "info",
  "unsupported-locale": "failure",
};

export function PricePreviewStatus({ preview }: PricePreviewStatusProps) {
  return (
    <BoundaryBand
      aria-label="Price preview authority"
      className={styles.preview}
      data-preview-state={preview.state}
      purpose="authority"
    >
      <BoundaryBandRow>
        <BoundaryBandTerm>
          <StatusLabel label={preview.label} state={previewStates[preview.state]} />
        </BoundaryBandTerm>
        <BoundaryBandDetail>
          <p className={styles.previewMessage}>{preview.message}</p>
          <output aria-atomic="true" aria-live="polite" className="ipx-sr-only">
            {preview.announcement}
          </output>
        </BoundaryBandDetail>
      </BoundaryBandRow>
      {preview.locale ? (
        <BoundaryBandRow>
          <BoundaryBandTerm>Pricing locale</BoundaryBandTerm>
          <BoundaryBandDetail>
            <bdi translate="no">{preview.locale}</bdi>
          </BoundaryBandDetail>
        </BoundaryBandRow>
      ) : null}
      <BoundaryBandRow>
        <BoundaryBandTerm>Tax and total</BoundaryBandTerm>
        <BoundaryBandDetail>{preview.taxDisclosure}</BoundaryBandDetail>
      </BoundaryBandRow>
    </BoundaryBand>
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
    <BoundaryBand
      aria-label="Price preview authority"
      aria-busy="true"
      className={styles.preview}
      data-preview-state="loading"
      purpose="authority"
    >
      <BoundaryBandRow>
        <BoundaryBandTerm>
          <StatusLabel label={message.label} state="current" />
        </BoundaryBandTerm>
        <BoundaryBandDetail>
          <p className={styles.previewMessage}>{message.message}</p>
          <output aria-atomic="true" aria-live="polite" className="ipx-sr-only">
            {message.announcement}
          </output>
        </BoundaryBandDetail>
      </BoundaryBandRow>
      <BoundaryBandRow>
        <BoundaryBandTerm>Tax and total</BoundaryBandTerm>
        <BoundaryBandDetail>{taxDisclosure}</BoundaryBandDetail>
      </BoundaryBandRow>
    </BoundaryBand>
  );
}

export function PriceLine({ price }: PriceLineProps) {
  return (
    <p className={styles.priceLine}>
      {price.qualifier ? <span className={styles.priceQualifier}>{price.qualifier}</span> : null}
      <bdi className={styles.priceAmount} translate="no">
        {price.formattedTotal}
      </bdi>
      <span className={styles.priceCadence}>{price.cadence}</span>
    </p>
  );
}
