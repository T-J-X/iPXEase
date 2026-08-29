import { PacketLabel } from "@/components/brand/PacketLabel";
import {
  DecorativeTopologyTrace,
  type BootSignalStage,
  type EvidenceOutcome,
} from "@/components/brand/TopologyTrace";
import {
  CopyLeadingEvidenceChapter,
  MediaLeadingEvidenceChapter,
} from "@/components/ui/marketing/EvidenceChapter";
import { OperationalLedger } from "@/components/ui/marketing/OperationalLedger";

import type { WorkflowExperienceModel } from "./content-seams";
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
import { VersionedProductFigure } from "./versioned-product-figure";

type WorkflowExperienceProps = Readonly<{
  content: WorkflowExperienceModel;
}>;

function topologyStateFor(stageId: string): Readonly<{
  outcome: EvidenceOutcome;
  stage: BootSignalStage;
}> {
  switch (stageId) {
    case "prepare":
      return { outcome: "pending", stage: "prepare" };
    case "publish":
      return { outcome: "pending", stage: "publish" };
    case "observe":
      return { outcome: "observed", stage: "observe" };
    case "diagnose-recover":
      return { outcome: "blocked", stage: "observe" };
    default:
      return { outcome: "pending", stage: "discover" };
  }
}

export function WorkflowExperience({ content }: WorkflowExperienceProps) {
  return (
    <article className={styles.experience} data-route={content.route}>
      <ExperienceHeroBlock content={content.hero} />

      <div className={styles.ledgerSection}>
        <OperationalLedger
          eyebrow={content.ledger.heading.eyebrow}
          intro={content.ledger.heading.introduction}
          title={
            <span id={content.ledger.heading.id}>
              {content.ledger.heading.title}
            </span>
          }
        >
          {content.ledger.stages.map((stage) => (
            <li
              key={stage.id}
              id={stage.id}
              className={styles.operationalLedgerRecord}
            >
              <header>
                <span className={styles.ledgerIndex}>{stage.index}</span>
                <div>
                  <PacketLabel kind="evidence">{stage.packetLabel}</PacketLabel>
                  <h3>{stage.name}</h3>
                  <p>{stage.summary}</p>
                </div>
              </header>
              <dl className={styles.ledgerFields}>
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
                  <dt>Evidence emitted</dt>
                  <dd>{stage.evidenceEmitted}</dd>
                </div>
                <div>
                  <dt>Blocked or degraded</dt>
                  <dd>{stage.blockedState}</dd>
                </div>
                <div>
                  <dt>Next action</dt>
                  <dd>{stage.nextAction}</dd>
                </div>
              </dl>
              <EvidenceReferences
                references={stage.evidence}
                density="compact"
              />
            </li>
          ))}
        </OperationalLedger>
      </div>

      <section
        className={styles.chaptersSection}
        aria-labelledby={content.chapters.heading.id}
      >
        <SectionHeadingBlock heading={content.chapters.heading} />
        <div className={styles.evidenceChapters}>
          {content.chapters.items.map((chapter, index) => {
            const ChapterLayout =
              index % 2 === 0
                ? CopyLeadingEvidenceChapter
                : MediaLeadingEvidenceChapter;
            const topologyState = topologyStateFor(chapter.stageId);

            return (
              <div
                key={chapter.id}
                id={chapter.id}
                className={styles.chapterFrame}
              >
                <ChapterLayout
                  body={
                    <div className={styles.chapterBody}>
                      {chapter.paragraphs.map((paragraph) => (
                        <p key={paragraph}>{paragraph}</p>
                      ))}
                      <details className={styles.technicalDisclosure}>
                        <summary>{chapter.detailSummary}</summary>
                        <dl>
                          {chapter.details.map((detail) => (
                            <div key={`${detail.label}:${detail.value}`}>
                              <dt>{detail.label}</dt>
                              <dd>{detail.value}</dd>
                            </div>
                          ))}
                        </dl>
                      </details>
                      <EvidenceReferences
                        references={chapter.evidence}
                        density="compact"
                      />
                    </div>
                  }
                  eyebrow={chapter.eyebrow}
                  media={<VersionedProductFigure media={chapter.media} />}
                  title={chapter.title}
                  topology={
                    <div className={styles.chapterRoute}>
                      <PacketLabel kind="interface">
                        {chapter.topologyLabel}
                      </PacketLabel>
                      <DecorativeTopologyTrace
                        outcome={topologyState.outcome}
                        stage={topologyState.stage}
                      />
                    </div>
                  }
                />
              </div>
            );
          })}
        </div>
      </section>

      <section
        className={styles.stateModelSection}
        aria-labelledby={content.stateModel.heading.id}
      >
        <SectionHeadingBlock heading={content.stateModel.heading} />
        <ol className={styles.stateSequence}>
          {content.stateModel.items.map((item) => (
            <li key={item.label}>
              <span className={styles.indexNumber}>{item.index}</span>
              <div>
                <h3>{item.label}</h3>
                <p>{item.definition}</p>
                <p className={styles.stateConsequence}>{item.consequence}</p>
                <EvidenceReferences
                  references={item.evidence}
                  density="compact"
                />
              </div>
            </li>
          ))}
        </ol>
      </section>

      <section
        className={styles.readinessSection}
        aria-labelledby={content.readiness.heading.id}
      >
        <SectionHeadingBlock heading={content.readiness.heading} />
        <dl className={styles.readinessLedger}>
          {content.readiness.items.map((item) => (
            <div key={item.label} data-tone={item.tone}>
              <dt>
                <span>{item.label}</span>
                <ExperienceStatus label={item.status} tone={item.tone} />
              </dt>
              <dd>
                <p>{item.explanation}</p>
                <EvidenceReferences
                  references={item.evidence}
                  density="compact"
                />
              </dd>
            </div>
          ))}
        </dl>
      </section>

      <section
        className={styles.failureSection}
        aria-labelledby={content.failureRoute.heading.id}
      >
        <SectionHeadingBlock heading={content.failureRoute.heading} />
        <ol className={styles.failureRoute}>
          {content.failureRoute.items.map((item) => (
            <li key={item.index}>
              <span className={styles.indexNumber}>{item.index}</span>
              <dl>
                <div>
                  <dt>Observed</dt>
                  <dd>{item.observation}</dd>
                </div>
                <div>
                  <dt>Interpretation</dt>
                  <dd>{item.interpretation}</dd>
                </div>
                <div>
                  <dt>Next action</dt>
                  <dd>{item.nextAction}</dd>
                </div>
              </dl>
              <EvidenceReferences
                references={item.evidence}
                density="compact"
              />
            </li>
          ))}
        </ol>
      </section>

      <ExperienceRequirements content={content.requirements} />

      <TrustNavigation items={content.trustDestinations} />

      <ReleaseAction content={content.releaseAction} />
    </article>
  );
}
