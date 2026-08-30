import type { ReactNode } from "react";

import { Container } from "@/components/ui/Container";
import { PrimaryLinkButton } from "@/components/ui/LinkButton";
import {
  BoundaryBand,
  BoundaryBandDetail,
  BoundaryBandRow,
  BoundaryBandTerm,
} from "@/components/ui/editorial/BoundaryBand";
import { NearBlackScene } from "@/components/ui/editorial/Scene";

import { CommercialFaq } from "../pricing/CommercialFaq";
import { CommercialProductContext } from "../pricing/CommercialProductContext";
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
    <main className={styles.page} id="main-content" tabIndex={-1}>
      <section aria-labelledby="business-title" className={styles.heroScene} data-purpose="answer">
        <Container size="wide">
          <header className={styles.hero}>
            <div className={styles.heroStatement}>
              <p className={styles.eyebrow}>{content.eyebrow}</p>
              <h1 className={styles.title} id="business-title">
                {content.title}
              </h1>
              <p className={styles.introduction}>{content.introduction}</p>
            </div>
            <CommercialProductContext idPrefix="business" />
          </header>
          <div className={styles.businessHeroPrice}>{children}</div>
        </Container>
      </section>

      <NearBlackScene
        aria-labelledby="business-operating-title"
        className={styles.operatingScene}
        purpose="operation"
      >
        <Container size="wide">
          <header className={styles.registerHeader}>
            <div>
              <p className={styles.eyebrow}>{content.values.title}</p>
              <h2 className={styles.sectionTitle} id="business-operating-title">
                {content.controlLedger.title}
              </h2>
            </div>
            <p className={styles.sectionIntroduction}>{content.controlLedger.introduction}</p>
          </header>

          <BoundaryBand
            aria-label="Business operating terms"
            className={styles.businessLedger}
            purpose="operation"
          >
            {content.controlLedger.rows.map((row) => (
              <BoundaryBandRow key={row.label}>
                <BoundaryBandTerm>{row.label}</BoundaryBandTerm>
                <BoundaryBandDetail>{row.value}</BoundaryBandDetail>
              </BoundaryBandRow>
            ))}
          </BoundaryBand>

          <section aria-labelledby="offline-title" className={styles.offlineNote}>
            <div>
              <p className={styles.dataLabel}>Operating limit</p>
              <h3 id="offline-title">{content.offline.title}</h3>
            </div>
            <div>
              <p>{content.offline.description}</p>
              <p className={styles.limitation}>{content.offline.limitation}</p>
            </div>
          </section>
        </Container>

        <section
          aria-labelledby="procurement-title"
          className={styles.procurementScene}
          data-purpose="decision"
        >
          <Container size="wide">
            <div className={styles.procurementDossier}>
              <header className={styles.sectionHeader}>
                <h2 className={styles.sectionTitle} id="procurement-title">
                  {content.procurement.title}
                </h2>
                <p className={styles.sectionIntroduction}>{content.procurement.introduction}</p>
              </header>

              <BoundaryBand
                aria-label="Business procurement path"
                className={styles.procurementGate}
                purpose="decision"
              >
                {content.procurement.steps.map((step) => (
                  <BoundaryBandRow key={step.id}>
                    <BoundaryBandTerm>{step.label}</BoundaryBandTerm>
                    <BoundaryBandDetail>
                      <strong className={styles.boundaryHeading}>{step.title}</strong>
                      <span className={styles.boundaryCopy}>{step.description}</span>
                    </BoundaryBandDetail>
                  </BoundaryBandRow>
                ))}
              </BoundaryBand>

              <div className={styles.procurementAction}>
                <p>{content.cta.description}</p>
                <div className={styles.planAction}>
                  <PrimaryLinkButton className={styles.actionControl} href={content.cta.href}>
                    {content.cta.label}
                  </PrimaryLinkButton>
                  <p className={styles.supportingText}>{content.cta.supportingText}</p>
                </div>
              </div>
            </div>

            <CommercialFaq faq={content.faq} headingId="business-faq-title" />
          </Container>
        </section>
      </NearBlackScene>
    </main>
  );
}
