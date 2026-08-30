import { ReadingContainer } from "@/components/ui/Container";
import {
  BoundaryBand,
  BoundaryBandDetail,
  BoundaryBandRow,
  BoundaryBandTerm,
} from "@/components/ui/editorial/BoundaryBand";
import { PrimaryLinkButton, SecondaryLinkButton } from "@/components/ui/LinkButton";
import { StatusLabel } from "@/components/ui/StatusLabel";
import type { ReleaseNoteEntry } from "@/content/releases";

import { formatReleaseDate } from "./release-page-shared";
import styles from "./release-pages.module.css";

export function ReleaseNoteDetail(
  props: Readonly<{
    entry: ReleaseNoteEntry;
    evidenceLabels: readonly Readonly<{
      evidenceId: string;
      label: string;
      sourceTitle: string;
    }>[];
    downloadHref: string;
    indexHref: string;
  }>,
) {
  const evidenceById = new Map(props.evidenceLabels.map((item) => [item.evidenceId, item]));

  return (
    <main className={styles.page} id="main-content" tabIndex={-1}>
      <section aria-labelledby="release-note-heading" className={styles.editorialOpening}>
        <ReadingContainer>
          <header className={styles.detailOpening}>
            <p className={styles.eyebrow}>Release Ledger Entry</p>
            <h1 className={styles.detailTitle} id="release-note-heading">
              {props.entry.title}
            </h1>
            <p className={styles.releaseSummary}>{props.entry.summary}</p>
            <StatusLabel
              label={props.entry.status === "approved" ? "Approved release note" : "Unpublished"}
              state={props.entry.status === "approved" ? "success" : "neutral"}
            />
          </header>
        </ReadingContainer>
      </section>
      <section aria-labelledby="release-note-record-heading" className={styles.recordScene}>
        <ReadingContainer>
          <article className={styles.dossierSurface} data-release-dossier="true">
            <div className={styles.detailDossier}>
              <header className={styles.recordIntro}>
                <div>
                  <p className={styles.eyebrow}>Publication Dossier</p>
                  <p className={styles.recordIndex}>Reviewed Record</p>
                </div>
                <h2 className={styles.recordTitle} id="release-note-record-heading">
                  Release Note Identity
                </h2>
              </header>
              <BoundaryBand aria-label="Release note publication record" purpose="authority">
                <BoundaryBandRow>
                  <BoundaryBandTerm>Publication State</BoundaryBandTerm>
                  <BoundaryBandDetail>
                    {props.entry.status === "approved" ? "Approved" : "Unpublished"}
                  </BoundaryBandDetail>
                </BoundaryBandRow>
                <BoundaryBandRow>
                  <BoundaryBandTerm>Release Date</BoundaryBandTerm>
                  <BoundaryBandDetail>
                    {props.entry.releaseDate === null ? (
                      "Not published"
                    ) : (
                      <time dateTime={props.entry.releaseDate}>
                        {formatReleaseDate(props.entry.releaseDate)}
                      </time>
                    )}
                  </BoundaryBandDetail>
                </BoundaryBandRow>
              </BoundaryBand>
              <section aria-labelledby="known-limitations-heading" className={styles.detailSection}>
                <h2 id="known-limitations-heading">Known Limitations</h2>
                <ul className={styles.limitationList}>
                  {props.entry.knownLimitations.map((limitation) => (
                    <li key={limitation}>{limitation}</li>
                  ))}
                </ul>
              </section>
              <section aria-labelledby="release-sources-heading" className={styles.detailSection}>
                <h2 id="release-sources-heading">Reviewed Evidence Sources</h2>
                <ul className={styles.sourceList}>
                  {props.entry.evidenceIds.map((evidenceId) => {
                    const evidence = evidenceById.get(evidenceId);
                    if (evidence === undefined)
                      throw new Error("Release note references unknown reviewed evidence");
                    return (
                      <li key={evidenceId}>
                        <strong>{evidence.label}</strong>
                        <span>{evidence.sourceTitle}</span>
                      </li>
                    );
                  })}
                </ul>
              </section>
              <nav aria-label="Release note actions" className={styles.actions}>
                <SecondaryLinkButton href={props.indexHref}>All Release Notes</SecondaryLinkButton>
                <PrimaryLinkButton href={props.downloadHref}>
                  Check Download Status
                </PrimaryLinkButton>
              </nav>
            </div>
          </article>
        </ReadingContainer>
      </section>
    </main>
  );
}
