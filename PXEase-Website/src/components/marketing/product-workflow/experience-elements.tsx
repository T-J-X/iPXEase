import Link from "next/link";

import type { ActionLink, ReleaseCallToAction } from "./content-seams";
import { EvidenceReferences } from "./evidence-references";
import { ExperienceStatus } from "./experience-status";
import styles from "./product-workflow.module.css";

type ActionLinkViewProps = Readonly<{
  action: ActionLink;
  appearance?: "primary" | "secondary";
}>;

export function ActionLinkView({ action, appearance = "primary" }: ActionLinkViewProps) {
  const className = appearance === "primary" ? styles.primaryAction : styles.secondaryAction;
  const content = (
    <>
      <span>{action.label}</span>
      <small>{action.description}</small>
    </>
  );

  if (!action.enabled) {
    return (
      <span className={className} aria-disabled="true" data-disabled="true">
        {content}
      </span>
    );
  }

  return (
    <Link href={action.href} className={className}>
      {content}
    </Link>
  );
}

export function ReleaseAction({ content }: { content: ReleaseCallToAction }) {
  return (
    <section className={styles.releaseAction} aria-labelledby="release-action-title">
      <div className={styles.releaseCopy}>
        <p className={styles.eyebrow}>{content.eyebrow}</p>
        <h2 id="release-action-title">{content.title}</h2>
        <p>{content.summary}</p>
      </div>
      <div className={styles.releaseState}>
        <ExperienceStatus label={content.statusLabel} tone={content.tone} />
        <ActionLinkView action={content.primaryAction} />
        <EvidenceReferences references={content.evidence} density="compact" />
      </div>
    </section>
  );
}
