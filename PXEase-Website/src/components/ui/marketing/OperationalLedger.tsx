import type { ReactNode } from "react";

import styles from "./marketing.module.css";
import type { MarketingHeadingLevel } from "./types";

export type OperationalLedgerProps = {
  children: ReactNode;
  eyebrow: ReactNode;
  headingLevel?: Extract<MarketingHeadingLevel, "h2" | "h3">;
  intro: ReactNode;
  title: ReactNode;
};

export function OperationalLedger({
  children,
  eyebrow,
  headingLevel = "h2",
  intro,
  title,
}: OperationalLedgerProps) {
  const Heading = headingLevel;

  return (
    <section className={styles.ledger}>
      <header className={styles.sectionHeader}>
        <p className={styles.eyebrow}>{eyebrow}</p>
        <Heading className={styles.sectionTitle}>{title}</Heading>
        <p className={styles.sectionIntro}>{intro}</p>
      </header>
      <ol className={styles.ledgerList}>{children}</ol>
    </section>
  );
}

export type OperationalLedgerStepProps = {
  authority: ReactNode;
  blockedState: ReactNode;
  evidence: ReactNode;
  input: ReactNode;
  headingLevel?: Extract<MarketingHeadingLevel, "h3" | "h4">;
  nextAction: ReactNode;
  number: string;
  title: ReactNode;
};

export function OperationalLedgerStep({
  authority,
  blockedState,
  evidence,
  input,
  headingLevel = "h3",
  nextAction,
  number,
  title,
}: OperationalLedgerStepProps) {
  const Heading = headingLevel;
  const facts = [
    { kind: "input", label: "Input", value: input },
    { kind: "authority", label: "Authority", value: authority },
    { kind: "evidence", label: "Evidence", value: evidence },
    { kind: "blocked", label: "Blocked state", value: blockedState },
    { kind: "next", label: "Next action", value: nextAction },
  ] as const;

  return (
    <li className={styles.ledgerStep}>
      <span className={styles.stepNumber}>{number}</span>
      <div className={styles.stepContent}>
        <Heading className={styles.stepTitle}>{title}</Heading>
        <dl className={styles.stepFacts}>
          {facts.map((fact) => (
            <div className={styles.fact} data-kind={fact.kind} key={fact.kind}>
              <dt>{fact.label}</dt>
              <dd>{fact.value}</dd>
            </div>
          ))}
        </dl>
      </div>
    </li>
  );
}
