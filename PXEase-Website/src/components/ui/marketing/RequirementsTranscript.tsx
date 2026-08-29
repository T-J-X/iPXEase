import type { ReactNode } from "react";

import { StatusLabel, type StatusState } from "../StatusLabel";
import styles from "./marketing.module.css";
import type { MarketingHeadingLevel } from "./types";

export type RequirementTranscriptItem = {
  evidence?: ReactNode;
  id: string;
  label: ReactNode;
  state: StatusState;
  status: ReactNode;
  value: ReactNode;
};

export type RequirementsTranscriptProps = {
  eyebrow: ReactNode;
  headingLevel?: Extract<MarketingHeadingLevel, "h2" | "h3">;
  intro: ReactNode;
  items: readonly RequirementTranscriptItem[];
  title: ReactNode;
};

export function RequirementsTranscript({
  eyebrow,
  headingLevel = "h2",
  intro,
  items,
  title,
}: RequirementsTranscriptProps) {
  const Heading = headingLevel;

  return (
    <section className={styles.transcript}>
      <header className={styles.sectionHeader}>
        <p className={styles.eyebrow}>{eyebrow}</p>
        <Heading className={styles.sectionTitle}>{title}</Heading>
        <p className={styles.sectionIntro}>{intro}</p>
      </header>
      <ol className={styles.requirementsList}>
        {items.map((item) => (
          <li className={styles.requirement} key={item.id}>
            <span className={styles.requirementLabel}>{item.label}</span>
            <span className={styles.requirementContent}>
              <StatusLabel label={item.status} state={item.state} />
              <span>{item.value}</span>
              {item.evidence ? (
                <span className={styles.requirementEvidence}>
                  {item.evidence}
                </span>
              ) : null}
            </span>
          </li>
        ))}
      </ol>
    </section>
  );
}
