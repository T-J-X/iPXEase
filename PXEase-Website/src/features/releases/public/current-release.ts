import {
  selectCurrentPublicRelease,
  type ReleaseCatalogueSnapshot,
} from "../domain/release-selection";
import type {
  MacArchitecture,
  ReleaseManifest,
} from "../domain/release-manifest";

export const PUBLIC_RELEASE_STATES = [
  "prelaunch",
  "available",
  "paused",
  "recalled",
  "degraded",
] as const;
export type PublicReleaseState = (typeof PUBLIC_RELEASE_STATES)[number];

export interface PublicReleaseEvidence {
  readonly sha256: string;
  readonly signing: Readonly<{
    certificateType: "Developer ID Application";
    identity: string;
    teamId: string;
    hardenedRuntime: true;
    secureTimestamp: true;
    nestedCodeVerified: true;
  }>;
  readonly notarization: Readonly<{
    status: "accepted";
    ticketStapled: true;
    stapleValidated: true;
  }>;
  readonly gatekeeper: Readonly<{ assessment: "accepted" }>;
  readonly sparkle: Readonly<{
    frameworkVersion: string;
    appcastUrl: string;
    appcastSha256: string;
    edSignature: string;
  }>;
  readonly installation: Readonly<{
    cleanMachine: true;
    installed: true;
    launched: true;
    testedTargets: readonly Readonly<{
      macOSVersion: string;
      architecture: MacArchitecture;
    }>[];
  }>;
  readonly malwareScan: Readonly<{
    verdict: "clean";
    engine: string;
    definitionsAt: string;
  }>;
  readonly approvedAt: string;
}

/** Public, credential-free projection. Object keys and version IDs are intentionally absent. */
export interface PublicReleaseMetadata {
  readonly releaseId: string;
  readonly version: string;
  readonly buildVersion: string;
  readonly publishedAt: string;
  readonly releaseNotesHref: string;
  readonly minimumMacOS: string;
  readonly maximumMacOS?: string;
  readonly architectures: readonly MacArchitecture[];
  readonly fileName: string;
  readonly contentType: string;
  readonly sizeBytes: number;
  readonly sha256: string;
  readonly knownLimitationIds: readonly string[];
  readonly evidence: PublicReleaseEvidence;
}

export interface PublicReleaseStateNoticeReference {
  readonly noticeId: string;
  readonly releaseId: string;
  readonly state: "paused" | "recalled";
  readonly reasonCode: string;
  readonly effectiveAt: string;
}

export type PublicReleaseDTO =
  | Readonly<{ state: "prelaunch" }>
  | Readonly<{ state: "available"; release: PublicReleaseMetadata }>
  | Readonly<{
      state: "paused";
      release: PublicReleaseMetadata;
      notice: PublicReleaseStateNoticeReference;
    }>
  | Readonly<{
      state: "recalled";
      release: PublicReleaseMetadata;
      notice: PublicReleaseStateNoticeReference;
    }>
  | Readonly<{ state: "degraded"; retryAfterSeconds?: number }>;

export function toPublicReleaseMetadata(
  manifest: ReleaseManifest,
): PublicReleaseMetadata {
  if (manifest.publishedAt === undefined || manifest.evidence === undefined) {
    throw new Error(
      "Only a validated published release can be exposed publicly",
    );
  }
  const evidence = manifest.evidence;
  return Object.freeze({
    releaseId: manifest.releaseId,
    version: manifest.version,
    buildVersion: manifest.buildVersion,
    publishedAt: manifest.publishedAt,
    releaseNotesHref: `/release-notes/${encodeURIComponent(manifest.releaseNotesSlug)}`,
    minimumMacOS: manifest.compatibility.macOS.minimum,
    ...(manifest.compatibility.macOS.maximum === undefined
      ? {}
      : { maximumMacOS: manifest.compatibility.macOS.maximum }),
    architectures: Object.freeze([...manifest.artifact.architectures]),
    fileName: manifest.artifact.fileName,
    contentType: manifest.artifact.contentType,
    sizeBytes: manifest.artifact.sizeBytes,
    sha256: manifest.artifact.sha256,
    knownLimitationIds: Object.freeze([...manifest.knownLimitationIds]),
    evidence: Object.freeze({
      sha256: manifest.artifact.sha256,
      signing: Object.freeze({
        certificateType: evidence.signing.certificateType,
        identity: evidence.signing.identity,
        teamId: evidence.signing.teamId,
        hardenedRuntime: evidence.signing.hardenedRuntime,
        secureTimestamp: evidence.signing.secureTimestamp,
        nestedCodeVerified: evidence.signing.nestedCodeVerified,
      }),
      notarization: Object.freeze({
        status: evidence.notarization.status,
        ticketStapled: evidence.notarization.ticketStapled,
        stapleValidated: evidence.notarization.stapleValidated,
      }),
      gatekeeper: Object.freeze({ assessment: evidence.gatekeeper.assessment }),
      sparkle: Object.freeze({
        frameworkVersion: evidence.sparkle.frameworkVersion,
        appcastUrl: evidence.sparkle.appcastUrl,
        appcastSha256: evidence.sparkle.appcastSha256,
        edSignature: evidence.sparkle.edSignature,
      }),
      installation: Object.freeze({
        cleanMachine: evidence.installation.cleanMachine,
        installed: evidence.installation.installed,
        launched: evidence.installation.launched,
        testedTargets: Object.freeze(
          evidence.installation.testedTargets.map((target) =>
            Object.freeze({ ...target }),
          ),
        ),
      }),
      malwareScan: Object.freeze({
        verdict: evidence.malwareScan.verdict,
        engine: evidence.malwareScan.engine,
        definitionsAt: evidence.malwareScan.definitionsAt,
      }),
      approvedAt: evidence.approval.approvedAt,
    }),
  });
}

/** Selects only an explicit validated current pointer; malformed data degrades rather than disappearing. */
export function getCurrentPublicRelease(
  snapshot: ReleaseCatalogueSnapshot,
): PublicReleaseDTO {
  const selected = selectCurrentPublicRelease(snapshot);
  if (selected.state === "prelaunch")
    return Object.freeze({ state: "prelaunch" });
  if (selected.state === "degraded")
    return Object.freeze({ state: "degraded" });

  const release = toPublicReleaseMetadata(selected.manifest);
  if (selected.manifest.state === "paused") {
    return selected.manifest.pause === undefined
      ? Object.freeze({ state: "degraded" })
      : Object.freeze({
          state: "paused",
          release,
          notice: Object.freeze({
            noticeId: selected.manifest.pause.noticeId,
            releaseId: selected.manifest.releaseId,
            state: "paused",
            reasonCode: selected.manifest.pause.reasonCode,
            effectiveAt: selected.manifest.pause.changedAt,
          }),
        });
  }
  if (selected.manifest.state === "recalled") {
    return selected.manifest.recall === undefined
      ? Object.freeze({ state: "degraded" })
      : Object.freeze({
          state: "recalled",
          release,
          notice: Object.freeze({
            noticeId: selected.manifest.recall.noticeId,
            releaseId: selected.manifest.releaseId,
            state: "recalled",
            reasonCode: selected.manifest.recall.reasonCode,
            effectiveAt: selected.manifest.recall.changedAt,
          }),
        });
  }
  return Object.freeze({ state: "available", release });
}
