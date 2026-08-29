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
  TrustNavigation,
} from "./experience-elements";
import styles from "./product-workflow.module.css";

type ProductExperienceProps = Readonly<{
  content: ProductExperienceModel;
}>;

export function ProductExperience({ content }: ProductExperienceProps) {
  return (
    <article className={styles.experience} data-route={content.route}>
      <ExperienceHeroBlock content={content.hero} />

      <section
        className={styles.shortAnswer}
        aria-labelledby={content.shortAnswer.heading.id}
      >
        <ShortAnswerSlab
          answer={
            <span id={content.shortAnswer.heading.id}>
              {content.shortAnswer.heading.title}
            </span>
          }
          detail={content.shortAnswer.heading.introduction}
          evidence={
            <EvidenceReferences references={content.shortAnswer.evidence} />
          }
          eyebrow={content.shortAnswer.heading.eyebrow}
        />
        <div className={styles.shortAnswerParagraphs}>
          {content.shortAnswer.paragraphs.map((paragraph) => (
            <p key={paragraph}>{paragraph}</p>
          ))}
        </div>
      </section>

      <section
        className={styles.evidenceRibbonSection}
        aria-labelledby={content.evidenceRibbon.heading.id}
      >
        <SectionHeadingBlock heading={content.evidenceRibbon.heading} />
        <ul className={styles.evidenceRibbon}>
          {content.evidenceRibbon.items.map((item) => (
            <li key={item.statement} data-tone={item.tone}>
              <ExperienceStatus label={item.label} tone={item.tone} />
              <p className={styles.ribbonStatement}>{item.statement}</p>
              <p>{item.detail}</p>
              <EvidenceReferences
                references={item.evidence}
                density="compact"
              />
            </li>
          ))}
        </ul>
      </section>

      <nav
        className={styles.situationsIndex}
        aria-labelledby={content.situations.heading.id}
      >
        <SectionHeadingBlock heading={content.situations.heading} />
        <ol>
          {content.situations.items.map((situation) => (
            <li key={situation.id}>
              <Link href={`#${situation.destinationId}`}>
                <span className={styles.indexNumber}>{situation.index}</span>
                <span>
                  <strong>{situation.title}</strong>
                  <small>{situation.summary}</small>
                </span>
              </Link>
              <EvidenceReferences
                references={situation.evidence}
                density="compact"
              />
            </li>
          ))}
        </ol>
      </nav>

      <div className={styles.boundarySection}>
        <ControlBoundaryMatrix
          boundaries={content.boundaries.items.map((item, index) => ({
            id: `${index}:${item.subject}`,
            operator: (
              <div className={styles.boundaryEvidence}>
                <p>{item.silentChangeBoundary}</p>
                <EvidenceReferences
                  references={item.evidence}
                  density="compact"
                />
              </div>
            ),
            product: item.productAuthority,
            router: item.routerAuthority,
            subject: item.subject,
          }))}
          eyebrow={content.boundaries.heading.eyebrow}
          intro={content.boundaries.heading.introduction}
          title={
            <span id={content.boundaries.heading.id}>
              {content.boundaries.heading.title}
            </span>
          }
        />
      </div>

      <section
        className={styles.capabilitySection}
        aria-labelledby={content.capabilityIndex.heading.id}
      >
        <SectionHeadingBlock heading={content.capabilityIndex.heading} />
        <div className={styles.capabilityIndex}>
          {content.capabilityIndex.groups.map((group) => (
            <section key={group.label}>
              <header>
                <h3>{group.label}</h3>
                <p>{group.introduction}</p>
              </header>
              <ol>
                {group.capabilities.map((capability, index) => (
                  <li key={capability.id} id={capability.id}>
                    <span className={styles.indexNumber}>
                      {String(index + 1).padStart(2, "0")}
                    </span>
                    <div>
                      <h4>{capability.title}</h4>
                      <p>{capability.detail}</p>
                      {capability.requirementHref ? (
                        <Link href={capability.requirementHref}>
                          Read the linked requirement
                        </Link>
                      ) : null}
                    </div>
                    <EvidenceReferences
                      references={capability.evidence}
                      density="compact"
                    />
                  </li>
                ))}
              </ol>
            </section>
          ))}
        </div>
      </section>

      <ExperienceRequirements content={content.requirements} />

      <section
        className={styles.limitationsSection}
        aria-labelledby={content.limitations.heading.id}
      >
        <SectionHeadingBlock heading={content.limitations.heading} />
        <ol className={styles.limitationLedger}>
          {content.limitations.items.map((item, index) => (
            <li key={item.title} data-tone={item.tone}>
              <div className={styles.limitationIndex}>
                <span className={styles.indexNumber}>
                  {String(index + 1).padStart(2, "0")}
                </span>
                <ExperienceStatus label={item.statusLabel} tone={item.tone} />
              </div>
              <div>
                <h3>{item.title}</h3>
                <p>{item.detail}</p>
                <p className={styles.limitationImpact}>{item.impact}</p>
                <Link href={item.nextAction.href}>{item.nextAction.label}</Link>
              </div>
              <EvidenceReferences
                references={item.evidence}
                density="compact"
              />
            </li>
          ))}
        </ol>
      </section>

      <section
        className={styles.questionsSection}
        aria-labelledby={content.questions.heading.id}
      >
        <SectionHeadingBlock heading={content.questions.heading} />
        <div className={styles.questionList}>
          {content.questions.items.map((item) => (
            <details key={item.question}>
              <summary>{item.question}</summary>
              <div>
                {item.answer.map((paragraph) => (
                  <p key={paragraph}>{paragraph}</p>
                ))}
                <EvidenceReferences
                  references={item.evidence}
                  density="compact"
                />
              </div>
            </details>
          ))}
        </div>
      </section>

      <TrustNavigation items={content.trustDestinations} />

      <ReleaseAction content={content.releaseAction} />
    </article>
  );
}
