import type { ReactNode } from "react";

import { BootSignalLoader } from "./BootSignalLoader";
import styles from "./BootSignalNarrative.module.css";

export const BOOT_SIGNAL_STAGE_IDS = ["discover", "prepare", "publish", "observe"] as const;

export type BootSignalStageId = (typeof BOOT_SIGNAL_STAGE_IDS)[number];

export interface BootSignalStage<Id extends BootSignalStageId> {
  id: Id;
  label: string;
  description: ReactNode;
  evidenceLabel: string;
  evidence: ReactNode;
}

export type BootSignalStages = readonly [
  BootSignalStage<"discover">,
  BootSignalStage<"prepare">,
  BootSignalStage<"publish">,
  BootSignalStage<"observe">,
];

export type BootSignalMediaLayout = "fixed" | "intrinsic";

export interface BootSignalNarrativeProps {
  /** Unique when a page renders the component in a test fixture more than once. */
  id?: string;
  className?: string;
  eyebrow: string;
  title: string;
  summary: ReactNode;
  stages: BootSignalStages;
  /**
   * A decorative W02 brand composition. The ordered evidence list is its text
   * equivalent, so this slot is intentionally hidden from assistive technology.
   */
  signalAperture: ReactNode;
  /** Approved W03 media or a visibly labelled product preview supplied by W08. */
  productMedia: ReactNode;
  /** Fixed for replaced media; intrinsic for text-rich panels that must reflow. */
  productMediaLayout: BootSignalMediaLayout;
  productMediaCaption: ReactNode;
}

/**
 * Server-rendered Boot Signal content. JavaScript only enhances W11-owned
 * wrappers; every word, stage, and media label is present in this static tree.
 */
export function BootSignalNarrative({
  id = "boot-signal-narrative",
  className,
  eyebrow,
  title,
  summary,
  stages,
  signalAperture,
  productMedia,
  productMediaLayout,
  productMediaCaption,
}: BootSignalNarrativeProps) {
  const headingId = `${id}-heading`;
  const summaryId = `${id}-summary`;
  const rootClassName = className ? `${styles.root} ${className}` : styles.root;

  return (
    <section
      id={id}
      className={rootClassName}
      aria-labelledby={headingId}
      aria-describedby={summaryId}
      data-boot-signal-root=""
      data-boot-motion-mode="static"
    >
      <div className={styles.frame} data-boot-signal-frame="">
        <header className={styles.header}>
          <p className={styles.eyebrow}>{eyebrow}</p>
          <h2 id={headingId} className={styles.title}>
            {title}
          </h2>
          <div id={summaryId} className={styles.summary}>
            {summary}
          </div>
        </header>

        <div className={styles.composition} data-boot-signal-scene="">
          <div className={styles.aperture} data-boot-aperture="" aria-hidden="true">
            {signalAperture}
          </div>

          <div className={styles.path} aria-hidden="true">
            <span className={styles.pathBase} />
            <span className={styles.pathSignal} data-boot-track="" />
          </div>

          <ol className={styles.stages} aria-label="Boot evidence path">
            {stages.map((stage, index) => (
              <li
                key={stage.id}
                className={styles.stageItem}
                data-boot-stage=""
                data-boot-stage-id={stage.id}
              >
                <article className={styles.stage}>
                  <span className={styles.stageIndex} aria-hidden="true">
                    {String(index + 1).padStart(2, "0")}
                  </span>

                  <div className={styles.stageCopy} data-boot-stage-copy="">
                    <h3 className={styles.stageTitle}>{stage.label}</h3>
                    <div className={styles.stageDescription}>{stage.description}</div>
                    <div className={styles.evidence}>
                      <span className={styles.evidenceLabel}>{stage.evidenceLabel}</span>
                      <div className={styles.evidenceValue}>{stage.evidence}</div>
                    </div>
                  </div>

                  <span
                    className={styles.stageSignal}
                    data-boot-stage-signal=""
                    aria-hidden="true"
                  />
                </article>
              </li>
            ))}
          </ol>

          <figure className={styles.media} data-boot-media="">
            <div className={styles.mediaFrame} data-boot-media-layout={productMediaLayout}>
              {productMedia}
            </div>
            <figcaption className={styles.mediaCaption}>{productMediaCaption}</figcaption>
          </figure>
        </div>
      </div>

      <BootSignalLoader rootId={id} />
    </section>
  );
}

export default BootSignalNarrative;
