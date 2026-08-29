import Link from "next/link";

import type { EvidenceReference } from "./content-seams";
import styles from "./product-workflow.module.css";

type EvidenceReferencesProps = Readonly<{
  references: readonly EvidenceReference[];
  density?: "default" | "compact";
}>;

function EvidenceReferenceValue({
  reference,
}: {
  reference: EvidenceReference;
}) {
  const content = (
    <>
      <span>{reference.label}</span>
      <code translate="no">{reference.evidenceId}</code>
    </>
  );

  return reference.href ? (
    <Link href={reference.href} className={styles.evidenceLink}>
      {content}
    </Link>
  ) : (
    <span className={styles.evidenceRecord}>{content}</span>
  );
}

export function EvidenceReferences({
  references,
  density = "default",
}: EvidenceReferencesProps) {
  if (references.length === 0) {
    return null;
  }

  return (
    <div
      className={
        density === "compact"
          ? styles.evidenceCompact
          : styles.evidenceReferences
      }
      role="group"
      aria-label="Evidence references"
    >
      <span className={styles.evidenceHeading}>Evidence</span>
      <ul className={styles.evidenceList}>
        {references.map((reference) => (
          <li
            key={`${reference.claimId}:${reference.evidenceId}`}
            data-claim-id={reference.claimId}
            data-evidence-id={reference.evidenceId}
            data-evidence-disposition={reference.disposition}
          >
            <EvidenceReferenceValue reference={reference} />
            <span className={styles.visuallyHidden} translate="no">
              Claim {reference.claimId}
            </span>
          </li>
        ))}
      </ul>
    </div>
  );
}

export function InlineEvidenceReferences({
  references,
}: Pick<EvidenceReferencesProps, "references">) {
  if (references.length === 0) {
    return null;
  }

  return (
    <span
      className={styles.evidenceInline}
      role="group"
      aria-label="Evidence references"
    >
      <span className={styles.evidenceHeading}>Evidence</span>
      {references.map((reference) => (
        <span
          key={`${reference.claimId}:${reference.evidenceId}`}
          className={styles.evidenceInlineItem}
          data-claim-id={reference.claimId}
          data-evidence-id={reference.evidenceId}
          data-evidence-disposition={reference.disposition}
        >
          <EvidenceReferenceValue reference={reference} />
          <span className={styles.visuallyHidden} translate="no">
            Claim {reference.claimId}
          </span>
        </span>
      ))}
    </span>
  );
}
