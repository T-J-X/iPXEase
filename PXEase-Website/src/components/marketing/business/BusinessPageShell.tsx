import type { ReactNode } from "react";

import { Container } from "@/components/ui/Container";
import { PrimaryLinkButton } from "@/components/ui/LinkButton";

import { CommercialFaq } from "../pricing/CommercialFaq";
import type { BusinessPageContent } from "../pricing/pricing-view-model";
import styles from "../pricing/commercial-experience.module.css";

export function BusinessPageShell({
  children,
  content,
}: {
  children: ReactNode;
  content: BusinessPageContent;
}) {
  return (
    <main className={styles.page} id="main-content">
      <Container size="wide">
        <header className={styles.hero}>
          <div className={styles.heroStatement}>
            <p className={styles.eyebrow}>{content.eyebrow}</p>
            <h1 className={styles.title}>{content.title}</h1>
            <p className={styles.introduction}>{content.introduction}</p>
          </div>
          <div className={styles.heroAside}>{children}</div>
        </header>

        <section
          aria-labelledby="business-values-title"
          className={styles.section}
        >
          <div className={styles.sectionHeader}>
            <h2 className={styles.sectionTitle} id="business-values-title">
              {content.values.title}
            </h2>
            <p className={styles.sectionIntroduction}>
              {content.values.introduction}
            </p>
          </div>
          <ol className={styles.valueList}>
            {content.values.items.map((item) => (
              <li className={styles.valueItem} key={item.id}>
                <p className={styles.dataLabel}>{item.label}</p>
                <h3>{item.title}</h3>
                {item.description ? <p>{item.description}</p> : null}
              </li>
            ))}
          </ol>
        </section>

        <section
          aria-labelledby="control-ledger-title"
          className={styles.section}
        >
          <div className={styles.sectionHeader}>
            <h2 className={styles.sectionTitle} id="control-ledger-title">
              {content.controlLedger.title}
            </h2>
            <p className={styles.sectionIntroduction}>
              {content.controlLedger.introduction}
            </p>
          </div>
          <dl className={styles.ledger}>
            {content.controlLedger.rows.map((row) => (
              <div className={styles.ledgerRow} key={row.label}>
                <dt>{row.label}</dt>
                <dd>{row.value}</dd>
              </div>
            ))}
          </dl>
        </section>

        <section aria-labelledby="procurement-title" className={styles.section}>
          <div className={styles.sectionHeader}>
            <h2 className={styles.sectionTitle} id="procurement-title">
              {content.procurement.title}
            </h2>
            <p className={styles.sectionIntroduction}>
              {content.procurement.introduction}
            </p>
          </div>
          <ol className={styles.procurementList}>
            {content.procurement.steps.map((step) => (
              <li className={styles.procurementItem} key={step.id}>
                <span className={styles.procurementLabel}>{step.label}</span>
                <div>
                  <h3>{step.title}</h3>
                  <p>{step.description}</p>
                </div>
              </li>
            ))}
          </ol>
        </section>

        <section
          aria-labelledby="offline-title"
          className={styles.offlinePanel}
        >
          <h2 id="offline-title">{content.offline.title}</h2>
          <div>
            <p>{content.offline.description}</p>
            <p className={styles.limitation}>{content.offline.limitation}</p>
          </div>
        </section>

        <CommercialFaq faq={content.faq} headingId="business-faq-title" />

        <section
          aria-labelledby="business-cta-title"
          className={styles.ctaPanel}
        >
          <div>
            <h2 id="business-cta-title">{content.cta.title}</h2>
            <p>{content.cta.description}</p>
          </div>
          <div className={styles.planAction}>
            <PrimaryLinkButton
              className={styles.actionControl}
              href={content.cta.href}
            >
              {content.cta.label}
            </PrimaryLinkButton>
            <p className={styles.supportingText}>
              {content.cta.supportingText}
            </p>
          </div>
        </section>
      </Container>
    </main>
  );
}
