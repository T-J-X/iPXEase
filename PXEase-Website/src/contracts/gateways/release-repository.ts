import type { AuditEvent } from "../audit";
import type {
  CurrentReleaseCatalogueDto,
  DownloadGrantId,
  ReleaseArtifactId,
  ReleaseId,
  ReleaseManifestDto,
  ReleaseChannel,
  ReleaseState,
} from "../releases";
import type {
  IsoDateTime,
  OrganizationId,
  RequestId,
  SessionId,
  Sha256Digest,
  UserId,
} from "../shared";
import type { EntitlementId } from "../billing";

export interface ReleaseRepository {
  getById(id: ReleaseId): Promise<ReleaseManifestDto | undefined>;
  getByManifestDigest(digest: Sha256Digest): Promise<ReleaseManifestDto | undefined>;
}

/** The current pointer is read-only outside ReleaseAuditTransaction. */
export interface CurrentReleaseCatalogueRepository {
  getCurrent(channel: ReleaseChannel): Promise<CurrentReleaseCatalogueDto | undefined>;
}

export interface CommitValidatedReleaseCandidateCommand {
  readonly manifest: ReleaseManifestDto & Readonly<{ state: "candidate" }>;
  readonly expectedReleaseVersion: bigint;
  readonly committedAt: IsoDateTime;
  readonly auditEvent: AuditEvent;
}

export interface PublishValidatedReleaseCommand {
  readonly manifest: ReleaseManifestDto & Readonly<{ state: "candidate" }>;
  readonly expectedReleaseVersion: bigint;
  /** Undefined is valid only for the first catalogue publication. */
  readonly expectedCatalogueRevision?: bigint;
  readonly publishedAt: IsoDateTime;
  readonly auditEvent: AuditEvent;
}

export interface TransitionReleaseCommand {
  readonly releaseId: ReleaseId;
  readonly expectedState: ReleaseState;
  readonly nextState: ReleaseState;
  readonly expectedReleaseVersion: bigint;
  readonly reasonCode: string;
  readonly transitionedAt: IsoDateTime;
  readonly auditEvent: AuditEvent;
  readonly catalogueMutation:
    | Readonly<{ kind: "unchanged" }>
    | Readonly<{
        kind: "point_to_release";
        expectedCatalogueRevision: bigint;
        targetReleaseId: ReleaseId;
        reason: "rollback" | "recall";
      }>;
}

export type ReleaseTransactionConflictReason =
  | "release_not_found"
  | "release_state_changed"
  | "release_version_changed"
  | "catalogue_revision_changed"
  | "manifest_digest_changed"
  | "manifest_incomplete"
  | "evidence_incomplete"
  | "approval_incomplete";

export type ReleaseTransactionResult =
  | Readonly<{
      outcome: "committed";
      release: ReleaseManifestDto;
      catalogue?: CurrentReleaseCatalogueDto;
    }>
  | Readonly<{
      outcome: "conflict";
      reason: ReleaseTransactionConflictReason;
      currentReleaseVersion?: bigint;
      currentCatalogueRevision?: bigint;
    }>;

/**
 * Every method is one database transaction. Implementations insert the audit
 * event in the same commit as manifest rows, state transition, append-only
 * catalogue revision, and compare-and-set current pointer.
 */
export interface ReleaseAuditTransaction {
  commitCandidateWithAudit(
    command: CommitValidatedReleaseCandidateCommand,
  ): Promise<ReleaseTransactionResult>;
  publishWithAudit(command: PublishValidatedReleaseCommand): Promise<ReleaseTransactionResult>;
  transitionWithAudit(command: TransitionReleaseCommand): Promise<ReleaseTransactionResult>;
}

export interface DownloadGrantRecord {
  readonly id: DownloadGrantId;
  readonly grantReferenceDigest: Sha256Digest;
  readonly artifactId: ReleaseArtifactId;
  readonly entitlementId: EntitlementId;
  readonly beneficiaryUserId: UserId;
  readonly activeOrganizationId?: OrganizationId;
  readonly sessionId?: SessionId;
  readonly requestId: RequestId;
  readonly issuedAt: IsoDateTime;
  readonly expiresAt: IsoDateTime;
  readonly maxRequests: number;
  readonly requestCount: number;
  readonly maxBytes: bigint;
  readonly bytesServed: bigint;
  readonly lastAccessedAt?: IsoDateTime;
  readonly revokedAt?: IsoDateTime;
  readonly revocationReason?: string;
}

export interface CreateDownloadGrantCommand extends Omit<
  DownloadGrantRecord,
  "requestCount" | "bytesServed" | "lastAccessedAt" | "revokedAt" | "revocationReason"
> {
  readonly auditEvent: AuditEvent;
}

export interface ReserveDownloadGrantAccessCommand {
  readonly grantReferenceDigest: Sha256Digest;
  readonly method: "HEAD" | "GET";
  /** Zero for HEAD; exact full/range response bytes for GET. */
  readonly requestedBytes: bigint;
  readonly accessedAt: IsoDateTime;
}

export type ReserveDownloadGrantAccessResult =
  | Readonly<{
      outcome: "reserved";
      grant: DownloadGrantRecord;
      remainingRequests: number;
      remainingBytes: bigint;
    }>
  | Readonly<{
      outcome: "unavailable";
      reason:
        "not_found" | "expired" | "revoked" | "request_budget_exhausted" | "byte_budget_exhausted";
    }>;

export interface DownloadGrantRepository {
  createWithAudit(command: CreateDownloadGrantCommand): Promise<DownloadGrantRecord>;
  reserveAccess(
    command: ReserveDownloadGrantAccessCommand,
  ): Promise<ReserveDownloadGrantAccessResult>;
  revoke(id: DownloadGrantId, revokedAt: IsoDateTime, reason: string): Promise<boolean>;
}
