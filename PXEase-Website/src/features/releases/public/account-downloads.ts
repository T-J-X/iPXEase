import type {
  MacArchitecture,
  ReleaseManifest,
} from "../domain/release-manifest";

export const ACCOUNT_DOWNLOAD_STATES = [
  "available",
  "paused",
  "recalled",
  "no-compatible",
  "ineligible",
  "degraded",
] as const;

export type AccountDownloadState = (typeof ACCOUNT_DOWNLOAD_STATES)[number];

/** Minimal approved manifest data. Object locations and credentials are omitted. */
export interface AccountReleaseMetadata {
  readonly releaseId: string;
  readonly version: string;
  readonly publishedAt: string;
  readonly releaseNotesHref: string;
  readonly architectures: readonly MacArchitecture[];
  readonly minimumMacOS: string;
  readonly maximumMacOS?: string;
  readonly sizeBytes: number;
  readonly sha256: string;
  readonly knownLimitationIds: readonly string[];
}

export type AccountDownloadDTO =
  | Readonly<{
      state: "available";
      release: AccountReleaseMetadata;
      canRequestDownload: true;
    }>
  | Readonly<{
      state: "paused";
      release: AccountReleaseMetadata;
      noticeId: string;
      canRequestDownload: false;
    }>
  | Readonly<{
      state: "recalled";
      release: AccountReleaseMetadata;
      noticeId: string;
      canRequestDownload: false;
    }>
  | Readonly<{
      state: "no-compatible";
      currentRelease: AccountReleaseMetadata | null;
      canRequestDownload: false;
    }>
  | Readonly<{
      state: "ineligible";
      reason:
        | "authentication-required"
        | "access-denied"
        | "no-entitlement"
        | "expired"
        | "revoked";
      canRequestDownload: false;
    }>
  | Readonly<{
      state: "degraded";
      retryAfterSeconds?: number;
      canRequestDownload: false;
    }>;

export interface CurrentAccountDownloadInput {
  /** Compatibility hint only; never an identity or authorisation input. */
  readonly target?: Readonly<{
    architecture: MacArchitecture;
    macOSVersion: string;
  }>;
}

export interface IssueAccountDownloadInput extends CurrentAccountDownloadInput {
  /** Opaque release selection only; eligibility and ownership are re-derived server-side. */
  readonly releaseId: string;
}

export type IssueAccountDownloadResult =
  | Readonly<{
      state: "issued";
      release: AccountReleaseMetadata;
      /** Same-origin session-authorised path. This URL contains no credential. */
      href: string;
      expiresAt: string;
    }>
  | Exclude<AccountDownloadDTO, Readonly<{ state: "available" }>>;

export function toAccountReleaseMetadata(
  manifest: ReleaseManifest,
): AccountReleaseMetadata {
  if (manifest.publishedAt === undefined || manifest.evidence === undefined) {
    throw new Error(
      "Only approved published releases can be projected to an account DTO",
    );
  }
  return Object.freeze({
    releaseId: manifest.releaseId,
    version: manifest.version,
    publishedAt: manifest.publishedAt,
    releaseNotesHref: `/release-notes/${encodeURIComponent(manifest.releaseNotesSlug)}`,
    architectures: Object.freeze([...manifest.artifact.architectures]),
    minimumMacOS: manifest.compatibility.macOS.minimum,
    ...(manifest.compatibility.macOS.maximum === undefined
      ? {}
      : { maximumMacOS: manifest.compatibility.macOS.maximum }),
    sizeBytes: manifest.artifact.sizeBytes,
    sha256: manifest.artifact.sha256,
    knownLimitationIds: Object.freeze([...manifest.knownLimitationIds]),
  });
}
