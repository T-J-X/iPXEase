import { Container } from "@/components/ui/Container";
import { StatusLabel } from "@/components/ui/StatusLabel";
import { homeBuyerJourneyContent } from "@/content/home";
import { resolveRoutePath } from "@/content/routes";

import type { HomePageModel } from "./home-page-model";
import { HomeReleaseAction } from "./HomeReleaseAction";
import styles from "./home.module.css";

const releaseStatusHref = resolveRoutePath("download");
const releaseNotesHref = resolveRoutePath("release-notes");

type ProductTruthsProps = Pick<HomePageModel, "productTruths">;

export function HomeProductTruths({ productTruths }: ProductTruthsProps) {
  const content = homeBuyerJourneyContent.boundary;

  return (
    <section aria-labelledby="product-truths-title" className={styles.boundarySection}>
      <Container size="wide">
        <header className={styles.sectionHeadingRow}>
          <div>
            <p className={styles.eyebrow}>{content.eyebrow}</p>
            <h2 className={styles.sectionTitle} id="product-truths-title">
              {content.heading}
            </h2>
          </div>
          <p className={styles.sectionSummary}>{content.summary}</p>
        </header>

        <div className={styles.boundaryRoute}>
          {content.nodes.map((node, index) => (
            <article data-boundary-node={index + 1} key={node.title}>
              <span aria-hidden="true" className={styles.boundaryNodeIndex}>
                0{index + 1}
              </span>
              <h3>{node.title}</h3>
              <p>{node.detail}</p>
            </article>
          ))}
        </div>

        <div className={styles.controlLedgerLayout}>
          <div className={styles.controlLedgerIntro}>
            <p className={styles.eyebrow}>What the Product Keeps Separate</p>
            <h3>{productTruths.heading}</h3>
            {productTruths.summary ? <p>{productTruths.summary}</p> : null}
          </div>

          <ul className={styles.controlLedger}>
            {productTruths.items.map((item) => (
              <li key={`${item.claimIds.join(":")}:${item.title}`}>
                <span className={styles.evidenceLabel}>
                  <span aria-hidden="true" className={styles.stateGlyph} />
                  {item.evidenceLabel}
                </span>
                <h4>{item.title}</h4>
                <p>{item.detail}</p>
              </li>
            ))}
          </ul>
        </div>
      </Container>
    </section>
  );
}

type WorkflowProps = Pick<HomePageModel, "workflow">;

export function HomeWorkflowProof({ workflow }: WorkflowProps) {
  const content = homeBuyerJourneyContent.workflow;

  return (
    <section aria-labelledby="workflow-proof-title" className={styles.workflowSection}>
      <Container size="wide">
        <header className={styles.workflowHeading}>
          <p className={styles.eyebrow}>{content.eyebrow}</p>
          <h2 className={styles.sectionTitle} id="workflow-proof-title">
            {content.heading}
          </h2>
          <p className={styles.sectionSummary}>{content.summary}</p>
        </header>

        <ol className={styles.workflowSequence}>
          {content.steps.map((step, index) => (
            <li key={step.title}>
              <article className={styles.workflowStep}>
                <header>
                  <span aria-hidden="true" className={styles.workflowIndex}>
                    {String(index + 1).padStart(2, "0")}
                  </span>
                  <h3>{step.title}</h3>
                </header>
                <p className={styles.workflowDecisionCopy}>{step.detail}</p>
              </article>
            </li>
          ))}
        </ol>

        <a className={styles.textLink} href={workflow.workflowHref}>
          {workflow.workflowLabel}
        </a>
      </Container>
    </section>
  );
}

type UseCasesProps = Pick<HomePageModel, "useCases">;

export function HomeUseCases({ useCases: contentModel }: UseCasesProps) {
  const content = homeBuyerJourneyContent.fit;

  return (
    <section aria-labelledby="use-cases-title" className={styles.casesSection}>
      <Container size="wide">
        <div className={styles.fitIntroduction}>
          <header>
            <p className={styles.eyebrow}>{content.eyebrow}</p>
            <h2 className={styles.sectionTitle} id="use-cases-title">
              {content.heading}
            </h2>
            <p className={styles.sectionSummary}>{content.summary}</p>
          </header>

          <aside aria-labelledby="fit-not-yet-title" className={styles.notYetPanel}>
            <p className={styles.notYetLabel}>Open Scope</p>
            <h3 id="fit-not-yet-title">{content.notYet.title}</h3>
            <p>{content.notYet.detail}</p>
          </aside>
        </div>

        <ul className={styles.caseIndex}>
          {contentModel.items.map((item) => (
            <li key={item.id}>
              <p className={styles.useCaseFit}>{item.fit}</p>
              <h3>{item.job}</h3>
              <p>{item.proofNeeded}</p>
            </li>
          ))}
        </ul>
      </Container>
    </section>
  );
}

type PricingProps = Pick<HomePageModel, "pricing">;

export function HomePricingSummary({ pricing }: PricingProps) {
  const content = homeBuyerJourneyContent.pricing;

  return (
    <section aria-labelledby="pricing-summary-title" className={styles.pricingSection}>
      <Container className={styles.pricingLayout} size="wide">
        <header className={styles.pricingIntro}>
          <p className={styles.eyebrow}>{content.eyebrow}</p>
          <h2 className={styles.sectionTitle} id="pricing-summary-title">
            {content.heading}
          </h2>
          <p className={styles.sectionSummary}>{content.summary}</p>
          {pricing.summary ? <p className={styles.sectionSummary}>{pricing.summary}</p> : null}
          <a className={styles.textLink} href={pricing.pricingHref}>
            {pricing.pricingLabel}
          </a>
        </header>

        <ol className={styles.offerLedger}>
          {pricing.offers.map((offer) => (
            <li data-plan={offer.id} key={offer.id}>
              <div className={styles.offerIdentity}>
                <p className={styles.offerStatus}>{offer.statusLabel}</p>
                <h3>{offer.name}</h3>
                <p>{offer.bestFor}</p>
              </div>
              <p className={styles.offerSummary}>{offer.summary}</p>
              <p className={styles.offerPrice}>
                <span>{offer.price}</span>
                <small>{offer.cadence}</small>
              </p>
            </li>
          ))}
        </ol>
      </Container>
    </section>
  );
}

export function HomeTrustProof() {
  const content = homeBuyerJourneyContent.qualification;

  return (
    <section aria-labelledby="trust-proof-title" className={styles.qualificationSection}>
      <Container size="wide">
        <header className={styles.sectionHeadingRow}>
          <div>
            <p className={styles.eyebrow}>{content.eyebrow}</p>
            <h2 className={styles.sectionTitle} id="trust-proof-title">
              {content.heading}
            </h2>
          </div>
          <p className={styles.sectionSummary}>{content.summary}</p>
        </header>

        <div className={styles.qualificationFrame}>
          <div className={styles.qualifiedColumn}>
            <p className={styles.qualificationLabel}>
              <span aria-hidden="true" className={styles.qualifiedGlyph} />
              {content.qualifiedHeading}
            </p>
            <ul>
              {content.qualified.map((item) => (
                <li key={item.title}>
                  <h3>{item.title}</h3>
                  <p>{item.detail}</p>
                </li>
              ))}
            </ul>
          </div>

          <div className={styles.openColumn}>
            <p className={styles.qualificationLabel}>{content.openHeading}</p>
            <ul>
              {content.open.map((item) => (
                <li key={item.title}>
                  <h3>{item.title}</h3>
                  <p>{item.detail}</p>
                </li>
              ))}
            </ul>
          </div>
        </div>

        <div className={styles.qualificationNote}>
          <p>{content.note}</p>
          <a className={styles.textLink} href={releaseNotesHref}>
            Read the Qualification Notes
          </a>
        </div>
      </Container>
    </section>
  );
}

type ReleaseCtaProps = Pick<HomePageModel, "finalCta" | "proof" | "release">;

export function HomeReleaseCta({ finalCta, proof, release }: ReleaseCtaProps) {
  const content = homeBuyerJourneyContent.availability;

  return (
    <section aria-labelledby="release-cta-title" className={styles.releaseCtaSection}>
      <Container className={styles.releaseCta} size="wide">
        <div className={styles.releaseCtaCopy}>
          <div className={styles.releaseCtaTopline}>
            <p className={styles.eyebrow}>{content.eyebrow}</p>
            <StatusLabel label={release.label} state="neutral" />
          </div>
          <h2 className={styles.sectionTitle} id="release-cta-title">
            {finalCta.heading}
          </h2>
          <p className={styles.releaseLead}>{proof.heading}</p>
          <p className={styles.sectionSummary}>{content.summary}</p>
          <p className={styles.releaseFinePrint}>{release.detail}</p>
          <p className={styles.releaseFinePrint}>{finalCta.summary}</p>
        </div>

        <div className={styles.releaseCtaActions}>
          <HomeReleaseAction action={release.primaryAction} />
          <a className={styles.textLink} href={releaseStatusHref}>
            {content.releaseLinkLabel}
          </a>
          <a className={styles.textLink} href={proof.securityHref}>
            {proof.securityLabel}
          </a>
        </div>
      </Container>
    </section>
  );
}
