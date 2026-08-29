import Link from "next/link";

import styles from "./account.module.css";
import { AccountActionForm } from "./account-action-form";
import {
  AccountDefinitionList,
  AccountNotice,
  AccountPageHeader,
  AccountSection,
  SafeProblemNotice,
} from "./account-frame";
import {
  formatAccountDateTime,
  formatBytes,
  getSafeInternalPath,
} from "./presentation";
import type {
  AccountFormAction,
  DownloadArtifactViewModel,
  DownloadsViewModel,
} from "./types";

export interface AccountDownloadsProps {
  readonly model: DownloadsViewModel;
  readonly issueDownloadAction: AccountFormAction;
}

export function AccountDownloads({
  model,
  issueDownloadAction,
}: AccountDownloadsProps) {
  const downloadsAvailable =
    model.availability === "ready" && model.releaseState === "available";

  return (
    <>
      <AccountPageHeader
        eyebrow="Release eligibility"
        title="Downloads"
        description="Download only releases that are approved, compatible and currently granted by the server-side entitlement check."
      />

      {model.problem ? <SafeProblemNotice problem={model.problem} /> : null}

      <ReleaseAvailabilityNotice model={model} />

      <AccountSection
        title="Eligible releases"
        description="A download action performs a new ownership and release-state check before issuing a short-lived link."
      >
        {downloadsAvailable && model.artifacts.length > 0 ? (
          <ul className={styles.recordList}>
            {model.artifacts.map((artifact) => (
              <DownloadRecord
                artifact={artifact}
                issueDownloadAction={issueDownloadAction}
                key={artifact.releaseId}
              />
            ))}
          </ul>
        ) : (
          <AccountNotice title="No downloadable release">
            <p>{model.reason}</p>
          </AccountNotice>
        )}
      </AccountSection>

      <AccountSection title="Verify the download">
        <div className={styles.surface}>
          <p className={styles.bodyCopy}>
            IPXEase release records include an immutable size, SHA-256 digest
            and signing/notarisation evidence. Compare the downloaded file with
            the values shown here before installation.
          </p>
          <p>
            <Link className={styles.textLink} href="/security" prefetch={false}>
              Read the release security model
            </Link>
          </p>
        </div>
      </AccountSection>
    </>
  );
}

function ReleaseAvailabilityNotice({
  model,
}: {
  readonly model: DownloadsViewModel;
}) {
  if (model.availability === "offline" || model.availability === "degraded") {
    return (
      <AccountNotice title="Live download checks are unavailable" role="alert">
        <p>
          Existing account data remains unchanged. New download links will not
          be issued until eligibility and release state can be checked again.
        </p>
      </AccountNotice>
    );
  }

  const presentation = {
    available: ["Release available", model.reason],
    paused: ["This release is paused", model.reason],
    recalled: ["This release has been recalled", model.reason],
    no_compatible_release: ["No compatible release", model.reason],
    ineligible: ["No eligible release", model.reason],
    degraded: ["Release checks are unavailable", model.reason],
  } as const;
  const [title, detail] = presentation[model.releaseState];

  return (
    <AccountNotice
      title={title}
      {...(model.releaseState === "recalled" ? { role: "alert" as const } : {})}
    >
      <p>{detail}</p>
    </AccountNotice>
  );
}

function DownloadRecord({
  artifact,
  issueDownloadAction,
}: {
  readonly artifact: DownloadArtifactViewModel;
  readonly issueDownloadAction: AccountFormAction;
}) {
  const releaseNotesPath = getSafeInternalPath(artifact.releaseNotesPath);

  return (
    <li className={styles.record}>
      <div className={styles.recordHeader}>
        <h3 className={styles.recordTitle}>
          IPXEase {artifact.version}
          {artifact.build ? ` (${artifact.build})` : ""}
        </h3>
        <span className={styles.telemetry}>{artifact.verificationLabel}</span>
      </div>

      <AccountDefinitionList
        items={[
          {
            label: "Published",
            value: formatAccountDateTime(artifact.publishedAt),
          },
          { label: "macOS", value: artifact.supportedMacOS },
          {
            label: "Architectures",
            value: artifact.architectures.join(", "),
          },
          { label: "Size", value: formatBytes(artifact.sizeBytes) },
        ]}
      />

      <div>
        <p className={styles.fieldLabel}>SHA-256</p>
        <code className={styles.hash} translate="no">
          {artifact.sha256}
        </code>
      </div>

      <div className={styles.actionRow}>
        <AccountActionForm
          action={issueDownloadAction}
          pendingLabel="Preparing secure download…"
          returnPath="/account/downloads"
          submitLabel={`Download IPXEase ${artifact.version}`}
        >
          {/* ASVS 8.2.2: this opaque selection never establishes eligibility. */}
          <input name="releaseId" type="hidden" value={artifact.releaseId} />
        </AccountActionForm>
        {releaseNotesPath ? (
          <Link
            className={styles.textLink}
            href={releaseNotesPath}
            prefetch={false}
          >
            Read release notes
          </Link>
        ) : null}
      </div>
    </li>
  );
}
