import type { ReactNode } from "react";

import type { BootSignalStageId } from "./BootSignalNarrative.contract";
import styles from "./BootSignalNarrative.module.css";

export { BOOT_SIGNAL_STAGE_IDS } from "./BootSignalNarrative.contract";
export type { BootSignalStageId } from "./BootSignalNarrative.contract";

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

export interface BootSignalTerminal {
  id: "stop-reconcile";
  label: string;
  description: ReactNode;
  evidenceLabel: string;
  evidence: ReactNode;
}

/** Padding and edge treatment only. This must never select content geometry. */
export type BootSignalMediaLayout = "contained" | "full-bleed";

/** Fixed is for replaced media; intrinsic is for content-driven, text-rich HTML. */
export type BootSignalMediaSizing = "fixed" | "intrinsic";

export interface BootSignalEvidenceMedia {
  content: ReactNode;
  caption: ReactNode;
  layout: BootSignalMediaLayout;
  sizing: BootSignalMediaSizing;
}

export interface BootSignalNarrativeProps {
  /** Unique when a page renders the component more than once. */
  id?: string;
  className?: string;
  eyebrow: string;
  title: string;
  summary: ReactNode;
  stages: BootSignalStages;
  /** The required W03 diagnose-recover record, mapped to this terminal shape by W08. */
  terminal: BootSignalTerminal;
  /**
   * A W02 AuthorityToClientMap whose labelledBy and describedBy values target
   * this narrative's `${id}-heading` and `${id}-summary` IDs. The map is
   * already a figure, so this slot is deliberately not wrapped in one.
   */
  hardwareContext: ReactNode;
  /** Approved, captioned W03 media only. Omit the entire figure when unavailable. */
  evidenceMedia?: BootSignalEvidenceMedia;
}

/**
 * Server-rendered GUI control-plane story. Every stage, authority boundary and
 * terminal action is present in the static tree; client motion may only
 * enhance the W11-owned presentation hooks.
 */
export function BootSignalNarrative({
  id = "boot-signal-narrative",
  className,
  eyebrow,
  title,
  summary,
  stages,
  terminal,
  hardwareContext,
  evidenceMedia,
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
          <div className={styles.hardwareContext} data-boot-hardware-context="">
            {hardwareContext}
          </div>

          <div className={styles.pathLedger}>
            <div className={styles.pathHeader}>
              <p className={styles.pathKicker}>GUI control plane</p>
              <p className={styles.pathBoundary}>
                One selected route at a time. The router keeps DHCP lease authority.
              </p>
            </div>

            <div
              className={styles.acquisitionBand}
              data-boot-acquisition-band=""
              aria-hidden="true"
            >
              {stages.map((stage) => (
                <span
                  key={stage.id}
                  className={styles.acquisitionSegment}
                  data-boot-acquisition-segment={stage.id}
                />
              ))}
              <span
                className={styles.acquisitionTerminal}
                data-boot-acquisition-segment={terminal.id}
              />
            </div>

            <ol className={styles.stages} aria-label="Boot evidence path">
              {stages.map((stage, index) => (
                <li
                  key={stage.id}
                  className={styles.stageItem}
                  data-boot-stage=""
                  data-boot-stage-id={stage.id}
                >
                  <article className={styles.stage} data-boot-stage-copy="">
                    <span className={styles.stageIndex} aria-hidden="true">
                      {String(index + 1).padStart(2, "0")}
                    </span>

                    <div className={styles.stageCopy}>
                      <h3 className={styles.stageTitle}>{stage.label}</h3>
                      <div className={styles.stageDescription}>{stage.description}</div>
                    </div>

                    <div className={styles.evidence}>
                      <span className={styles.evidenceLabel}>{stage.evidenceLabel}</span>
                      <div className={styles.evidenceValue}>{stage.evidence}</div>
                    </div>
                  </article>
                </li>
              ))}
            </ol>

            <article
              className={styles.terminal}
              data-boot-terminal=""
              data-boot-terminal-id={terminal.id}
            >
              <span className={styles.terminalIndex} aria-hidden="true">
                05
              </span>
              <div className={styles.terminalCopy}>
                <p className={styles.terminalKicker}>Terminal authority</p>
                <h3 className={styles.terminalTitle}>{terminal.label}</h3>
                <div className={styles.terminalDescription}>{terminal.description}</div>
              </div>
              <div className={styles.terminalEvidence}>
                <span className={styles.evidenceLabel}>{terminal.evidenceLabel}</span>
                <div className={styles.evidenceValue}>{terminal.evidence}</div>
              </div>
            </article>
          </div>

          {evidenceMedia ? (
            <figure
              className={styles.media}
              data-boot-media=""
              data-boot-media-layout={evidenceMedia.layout}
            >
              <div className={styles.mediaFrame} data-boot-media-sizing={evidenceMedia.sizing}>
                {evidenceMedia.content}
              </div>
              <figcaption className={styles.mediaCaption}>{evidenceMedia.caption}</figcaption>
            </figure>
          ) : null}
        </div>
      </div>
    </section>
  );
}

export default BootSignalNarrative;
