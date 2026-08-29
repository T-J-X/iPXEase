import { createHash } from "node:crypto";

/**
 * Customer-release identity and evidence contract.
 *
 * Nothing in this module discovers or manufactures native evidence. A publisher
 * may only reference retained evidence produced by the native release pipeline.
 */

export const RELEASE_STATES = [
  "draft",
  "candidate",
  "available",
  "paused",
  "recalled",
] as const;
export type ReleaseState = (typeof RELEASE_STATES)[number];

/** W05 currently freezes the website release catalogue to the stable channel. */
export const RELEASE_CHANNELS = ["stable"] as const;
export type ReleaseChannel = (typeof RELEASE_CHANNELS)[number];

export const MAC_ARCHITECTURES = ["arm64", "x86_64"] as const;
export type MacArchitecture = (typeof MAC_ARCHITECTURES)[number];

export const ARTIFACT_CONTENT_TYPES = [
  "application/zip",
  "application/x-apple-diskimage",
  "application/vnd.apple.installer+xml",
] as const;
export type ArtifactContentType = (typeof ARTIFACT_CONTENT_TYPES)[number];

export const DOWNLOAD_ELIGIBLE_ENTITLEMENT_STATES = [
  "active",
  "past_due_grace",
  "cancel_scheduled",
] as const;
export type DownloadEligibleEntitlementState =
  (typeof DOWNLOAD_ELIGIBLE_ENTITLEMENT_STATES)[number];

/** Single immutable S3 PutObject ceiling; larger artifacts need a separately reviewed multipart path. */
export const MAX_RELEASE_ARTIFACT_SIZE_BYTES = 5 * 1024 * 1024 * 1024;

export type Sha256Hex = string;

export interface ReleaseArtifactIdentity {
  readonly objectKey: string;
  readonly objectVersionId: string;
  readonly fileName: string;
  readonly contentType: ArtifactContentType;
  readonly sizeBytes: number;
  readonly sha256: Sha256Hex;
  readonly architectures: readonly MacArchitecture[];
  readonly metadata: Readonly<{
    releaseId: string;
    version: string;
    sha256: Sha256Hex;
    contentType: ArtifactContentType;
    sizeBytes: string;
  }>;
}

export interface MacOSCompatibility {
  /** Three-part version used by the corresponding Sparkle item. */
  readonly minimum: string;
  readonly maximum?: string;
}

export interface ReleaseEligibility {
  /** Canonical W05 product keys evaluated against W17's server projection. */
  readonly productKeys: readonly string[];
  /** Canonical W05 licence states admitted by this release. */
  readonly entitlementStates: readonly DownloadEligibleEntitlementState[];
}

export interface NativeEvidenceReference {
  /** Repository-relative, traversal-free retained evidence path. */
  readonly path: string;
  readonly sha256: Sha256Hex;
  readonly observedAt: string;
  readonly sourceCommit: string;
  readonly reviewerId: string;
}

export interface ReleaseEvidence {
  readonly build: Readonly<{
    sourceCommit: string;
    sourceTree: "clean";
    configuration: "release";
    hostMacOSBuild: string;
    xcodeVersion: string;
    sdkBuild: string;
    reference: NativeEvidenceReference;
  }>;
  readonly architecture: Readonly<{
    architectures: readonly MacArchitecture[];
    universal2: boolean;
    artifactSha256: Sha256Hex;
    reference: NativeEvidenceReference;
  }>;
  readonly signing: Readonly<{
    certificateType: "Developer ID Application";
    identity: string;
    teamId: string;
    designatedRequirement: string;
    hardenedRuntime: true;
    secureTimestamp: true;
    nestedCodeVerified: true;
    artifactSha256: Sha256Hex;
    reference: NativeEvidenceReference;
  }>;
  readonly notarization: Readonly<{
    status: "accepted";
    submissionId: string;
    logSha256: Sha256Hex;
    ticketStapled: true;
    stapleValidated: true;
    artifactSha256: Sha256Hex;
    reference: NativeEvidenceReference;
  }>;
  readonly gatekeeper: Readonly<{
    assessment: "accepted";
    artifactSha256: Sha256Hex;
    reference: NativeEvidenceReference;
  }>;
  readonly sparkle: Readonly<{
    frameworkVersion: string;
    appcastUrl: string;
    appcastSha256: Sha256Hex;
    enclosureLength: number;
    edSignature: string;
    artifactSha256: Sha256Hex;
    reference: NativeEvidenceReference;
  }>;
  readonly installation: Readonly<{
    cleanMachine: true;
    installed: true;
    launched: true;
    readonly testedTargets: readonly Readonly<{
      macOSVersion: string;
      architecture: MacArchitecture;
    }>[];
    artifactSha256: Sha256Hex;
    reference: NativeEvidenceReference;
  }>;
  readonly malwareScan: Readonly<{
    verdict: "clean";
    engine: string;
    definitionsAt: string;
    artifactSha256: Sha256Hex;
    reference: NativeEvidenceReference;
  }>;
  readonly approval: Readonly<{
    releaseReviewerId: string;
    securityReviewerId: string;
    approvedAt: string;
    /** SHA-256 of the canonical material claims and retained evidence payload. */
    approvedPayloadSha256: Sha256Hex;
  }>;
}

export interface ReleaseStateNotice {
  /** Identifier of reviewed copy from `@/content/releases`; never free-form HTML. */
  readonly noticeId: string;
  readonly changedAt: string;
  readonly reasonCode: string;
}

export interface ReleaseManifest {
  readonly schemaVersion: 1;
  readonly releaseId: string;
  readonly revision: number;
  readonly channel: ReleaseChannel;
  readonly version: string;
  readonly buildVersion: string;
  readonly state: ReleaseState;
  readonly createdAt: string;
  readonly updatedAt: string;
  readonly publishedAt?: string;
  readonly predecessorReleaseId?: string;
  readonly releaseNotesSlug: string;
  readonly knownLimitationIds: readonly string[];
  readonly eligibility: ReleaseEligibility;
  readonly compatibility: Readonly<{
    macOS: MacOSCompatibility;
  }>;
  readonly artifact: ReleaseArtifactIdentity;
  readonly evidence?: ReleaseEvidence;
  readonly pause?: ReleaseStateNotice;
  readonly recall?: ReleaseStateNotice;
}

export function buildImmutableArtifactKey(
  channel: ReleaseChannel,
  version: string,
  sha256: Sha256Hex,
  fileName: string,
): string {
  return `releases/${channel}/${version}/${sha256}/${fileName}`;
}

export function releaseArtifactEtag(sha256: Sha256Hex): string {
  return `"sha256-${sha256}"`;
}

function canonicalJson(value: unknown): string {
  if (value === null || typeof value === "boolean" || typeof value === "string")
    return JSON.stringify(value);
  if (typeof value === "number") {
    if (!Number.isFinite(value)) throw new Error("Non-finite release payload");
    return JSON.stringify(value);
  }
  if (Array.isArray(value))
    return `[${value.map((item) => canonicalJson(item)).join(",")}]`;
  if (typeof value !== "object" || value === null || Array.isArray(value))
    throw new Error("Unsupported release payload value");
  const record = Object.fromEntries(Object.entries(value));
  return `{${Object.keys(record)
    .filter((key) => record[key] !== undefined)
    .toSorted((left, right) => {
      if (left < right) return -1;
      if (left > right) return 1;
      return 0;
    })
    .map((key) => `${JSON.stringify(key)}:${canonicalJson(record[key])}`)
    .join(",")}}`;
}

/**
 * Binds every material release claim and retained evidence reference while
 * excluding mutable catalogue lifecycle fields and the approval itself.
 */
export function computeReleaseApprovalPayloadSha256(
  manifest: ReleaseManifest,
): Sha256Hex {
  const evidence = manifest.evidence;
  const materialPayload = {
    schemaVersion: manifest.schemaVersion,
    releaseId: manifest.releaseId,
    channel: manifest.channel,
    version: manifest.version,
    buildVersion: manifest.buildVersion,
    predecessorReleaseId: manifest.predecessorReleaseId ?? null,
    releaseNotesSlug: manifest.releaseNotesSlug,
    knownLimitationIds: manifest.knownLimitationIds,
    eligibility: manifest.eligibility,
    compatibility: manifest.compatibility,
    artifact: manifest.artifact,
    evidence:
      evidence === undefined
        ? null
        : {
            build: evidence.build,
            architecture: evidence.architecture,
            signing: evidence.signing,
            notarization: evidence.notarization,
            gatekeeper: evidence.gatekeeper,
            sparkle: evidence.sparkle,
            installation: evidence.installation,
            malwareScan: evidence.malwareScan,
          },
  };
  return createHash("sha256")
    .update(canonicalJson(materialPayload), "utf8")
    .digest("hex");
}
