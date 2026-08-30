import { PageContainer } from "@/components/ui/Container";
import { PrimaryLinkButton } from "@/components/ui/LinkButton";
import { Notice } from "@/components/ui/Notice";
import type { ReleaseNoteEntry } from "@/content/releases";

import { formatReleaseDate } from "./release-page-shared";
import styles from "./release-pages.module.css";

export function ReleaseNotesIndex(
  props: Readonly<{
    entries: readonly ReleaseNoteEntry[];
    downloadHref: string;
  }>,
) {
  return (
    <main className={styles.page} id="main-content" tabIndex={-1}>
      <section aria-labelledby="release-notes-heading" className={styles.editorialOpening}>
        <PageContainer>
          <header className={styles.ledgerOpening}>
            <p className={styles.eyebrow}>Release Ledger</p>
            <h1 className={styles.releaseTitle} id="release-notes-heading">
              Release notes
            </h1>
            <p className={styles.releaseSummary}>
              Only approved public releases appear here. Draft checkpoints are never release claims.
            </p>
            <PrimaryLinkButton href={props.downloadHref}>Check Download Status</PrimaryLinkButton>
          </header>
        </PageContainer>
      </section>
      <section aria-labelledby="release-ledger-heading" className={styles.ledgerScene}>
        <PageContainer>
          <div className={styles.ledgerShell}>
            <header className={styles.recordIntro}>
              <div>
                <p className={styles.eyebrow}>Chronology</p>
                <p className={styles.recordIndex}>
                  {String(props.entries.length).padStart(2, "0")} Records
                </p>
              </div>
              <h2 className={styles.recordTitle} id="release-ledger-heading">
                Public Release Record
              </h2>
              <p className={styles.recordCopy}>
                Each entry is tied to an approved release. Newest approved records appear first.
              </p>
            </header>
            {props.entries.length === 0 ? (
              <Notice title="No Approved Release Notes Yet" tone="info">
                The public release ledger will remain empty until an immutable artifact and its
                evidence pass every gate.
              </Notice>
            ) : (
              <ol className={styles.releaseLedger}>
                {props.entries.map((entry, index) => (
                  <li key={entry.slug}>
                    <article
                      aria-labelledby={`release-note-${entry.slug}`}
                      className={styles.ledgerEntry}
                    >
                      <p className={styles.ledgerNumber} aria-hidden="true">
                        {String(index + 1).padStart(2, "0")}
                      </p>
                      <div className={styles.ledgerDate}>
                        <span>{entry.status === "approved" ? "Approved" : "Unpublished"}</span>
                        {entry.releaseDate === null ? (
                          <span>No release date</span>
                        ) : (
                          <time dateTime={entry.releaseDate}>
                            {formatReleaseDate(entry.releaseDate)}
                          </time>
                        )}
                      </div>
                      <div className={styles.ledgerRecord}>
                        <h3 className={styles.ledgerTitle} id={`release-note-${entry.slug}`}>
                          <a href={`/release-notes/${encodeURIComponent(entry.slug)}`}>
                            {entry.title}
                          </a>
                        </h3>
                        <p>{entry.summary}</p>
                      </div>
                    </article>
                  </li>
                ))}
              </ol>
            )}
          </div>
        </PageContainer>
      </section>
    </main>
  );
}
