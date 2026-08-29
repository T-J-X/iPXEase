import Link from "next/link";

import { IPXEaseMark } from "@/components/brand/IPXEaseMark";
import { DecorativeTopologyTrace } from "@/components/brand/TopologyTrace";
import { ReleaseCTA } from "@/components/ui/marketing/ReleaseCTA";
import { RequirementsTranscript } from "@/components/ui/marketing/RequirementsTranscript";
import { SignalAperture } from "@/components/ui/marketing/SignalAperture";

import type {
  ActionLink,
  ExperienceHero,
  ReleaseCallToAction,
  RequirementsContent,
  SectionHeading,
  TrustDestination,
} from "./content-seams";
import {
  EvidenceReferences,
  InlineEvidenceReferences,
} from "./evidence-references";
import { ExperienceStatus, statusStateForTone } from "./experience-status";
import styles from "./product-workflow.module.css";
import { VersionedProductFigure } from "./versioned-product-figure";

type SectionHeadingBlockProps = Readonly<{
  heading: SectionHeading;
}>;

export function SectionHeadingBlock({ heading }: SectionHeadingBlockProps) {
  return (
    <header className={styles.sectionHeading}>
      <p className={styles.eyebrow}>{heading.eyebrow}</p>
      <h2 id={heading.id}>{heading.title}</h2>
      <p>{heading.introduction}</p>
    </header>
  );
}

type ActionClusterProps = Readonly<{
  primary: ActionLink;
  secondary?: ActionLink;
}>;

type ActionLinkViewProps = Readonly<{
  action: ActionLink;
  appearance: "primary" | "secondary";
}>;

function ActionLinkView({ action, appearance }: ActionLinkViewProps) {
  return (
    <Link
      href={action.href}
      className={
        appearance === "primary" ? styles.primaryAction : styles.secondaryAction
      }
    >
      <span>{action.label}</span>
      {action.description ? <small>{action.description}</small> : null}
    </Link>
  );
}

export function ActionCluster({ primary, secondary }: ActionClusterProps) {
  return (
    <div className={styles.actionCluster}>
      <ActionLinkView action={primary} appearance="primary" />
      {secondary ? (
        <ActionLinkView action={secondary} appearance="secondary" />
      ) : null}
    </div>
  );
}

export function ExperienceHeroBlock({ content }: { content: ExperienceHero }) {
  return (
    <div className={styles.heroFrame}>
      <SignalAperture
        actions={
          <div className={styles.heroActions}>
            <ActionCluster
              primary={content.primaryAction}
              secondary={content.secondaryAction}
            />
            <EvidenceReferences references={content.evidence} />
          </div>
        }
        description={content.summary}
        eyebrow={content.eyebrow}
        productFrame={<VersionedProductFigure media={content.media} />}
        releaseStatus={
          <p className={styles.releaseTruth}>{content.releaseTruth}</p>
        }
        signal={
          <div className={styles.heroSignal} aria-hidden="true">
            <IPXEaseMark />
            <DecorativeTopologyTrace outcome="pending" stage="observe" />
          </div>
        }
        title={content.title}
      />
    </div>
  );
}

export function ExperienceRequirements({
  content,
}: {
  content: RequirementsContent;
}) {
  return (
    <div className={styles.requirementsSection}>
      <RequirementsTranscript
        eyebrow={content.heading.eyebrow}
        intro={content.heading.introduction}
        items={content.items.map((item, index) => ({
          evidence: <InlineEvidenceReferences references={item.evidence} />,
          id: `${index}:${item.label}`,
          label: item.label,
          state: statusStateForTone(item.tone),
          status: item.value,
          value: item.detail,
        }))}
        title={<span id={content.heading.id}>{content.heading.title}</span>}
      />
    </div>
  );
}

export function TrustNavigation({
  items,
}: {
  items: readonly TrustDestination[];
}) {
  return (
    <nav
      className={styles.trustNavigation}
      aria-label="Product evidence and help"
    >
      <p className={styles.eyebrow}>Continue with current evidence</p>
      <ul>
        {items.map((item) => (
          <li key={item.href}>
            <Link href={item.href}>
              <span>{item.label}</span>
              <small>{item.description}</small>
            </Link>
          </li>
        ))}
      </ul>
    </nav>
  );
}

export function ReleaseAction({ content }: { content: ReleaseCallToAction }) {
  return (
    <div className={styles.releaseAction}>
      <ReleaseCTA
        description={content.summary}
        eyebrow={content.eyebrow}
        primaryAction={
          <ActionLinkView action={content.primaryAction} appearance="primary" />
        }
        secondaryAction={
          content.secondaryAction ? (
            <ActionLinkView
              action={content.secondaryAction}
              appearance="secondary"
            />
          ) : undefined
        }
        status={
          <div className={styles.releaseStatus}>
            <ExperienceStatus label={content.statusLabel} tone={content.tone} />
            <EvidenceReferences
              references={content.evidence}
              density="compact"
            />
          </div>
        }
        title={content.title}
      />
    </div>
  );
}
