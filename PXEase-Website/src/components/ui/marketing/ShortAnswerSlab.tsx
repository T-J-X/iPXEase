import type { ReactNode } from "react";

import styles from "./marketing.module.css";

export type ShortAnswerSlabProps = {
  answer: ReactNode;
  detail: ReactNode;
  evidence: ReactNode;
  eyebrow: ReactNode;
};

export function ShortAnswerSlab({ answer, detail, evidence, eyebrow }: ShortAnswerSlabProps) {
  return (
    <div className={styles.shortAnswer} data-theme="dark">
      <div className={styles.sectionHeader}>
        <p className={styles.eyebrow}>{eyebrow}</p>
        <p className={styles.shortAnswerStatement}>{answer}</p>
      </div>
      <div className={styles.sectionHeader}>
        <p className={styles.shortAnswerDetail}>{detail}</p>
        <div className={styles.shortAnswerEvidence}>{evidence}</div>
      </div>
    </div>
  );
}
