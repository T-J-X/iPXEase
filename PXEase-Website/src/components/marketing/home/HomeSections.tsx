import { Container } from "@/components/ui/Container";
import { LinkButton } from "@/components/ui/LinkButton";

import type { HomePageModel } from "./home-page-model";
import styles from "./home.module.css";

type ProductTruthsProps = Pick<HomePageModel, "productTruths">;

export function HomeProductTruths({ productTruths }: ProductTruthsProps) {
  return (
    <section
      aria-labelledby="product-truths-title"
      className={styles.truthsSection}
    >
      <Container>
        <div className={styles.sectionHeadingRow}>
          <div>
            <p className={styles.eyebrow}>{productTruths.eyebrow}</p>
            <h2 className={styles.sectionTitle} id="product-truths-title">
              {productTruths.heading}
            </h2>
          </div>
          {productTruths.summary ? (
            <p className={styles.sectionSummary}>{productTruths.summary}</p>
          ) : null}
        </div>

        <ol className={styles.truthLedger}>
          {productTruths.items.map((item, index) => (
            <li
              className={styles.truthItem}
              key={`${item.claimIds.join(":")}:${item.title}`}
            >
              <span className={styles.sequence} aria-hidden="true">
                {String(index + 1).padStart(2, "0")}
              </span>
              <h3>{item.title}</h3>
              <p>{item.detail}</p>
              <span className={styles.evidenceLabel}>
                <span className={styles.stateGlyph} aria-hidden="true" />
                {item.evidenceLabel}
              </span>
            </li>
          ))}
        </ol>
      </Container>
    </section>
  );
}

type WorkflowProps = Pick<HomePageModel, "workflow">;

export function HomeWorkflowProof({ workflow }: WorkflowProps) {
  return (
    <section
      aria-labelledby="workflow-proof-title"
      className={styles.workflowSection}
    >
      <Container>
        <div className={styles.workflowHeading}>
          <p className={styles.eyebrow}>{workflow.eyebrow}</p>
          <h2 className={styles.sectionTitle} id="workflow-proof-title">
            {workflow.heading}
          </h2>
          <p className={styles.sectionSummary}>{workflow.summary}</p>
        </div>

        <ol className={styles.workflowLedger}>
          {workflow.stages.map((stage, index) => (
            <li className={styles.workflowStage} key={stage.id}>
              <header>
                <span className={styles.sequence} aria-hidden="true">
                  {String(index + 1).padStart(2, "0")}
                </span>
                <h3>{stage.label}</h3>
              </header>
              <dl>
                <div>
                  <dt>Input</dt>
                  <dd>{stage.input}</dd>
                </div>
                <div>
                  <dt>Authority</dt>
                  <dd>{stage.authority}</dd>
                </div>
                <div>
                  <dt>Action</dt>
                  <dd>{stage.action}</dd>
                </div>
                <div>
                  <dt>Evidence</dt>
                  <dd>{stage.evidence}</dd>
                </div>
                <div>
                  <dt>Blocked state</dt>
                  <dd>{stage.blocked}</dd>
                </div>
                <div>
                  <dt>Degraded state</dt>
                  <dd>{stage.degraded}</dd>
                </div>
                <div>
                  <dt>Next action</dt>
                  <dd>{stage.nextAction}</dd>
                </div>
              </dl>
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

export function HomeUseCases({ useCases: content }: UseCasesProps) {
  return (
    <section aria-labelledby="use-cases-title" className={styles.casesSection}>
      <Container>
        <div className={styles.sectionHeadingRow}>
          <div>
            <p className={styles.eyebrow}>{content.eyebrow}</p>
            <h2 className={styles.sectionTitle} id="use-cases-title">
              {content.heading}
            </h2>
          </div>
          <p className={styles.sectionSummary}>{content.summary}</p>
        </div>

        <ul className={styles.caseIndex}>
          {content.items.map((item) => (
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
  return (
    <section
      aria-labelledby="pricing-summary-title"
      className={styles.pricingSection}
    >
      <Container className={styles.pricingLayout}>
        <div className={styles.pricingIntro}>
          <p className={styles.eyebrow}>{pricing.eyebrow}</p>
          <h2 className={styles.sectionTitle} id="pricing-summary-title">
            {pricing.heading}
          </h2>
          {pricing.summary ? (
            <p className={styles.sectionSummary}>{pricing.summary}</p>
          ) : null}
          <a className={styles.textLink} href={pricing.pricingHref}>
            {pricing.pricingLabel}
          </a>
        </div>

        <ol className={styles.offerLedger}>
          {pricing.offers.map((offer) => (
            <li key={offer.id}>
              <div>
                <p className={styles.offerStatus}>{offer.statusLabel}</p>
                <h3>{offer.name}</h3>
                <p>{offer.bestFor}</p>
                <p>{offer.summary}</p>
              </div>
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

type ProofProps = Pick<HomePageModel, "proof">;

export function HomeTrustProof({ proof }: ProofProps) {
  return (
    <section
      aria-labelledby="trust-proof-title"
      className={styles.proofSection}
    >
      <Container className={styles.proofLayout}>
        <div className={styles.proofIntro}>
          <p className={styles.eyebrow}>{proof.eyebrow}</p>
          <h2 className={styles.sectionTitle} id="trust-proof-title">
            {proof.heading}
          </h2>
          <p className={styles.sectionSummary}>{proof.summary}</p>
          <a className={styles.textLink} href={proof.securityHref}>
            {proof.securityLabel}
          </a>
        </div>

        <dl className={styles.proofTranscript}>
          {proof.items.map((item) => (
            <div key={item.id}>
              <dt>{item.label}</dt>
              <dd>
                <span className={styles.proofState}>
                  <span className={styles.stateGlyph} aria-hidden="true" />
                  {item.stateLabel}
                </span>
                <span>{item.detail}</span>
              </dd>
            </div>
          ))}
        </dl>
      </Container>
    </section>
  );
}

type ReleaseCtaProps = Pick<HomePageModel, "finalCta" | "release">;

export function HomeReleaseCta({ finalCta, release }: ReleaseCtaProps) {
  const primaryActionHref = release.primaryAction.href
    ? { href: release.primaryAction.href }
    : {};

  return (
    <section
      aria-labelledby="release-cta-title"
      className={styles.releaseCtaSection}
    >
      <Container className={styles.releaseCta}>
        <div>
          <p className={styles.eyebrow}>{release.label}</p>
          <h2 className={styles.sectionTitle} id="release-cta-title">
            {finalCta.heading}
          </h2>
          <p className={styles.sectionSummary}>{finalCta.summary}</p>
        </div>
        <LinkButton
          appearance="primary"
          disabled={release.primaryAction.disabled}
          {...primaryActionHref}
        >
          {release.primaryAction.label}
        </LinkButton>
      </Container>
    </section>
  );
}
