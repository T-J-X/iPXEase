"use server";

import "server-only";

import { cookies, headers } from "next/headers";

import { resolveCurrentAuthPrincipal } from "@/features/auth/public/principal";
import { createRequestId } from "@/lib/observability/request-id";
import { createAuditContext } from "@/lib/security/audit";
import { evaluateSensitiveRequest } from "@/lib/security/cache-policy";
import { verifyBrowserMutation } from "@/lib/security/origin";
import {
  asOpaqueRateLimitSubject,
  consumeRateLimit,
} from "@/lib/security/rate-limit";

import {
  issueAccountDownloadGrant,
  queryAccountDownload,
  type DownloadEntitlementDecision,
} from "../application/account-download-service";
import { DOWNLOAD_GRANT_COOKIE_NAME } from "../authorization/download-grants";
import { getCurrentDownloadEntitlementDecision } from "../integrations/licensing-entitlement";
import { authorizePrincipalForDownloadEntitlement } from "../integrations/security-authorization";
import {
  getReleaseRuntime,
  type ReleaseRuntime,
} from "../server/release-runtime";
import { getVerifiedReleaseCatalogue } from "../server/verified-release-catalogue";
import type {
  AccountDownloadDTO,
  CurrentAccountDownloadInput,
  IssueAccountDownloadInput,
  IssueAccountDownloadResult,
} from "./account-downloads";

const RELEASE_ID_PATTERN = /^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$/u;
const MACOS_VERSION_PATTERN = /^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$/u;

function degraded(
  retryAfterSeconds?: number,
): Extract<AccountDownloadDTO, { state: "degraded" }> {
  return Object.freeze({
    state: "degraded",
    ...(retryAfterSeconds === undefined ? {} : { retryAfterSeconds }),
    canRequestDownload: false,
  });
}

function isRecord(input: unknown): input is Record<string, unknown> {
  return typeof input === "object" && input !== null && !Array.isArray(input);
}

function validInput(
  input: unknown,
  allowReleaseId = false,
): input is CurrentAccountDownloadInput {
  if (!isRecord(input)) return false;
  const allowedKeys = allowReleaseId ? ["releaseId", "target"] : ["target"];
  if (!Object.keys(input).every((key) => allowedKeys.includes(key)))
    return false;
  const target = input.target;
  if (target === undefined) return true;
  if (
    !isRecord(target) ||
    !Object.keys(target).every(
      (key) => key === "architecture" || key === "macOSVersion",
    )
  ) {
    return false;
  }
  return (
    (target.architecture === "arm64" || target.architecture === "x86_64") &&
    typeof target.macOSVersion === "string" &&
    MACOS_VERSION_PATTERN.test(target.macOSVersion)
  );
}

function principalFailure(
  state: "anonymous" | "expired" | "verification_required" | "degraded",
): Exclude<AccountDownloadDTO, { state: "available" }> {
  if (state === "degraded") return degraded();
  return Object.freeze({
    state: "ineligible",
    reason:
      state === "verification_required"
        ? "access-denied"
        : "authentication-required",
    canRequestDownload: false,
  });
}

function serviceDependencies(
  runtime: ReleaseRuntime,
  entitlement: DownloadEntitlementDecision,
) {
  return Object.freeze({
    authorizePrincipalForEntitlement: authorizePrincipalForDownloadEntitlement,
    grantRepository: runtime.grantRepository,
    getEntitlementForCurrentPrincipal: async () => entitlement,
    getReleaseCatalogue: () => getVerifiedReleaseCatalogue(runtime),
    now: () => runtime.now(),
  });
}

/**
 * Configured principal-scoped query for W14. It accepts compatibility only;
 * principal, owner, entitlement and catalogue authority are always server-side.
 */
export async function getCurrentAccountDownload(
  input: CurrentAccountDownloadInput = {},
): Promise<AccountDownloadDTO> {
  if (!validInput(input)) return degraded();

  try {
    const resolved = await resolveCurrentAuthPrincipal();
    if (resolved.state !== "authenticated")
      return principalFailure(resolved.state);

    const [runtime, entitlement] = await Promise.all([
      getReleaseRuntime(),
      getCurrentDownloadEntitlementDecision(),
    ]);
    if (runtime === null) return degraded();
    return queryAccountDownload(
      resolved.principal,
      input,
      serviceDependencies(runtime, entitlement),
    );
  } catch {
    return degraded();
  }
}

function auditReason(result: IssueAccountDownloadResult) {
  if (result.state === "issued") {
    return Object.freeze({
      outcome: "succeeded" as const,
      reason: "allowed" as const,
    });
  }
  if (result.state === "degraded") {
    return Object.freeze({
      outcome: "failed" as const,
      reason: "dependency_failure" as const,
    });
  }
  if (
    result.state === "ineligible" &&
    result.reason === "authentication-required"
  ) {
    return Object.freeze({
      outcome: "denied" as const,
      reason: "authentication_required" as const,
    });
  }
  return Object.freeze({
    outcome: "denied" as const,
    reason: "object_denied" as const,
  });
}

async function emitIssuanceAudit(
  runtime: ReleaseRuntime,
  requestHeaders: Headers,
  requestId: string,
  principal: Readonly<{
    kind: "browser_session" | "native_oauth";
    subjectId: string;
    organisationId?: string;
  }>,
  releaseId: string,
  result: IssueAccountDownloadResult,
): Promise<boolean> {
  try {
    const decision = auditReason(result);
    const networkKey = asOpaqueRateLimitSubject(
      runtime.pseudonymizeRateLimitSubject(
        "network",
        runtime.readNetworkIdentifier(requestHeaders),
      ),
    );
    await runtime.auditSink.emit(
      createAuditContext({
        eventId: runtime.generateAuditEventId(),
        requestId,
        event: "download.issue",
        outcome: decision.outcome,
        reason: decision.reason,
        actorId: principal.subjectId,
        ...(principal.organisationId === undefined
          ? {}
          : { organisationId: principal.organisationId }),
        targetType: "release",
        targetId: releaseId,
        networkKey,
        authenticationMethod:
          principal.kind === "browser_session" ? "session" : "native_oauth",
        occurredAt: runtime.now(),
      }),
    );
    return true;
  } catch {
    return false;
  }
}

/**
 * Configured issuance boundary. Invoke it from a Next Server Action. The only
 * navigation returned is same-origin; the raw grant is written to an HttpOnly
 * `__Host-` cookie and never enters action data, RSC props, logs or URLs.
 */
export async function issueAccountDownload(
  input: IssueAccountDownloadInput,
): Promise<IssueAccountDownloadResult> {
  if (
    !validInput(input, true) ||
    typeof input.releaseId !== "string" ||
    !RELEASE_ID_PATTERN.test(input.releaseId)
  ) {
    return degraded();
  }

  const requestId = createRequestId();
  try {
    const resolved = await resolveCurrentAuthPrincipal();
    if (resolved.state !== "authenticated")
      return principalFailure(resolved.state);

    const [runtime, entitlement, requestHeaders] = await Promise.all([
      getReleaseRuntime(),
      getCurrentDownloadEntitlementDecision(),
      headers(),
    ]);
    if (runtime === null) return degraded();
    const mutableHeaders = new Headers(requestHeaders);

    if (!evaluateSensitiveRequest(mutableHeaders).allowed) {
      const result = Object.freeze({
        state: "ineligible" as const,
        reason: "access-denied" as const,
        canRequestDownload: false as const,
      });
      await emitIssuanceAudit(
        runtime,
        mutableHeaders,
        requestId,
        resolved.principal,
        input.releaseId,
        result,
      );
      return result;
    }
    const origin = verifyBrowserMutation({
      method: "POST",
      headers: mutableHeaders,
      trustedOrigins: runtime.trustedOrigins,
      csrf: { mechanism: "next_server_action", verified: true },
      ...(runtime.allowHttpLocalhost === undefined
        ? {}
        : { allowHttpLocalhost: runtime.allowHttpLocalhost }),
    });
    if (!origin.allowed) {
      const result = Object.freeze({
        state: "ineligible" as const,
        reason: "access-denied" as const,
        canRequestDownload: false as const,
      });
      await emitIssuanceAudit(
        runtime,
        mutableHeaders,
        requestId,
        resolved.principal,
        input.releaseId,
        result,
      );
      return result;
    }

    const rateLimit = await consumeRateLimit(
      runtime.rateLimitStore,
      "download.issue",
      {
        principal: asOpaqueRateLimitSubject(
          runtime.pseudonymizeRateLimitSubject(
            "principal",
            resolved.principal.subjectId,
          ),
        ),
        resource: asOpaqueRateLimitSubject(
          runtime.pseudonymizeRateLimitSubject("resource", input.releaseId),
        ),
      },
    );
    if (!rateLimit.allowed) {
      const result = degraded(rateLimit.retryAfterSeconds);
      await emitIssuanceAudit(
        runtime,
        mutableHeaders,
        requestId,
        resolved.principal,
        input.releaseId,
        result,
      );
      return result;
    }

    const issued = await issueAccountDownloadGrant(
      resolved.principal,
      input,
      serviceDependencies(runtime, entitlement),
    );
    if (
      !(await emitIssuanceAudit(
        runtime,
        mutableHeaders,
        requestId,
        resolved.principal,
        input.releaseId,
        issued.result,
      ))
    ) {
      return degraded();
    }
    if (issued.result.state !== "issued" || issued.grant === undefined)
      return issued.result;

    const cookieStore = await cookies();
    cookieStore.set(DOWNLOAD_GRANT_COOKIE_NAME, issued.grant.token, {
      expires: new Date(issued.grant.expiresAt),
      httpOnly: true,
      path: "/",
      sameSite: "strict",
      secure: true,
    });
    return issued.result;
  } catch {
    return degraded();
  }
}

export type {
  AccountDownloadDTO,
  CurrentAccountDownloadInput,
  IssueAccountDownloadInput,
  IssueAccountDownloadResult,
} from "./account-downloads";
