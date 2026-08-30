import { Container } from "@/components/ui/Container";
import type { LegalDocument } from "@/content/legal";
import {
  thirdPartyNoticeRouteCopy,
  type ThirdPartyNoticePublication,
} from "@/content/third-party-notices";

import { SectionIndex, type SectionIndexItem } from "./SectionIndex";
import styles from "./trust-support-legal.module.css";

const LEGAL_DATE_FORMATTER = new Intl.DateTimeFormat("en-GB", {
  dateStyle: "long",
  timeZone: "UTC",
});

const DISTRIBUTION_SCOPE_LABELS = Object.freeze({
  "website-deployment-runtime": "Website runtime",
  "website-build-only": "Website build only",
  "native-shipped-runtime": "Native app runtime",
  "native-conditional-runtime": "Native conditional runtime",
  "native-build-only": "Native build only",
  "test-qualification-only": "Test and qualification only",
  "corresponding-source-only": "Corresponding source only",
});

function legalDate(value: string | null): string {
  if (!value) return "Not approved";
  return LEGAL_DATE_FORMATTER.format(new Date(`${value}T12:00:00Z`));
}

function publicationContents(
  publication: ThirdPartyNoticePublication,
): readonly SectionIndexItem[] {
  if (publication.status === "blocked") {
    return [{ id: "publication-state", label: "Publication state" }];
  }

  return [
    ...publication.body.sections.map(({ heading, id }) => ({ id, label: heading })),
    { id: "component-register", label: "Component register" },
  ];
}

export interface ThirdPartyNoticesViewProps {
  readonly document: LegalDocument;
  readonly publication: ThirdPartyNoticePublication;
}

export function ThirdPartyNoticesView({ document, publication }: ThirdPartyNoticesViewProps) {
  const approved = publication.status === "approved";
  const displayDocument = approved ? publication.legalDocument : document;

  return (
    <>
      <SectionIndex
        items={publicationContents(publication)}
        label={thirdPartyNoticeRouteCopy.tableOfContentsLabel}
      />
      <div className={styles.legalScene}>
        <Container>
          <article className={`${styles.legalDocument} ${styles.noticeFolio}`}>
            <dl aria-label="Publication record" className={styles.legalMeta}>
              <div>
                <dt>Record</dt>
                <dd>Third-party notices</dd>
              </div>
              <div>
                <dt>Version</dt>
                <dd translate="no">{displayDocument.version}</dd>
              </div>
              <div>
                <dt>Publication state</dt>
                <dd>{approved ? "Approved" : thirdPartyNoticeRouteCopy.statusLabel}</dd>
              </div>
              <div>
                <dt>Effective date</dt>
                <dd>{legalDate(displayDocument.effectiveDate)}</dd>
              </div>
              <div>
                <dt>Next review</dt>
                <dd>{legalDate(displayDocument.nextReviewDate)}</dd>
              </div>
              {approved ? (
                <div>
                  <dt>Release</dt>
                  <dd translate="no">{publication.publicationIdentity.releaseId}</dd>
                </div>
              ) : null}
            </dl>

            {publication.status === "blocked" ? (
              <section
                aria-labelledby="publication-state-heading"
                className={styles.publicationGate}
                id="publication-state"
              >
                <p className={styles.publicationState}>{thirdPartyNoticeRouteCopy.statusLabel}</p>
                <h2 className={styles.sectionHeading} id="publication-state-heading">
                  {publication.heading}
                </h2>
                <p>{publication.body}</p>
              </section>
            ) : (
              <div className={styles.noticeBody}>
                {publication.body.sections.map((section) => (
                  <section
                    aria-labelledby={`${section.id}-heading`}
                    className={styles.noticeSection}
                    id={section.id}
                    key={section.id}
                  >
                    <h2 className={styles.sectionHeading} id={`${section.id}-heading`}>
                      {section.heading}
                    </h2>
                    {section.body.map((paragraph) => (
                      <p key={`${section.id}:${paragraph}`}>{paragraph}</p>
                    ))}
                  </section>
                ))}

                <section
                  aria-labelledby="component-register-heading"
                  className={styles.noticeSection}
                  id="component-register"
                >
                  <h2 className={styles.sectionHeading} id="component-register-heading">
                    Component register
                  </h2>
                  <ol className={styles.noticeComponentList}>
                    {publication.components.map((component) => (
                      <li id={component.id} key={component.id}>
                        <details className={styles.noticeComponent}>
                          <summary>
                            <span>{component.packageName}</span>
                            <span translate="no">{component.version}</span>
                          </summary>
                          <div className={styles.noticeComponentBody}>
                            <dl className={styles.noticeComponentMeta}>
                              <div>
                                <dt>Licence</dt>
                                <dd translate="no">{component.licenceExpression}</dd>
                              </div>
                              <div>
                                <dt>Included in</dt>
                                <dd>
                                  {component.distributionScopes
                                    .map((scope) => DISTRIBUTION_SCOPE_LABELS[scope])
                                    .join(", ")}
                                </dd>
                              </div>
                            </dl>
                            <p className={styles.noticeText}>{component.copyrightOrNotice}</p>
                            {component.references.length > 0 ? (
                              <ul aria-label={`${component.packageName} files`}>
                                {component.references.map((reference) => (
                                  <li key={reference.id}>
                                    <a href={reference.href}>{reference.label}</a>
                                  </li>
                                ))}
                              </ul>
                            ) : null}
                          </div>
                        </details>
                      </li>
                    ))}
                  </ol>
                </section>
              </div>
            )}
          </article>
        </Container>
      </div>
    </>
  );
}
