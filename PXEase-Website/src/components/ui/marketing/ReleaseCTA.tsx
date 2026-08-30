import type { ReactNode } from "react";

import styles from "./marketing.module.css";
import type { MarketingHeadingLevel } from "./types";

export type ReleaseCTAProps = {
  description: ReactNode;
  eyebrow: ReactNode;
  headingLevel?: Extract<MarketingHeadingLevel, "h2" | "h3">;
  primaryAction: ReactNode;
  secondaryAction?: ReactNode;
  status: ReactNode;
  title: ReactNode;
};

export function ReleaseCTA({
  description,
  eyebrow,
  headingLevel = "h2",
  primaryAction,
  secondaryAction,
  status,
  title,
}: ReleaseCTAProps) {
  const Heading = headingLevel;

  return (
    <section className={styles.release} data-publication-gate="" data-theme="dark">
      <div className={styles.releaseCopy}>
        <p className={styles.eyebrow}>{eyebrow}</p>
        <Heading className={styles.releaseTitle}>{title}</Heading>
        <p className={styles.releaseDescription}>{description}</p>
      </div>
      <div className={styles.releaseMeta}>
        {status}
        <div className={styles.releaseActions}>
          {primaryAction}
          {secondaryAction}
        </div>
      </div>
    </section>
  );
}
