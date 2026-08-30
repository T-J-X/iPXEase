import Link from "next/link";

import { ControlBoundaryMatrix } from "@/components/ui/marketing/ControlBoundaryMatrix";
import { ShortAnswerSlab } from "@/components/ui/marketing/ShortAnswerSlab";

import type { ProductExperienceModel } from "./content-seams";
import { EvidenceReferences } from "./evidence-references";
import { ExperienceStatus } from "./experience-status";
import {
  ExperienceHeroBlock,
  ExperienceRequirements,
  ReleaseAction,
  SectionHeadingBlock,
} from "./experience-elements";
import styles from "./product-workflow.module.css";

type ProductExperienceProps = Readonly<{
  content: ProductExperienceModel;
}>;

type Boundary = ProductExperienceModel["boundaries"]["product"];

function BoundaryFacts({ boundary }: { boundary: Boundary }) {
  return (
    <div className={styles.boundaryEvidence}>
      <strong>{boundary.label}</strong>
      <ul>
        {boundary.facts.map((fact) => (
          <li key={fact.text}>
            <p>{fact.text}</p>
            <EvidenceReferences references={fact.evidence} density="compact" />
          </li>
        ))}
      </ul>
    </div>
  );
}

export function ProductExperience({ content }: ProductExperienceProps) {
  const leadAnswer = content.shortAnswer.items[0]!;

  return (
    <main id="main-content" className={styles.experience} data-route={content.route} tabIndex={-1}>
      <ExperienceHeroBlock content={content.hero} />

      <section className={styles.shortAnswer} aria-labelledby={content.shortAnswer.id}>
        <ShortAnswerSlab
          answer={<span id={content.shortAnswer.id}>{content.shortAnswer.title}</span>}
          detail={leadAnswer.text}
          evidence={<EvidenceReferences references={leadAnswer.evidence} />}
          eyebrow={content.shortAnswer.eyebrow}
        />
        <div className={styles.shortAnswerParagraphs}>
          {content.shortAnswer.items.slice(1).map((item) => (
            <div key={item.text}>
              <p>{item.text}</p>
              <EvidenceReferences references={item.evidence} density="compact" />
            </div>
          ))}
        </div>
      </section>

      <section className={styles.evidenceRibbonSection} aria-label={content.shortAnswer.eyebrow}>
        <ul className={styles.evidenceRibbon}>
          {content.evidenceRibbon.map((item) => (
            <li key={item.text} data-tone={item.tone}>
              <ExperienceStatus label={item.status} tone={item.tone} />
              <p className={styles.ribbonStatement}>{item.text}</p>
              <EvidenceReferences references={item.evidence} density="compact" />
            </li>
          ))}
        </ul>
      </section>

      <nav className={styles.situationsIndex} aria-label={content.routePurpose}>
        <ol>
          {content.situations.map((situation) => (
            <li key={situation.id}>
              <Link href={`#${situation.id}`}>
                <span className={styles.indexNumber}>{situation.index}</span>
                <span>
                  <strong>{situation.title}</strong>
                  <small>{situation.situation}</small>
                </span>
              </Link>
            </li>
          ))}
        </ol>
      </nav>

      <section className={styles.capabilitySection} aria-label={content.routePurpose}>
        <div className={styles.capabilityIndex}>
          <section>
            <ol>
              {content.situations.map((situation) => (
                <li key={situation.id} id={situation.id}>
                  <span className={styles.indexNumber}>{situation.index}</span>
                  <div>
                    <h2>{situation.title}</h2>
                    <p>{situation.situation}</p>
                    <p>{situation.productResponse}</p>
                  </div>
                  <EvidenceReferences references={situation.evidence} density="compact" />
                </li>
              ))}
            </ol>
          </section>
        </div>
      </section>

      <div className={styles.boundarySection}>
        <ControlBoundaryMatrix
          boundaries={[
            {
              id: content.boundaries.heading.id,
              operator: <BoundaryFacts boundary={content.boundaries.operator} />,
              product: <BoundaryFacts boundary={content.boundaries.product} />,
              router: <BoundaryFacts boundary={content.boundaries.router} />,
              subject: content.routeLabel,
            },
          ]}
          eyebrow={content.boundaries.heading.eyebrow}
          intro={content.boundaries.heading.introduction}
          title={<span id={content.boundaries.heading.id}>{content.boundaries.heading.title}</span>}
        />
      </div>

      <section
        className={styles.capabilitySection}
        aria-labelledby={content.capabilityIndex.heading.id}
      >
        <SectionHeadingBlock heading={content.capabilityIndex.heading} />
        <div className={styles.capabilityIndex}>
          <section>
            <ol>
              {content.capabilityIndex.items.map((capability) => (
                <li key={capability.id} id={capability.id}>
                  <span className={styles.indexNumber}>
                    {String(capability.order).padStart(2, "0")}
                  </span>
                  <div>
                    <h3>{capability.title}</h3>
                    <p>{capability.detail}</p>
                  </div>
                  <EvidenceReferences references={capability.evidence} density="compact" />
                </li>
              ))}
            </ol>
          </section>
        </div>
      </section>

      <ExperienceRequirements content={content.requirements} />

      <section className={styles.limitationsSection} aria-label={content.releaseAction.summary}>
        <ol className={styles.limitationLedger}>
          {content.limitations.map((item, index) => (
            <li key={item.id} data-tone={item.tone}>
              <div className={styles.limitationIndex}>
                <span className={styles.indexNumber}>{String(index + 1).padStart(2, "0")}</span>
                <ExperienceStatus label={item.status} tone={item.tone} />
              </div>
              <div>
                <h3>{item.title}</h3>
                <p>{item.detail}</p>
                <Link href={item.nextAction.href}>{item.nextAction.label}</Link>
              </div>
              <EvidenceReferences references={item.evidence} density="compact" />
            </li>
          ))}
        </ol>
      </section>

      <section className={styles.questionsSection} aria-label={content.routePurpose}>
        <div className={styles.questionList}>
          {content.questions.map((item) => (
            <details key={item.id}>
              <summary>{item.question}</summary>
              <div>
                <p>{item.answer}</p>
                {item.nextAction ? (
                  <Link href={item.nextAction.href}>{item.nextAction.label}</Link>
                ) : null}
                <EvidenceReferences references={item.evidence} density="compact" />
              </div>
            </details>
          ))}
        </div>
      </section>

      <ReleaseAction content={content.releaseAction} />
    </main>
  );
}
