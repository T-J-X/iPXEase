import type { ReactNode } from "react";

import { Container } from "@/components/ui/Container";

import { ProBillingSelector } from "./ProBillingSelector";
import type { BillingTerm, PricingPageContent } from "./pricing-view-model";
import styles from "./commercial-experience.module.css";

export function PricingPageShell({
  billingTerm,
  children,
  content,
}: {
  billingTerm: BillingTerm;
  children: ReactNode;
  content: PricingPageContent;
}) {
  return (
    <main className={styles.page} id="main-content" tabIndex={-1}>
      <Container size="wide">
        <header className={styles.hero}>
          <div className={styles.heroStatement}>
            <p className={styles.eyebrow}>{content.eyebrow}</p>
            <h1 className={styles.title}>{content.title}</h1>
            <p className={styles.introduction}>{content.introduction}</p>
          </div>

          <div className={styles.heroAside}>
            <ProBillingSelector
              annualComparison={content.annualComparison}
              billingTerm={billingTerm}
              content={content.termSelector}
            />
          </div>
        </header>

        {children}
      </Container>
    </main>
  );
}
