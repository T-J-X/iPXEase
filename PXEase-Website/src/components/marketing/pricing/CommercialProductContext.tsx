import { publicProductContext } from "@/content/copy";
import {
  BoundaryBand,
  BoundaryBandDetail,
  BoundaryBandRow,
  BoundaryBandTerm,
} from "@/components/ui/editorial/BoundaryBand";

import styles from "./commercial-experience.module.css";

export function CommercialProductContext({ idPrefix }: { idPrefix: "business" | "pricing" }) {
  const headingId = `${idPrefix}-product-context-title`;

  return (
    <section aria-labelledby={headingId} className={styles.productContext}>
      <p className={styles.eyebrow}>{publicProductContext.eyebrow}</p>
      <h2 className={styles.contextTitle} id={headingId}>
        {publicProductContext.heading}
      </h2>
      <p className={styles.contextSummary}>{publicProductContext.summary}</p>
      <BoundaryBand
        aria-label="Product, network and qualification boundaries"
        className={styles.contextBoundaries}
        purpose="authority"
      >
        {publicProductContext.boundaries.map((boundary) => (
          <BoundaryBandRow key={boundary.id}>
            <BoundaryBandTerm>{boundary.label}</BoundaryBandTerm>
            <BoundaryBandDetail>{boundary.body}</BoundaryBandDetail>
          </BoundaryBandRow>
        ))}
      </BoundaryBand>
    </section>
  );
}
