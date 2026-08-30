import type { ReactNode } from "react";

import { Container } from "@/components/ui/Container";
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

const LEGAL_DATE_FORMATTER = new Intl.DateTimeFormat("en-GB", {
  dateStyle: "long",
  timeZone: "UTC",
});

function legalDate(value: string | null): string {
  if (!value) return "Not approved";
  return LEGAL_DATE_FORMATTER.format(new Date(`${value}T12:00:00Z`));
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
      <div className={styles.legalScene}>
        <Container>
          <article className={styles.legalDocument}>
            <dl className={styles.legalMeta}>
              <div>
                <dt>Record</dt>
                <dd>{document.slug}</dd>
              </div>
              <div>
                <dt>Version</dt>
                <dd>{document.version}</dd>
              </div>
              <div>
                <dt>Publication state</dt>
                <dd>Unavailable — {document.status}</dd>
              </div>
              <div>
                <dt>Effective date</dt>
                <dd>{legalDate(document.effectiveDate)}</dd>
              </div>
              <div>
                <dt>Next review</dt>
                <dd>{legalDate(document.nextReviewDate)}</dd>
              </div>
            </dl>
            <section aria-labelledby="approval-needed" className={styles.publicationGate}>
              <p className={styles.publicationState}>This legal document is not published</p>
              <p>{BLOCKED_COPY[publication.reason]}</p>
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
        </Container>
      </div>
    );
  }

  const approved = publication.document;
  return (
    <div className={styles.legalScene}>
      <Container>
        <article className={styles.legalDocument}>
          <dl className={styles.legalMeta}>
            <div>
              <dt>Version</dt>
              <dd>{approved.version}</dd>
            </div>
            <div>
              <dt>Effective</dt>
              <dd>
                <time dateTime={approved.effectiveDate ?? undefined}>
                  {legalDate(approved.effectiveDate)}
                </time>
              </dd>
            </div>
            <div>
              <dt>Last reviewed</dt>
              <dd>
                <time dateTime={approved.lastReviewedDate ?? undefined}>
                  {legalDate(approved.lastReviewedDate)}
                </time>
              </dd>
            </div>
            <div>
              <dt>Next review</dt>
              <dd>
                <time dateTime={approved.nextReviewDate ?? undefined}>
                  {legalDate(approved.nextReviewDate)}
                </time>
              </dd>
            </div>
            <div>
              <dt>Approved by</dt>
              <dd>
                {approved.qualifiedApprover?.name}, {approved.qualifiedApprover?.role} —{" "}
                {approved.qualifiedApprover?.qualification}
              </dd>
            </div>
          </dl>
          <div className={styles.legalBody}>{children}</div>
        </article>
      </Container>
    </div>
  );
}
