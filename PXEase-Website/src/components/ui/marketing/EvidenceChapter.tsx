import type { ReactNode } from "react";

import styles from "./marketing.module.css";
import type { MarketingHeadingLevel } from "./types";

export type EvidenceChapterProps = {
  body: ReactNode;
  eyebrow: ReactNode;
  headingLevel?: Extract<MarketingHeadingLevel, "h2" | "h3">;
  media: ReactNode;
  title: ReactNode;
  topology?: ReactNode;
};

type EvidenceChapterBaseProps = EvidenceChapterProps & {
  order: "copy-leading" | "media-leading";
};

function EvidenceChapterBase({
  body,
  eyebrow,
  headingLevel = "h2",
  media,
  order,
  title,
  topology,
}: EvidenceChapterBaseProps) {
  const Heading = headingLevel;

  return (
    <article
      className={styles.chapter}
      data-order={order}
      data-theme={order === "media-leading" ? "dark" : undefined}
    >
      <div className={styles.chapterCopy}>
        <p className={styles.eyebrow}>{eyebrow}</p>
        <Heading className={styles.chapterTitle}>{title}</Heading>
        <div className={styles.chapterBody}>{body}</div>
        {topology ? <div className={styles.chapterTopology}>{topology}</div> : null}
      </div>
      <div className={styles.chapterMedia}>{media}</div>
    </article>
  );
}

export function CopyLeadingEvidenceChapter(props: EvidenceChapterProps) {
  return <EvidenceChapterBase order="copy-leading" {...props} />;
}

export function MediaLeadingEvidenceChapter(props: EvidenceChapterProps) {
  return <EvidenceChapterBase order="media-leading" {...props} />;
}

export const EvidenceChapter = CopyLeadingEvidenceChapter;
