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
import { ExperienceHeroBlock, ReleaseAction } from "./experience-elements";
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
    <main id="main-content" className={styles.experience} data-route={content.route} tabIndex={-1}>
      <ExperienceHeroBlock content={content.hero} />

      <div className={styles.ledgerSection}>
        <OperationalLedger
          eyebrow={content.ledger.heading.eyebrow}
          intro={content.ledger.heading.introduction}
          title={<span id={content.ledger.heading.id}>{content.ledger.heading.title}</span>}
        >
          {content.ledger.stages.map((stage) => (
            <li key={stage.id} id={stage.id} className={styles.operationalLedgerRecord}>
              <header>
                <span className={styles.ledgerIndex}>{stage.index}</span>
                <div>
                  <PacketLabel kind="evidence">{stage.mediaChapterId}</PacketLabel>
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
                  <dt>Evidence</dt>
                  <dd>{stage.evidenceEmitted}</dd>
                </div>
                <div>
                  <dt>Blocked</dt>
                  <dd>{stage.blockedState}</dd>
                </div>
                <div>
                  <dt>Degraded</dt>
                  <dd>{stage.degradedState}</dd>
                </div>
                <div>
                  <dt>Next action</dt>
                  <dd>{stage.nextAction}</dd>
                </div>
              </dl>
              <EvidenceReferences references={stage.evidence} density="compact" />
            </li>
          ))}
        </OperationalLedger>
      </div>

      <section className={styles.chaptersSection} aria-label={content.routePurpose}>
        <div className={styles.evidenceChapters}>
          {content.chapters.map((chapter, index) => {
            const ChapterLayout =
              index % 2 === 0 ? CopyLeadingEvidenceChapter : MediaLeadingEvidenceChapter;
            const topologyState = topologyStateFor(chapter.stage.id);

            return (
              <div key={chapter.id} id={chapter.id} className={styles.chapterFrame}>
                <ChapterLayout
                  body={
                    <div className={styles.chapterBody}>
                      <p>{chapter.stage.summary}</p>
                      <details className={styles.technicalDisclosure}>
                        <summary>{chapter.stage.evidenceEmitted}</summary>
                        <dl>
                          <div>
                            <dt>Input</dt>
                            <dd>{chapter.stage.input}</dd>
                          </div>
                          <div>
                            <dt>Authority</dt>
                            <dd>{chapter.stage.authority}</dd>
                          </div>
                          <div>
                            <dt>Action</dt>
                            <dd>{chapter.stage.action}</dd>
                          </div>
                          <div>
                            <dt>Blocked</dt>
                            <dd>{chapter.stage.blockedState}</dd>
                          </div>
                          <div>
                            <dt>Degraded</dt>
                            <dd>{chapter.stage.degradedState}</dd>
                          </div>
                          <div>
                            <dt>Next action</dt>
                            <dd>{chapter.stage.nextAction}</dd>
                          </div>
                        </dl>
                      </details>
                      <EvidenceReferences references={chapter.stage.evidence} density="compact" />
                    </div>
                  }
                  eyebrow={chapter.media.title}
                  media={<VersionedProductFigure media={chapter.media} />}
                  title={chapter.stage.name}
                  topology={
                    <div className={styles.chapterRoute}>
                      <PacketLabel kind="interface">
                        {chapter.media.chapterId ?? chapter.id}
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

      <ReleaseAction content={content.releaseAction} />
    </main>
  );
}
