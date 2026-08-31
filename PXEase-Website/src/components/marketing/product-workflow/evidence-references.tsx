import Link from "next/link";

import type { EvidenceReference } from "./content-seams";
import styles from "./product-workflow.module.css";

const reviewDateFormatter = new Intl.DateTimeFormat("en-GB", {
  day: "numeric",
  month: "short",
  year: "numeric",
  timeZone: "Europe/London",
});

type EvidenceReferencesProps = Readonly<{
  references: readonly EvidenceReference[];
  density?: "default" | "compact";
}>;

function EvidenceReferenceValue({ reference }: { reference: EvidenceReference }) {
  const content = (
    <span className={styles.evidenceRecordCopy}>
      <strong>{reference.label}</strong>
      <time dateTime={reference.reviewedAt}>
        Reviewed {reviewDateFormatter.format(new Date(reference.reviewedAt))}
      </time>
    </span>
  );

  return reference.href ? (
    <Link href={reference.href} className={styles.evidenceLink}>
      {content}
    </Link>
  ) : (
    <span className={styles.evidenceRecord}>{content}</span>
  );
}

export function EvidenceReferences({ references, density = "default" }: EvidenceReferencesProps) {
  if (references.length === 0) {
    return null;
  }

  return (
    <details className={density === "compact" ? styles.evidenceCompact : styles.evidenceReferences}>
      <summary className={styles.evidenceHeading}>
        Review evidence <span>{references.length}</span>
      </summary>
      <ul className={styles.evidenceList}>
        {references.map((reference) => (
          <li key={reference.key}>
            <EvidenceReferenceValue reference={reference} />
          </li>
        ))}
      </ul>
    </details>
  );
}

export function InlineEvidenceReferences({
  references,
}: Pick<EvidenceReferencesProps, "references">) {
  if (references.length === 0) {
    return null;
  }

  return (
    <span className={styles.evidenceInline}>
      {references.map((reference) => (
        <span key={reference.key} className={styles.evidenceInlineItem}>
          <EvidenceReferenceValue reference={reference} />
        </span>
      ))}
    </span>
  );
}
