import "server-only";

import { createHash, randomBytes, timingSafeEqual } from "node:crypto";

import type { ReleaseArtifactIdentity } from "../domain/release-manifest";
import { artifactDownloadPath } from "../http/download-routes";

export const DOWNLOAD_GRANT_COOKIE_NAME = "__Host-ipxease-download";
export const DOWNLOAD_GRANT_AUDIENCE = "website_artifact_transfer" as const;
export const DOWNLOAD_GRANT_METHODS = Object.freeze(["GET", "HEAD"] as const);
export const DEFAULT_DOWNLOAD_GRANT_TTL_SECONDS = 5 * 60;
export const MAX_DOWNLOAD_GRANT_TTL_SECONDS = 10 * 60;
export const DEFAULT_DOWNLOAD_GRANT_MAX_REQUESTS = 32;
export const DOWNLOAD_GRANT_BYTE_BUDGET_MULTIPLIER = 4n;

export interface DownloadGrantPrincipalScope {
  readonly subjectId: string;
  readonly sessionId: string;
  /** Absent for a personal-account entitlement; never filled with a synthetic tenant. */
  readonly organisationId?: string;
}

export interface DownloadGrantRecord extends DownloadGrantPrincipalScope {
  readonly audience: typeof DOWNLOAD_GRANT_AUDIENCE;
  readonly allowedMethods: readonly (typeof DOWNLOAD_GRANT_METHODS)[number][];
  readonly tokenDigest: string;
  readonly releaseId: string;
  readonly artifactSha256: string;
  readonly objectVersionId: string;
  readonly issuedAt: string;
  readonly expiresAt: string;
  readonly maxRequests: number;
  readonly requestCount: number;
  readonly maxBytes: bigint;
  readonly bytesServed: bigint;
  readonly revokedAt?: string;
}

export interface ReserveDownloadGrantAccessInput {
  readonly tokenDigest: string;
  readonly method: (typeof DOWNLOAD_GRANT_METHODS)[number];
  readonly requestedBytes: bigint;
  readonly accessedAt: string;
}

export type ReserveDownloadGrantAccessResult =
  | Readonly<{ outcome: "reserved"; grant: DownloadGrantRecord }>
  | Readonly<{
      outcome: "unavailable";
      reason:
        | "not_found"
        | "expired"
        | "revoked"
        | "request_budget_exhausted"
        | "byte_budget_exhausted";
    }>;

export interface DownloadGrantRepository {
  create(record: DownloadGrantRecord): Promise<"created" | "conflict">;
  findByTokenDigest(tokenDigest: string): Promise<DownloadGrantRecord | null>;
  reserveAccess(
    input: ReserveDownloadGrantAccessInput,
  ): Promise<ReserveDownloadGrantAccessResult>;
}

export interface RevocableDownloadGrantRepository extends DownloadGrantRepository {
  revokeActiveForRelease(releaseId: string, revokedAt: string): Promise<number>;
}

export interface IssuedDownloadGrant {
  /** Secret cookie value. Never serialize this object into a client payload. */
  readonly token: string;
  readonly expiresAt: string;
  readonly href: string;
}

export type DownloadGrantValidation =
  | Readonly<{ valid: true; grant: DownloadGrantRecord }>
  | Readonly<{
      valid: false;
      reason:
        | "missing"
        | "invalid"
        | "expired"
        | "revoked"
        | "audience_mismatch"
        | "method_mismatch"
        | "principal_mismatch"
        | "artifact_mismatch";
    }>;

function isBoundedId(value: string): boolean {
  if (value.length < 1 || value.length > 200) return false;
  for (let index = 0; index < value.length; index += 1) {
    const codeUnit = value.charCodeAt(index);
    if (codeUnit <= 0x1f || codeUnit === 0x7f) return false;
  }
  return true;
}

function tokenDigest(token: string): string {
  return createHash("sha256").update(token, "utf8").digest("hex");
}

function equalOpaqueValue(left: string, right: string): boolean {
  const leftDigest = createHash("sha256").update(left, "utf8").digest();
  const rightDigest = createHash("sha256").update(right, "utf8").digest();
  return timingSafeEqual(leftDigest, rightDigest);
}

function equalOptionalOpaqueValue(
  left: string | undefined,
  right: string | undefined,
): boolean {
  if (left === undefined || right === undefined) return left === right;
  return equalOpaqueValue(left, right);
}

/**
 * Uses 256 bits from Node's CSPRNG (ASVS 11.5.1). The raw grant is only sent in
 * an HttpOnly cookie; storage receives a digest and no credential appears in a
 * URL, response DTO, history or referrer (ASVS 14.2.1).
 */
export async function issueDownloadGrant(
  repository: DownloadGrantRepository,
  principal: DownloadGrantPrincipalScope,
  release: Readonly<{ releaseId: string; artifact: ReleaseArtifactIdentity }>,
  options: Readonly<{
    now?: Date;
    ttlSeconds?: number;
    generateToken?: () => string;
  }> = {},
): Promise<IssuedDownloadGrant> {
  const ttlSeconds = options.ttlSeconds ?? DEFAULT_DOWNLOAD_GRANT_TTL_SECONDS;
  if (
    !Number.isSafeInteger(ttlSeconds) ||
    ttlSeconds < 1 ||
    ttlSeconds > MAX_DOWNLOAD_GRANT_TTL_SECONDS
  ) {
    throw new Error("Download grant lifetime is outside policy");
  }
  if (
    ![principal.subjectId, principal.sessionId, release.releaseId].every(
      isBoundedId,
    ) ||
    (principal.organisationId !== undefined &&
      !isBoundedId(principal.organisationId))
  ) {
    throw new Error("Download grant scope is invalid");
  }

  const now = options.now ?? new Date();
  const token =
    options.generateToken?.() ?? `v1.${randomBytes(32).toString("base64url")}`;
  if (!/^v1\.[A-Za-z0-9_-]{43}$/u.test(token))
    throw new Error("Download grant generator returned an invalid token");
  const expiresAt = new Date(now.getTime() + ttlSeconds * 1_000);
  const record: DownloadGrantRecord = Object.freeze({
    ...principal,
    audience: DOWNLOAD_GRANT_AUDIENCE,
    allowedMethods: DOWNLOAD_GRANT_METHODS,
    tokenDigest: tokenDigest(token),
    releaseId: release.releaseId,
    artifactSha256: release.artifact.sha256,
    objectVersionId: release.artifact.objectVersionId,
    issuedAt: now.toISOString(),
    expiresAt: expiresAt.toISOString(),
    maxRequests: DEFAULT_DOWNLOAD_GRANT_MAX_REQUESTS,
    requestCount: 0,
    maxBytes:
      BigInt(release.artifact.sizeBytes) *
      DOWNLOAD_GRANT_BYTE_BUDGET_MULTIPLIER,
    bytesServed: 0n,
  });
  if ((await repository.create(record)) !== "created")
    throw new Error("Download grant could not be issued");

  return Object.freeze({
    token,
    expiresAt: record.expiresAt,
    href: artifactDownloadPath(release.releaseId),
  });
}

/** Grant lookup is followed by exact subject/session/tenant and artifact checks (ASVS 8.2.2). */
export async function validateDownloadGrant(
  repository: DownloadGrantRepository,
  token: string | null,
  principal: DownloadGrantPrincipalScope,
  release: Readonly<{ releaseId: string; artifact: ReleaseArtifactIdentity }>,
  options: Readonly<{
    method: (typeof DOWNLOAD_GRANT_METHODS)[number];
    now?: Date;
  }>,
): Promise<DownloadGrantValidation> {
  if (token === null) return Object.freeze({ valid: false, reason: "missing" });
  if (!/^v1\.[A-Za-z0-9_-]{43}$/u.test(token))
    return Object.freeze({ valid: false, reason: "invalid" });
  const record = await repository.findByTokenDigest(tokenDigest(token));
  if (record === null)
    return Object.freeze({ valid: false, reason: "invalid" });
  if (record.revokedAt !== undefined)
    return Object.freeze({ valid: false, reason: "revoked" });
  if (record.audience !== DOWNLOAD_GRANT_AUDIENCE) {
    return Object.freeze({ valid: false, reason: "audience_mismatch" });
  }
  if (
    record.allowedMethods.length !== DOWNLOAD_GRANT_METHODS.length ||
    !DOWNLOAD_GRANT_METHODS.every((method) =>
      record.allowedMethods.includes(method),
    )
  ) {
    return Object.freeze({ valid: false, reason: "method_mismatch" });
  }
  if (!record.allowedMethods.includes(options.method)) {
    return Object.freeze({ valid: false, reason: "method_mismatch" });
  }
  const now = options.now ?? new Date();
  const issuedAt = Date.parse(record.issuedAt);
  const expiresAt = Date.parse(record.expiresAt);
  const expectedMaxBytes =
    BigInt(release.artifact.sizeBytes) * DOWNLOAD_GRANT_BYTE_BUDGET_MULTIPLIER;
  if (
    !Number.isFinite(issuedAt) ||
    !Number.isFinite(expiresAt) ||
    issuedAt > now.getTime() ||
    expiresAt <= issuedAt ||
    expiresAt - issuedAt > MAX_DOWNLOAD_GRANT_TTL_SECONDS * 1_000 ||
    record.maxRequests !== DEFAULT_DOWNLOAD_GRANT_MAX_REQUESTS ||
    !Number.isSafeInteger(record.requestCount) ||
    record.requestCount < 0 ||
    record.requestCount > record.maxRequests ||
    record.maxBytes !== expectedMaxBytes ||
    record.bytesServed < 0n ||
    record.bytesServed > record.maxBytes
  ) {
    return Object.freeze({ valid: false, reason: "invalid" });
  }
  if (expiresAt <= now.getTime()) {
    return Object.freeze({ valid: false, reason: "expired" });
  }
  if (
    !equalOpaqueValue(record.subjectId, principal.subjectId) ||
    !equalOpaqueValue(record.sessionId, principal.sessionId) ||
    !equalOptionalOpaqueValue(record.organisationId, principal.organisationId)
  ) {
    return Object.freeze({ valid: false, reason: "principal_mismatch" });
  }
  if (
    record.releaseId !== release.releaseId ||
    record.artifactSha256 !== release.artifact.sha256 ||
    record.objectVersionId !== release.artifact.objectVersionId
  ) {
    return Object.freeze({ valid: false, reason: "artifact_mismatch" });
  }
  return Object.freeze({ valid: true, grant: record });
}

export function serializeDownloadGrantCookie(
  grant: IssuedDownloadGrant,
  now = new Date(),
): string {
  const maxAge = Math.max(
    0,
    Math.floor((Date.parse(grant.expiresAt) - now.getTime()) / 1_000),
  );
  return `${DOWNLOAD_GRANT_COOKIE_NAME}=${grant.token}; Path=/; Max-Age=${maxAge}; Secure; HttpOnly; SameSite=Strict`;
}

export function serializeExpiredDownloadGrantCookie(): string {
  return `${DOWNLOAD_GRANT_COOKIE_NAME}=; Path=/; Max-Age=0; Secure; HttpOnly; SameSite=Strict`;
}
