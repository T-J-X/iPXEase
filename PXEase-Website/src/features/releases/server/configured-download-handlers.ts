import "server-only";

import { resolveCurrentAuthPrincipal } from "@/features/auth/public/principal";
import { createRequestId } from "@/lib/observability/request-id";
import { createAuditContext, type AuditReason } from "@/lib/security/audit";
import {
  authorizePermission,
  requireAuthorization,
  type AuthorizationPrincipal,
} from "@/lib/security/authorize";
import {
  evaluateSensitiveRequest,
  PRIVATE_NO_STORE_HEADERS,
} from "@/lib/security/cache-policy";
import {
  verifyBrowserMutation,
  verifySameOriginMutationIntent,
} from "@/lib/security/origin";
import {
  asOpaqueRateLimitSubject,
  consumeRateLimit,
} from "@/lib/security/rate-limit";
import { mapSecurityFailure } from "@/lib/security/safe-problem";

import { issueAccountDownloadGrant } from "../application/account-download-service";
import {
  createArtifactDownloadHandler,
  type ArtifactDownloadFailure,
} from "../http/artifact-download-handler";
import {
  createDownloadIssuanceHandler,
  type DownloadIssuanceFailure,
} from "../http/download-issuance-handler";
import { getCurrentDownloadEntitlementDecision } from "../integrations/licensing-entitlement";
import { authorizePrincipalForDownloadEntitlement } from "../integrations/security-authorization";
import { getReleaseRuntime, type ReleaseRuntime } from "./release-runtime";
import { getVerifiedReleaseCatalogue } from "./verified-release-catalogue";

function securityHeaders(retryAfterSeconds?: number): Headers {
  const result = new Headers(PRIVATE_NO_STORE_HEADERS);
  result.set("Content-Type", "application/problem+json; charset=utf-8");
  result.set("Cross-Origin-Resource-Policy", "same-origin");
  result.set("Referrer-Policy", "no-referrer");
  result.set("X-Content-Type-Options", "nosniff");
  if (retryAfterSeconds !== undefined)
    result.set("Retry-After", String(Math.ceil(retryAfterSeconds)));
  return result;
}

function artifactFailurePolicy(failure: ArtifactDownloadFailure) {
  if (failure === "invalid_request") return "invalid_request" as const;
  if (failure === "authentication_required") return "unauthenticated" as const;
  if (failure === "rate_limited") return "rate_limited" as const;
  if (failure === "dependency_unavailable" || failure === "integrity_failure") {
    return "dependency_unavailable" as const;
  }
  return "object_not_found_or_forbidden" as const;
}

function artifactFailureResponse(
  input: Readonly<{
    failure: ArtifactDownloadFailure;
    requestId: string;
    method: "GET" | "HEAD";
    retryAfterSeconds?: number;
  }>,
): Response {
  const problem = mapSecurityFailure(
    artifactFailurePolicy(input.failure),
    input.requestId,
    input.retryAfterSeconds === undefined
      ? {}
      : { retryAfterSeconds: input.retryAfterSeconds },
  );
  return new Response(
    input.method === "HEAD" ? null : JSON.stringify(problem),
    {
      status: problem.status,
      headers: securityHeaders(problem.retryAfterSeconds),
    },
  );
}

function issuanceFailurePolicy(failure: DownloadIssuanceFailure) {
  if (failure === "invalid_request") return "invalid_request" as const;
  if (failure === "authentication_required") return "unauthenticated" as const;
  if (failure === "rate_limited") return "rate_limited" as const;
  if (failure === "dependency_unavailable")
    return "dependency_unavailable" as const;
  return "forbidden" as const;
}

function issuanceFailureResponse(
  input: Readonly<{
    failure: DownloadIssuanceFailure;
    requestId: string;
    retryAfterSeconds?: number;
  }>,
): Response {
  const problem = mapSecurityFailure(
    issuanceFailurePolicy(input.failure),
    input.requestId,
    input.retryAfterSeconds === undefined
      ? {}
      : { retryAfterSeconds: input.retryAfterSeconds },
  );
  return new Response(JSON.stringify(problem), {
    status: problem.status,
    headers: securityHeaders(problem.retryAfterSeconds),
  });
}

function transferAuditReason(
  reason: ArtifactDownloadFailure | "allowed",
): AuditReason {
  if (reason === "allowed") return "allowed";
  if (reason === "authentication_required") return "authentication_required";
  if (reason === "rate_limited") return "rate_limited";
  if (reason === "grant_invalid" || reason === "grant_expired")
    return "signature_invalid";
  if (reason === "dependency_unavailable" || reason === "integrity_failure")
    return "dependency_failure";
  if (reason === "access_denied" || reason === "release_unavailable")
    return "object_denied";
  return "internal_failure";
}

function issuanceAuditReason(
  reason: DownloadIssuanceFailure | "allowed" | "not_issued",
): AuditReason {
  if (reason === "allowed") return "allowed";
  if (reason === "authentication_required") return "authentication_required";
  if (reason === "origin_denied") return "origin_denied";
  if (reason === "rate_limited") return "rate_limited";
  if (reason === "dependency_unavailable") return "dependency_failure";
  if (reason === "not_issued") return "object_denied";
  return "internal_failure";
}

function networkKey(runtime: ReleaseRuntime, request: Request) {
  return asOpaqueRateLimitSubject(
    runtime.pseudonymizeRateLimitSubject(
      "network",
      runtime.readNetworkIdentifier(request.headers),
    ),
  );
}

interface DownloadAuditActor {
  readonly actorId: string;
  readonly organisationId?: string;
  readonly authenticationMethod: "session" | "native_oauth";
}

function toDownloadAuditActor(
  principal: AuthorizationPrincipal,
): DownloadAuditActor {
  return Object.freeze({
    actorId: principal.subjectId,
    ...(principal.organisationId === undefined
      ? {}
      : { organisationId: principal.organisationId }),
    authenticationMethod:
      principal.kind === "browser_session" ? "session" : "native_oauth",
  });
}

async function unavailableResponse(request: Request): Promise<Response> {
  const method = request.method.toUpperCase();
  const problem = mapSecurityFailure(
    "dependency_unavailable",
    createRequestId(),
  );
  return new Response(method === "HEAD" ? null : JSON.stringify(problem), {
    status: problem.status,
    headers: securityHeaders(),
  });
}

async function handleConfiguredArtifactDownloadUnsafe(
  request: Request,
  releaseId: string,
): Promise<Response> {
  const runtime = await getReleaseRuntime();
  if (runtime === null) return unavailableResponse(request);

  let auditActor: DownloadAuditActor | undefined;
  const requestNetworkKey = networkKey(runtime, request);
  const handler = createArtifactDownloadHandler<AuthorizationPrincipal>({
    grantRepository: runtime.grantRepository,
    artifactAccess: runtime.artifactAccess,
    resolveRequestId: () => createRequestId(),
    evaluateSensitiveRequest: (candidate) =>
      evaluateSensitiveRequest(candidate.headers).allowed
        ? "allowed"
        : "prefetch_denied",
    consumeTransferRateLimit: async ({
      request: candidate,
      releaseId: resource,
    }) => {
      const decision = await consumeRateLimit(
        runtime.rateLimitStore,
        "download.artifact_transfer",
        {
          network: networkKey(runtime, candidate),
          resource: asOpaqueRateLimitSubject(
            runtime.pseudonymizeRateLimitSubject("resource", resource),
          ),
        },
      );
      return decision.allowed
        ? Object.freeze({ allowed: true })
        : Object.freeze({
            allowed: false,
            retryAfterSeconds: decision.retryAfterSeconds,
          });
    },
    resolveAndAuthorizePrincipal: async () => {
      const resolved = await resolveCurrentAuthPrincipal();
      if (resolved.state !== "authenticated") {
        return Object.freeze({
          allowed: false,
          reason:
            resolved.state === "degraded"
              ? "dependency-unavailable"
              : "authentication-required",
        });
      }
      try {
        requireAuthorization(
          authorizePermission(resolved.principal, "downloads:read"),
        );
      } catch {
        return Object.freeze({ allowed: false, reason: "access-denied" });
      }
      auditActor = toDownloadAuditActor(resolved.principal);
      return Object.freeze({
        allowed: true,
        principal: resolved.principal,
        scope: Object.freeze({
          subjectId: resolved.principal.subjectId,
          sessionId: resolved.principal.sessionId,
          ...(resolved.principal.organisationId === undefined
            ? {}
            : { organisationId: resolved.principal.organisationId }),
        }),
      });
    },
    authorizeEntitlementObject: async (resolvedPrincipal, entitlement) =>
      authorizePrincipalForDownloadEntitlement(
        resolvedPrincipal,
        entitlement,
      ) !== null,
    getEntitlementForCurrentPrincipal: getCurrentDownloadEntitlementDecision,
    getReleaseCatalogue: () => getVerifiedReleaseCatalogue(runtime),
    toFailureResponse: artifactFailureResponse,
    audit: async (input) => {
      await runtime.auditSink.emit(
        createAuditContext({
          eventId: runtime.generateAuditEventId(),
          requestId: input.requestId,
          event: "download.transfer",
          outcome: input.outcome,
          reason: transferAuditReason(input.reason),
          ...(auditActor === undefined ? {} : { actorId: auditActor.actorId }),
          ...(auditActor?.organisationId === undefined
            ? {}
            : { organisationId: auditActor.organisationId }),
          targetType: "artifact",
          targetId: input.releaseId,
          networkKey: requestNetworkKey,
          ...(auditActor === undefined
            ? {}
            : {
                authenticationMethod: auditActor.authenticationMethod,
              }),
          occurredAt: runtime.now(),
        }),
      );
    },
    now: () => runtime.now(),
  });
  return handler(request, releaseId);
}

export async function handleConfiguredArtifactDownload(
  request: Request,
  releaseId: string,
): Promise<Response> {
  try {
    return await handleConfiguredArtifactDownloadUnsafe(request, releaseId);
  } catch {
    return unavailableResponse(request);
  }
}

async function handleConfiguredDownloadIssuanceUnsafe(
  request: Request,
): Promise<Response> {
  const runtime = await getReleaseRuntime();
  if (runtime === null) return unavailableResponse(request);

  let auditActor: DownloadAuditActor | undefined;
  const requestNetworkKey = networkKey(runtime, request);
  const handler = createDownloadIssuanceHandler<AuthorizationPrincipal>({
    resolveRequestId: () => createRequestId(),
    evaluateSensitiveRequest: (candidate) =>
      evaluateSensitiveRequest(candidate.headers).allowed
        ? "allowed"
        : "prefetch_denied",
    verifyMutationOrigin: (candidate) =>
      verifyBrowserMutation({
        method: candidate.method,
        headers: candidate.headers,
        trustedOrigins: runtime.trustedOrigins,
        csrf: verifySameOriginMutationIntent(candidate.headers),
        ...(runtime.allowHttpLocalhost === undefined
          ? {}
          : { allowHttpLocalhost: runtime.allowHttpLocalhost }),
      }).allowed,
    resolveCurrentPrincipal: async () => {
      const resolved = await resolveCurrentAuthPrincipal();
      if (resolved.state === "authenticated") {
        auditActor = toDownloadAuditActor(resolved.principal);
        return Object.freeze({
          state: "authenticated",
          principal: resolved.principal,
        });
      }
      return Object.freeze({
        state:
          resolved.state === "degraded"
            ? "degraded"
            : resolved.state === "expired"
              ? "expired"
              : "anonymous",
      });
    },
    consumeIssuanceRateLimit: async ({
      principal: resolvedPrincipal,
      releaseId,
    }) => {
      const decision = await consumeRateLimit(
        runtime.rateLimitStore,
        "download.issue",
        {
          principal: asOpaqueRateLimitSubject(
            runtime.pseudonymizeRateLimitSubject(
              "principal",
              resolvedPrincipal.subjectId,
            ),
          ),
          resource: asOpaqueRateLimitSubject(
            runtime.pseudonymizeRateLimitSubject("resource", releaseId),
          ),
        },
      );
      return decision.allowed
        ? Object.freeze({ allowed: true })
        : Object.freeze({
            allowed: false,
            retryAfterSeconds: decision.retryAfterSeconds,
          });
    },
    issue: async (resolvedPrincipal, input) =>
      issueAccountDownloadGrant(resolvedPrincipal, input, {
        authorizePrincipalForEntitlement:
          authorizePrincipalForDownloadEntitlement,
        grantRepository: runtime.grantRepository,
        getEntitlementForCurrentPrincipal:
          getCurrentDownloadEntitlementDecision,
        getReleaseCatalogue: () => getVerifiedReleaseCatalogue(runtime),
        now: () => runtime.now(),
      }),
    toFailureResponse: issuanceFailureResponse,
    audit: async (input) => {
      await runtime.auditSink.emit(
        createAuditContext({
          eventId: runtime.generateAuditEventId(),
          requestId: input.requestId,
          event: "download.issue",
          outcome: input.outcome,
          reason: issuanceAuditReason(input.reason),
          ...(auditActor === undefined ? {} : { actorId: auditActor.actorId }),
          ...(auditActor?.organisationId === undefined
            ? {}
            : { organisationId: auditActor.organisationId }),
          targetType: "release",
          ...(input.releaseId === undefined
            ? {}
            : { targetId: input.releaseId }),
          networkKey: requestNetworkKey,
          ...(auditActor === undefined
            ? {}
            : {
                authenticationMethod: auditActor.authenticationMethod,
              }),
          occurredAt: runtime.now(),
        }),
      );
    },
    now: () => runtime.now(),
  });
  return handler(request);
}

export async function handleConfiguredDownloadIssuance(
  request: Request,
): Promise<Response> {
  try {
    return await handleConfiguredDownloadIssuanceUnsafe(request);
  } catch {
    return unavailableResponse(request);
  }
}
