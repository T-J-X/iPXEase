import type { ReactNode } from "react";

import styles from "./marketing.module.css";
import type { MarketingHeadingLevel } from "./types";

export type SignalApertureProps = {
  actions: ReactNode;
  description: ReactNode;
  eyebrow: ReactNode;
  headingLevel?: Extract<MarketingHeadingLevel, "h1" | "h2" | "h3">;
  productFrame?: ReactNode;
  releaseStatus: ReactNode;
  signal: ReactNode;
  title: ReactNode;
};

export function SignalAperture({
  actions,
  description,
  eyebrow,
  headingLevel = "h1",
  productFrame,
  releaseStatus,
  signal,
  title,
}: SignalApertureProps) {
  const Heading = headingLevel;

  return (
    <header className={styles.aperture} data-theme="light">
      <div className={styles.apertureCopy}>
        <p className={styles.eyebrow}>{eyebrow}</p>
        <Heading className={styles.apertureTitle}>{title}</Heading>
        <div>{releaseStatus}</div>
        <p className={styles.apertureDescription}>{description}</p>
        <div className={styles.apertureActions}>{actions}</div>
      </div>
      <div className={styles.apertureSignal}>{signal}</div>
      {productFrame ? <div className={styles.apertureProduct}>{productFrame}</div> : null}
    </header>
  );
}
