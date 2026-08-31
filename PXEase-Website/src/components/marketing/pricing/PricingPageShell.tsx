import type { ReactNode } from "react";

import { Container } from "@/components/ui/Container";

import { CommercialProductContext } from "./CommercialProductContext";
import type { PricingPageContent } from "./pricing-view-model";
import styles from "./commercial-experience.module.css";

export function PricingPageShell({
  children,
  content,
}: {
  children: ReactNode;
  content: PricingPageContent;
}) {
  return (
    <main className={styles.page} id="main-content" tabIndex={-1}>
      <section aria-labelledby="pricing-title" className={styles.heroScene} data-purpose="answer">
        <Container size="wide">
          <header className={styles.hero}>
            <div className={styles.heroStatement}>
              <p className={styles.eyebrow}>{content.eyebrow}</p>
              <h1 className={styles.title} id="pricing-title">
                {content.title}
              </h1>
              <p className={styles.introduction}>{content.introduction}</p>
            </div>
            <CommercialProductContext idPrefix="pricing" />
          </header>
        </Container>
      </section>

      {children}
    </main>
  );
}
