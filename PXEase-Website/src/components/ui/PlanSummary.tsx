import type { ReactNode } from "react";

import { PricePreview, type PricePreviewProps } from "./PricePreview";
import styles from "./commerce.module.css";

export type PlanSummaryProps = {
  description: ReactNode;
  name: string;
  price: PricePreviewProps;
  status?: ReactNode;
};

export function PlanSummary({
  description,
  name,
  price,
  status,
}: PlanSummaryProps) {
  return (
    <div className={styles.planSummary}>
      <strong className={styles.planName}>{name}</strong>
      <p className={styles.planDescription}>{description}</p>
      {status}
      <PricePreview {...price} />
    </div>
  );
}
