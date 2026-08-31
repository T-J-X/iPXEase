import type { AuthenticatedPrincipal, PrincipalScopedQuery } from "./auth";
import type { EntitlementId, EntitlementState } from "./billing";
import type { ActionResult } from "./problem";
import type { IsoDate, IsoDateTime, OperationId, RequestId, Sha256Digest, UUID } from "./shared";

export type ReleaseId = UUID & { readonly __releaseId: true };
export type ReleaseArtifactId = UUID & { readonly __releaseArtifactId: true };
export type DownloadGrantId = UUID & { readonly __downloadGrantId: true };
export type ReleaseChannel = "stable";

export const RELEASE_MANIFEST_CANONICALIZATION = "ipxease.release-manifest.v1+jcs" as const;
export type ReleaseManifestCanonicalization = typeof RELEASE_MANIFEST_CANONICALIZATION;

export const RELEASE_STATES = ["draft", "candidate", "available", "paused", "recalled"] as const;
export type ReleaseState = (typeof RELEASE_STATES)[number];

export const RELEASE_EVIDENCE_KINDS = [
  "artifact_digest_verified",
  "build_provenance_verified",
  "architecture_binding_verified",
  "code_signature_verified",
  "notarization_verified",
  "gatekeeper_verified",
  "sparkle_update_verified",
  "clean_machine_install_launch_passed",
  "malware_scan_passed",
] as const;
export type ReleaseEvidenceKind = (typeof RELEASE_EVIDENCE_KINDS)[number];

export interface BuildProvenanceManifest {
  readonly schemaVersion: number;
  readonly manifestDigest: Sha256Digest;
  readonly sourceRepository: string;
  readonly sourceCommit: string;
  readonly sourceTreeDigest: Sha256Digest;
  readonly buildWorkflow: string;
  readonly buildRunId: string;
  readonly runnerImageDigest: Sha256Digest;
  readonly xcodeVersion: string;
  readonly macosSdkVersion: string;
  readonly swiftVersion: string;
  readonly producedAt: IsoDateTime;
}

export interface ReleaseEvidenceDetailsByKind {
  readonly artifact_digest_verified: Readonly<{ sha256: Sha256Digest }>;
  readonly build_provenance_verified: Readonly<{
    provenanceManifestDigest: Sha256Digest;
  }>;
  readonly architecture_binding_verified: Readonly<{
    binarySlicesDigest: Sha256Digest;
  }>;
  readonly code_signature_verified: Readonly<{
    developerIdApplication: string;
    teamId: string;
    designatedRequirement: string;
    hardenedRuntime: true;
    secureTimestamp: true;
    nestedCodeVerified: true;
  }>;
  readonly notarization_verified: Readonly<{
    submissionId: string;
    logDigest: Sha256Digest;
    ticketDigest: Sha256Digest;
    stapled: true;
  }>;
  readonly gatekeeper_verified: Readonly<{
    assessmentType: "execute" | "install";
    authority: string;
  }>;
  readonly sparkle_update_verified: Readonly<{
    sparkleVersion: string;
    appcastDigest: Sha256Digest;
    enclosureEd25519Signature: string;
  }>;
  readonly clean_machine_install_launch_passed: Readonly<{
    osVersion: string;
    architecture: "arm64" | "x86_64";
    evidenceDigest: Sha256Digest;
  }>;
  readonly malware_scan_passed: Readonly<{
    engine: string;
    engineVersion: string;
    definitionsVersion: string;
    scannedAt: IsoDateTime;
  }>;
}

export type ReleaseEvidenceDto = {
  readonly [Kind in ReleaseEvidenceKind]: Readonly<{
    kind: Kind;
    passed: boolean;
    evidenceReference: string;
    evidenceDigest: Sha256Digest;
    verifiedAt: IsoDateTime;
    details: ReleaseEvidenceDetailsByKind[Kind];
  }>;
}[ReleaseEvidenceKind];

export interface ReleaseApprovalDto {
  readonly role: "release_reviewer" | "security_reviewer";
  readonly reviewerReference: string;
  readonly approvedManifestDigest: Sha256Digest;
  readonly passed: boolean;
  readonly approvedAt: IsoDateTime;
}

export interface ReleaseArtifactDto {
  readonly id: ReleaseArtifactId;
  readonly immutableObjectKey: string;
  readonly versionId: string;
  readonly artifactKind: "zip" | "dmg" | "pkg";
  readonly fileName: string;
  readonly sizeBytes: bigint;
  readonly contentType: string;
  readonly sha256: Sha256Digest;
  readonly architectureBindings: readonly Readonly<{
    architecture: "arm64" | "x86_64";
    sha256: Sha256Digest;
  }>[];
  readonly provenance: BuildProvenanceManifest;
  readonly evidence: readonly ReleaseEvidenceDto[];
}

export interface ReleaseManifestDto {
  readonly id: ReleaseId;
  readonly version: string;
  readonly build: string;
  readonly channel: ReleaseChannel;
  readonly state: ReleaseState;
  readonly releasedAt?: IsoDateTime;
  readonly releaseDate?: IsoDate;
  readonly minimumMacOS: string;
  readonly maximumMacOS?: string;
  readonly releaseNotesId: string;
  readonly knownLimitations: readonly string[];
  readonly eligibility: Readonly<{
    productKeys: readonly string[];
    entitlementStates: readonly Extract<
      EntitlementState,
      "active" | "past_due_grace" | "cancel_scheduled"
    >[];
  }>;
  readonly artifacts: readonly ReleaseArtifactDto[];
  readonly approvals: readonly ReleaseApprovalDto[];
  /**
   * SHA-256 of RFC 8785 JCS bytes for ReleaseManifestDigestMaterialV1. Approval,
   * state, publication timestamps, and catalogue revision are excluded so the
   * candidate digest remains stable through its audited lifecycle.
   */
  readonly manifestCanonicalization: ReleaseManifestCanonicalization;
  readonly manifestDigest: Sha256Digest;
  readonly catalogueRevision?: bigint;
  readonly predecessorReleaseId?: ReleaseId;
  readonly predecessorVersion?: string;
}

/**
 * Immutable digest material. Before JCS serialization, sizeBytes is encoded as
 * an unsigned base-10 string; undefined fields are omitted; artifacts are
 * sorted by immutableObjectKey then versionId, architecture bindings by name,
 * and evidence by kind then clean-machine OS/architecture target.
 */
export interface ReleaseManifestDigestMaterialV1 {
  readonly schemaVersion: 1;
  readonly canonicalization: ReleaseManifestCanonicalization;
  readonly id: ReleaseId;
  readonly version: string;
  readonly build: string;
  readonly channel: ReleaseChannel;
  readonly minimumMacOS: string;
  readonly maximumMacOS?: string;
  readonly releaseNotesId: string;
  readonly knownLimitations: readonly string[];
  readonly eligibility: ReleaseManifestDto["eligibility"];
  readonly artifacts: readonly ReleaseManifestDigestArtifactV1[];
  readonly predecessorReleaseId?: ReleaseId;
  readonly predecessorVersion?: string;
}

export type ReleaseManifestDigestArtifactV1 = Omit<ReleaseArtifactDto, "sizeBytes"> &
  Readonly<{ sizeBytesDecimal: string }>;

export interface GetReleaseManifestQuery {
  readonly channel: ReleaseChannel;
}

export interface EligibleDownloadDto {
  readonly release: ReleaseManifestDto;
  readonly artifact: ReleaseArtifactDto;
  readonly entitlementId: EntitlementId;
  readonly downloadAvailable: boolean;
  readonly reason?: "release_paused" | "release_recalled" | "not_entitled";
}

export interface GetEligibleDownloadsQuery extends PrincipalScopedQuery {}

export interface IssueDownloadCommand {
  readonly principal: AuthenticatedPrincipal;
  readonly artifactId: ReleaseArtifactId;
  readonly requestId: RequestId;
}

export interface DownloadIssuedDto {
  readonly operationId: OperationId;
  readonly grantId: DownloadGrantId;
  readonly downloadReference: string;
  readonly expiresAt: IsoDateTime;
  readonly sha256: Sha256Digest;
  readonly sizeBytes: bigint;
  readonly grantLimits: Readonly<{
    maxRequests: number;
    maxBytes: bigint;
  }>;
}

export type IssueDownloadResult = ActionResult<DownloadIssuedDto>;

export interface PublishReleaseCommand {
  readonly principal: AuthenticatedPrincipal;
  readonly releaseId: ReleaseId;
  readonly expectedState: "candidate";
  readonly expectedVersion: bigint;
  readonly requestId: RequestId;
}

export type PublishReleaseResult = ActionResult<ReleaseManifestDto>;

export interface RecallReleaseCommand {
  readonly principal: AuthenticatedPrincipal;
  readonly releaseId: ReleaseId;
  readonly expectedVersion: bigint;
  readonly reasonCode: string;
  readonly requestId: RequestId;
}

export type RecallReleaseResult = ActionResult<ReleaseManifestDto>;

export interface CurrentReleaseCatalogueDto {
  readonly channel: ReleaseChannel;
  readonly revision: bigint;
  readonly release: ReleaseManifestDto;
  readonly manifestDigest: Sha256Digest;
  readonly updatedAt: IsoDateTime;
}
