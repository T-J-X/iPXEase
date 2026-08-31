import Link from "next/link";

import type { WorkflowExperienceModel } from "./content-seams";
import { EvidenceReferences } from "./evidence-references";
import { ActionLinkView, ReleaseAction } from "./experience-elements";
import styles from "./product-workflow.module.css";

type WorkflowExperienceProps = Readonly<{
  content: WorkflowExperienceModel;
}>;

type WorkflowStage = WorkflowExperienceModel["ledger"]["stages"][number];

function requireStage(content: WorkflowExperienceModel, stageId: string): WorkflowStage {
  const stage = content.ledger.stages.find((item) => item.id === stageId);
  if (!stage) throw new Error(`W09 workflow requires W03 stage ${stageId}`);
  return stage;
}

function StageDisclosure({ stage }: { stage: WorkflowStage }) {
  return (
    <details className={styles.stageDisclosure}>
      <summary>Evidence, blocked state & next safe action</summary>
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
          <dd>{stage.evidenceEmitted}</dd>
        </div>
        <div>
          <dt>Blocked state</dt>
          <dd>{stage.blockedState}</dd>
        </div>
        <div>
          <dt>Degraded state</dt>
          <dd>{stage.degradedState}</dd>
        </div>
        <div>
          <dt>Next safe action</dt>
          <dd>{stage.nextAction}</dd>
        </div>
      </dl>
      <EvidenceReferences references={stage.evidence} />
    </details>
  );
}

function StageRecord({ stage }: { stage: WorkflowStage }) {
  return (
    <article className={styles.stageRecord} aria-labelledby={`${stage.id}-title`}>
      <header>
        <span className={styles.stageNumber}>{stage.index}</span>
        <div>
          <h2 id={`${stage.id}-title`}>{stage.name}</h2>
          <p>{stage.summary}</p>
        </div>
      </header>
      <StageDisclosure stage={stage} />
    </article>
  );
}

export function WorkflowExperience({ content }: WorkflowExperienceProps) {
  const discover = requireStage(content, "discover");
  const prepare = requireStage(content, "prepare");
  const publish = requireStage(content, "publish");
  const observe = requireStage(content, "observe");
  const reconcile = requireStage(content, "diagnose-recover");

  if (content.ledger.stages.length !== 5) {
    throw new Error("W09 workflow requires all 5 W03 operating stages");
  }

  return (
    <main id="main-content" className={styles.experience} data-route={content.route} tabIndex={-1}>
      <section className={styles.workflowHero} aria-labelledby={content.hero.id}>
        <div className={styles.shell}>
          <header className={styles.workflowHeroCopy}>
            <p className={styles.eyebrow}>{content.hero.eyebrow}</p>
            <h1 id={content.hero.id}>{content.hero.title}</h1>
            <p>{content.hero.summary}</p>
            <p className={styles.releaseTruth}>{content.hero.releaseTruth}</p>
            <ActionLinkView action={content.hero.primaryAction} />
            <EvidenceReferences references={content.hero.evidence} />
          </header>

          <nav className={styles.workflowRail} aria-label={content.ledger.heading.title}>
            <ol>
              {content.ledger.stages.map((stage) => (
                <li key={stage.id}>
                  <Link href={`#${stage.id}`}>
                    <span>{stage.index}</span>
                    <strong>{stage.name}</strong>
                  </Link>
                </li>
              ))}
            </ol>
          </nav>
        </div>
      </section>

      <section className={styles.workflowSequence} aria-labelledby={content.ledger.heading.id}>
        <div className={styles.shell}>
          <header className={styles.sectionLead}>
            <p className={styles.eyebrow}>{content.ledger.heading.eyebrow}</p>
            <h2 id={content.ledger.heading.id}>{content.ledger.heading.title}</h2>
            <p>{content.ledger.heading.introduction}</p>
          </header>

          <ol className={styles.stageList}>
            {[discover, prepare, publish, observe].map((stage) => (
              <li key={stage.id} id={stage.id}>
                <StageRecord stage={stage} />
              </li>
            ))}
          </ol>
        </div>
      </section>

      <section className={styles.outcomeScene} aria-labelledby="workflow-outcome-title">
        <div className={styles.shell}>
          <article className={styles.outcomeObject}>
            <header>
              <p className={styles.eyebrow}>Session evidence</p>
              <h2 id="workflow-outcome-title">Configured, delivered, qualified, outcome</h2>
            </header>
            <dl>
              <div>
                <dt>Configured</dt>
                <dd>{prepare.evidenceEmitted}</dd>
              </div>
              <div>
                <dt>Delivered</dt>
                <dd>{observe.action}</dd>
              </div>
              <div>
                <dt>Qualified</dt>
                <dd>
                  <ul>
                    {content.qualification.map((claim) => (
                      <li key={claim.key}>{claim.title}</li>
                    ))}
                  </ul>
                </dd>
              </div>
              <div>
                <dt>Outcome</dt>
                <dd>{observe.evidenceEmitted}</dd>
              </div>
            </dl>
            <aside className={styles.outcomeBoundary}>
              <strong>{content.clientBoundary.title}</strong>
              <p>{content.clientBoundary.detail}</p>
            </aside>
            {content.qualification.map((claim) => (
              <EvidenceReferences key={claim.key} references={claim.evidence} density="compact" />
            ))}
            <EvidenceReferences references={content.clientBoundary.evidence} density="compact" />
          </article>
        </div>
      </section>

      <section id={reconcile.id} className={styles.workflowTerminal} aria-label={reconcile.name}>
        <div className={styles.shell}>
          <StageRecord stage={reconcile} />
        </div>
      </section>

      <ReleaseAction content={content.releaseAction} />
    </main>
  );
}
