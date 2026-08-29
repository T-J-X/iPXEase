import type { ReactNode } from "react";

import { WarningNotice } from "@/components/ui/Notice";
import type { LegalDocument } from "@/content/legal";

import { resolveLegalPublication, type LegalPublicationDecision } from "./legal-publication";
import styles from "./trust-support-legal.module.css";

const BLOCKED_COPY: Readonly<
  Record<Exclude<LegalPublicationDecision, { publish: true }>["reason"], string>
> = {
  "record-missing": "The versioned legal record is missing, so this document cannot be published.",
  "approval-not-current":
    "This document has no current named qualified approval. Draft and expired copy stays unpublished.",
  "approval-mismatch":
    "The approved identity does not match this document version and source, so publication is blocked.",
  "approved-copy-missing":
    "Approval metadata exists, but matching approved copy is unavailable. Publication remains blocked.",
};

function legalDate(value: string | null): string {
  if (!value) return "Not approved";
  return new Intl.DateTimeFormat("en-GB", {
    dateStyle: "long",
    timeZone: "UTC",
  }).format(new Date(`${value}T12:00:00Z`));
}

export interface LegalDocumentViewProps {
  readonly approvedDocument: LegalDocument | null;
  readonly children?: ReactNode;
  readonly document: LegalDocument;
}

export function LegalDocumentView({
  approvedDocument,
  children,
  document,
}: LegalDocumentViewProps) {
  const publication = resolveLegalPublication(
    document,
    approvedDocument,
    children !== undefined && children !== null,
  );

  if (!publication.publish) {
    return (
      <article className={styles.legalDocument}>
        <ul className={styles.legalMeta}>
          <li>
            <strong>Record</strong>
            <span>{document.slug}</span>
          </li>
          <li>
            <strong>Version</strong>
            <span>{document.version}</span>
          </li>
          <li>
            <strong>Publication state</strong>
            <span>Unavailable — {document.status}</span>
          </li>
          <li>
            <strong>Effective date</strong>
            <span>{legalDate(document.effectiveDate)}</span>
          </li>
          <li>
            <strong>Next review</strong>
            <span>{legalDate(document.nextReviewDate)}</span>
          </li>
        </ul>
        <WarningNotice title="This legal document is not published">
          <span>{BLOCKED_COPY[publication.reason]}</span>
        </WarningNotice>
        <section aria-labelledby="approval-needed">
          <h2 className={styles.sectionHeading} id="approval-needed">
            Approval needed
          </h2>
          <p>{document.approvalRequirement}</p>
          <p>
            Trial, checkout, and production support-data collection stay blocked wherever this
            approval is a prerequisite.
          </p>
        </section>
      </article>
    );
  }

  const approved = publication.document;
  return (
    <article className={styles.legalDocument}>
      <ul className={styles.legalMeta}>
        <li>
          <strong>Version</strong>
          <span>{approved.version}</span>
        </li>
        <li>
          <strong>Effective</strong>
          <time dateTime={approved.effectiveDate ?? undefined}>
            {legalDate(approved.effectiveDate)}
          </time>
        </li>
        <li>
          <strong>Last reviewed</strong>
          <time dateTime={approved.lastReviewedDate ?? undefined}>
            {legalDate(approved.lastReviewedDate)}
          </time>
        </li>
        <li>
          <strong>Next review</strong>
          <time dateTime={approved.nextReviewDate ?? undefined}>
            {legalDate(approved.nextReviewDate)}
          </time>
        </li>
        <li>
          <strong>Approved by</strong>
          <span>
            {approved.qualifiedApprover?.name}, {approved.qualifiedApprover?.role} —{" "}
            {approved.qualifiedApprover?.qualification}
          </span>
        </li>
      </ul>
      <div className={styles.legalBody}>{children}</div>
    </article>
  );
}
