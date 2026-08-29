import "server-only";

import {
  DOWNLOAD_GRANT_COOKIE_NAME,
  serializeExpiredDownloadGrantCookie,
  validateDownloadGrant,
  type DownloadGrantPrincipalScope,
  type DownloadGrantRepository,
} from "../authorization/download-grants";
import { releaseArtifactEtag } from "../domain/release-manifest";
import {
  selectPublicReleaseById,
  type ReleaseCatalogueSnapshot,
} from "../domain/release-selection";
import {
  entitlementAllowsRelease,
  type DownloadEntitlementDecision,
} from "../application/account-download-service";
import {
  verifyStoredArtifactMetadata,
  verifyStoredArtifactRead,
} from "../storage/artifact-integrity";
import type { ReleaseArtifactAccess } from "../storage/release-artifact-access";
import { parseSingleByteRange, shouldApplyRequestedRange } from "./byte-range";
import {
  buildArtifactDownloadHeaders,
  buildUnsatisfiableRangeHeaders,
} from "./download-response";

const RELEASE_ID_PATTERN = /^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$/u;
const MAX_COOKIE_HEADER_LENGTH = 8_192;

export type ArtifactDownloadFailure =
  | "invalid_request"
  | "authentication_required"
  | "access_denied"
  | "release_unavailable"
  | "grant_invalid"
  | "grant_expired"
  | "rate_limited"
  | "dependency_unavailable"
  | "integrity_failure";

export interface ArtifactFailureResponseInput {
  readonly failure: ArtifactDownloadFailure;
  readonly requestId: string;
  readonly method: "GET" | "HEAD";
  readonly retryAfterSeconds?: number;
  readonly expireGrantCookie?: boolean;
}

export interface ArtifactDownloadAuditInput {
  readonly requestId: string;
  readonly outcome: "succeeded" | "denied" | "failed";
  readonly reason: ArtifactDownloadFailure | "allowed";
  readonly releaseId: string;
  readonly artifactSha256?: string;
  readonly method: "GET" | "HEAD";
  readonly rangeRequested: boolean;
}

export type DownloadPrincipalDecision =
  | Readonly<{ allowed: true; scope: DownloadGrantPrincipalScope }>
  | Readonly<{
      allowed: false;
      reason:
        "authentication-required" | "access-denied" | "dependency-unavailable";
    }>;

export interface ArtifactDownloadHandlerDependencies<Principal> {
  readonly grantRepository: DownloadGrantRepository;
  readonly artifactAccess: ReleaseArtifactAccess;
  resolveRequestId(request: Request): string;
  evaluateSensitiveRequest(request: Request): "allowed" | "prefetch_denied";
  consumeTransferRateLimit(
    input: Readonly<{
      request: Request;
      releaseId: string;
    }>,
  ): Promise<
    | Readonly<{ allowed: true }>
    | Readonly<{ allowed: false; retryAfterSeconds: number }>
  >;
  resolveAndAuthorizePrincipal(
    request: Request,
  ): Promise<DownloadPrincipalDecision & Readonly<{ principal?: Principal }>>;
  authorizeEntitlementObject(
    principal: Principal,
    entitlement: Extract<DownloadEntitlementDecision, { state: "eligible" }>,
  ): Promise<boolean>;
  getEntitlementForCurrentPrincipal(): Promise<DownloadEntitlementDecision>;
  getReleaseCatalogue(): Promise<ReleaseCatalogueSnapshot>;
  toFailureResponse(input: ArtifactFailureResponseInput): Response;
  audit(input: ArtifactDownloadAuditInput): Promise<void>;
  now(): Date;
}

type GrantCookie =
  | Readonly<{ state: "present"; token: string }>
  | Readonly<{ state: "missing" | "invalid" }>;

function readGrantCookie(headers: Headers): GrantCookie {
  const value = headers.get("cookie");
  if (value === null) return Object.freeze({ state: "missing" });
  if (
    value.length > MAX_COOKIE_HEADER_LENGTH ||
    value.includes("\r") ||
    value.includes("\n") ||
    value.includes("\0")
  ) {
    return Object.freeze({ state: "invalid" });
  }
  const matches = value
    .split(";")
    .map((part) => part.trim())
    .filter((part) => part.startsWith(`${DOWNLOAD_GRANT_COOKIE_NAME}=`));
  if (matches.length !== 1)
    return Object.freeze({
      state: matches.length === 0 ? "missing" : "invalid",
    });
  const token = matches[0]?.slice(DOWNLOAD_GRANT_COOKIE_NAME.length + 1) ?? "";
  return /^v1\.[A-Za-z0-9_-]{43}$/u.test(token)
    ? Object.freeze({ state: "present", token })
    : Object.freeze({ state: "invalid" });
}

function withExpiredGrantCookie(response: Response): Response {
  const headers = new Headers(response.headers);
  headers.append("Set-Cookie", serializeExpiredDownloadGrantCookie());
  return new Response(response.body, {
    status: response.status,
    statusText: response.statusText,
    headers,
  });
}

/**
 * Creates a same-origin authorised distribution handler. The bearer grant is
 * read only from an HttpOnly cookie and never accepted in the path or query.
 * Every GET/HEAD rechecks principal, entitlement, release state, grant scope,
 * immutable object metadata and the shared transfer rate limit.
 */
export function createArtifactDownloadHandler<Principal>(
  dependencies: ArtifactDownloadHandlerDependencies<Principal>,
): (request: Request, releaseId: string) => Promise<Response> {
  return async (request, releaseId) => {
    const method = request.method.toUpperCase();
    if (method !== "GET" && method !== "HEAD") {
      return new Response(null, {
        status: 405,
        headers: {
          Allow: "GET, HEAD",
          "Cache-Control": "private, no-store",
          "Referrer-Policy": "no-referrer",
          "X-Content-Type-Options": "nosniff",
        },
      });
    }
    const safeMethod = method;
    const requestId = dependencies.resolveRequestId(request);
    const rangeRequested = request.headers.has("range");

    const fail = async (
      failure: ArtifactDownloadFailure,
      options: Readonly<{
        retryAfterSeconds?: number;
        expireGrantCookie?: boolean;
        artifactSha256?: string;
        auditOutcome?: "denied" | "failed";
      }> = {},
    ): Promise<Response> => {
      try {
        await dependencies.audit({
          requestId,
          outcome:
            options.auditOutcome ??
            (failure === "dependency_unavailable" ||
            failure === "integrity_failure"
              ? "failed"
              : "denied"),
          reason: failure,
          releaseId,
          ...(options.artifactSha256 === undefined
            ? {}
            : { artifactSha256: options.artifactSha256 }),
          method: safeMethod,
          rangeRequested,
        });
      } catch {
        // A telemetry outage must not replace a controlled no-store denial with an unhandled response.
      }
      const response = dependencies.toFailureResponse({
        failure,
        requestId,
        method: safeMethod,
        ...(options.retryAfterSeconds === undefined
          ? {}
          : { retryAfterSeconds: options.retryAfterSeconds }),
        ...(options.expireGrantCookie === undefined
          ? {}
          : { expireGrantCookie: options.expireGrantCookie }),
      });
      return options.expireGrantCookie === true
        ? withExpiredGrantCookie(response)
        : response;
    };

    let parsedUrl: URL;
    try {
      parsedUrl = new URL(request.url);
    } catch {
      return fail("invalid_request");
    }
    if (
      !RELEASE_ID_PATTERN.test(releaseId) ||
      parsedUrl.username !== "" ||
      parsedUrl.password !== "" ||
      parsedUrl.search !== ""
    ) {
      return fail("invalid_request");
    }
    try {
      if (dependencies.evaluateSensitiveRequest(request) !== "allowed")
        return fail("invalid_request");
    } catch {
      return fail("dependency_unavailable");
    }

    let rateLimit: Awaited<
      ReturnType<typeof dependencies.consumeTransferRateLimit>
    >;
    try {
      rateLimit = await dependencies.consumeTransferRateLimit({
        request,
        releaseId,
      });
    } catch {
      return fail("dependency_unavailable");
    }
    if (!rateLimit.allowed) {
      return fail("rate_limited", {
        retryAfterSeconds: rateLimit.retryAfterSeconds,
      });
    }

    let principal: Awaited<
      ReturnType<typeof dependencies.resolveAndAuthorizePrincipal>
    >;
    try {
      principal = await dependencies.resolveAndAuthorizePrincipal(request);
    } catch {
      return fail("dependency_unavailable");
    }
    if (!principal.allowed) {
      return fail(
        principal.reason === "authentication-required"
          ? "authentication_required"
          : principal.reason === "dependency-unavailable"
            ? "dependency_unavailable"
            : "access_denied",
      );
    }
    if (principal.principal === undefined) return fail("access_denied");

    let catalogue: ReleaseCatalogueSnapshot;
    let entitlement: DownloadEntitlementDecision;
    try {
      [catalogue, entitlement] = await Promise.all([
        dependencies.getReleaseCatalogue(),
        dependencies.getEntitlementForCurrentPrincipal(),
      ]);
    } catch {
      return fail("dependency_unavailable");
    }
    const selected = selectPublicReleaseById(catalogue, releaseId);
    if (selected.state === "degraded") return fail("integrity_failure");
    if (selected.state !== "available")
      return fail("release_unavailable", { expireGrantCookie: true });
    if (entitlement.state === "degraded") {
      return fail(
        "dependency_unavailable",
        entitlement.retryAfterSeconds === undefined
          ? {}
          : { retryAfterSeconds: entitlement.retryAfterSeconds },
      );
    }
    if (
      entitlement.state !== "eligible" ||
      !entitlementAllowsRelease(entitlement, selected.manifest)
    ) {
      return fail("access_denied", { expireGrantCookie: true });
    }
    let objectAuthorized: boolean;
    try {
      objectAuthorized = await dependencies.authorizeEntitlementObject(
        principal.principal,
        entitlement,
      );
    } catch {
      return fail("dependency_unavailable");
    }
    if (!objectAuthorized) {
      return fail("access_denied", { expireGrantCookie: true });
    }

    const cookie = readGrantCookie(request.headers);
    if (cookie.state !== "present")
      return fail("grant_invalid", {
        expireGrantCookie: cookie.state === "invalid",
      });
    let grant: Awaited<ReturnType<typeof validateDownloadGrant>>;
    try {
      grant = await validateDownloadGrant(
        dependencies.grantRepository,
        cookie.token,
        principal.scope,
        selected.manifest,
        { method: safeMethod, now: dependencies.now() },
      );
    } catch {
      return fail("dependency_unavailable");
    }
    if (!grant.valid) {
      return fail(
        grant.reason === "expired" ? "grant_expired" : "grant_invalid",
        {
          expireGrantCookie: true,
        },
      );
    }

    const address = {
      objectKey: selected.manifest.artifact.objectKey,
      objectVersionId: selected.manifest.artifact.objectVersionId,
    } as const;
    let stored;
    try {
      stored = await dependencies.artifactAccess.head(address);
    } catch {
      return fail("dependency_unavailable", {
        artifactSha256: selected.manifest.artifact.sha256,
      });
    }
    if (!verifyStoredArtifactMetadata(selected.manifest, stored).valid) {
      return fail("integrity_failure", {
        artifactSha256: selected.manifest.artifact.sha256,
      });
    }

    const etag = releaseArtifactEtag(selected.manifest.artifact.sha256);
    const requestedRange = shouldApplyRequestedRange(
      request.headers.get("if-range"),
      etag,
      stored.lastModified,
    )
      ? request.headers.get("range")
      : null;
    const range = parseSingleByteRange(
      requestedRange,
      selected.manifest.artifact.sizeBytes,
    );
    if (range.state === "invalid" || range.state === "unsatisfiable") {
      try {
        await dependencies.audit({
          requestId,
          outcome: "denied",
          reason: "invalid_request",
          releaseId,
          artifactSha256: selected.manifest.artifact.sha256,
          method: safeMethod,
          rangeRequested,
        });
      } catch {
        return fail("dependency_unavailable", {
          artifactSha256: selected.manifest.artifact.sha256,
        });
      }
      return new Response(null, {
        status: 416,
        headers: buildUnsatisfiableRangeHeaders(
          selected.manifest.artifact.sizeBytes,
        ),
      });
    }

    let reservation: Awaited<
      ReturnType<typeof dependencies.grantRepository.reserveAccess>
    >;
    try {
      reservation = await dependencies.grantRepository.reserveAccess({
        tokenDigest: grant.grant.tokenDigest,
        method: safeMethod,
        requestedBytes:
          safeMethod === "HEAD"
            ? 0n
            : BigInt(
                range.state === "partial"
                  ? range.length
                  : selected.manifest.artifact.sizeBytes,
              ),
        accessedAt: dependencies.now().toISOString(),
      });
    } catch {
      return fail("dependency_unavailable", {
        artifactSha256: selected.manifest.artifact.sha256,
      });
    }
    if (reservation.outcome !== "reserved") {
      return fail(
        reservation.reason === "expired" ? "grant_expired" : "grant_invalid",
        { expireGrantCookie: true },
      );
    }

    const headers = buildArtifactDownloadHeaders(
      selected.manifest.artifact,
      range,
    );
    const status = range.state === "partial" ? 206 : 200;
    if (safeMethod === "HEAD") {
      try {
        await dependencies.audit({
          requestId,
          outcome: "succeeded",
          reason: "allowed",
          releaseId,
          artifactSha256: selected.manifest.artifact.sha256,
          method: safeMethod,
          rangeRequested,
        });
      } catch {
        return fail("dependency_unavailable", {
          artifactSha256: selected.manifest.artifact.sha256,
        });
      }
      return new Response(null, { status, headers });
    }

    const expectedRange =
      range.state === "partial"
        ? { start: range.start, end: range.end }
        : undefined;
    let read;
    try {
      read = await dependencies.artifactAccess.read(address, expectedRange);
    } catch {
      return fail("dependency_unavailable", {
        artifactSha256: selected.manifest.artifact.sha256,
      });
    }
    if (
      !verifyStoredArtifactRead(selected.manifest, read, expectedRange).valid
    ) {
      return fail("integrity_failure", {
        artifactSha256: selected.manifest.artifact.sha256,
      });
    }
    try {
      await dependencies.audit({
        requestId,
        outcome: "succeeded",
        reason: "allowed",
        releaseId,
        artifactSha256: selected.manifest.artifact.sha256,
        method: safeMethod,
        rangeRequested,
      });
    } catch {
      return fail("dependency_unavailable", {
        artifactSha256: selected.manifest.artifact.sha256,
      });
    }
    return new Response(read.body, { status, headers });
  };
}
