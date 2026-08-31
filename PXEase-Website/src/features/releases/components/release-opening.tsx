import { PageContainer } from "@/components/ui/Container";
import { PrimaryLinkButton, SecondaryLinkButton } from "@/components/ui/LinkButton";
import { StatusLabel } from "@/components/ui/StatusLabel";

import type { PublicReleaseDTO } from "../public/current-release";
import type { DownloadExperienceCopy } from "./release-page-shared";
import { releaseStatusState } from "./release-page-shared";
import styles from "./release-pages.module.css";

export function ReleaseOpening(
  props: Readonly<{
    release: PublicReleaseDTO;
    copy: DownloadExperienceCopy;
    primaryHref: string;
    primaryEnabled: boolean;
    releaseNotesHref: string;
  }>,
) {
  const primaryDisabled =
    !props.primaryEnabled ||
    (props.copy.primaryCta.action === "download" && props.release.state !== "available");

  return (
    <section
      aria-labelledby="release-state-heading"
      className={styles.openingScene}
      data-release-state={props.release.state}
    >
      <PageContainer>
        <header className={styles.releaseOpening}>
          <div className={styles.openingCopy}>
            <p className={styles.eyebrow}>{props.copy.eyebrow}</p>
            <h1 className={styles.releaseTitle} id="release-state-heading">
              {props.copy.headline}
            </h1>
            <p className={styles.releaseSummary}>{props.copy.summary}</p>
          </div>
          <aside aria-label="Current release decision" className={styles.releaseDecision}>
            <StatusLabel
              label={props.copy.statusLabel}
              state={releaseStatusState(props.release.state)}
            />
            <p>{props.copy.primaryCta.description}</p>
            <div className={styles.actions}>
              {primaryDisabled ? (
                <PrimaryLinkButton disabled>{props.copy.primaryCta.label}</PrimaryLinkButton>
              ) : (
                <PrimaryLinkButton href={props.primaryHref}>
                  {props.copy.primaryCta.label}
                </PrimaryLinkButton>
              )}
              <SecondaryLinkButton href={props.releaseNotesHref}>
                Read Release Notes
              </SecondaryLinkButton>
            </div>
          </aside>
        </header>
      </PageContainer>
    </section>
  );
}
