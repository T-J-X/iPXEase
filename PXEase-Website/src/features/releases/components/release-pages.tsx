import { EvidenceList, type EvidenceItem } from "@/components/ui/EvidenceList";
import {
  PrimaryLinkButton,
  SecondaryLinkButton,
} from "@/components/ui/LinkButton";
import { Notice } from "@/components/ui/Notice";
import { PageContainer, ReadingContainer } from "@/components/ui/Container";
import { EditorialSection } from "@/components/ui/Section";
import { ContentStack, SectionStack } from "@/components/ui/Stack";
import { StatusLabel } from "@/components/ui/StatusLabel";
import type { ReleaseCta, ReleaseNoteEntry } from "@/content/releases";

import type {
  PublicReleaseDTO,
  PublicReleaseMetadata,
} from "../public/current-release";
import styles from "./release-pages.module.css";

export interface DownloadExperienceCopy {
  readonly eyebrow: string;
  readonly headline: string;
  readonly summary: string;
  readonly statusLabel: string;
  readonly requirementLabel: string;
  readonly limitationHeading: string;
  readonly limitationBody: string;
  readonly primaryCta: ReleaseCta;
}

export interface ReleaseStateNoticePresentation {
  readonly copy: Readonly<{
    eyebrow: string;
    heading: string;
    summary: string;
    detail: string;
    nextAction: string;
  }>;
}

function formatDate(value: string): string {
  return new Intl.DateTimeFormat("en-GB", {
    dateStyle: "long",
    timeZone: "UTC",
  }).format(new Date(value));
}

function formatBytes(value: number): string {
  const units = ["bytes", "KB", "MB", "GB"] as const;
  let amount = value;
  let unitIndex = 0;
  while (amount >= 1_000 && unitIndex < units.length - 1) {
    amount /= 1_000;
    unitIndex += 1;
  }
  return `${new Intl.NumberFormat("en-GB", {
    maximumFractionDigits: unitIndex === 0 ? 0 : 1,
  }).format(amount)} ${units[unitIndex]}`;
}

function supportedMacOS(release: PublicReleaseMetadata): string {
  return release.maximumMacOS === undefined
    ? `${release.minimumMacOS} or later`
    : `${release.minimumMacOS}–${release.maximumMacOS}`;
}

function evidenceItems(
  release: PublicReleaseMetadata,
): readonly EvidenceItem[] {
  return Object.freeze([
    {
      id: "version",
      label: "Version",
      value: `${release.version} (${release.buildVersion})`,
      status: "Approved",
      state: "success",
    },
    {
      id: "published",
      label: "Published",
      value: formatDate(release.publishedAt),
    },
    {
      id: "compatibility",
      label: "Verified macOS range",
      value: supportedMacOS(release),
      detail: `Architectures: ${release.architectures.join(", ")}`,
    },
    {
      id: "artifact",
      label: "Artifact",
      value: `${release.fileName} · ${formatBytes(release.sizeBytes)}`,
      detail: release.contentType,
    },
    {
      id: "sha256",
      label: "SHA-256",
      value: <code className={styles.digest}>{release.sha256}</code>,
    },
    {
      id: "signing",
      label: "Apple signing",
      value: release.evidence.signing.identity,
      detail: `Team ${release.evidence.signing.teamId}; hardened runtime, secure timestamp and nested code verified.`,
      status: "Verified",
      state: "success",
    },
    {
      id: "notarization",
      label: "Notarisation",
      value: "Accepted; ticket stapled and validated",
      status: "Verified",
      state: "success",
    },
    {
      id: "sparkle",
      label: "Sparkle",
      value: `Framework ${release.evidence.sparkle.frameworkVersion}`,
      detail: (
        <>
          Appcast SHA-256:{" "}
          <code className={styles.digest}>
            {release.evidence.sparkle.appcastSha256}
          </code>
        </>
      ),
      status: "Signed",
      state: "success",
    },
    {
      id: "sparkle-signature",
      label: "Sparkle Ed25519 signature",
      value: (
        <code className={styles.digest}>
          {release.evidence.sparkle.edSignature}
        </code>
      ),
    },
    {
      id: "installation",
      label: "Install and launch",
      value: "Verified on a clean machine",
      detail: release.evidence.installation.testedTargets
        .map(
          (target) => `macOS ${target.macOSVersion} (${target.architecture})`,
        )
        .join("; "),
      status: "Passed",
      state: "success",
    },
    {
      id: "malware",
      label: "Malware scan",
      value: `${release.evidence.malwareScan.engine}; definitions ${formatDate(release.evidence.malwareScan.definitionsAt)}`,
      status: "Clean",
      state: "success",
    },
  ]);
}

function releaseNotice(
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
      <Notice
        live="polite"
        title="Release status is temporarily unavailable"
        tone="warning"
      >
        No download is offered while the release record cannot be verified. Try
        again later.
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
  const primaryDisabled =
    !props.primaryEnabled ||
    (props.copy.primaryCta.action === "download" &&
      props.release.state !== "available");
  const published =
    props.release.state === "available" ||
    props.release.state === "paused" ||
    props.release.state === "recalled"
      ? props.release.release
      : null;
  const statusState =
    props.release.state === "available"
      ? "success"
      : props.release.state === "recalled"
        ? "danger"
        : props.release.state === "paused" || props.release.state === "degraded"
          ? "warning"
          : "signal";

  return (
    <main id="main-content" className={styles.page}>
      <PageContainer>
        <SectionStack>
          <header className={styles.hero}>
            <p className={styles.eyebrow}>{props.copy.eyebrow}</p>
            <StatusLabel label={props.copy.statusLabel} state={statusState} />
            <h1>{props.copy.headline}</h1>
            <p className={styles.lede}>{props.copy.summary}</p>
            <div className={styles.actions}>
              {primaryDisabled ? (
                <PrimaryLinkButton disabled>
                  {props.copy.primaryCta.label}
                </PrimaryLinkButton>
              ) : (
                <PrimaryLinkButton href={props.primaryHref}>
                  {props.copy.primaryCta.label}
                </PrimaryLinkButton>
              )}
              <SecondaryLinkButton href={props.releaseNotesHref}>
                Read release notes
              </SecondaryLinkButton>
            </div>
          </header>

          {releaseNotice(props.release, props.reviewedNotice)}

          {published === null ? (
            <EditorialSection aria-labelledby="release-gate-heading">
              <ContentStack>
                <h2 id="release-gate-heading">{props.copy.requirementLabel}</h2>
                <Notice title={props.copy.limitationHeading} tone="info">
                  {props.copy.limitationBody}
                </Notice>
              </ContentStack>
            </EditorialSection>
          ) : (
            <EditorialSection aria-labelledby="release-evidence-heading">
              <ContentStack>
                <div>
                  <p className={styles.eyebrow}>Immutable release manifest</p>
                  <h2 id="release-evidence-heading">
                    Verified release evidence
                  </h2>
                </div>
                <EvidenceList items={evidenceItems(published)} />
                {(props.knownLimitationLabels?.length ?? 0) > 0 ? (
                  <div>
                    <h3>Known limitations</h3>
                    <ul className={styles.list}>
                      {props.knownLimitationLabels?.map((limitation) => (
                        <li key={limitation}>{limitation}</li>
                      ))}
                    </ul>
                  </div>
                ) : null}
              </ContentStack>
            </EditorialSection>
          )}
        </SectionStack>
      </PageContainer>
    </main>
  );
}

export function ReleaseNotesIndex(
  props: Readonly<{
    entries: readonly ReleaseNoteEntry[];
    downloadHref: string;
  }>,
) {
  return (
    <main id="main-content" className={styles.page}>
      <PageContainer>
        <SectionStack>
          <header className={styles.hero}>
            <p className={styles.eyebrow}>Release ledger</p>
            <h1>Release notes</h1>
            <p className={styles.lede}>
              Only approved public releases appear here. Draft checkpoints are
              never release claims.
            </p>
            <PrimaryLinkButton href={props.downloadHref}>
              Check download status
            </PrimaryLinkButton>
          </header>
          {props.entries.length === 0 ? (
            <Notice title="No approved release notes yet" tone="info">
              The public release ledger will remain empty until an immutable
              artifact and its evidence pass every gate.
            </Notice>
          ) : (
            <ol className={styles.releaseList}>
              {props.entries.map((entry) => (
                <li key={entry.slug}>
                  <article className={styles.releaseCard}>
                    <ContentStack>
                      <p className={styles.eyebrow}>
                        {entry.releaseDate === null
                          ? "Unpublished"
                          : formatDate(entry.releaseDate)}
                      </p>
                      <h2>
                        <a
                          href={`/release-notes/${encodeURIComponent(entry.slug)}`}
                        >
                          {entry.title}
                        </a>
                      </h2>
                      <p>{entry.summary}</p>
                    </ContentStack>
                  </article>
                </li>
              ))}
            </ol>
          )}
        </SectionStack>
      </PageContainer>
    </main>
  );
}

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
  const evidenceById = new Map(
    props.evidenceLabels.map((item) => [item.evidenceId, item]),
  );
  return (
    <main id="main-content" className={styles.page}>
      <ReadingContainer>
        <SectionStack>
          <header className={styles.hero}>
            <p className={styles.eyebrow}>
              {props.entry.releaseDate === null
                ? "Unpublished"
                : formatDate(props.entry.releaseDate)}
            </p>
            <StatusLabel label="Approved release note" state="success" />
            <h1>{props.entry.title}</h1>
            <p className={styles.lede}>{props.entry.summary}</p>
          </header>
          <EditorialSection aria-labelledby="known-limitations-heading">
            <ContentStack>
              <h2 id="known-limitations-heading">Known limitations</h2>
              <ul className={styles.list}>
                {props.entry.knownLimitations.map((limitation) => (
                  <li key={limitation}>{limitation}</li>
                ))}
              </ul>
            </ContentStack>
          </EditorialSection>
          <EditorialSection aria-labelledby="release-sources-heading">
            <ContentStack>
              <h2 id="release-sources-heading">Reviewed evidence sources</h2>
              <ul className={styles.list}>
                {props.entry.evidenceIds.map((evidenceId) => {
                  const evidence = evidenceById.get(evidenceId);
                  if (evidence === undefined)
                    throw new Error(
                      "Release note references unknown reviewed evidence",
                    );
                  return (
                    <li key={evidenceId}>
                      {evidence.label}: {evidence.sourceTitle}
                    </li>
                  );
                })}
              </ul>
            </ContentStack>
          </EditorialSection>
          <nav aria-label="Release note actions" className={styles.actions}>
            <SecondaryLinkButton href={props.indexHref}>
              All release notes
            </SecondaryLinkButton>
            <PrimaryLinkButton href={props.downloadHref}>
              Check download status
            </PrimaryLinkButton>
          </nav>
        </SectionStack>
      </ReadingContainer>
    </main>
  );
}
