import { PageContainer } from "@/components/ui/Container";
import { Notice } from "@/components/ui/Notice";

import type { PublicReleaseDTO } from "../public/current-release";
import { ArtifactDossier } from "./artifact-dossier";
import { ClosedReleaseRecord } from "./closed-release-record";
import type { DownloadExperienceCopy, ReleaseStateNoticePresentation } from "./release-page-shared";
import styles from "./release-pages.module.css";
import { ReleaseOpening } from "./release-opening";

function renderReleaseNotice(
  release: PublicReleaseDTO,
  reviewedNotice: ReleaseStateNoticePresentation | undefined,
) {
  if (release.state === "paused") {
    if (reviewedNotice === undefined) return null;
    return (
      <Notice live="polite" title={reviewedNotice.copy.heading} tone="warning">
        <p>{reviewedNotice.copy.summary}</p>
        <p>{reviewedNotice.copy.detail}</p>
        <p>{reviewedNotice.copy.nextAction}</p>
      </Notice>
    );
  }
  if (release.state === "recalled") {
    if (reviewedNotice === undefined) return null;
    return (
      <Notice live="polite" title={reviewedNotice.copy.heading} tone="danger">
        <p>{reviewedNotice.copy.summary}</p>
        <p>{reviewedNotice.copy.detail}</p>
        <p>{reviewedNotice.copy.nextAction}</p>
      </Notice>
    );
  }
  if (release.state === "degraded") {
    return (
      <Notice live="polite" title="Release status is temporarily unavailable" tone="warning">
        No download is offered while the release record cannot be verified. Try again later.
      </Notice>
    );
  }
  return null;
}

export function DownloadExperience(
  props: Readonly<{
    release: PublicReleaseDTO;
    copy: DownloadExperienceCopy;
    primaryHref: string;
    primaryEnabled: boolean;
    releaseNotesHref: string;
    knownLimitationLabels?: readonly string[];
    reviewedNotice?: ReleaseStateNoticePresentation;
  }>,
) {
  const publishedRecord =
    props.release.state === "available" ||
    props.release.state === "paused" ||
    props.release.state === "recalled"
      ? Object.freeze({ release: props.release.release, state: props.release.state })
      : null;
  const notice = renderReleaseNotice(props.release, props.reviewedNotice);

  return (
    <main
      className={styles.page}
      data-release-state={props.release.state}
      id="main-content"
      tabIndex={-1}
    >
      <ReleaseOpening
        copy={props.copy}
        primaryEnabled={props.primaryEnabled}
        primaryHref={props.primaryHref}
        release={props.release}
        releaseNotesHref={props.releaseNotesHref}
      />
      <section aria-label="Release dossier" className={styles.recordScene}>
        <PageContainer>
          <div
            className={styles.dossierSurface}
            data-release-dossier="true"
            data-release-state={props.release.state}
          >
            {notice === null ? null : <div className={styles.noticeSlot}>{notice}</div>}
            {publishedRecord === null ? (
              <ClosedReleaseRecord copy={props.copy} release={props.release} />
            ) : (
              <ArtifactDossier
                knownLimitationLabels={props.knownLimitationLabels ?? []}
                release={publishedRecord.release}
                state={publishedRecord.state}
              />
            )}
          </div>
        </PageContainer>
      </section>
    </main>
  );
}
