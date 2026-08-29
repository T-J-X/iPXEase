import "server-only";

import { Buffer } from "node:buffer";

import type { IssuedAccountDownload } from "../application/account-download-service";
import { serializeDownloadGrantCookie } from "../authorization/download-grants";
import type { CurrentAccountDownloadInput } from "../public/account-downloads";

const MAX_ISSUANCE_BODY_BYTES = 1_024;
const RELEASE_ID_PATTERN = /^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$/u;
const MACOS_VERSION_PATTERN = /^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$/u;

export interface DownloadIssuanceInput extends CurrentAccountDownloadInput {
  readonly releaseId: string;
}

export type DownloadIssuanceFailure =
  | "invalid_request"
  | "origin_denied"
  | "authentication_required"
  | "rate_limited"
  | "dependency_unavailable";

export interface DownloadIssuanceHandlerDependencies<Principal> {
  resolveRequestId(request: Request): string;
  evaluateSensitiveRequest(request: Request): "allowed" | "prefetch_denied";
  verifyMutationOrigin(request: Request): boolean;
  resolveCurrentPrincipal(
    request: Request,
  ): Promise<
    | Readonly<{ state: "authenticated"; principal: Principal }>
    | Readonly<{ state: "anonymous" | "expired" | "degraded" }>
  >;
  consumeIssuanceRateLimit(
    input: Readonly<{
      request: Request;
      principal: Principal;
      releaseId: string;
    }>,
  ): Promise<
    | Readonly<{ allowed: true }>
    | Readonly<{ allowed: false; retryAfterSeconds: number }>
  >;
  issue(
    principal: Principal,
    input: DownloadIssuanceInput,
  ): Promise<IssuedAccountDownload>;
  toFailureResponse(
    input: Readonly<{
      failure: DownloadIssuanceFailure;
      requestId: string;
      retryAfterSeconds?: number;
    }>,
  ): Response;
  audit(
    input: Readonly<{
      requestId: string;
      outcome: "succeeded" | "denied" | "failed";
      reason: DownloadIssuanceFailure | "allowed" | "not_issued";
      releaseId?: string;
    }>,
  ): Promise<void>;
  now(): Date;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function parseInput(value: unknown): DownloadIssuanceInput | null {
  if (!isRecord(value)) return null;
  const record = value;
  if (
    !Object.keys(record).every((key) => key === "releaseId" || key === "target")
  )
    return null;
  if (
    typeof record.releaseId !== "string" ||
    !RELEASE_ID_PATTERN.test(record.releaseId)
  )
    return null;
  if (record.target === undefined)
    return Object.freeze({ releaseId: record.releaseId });
  if (!isRecord(record.target)) return null;
  const target = record.target;
  if (
    !Object.keys(target).every(
      (key) => key === "architecture" || key === "macOSVersion",
    )
  )
    return null;
  if (
    (target.architecture !== "arm64" && target.architecture !== "x86_64") ||
    typeof target.macOSVersion !== "string" ||
    !MACOS_VERSION_PATTERN.test(target.macOSVersion)
  ) {
    return null;
  }
  return Object.freeze({
    releaseId: record.releaseId,
    target: Object.freeze({
      architecture: target.architecture,
      macOSVersion: target.macOSVersion,
    }),
  });
}

function responseStatus(result: IssuedAccountDownload["result"]): number {
  if (result.state === "issued") return 201;
  if (result.state === "ineligible")
    return result.reason === "authentication-required" ? 401 : 403;
  if (result.state === "recalled") return 410;
  if (result.state === "paused" || result.state === "no-compatible") return 409;
  return 503;
}

function assertSafeIssuedNavigation(issued: IssuedAccountDownload): void {
  if (issued.result.state !== "issued" || issued.grant === undefined) return;
  if (
    issued.result.href !== issued.grant.href ||
    !/^\/api\/releases\/artifacts\/[A-Za-z0-9._:-]+$/u.test(
      issued.result.href,
    ) ||
    issued.result.href.includes("?") ||
    issued.result.href.includes("#")
  ) {
    throw new Error(
      "Issued download navigation is not a safe same-origin path",
    );
  }
  const serialized = JSON.stringify(issued.result);
  if (serialized.includes(issued.grant.token)) {
    throw new Error("Download grant escaped into the response payload");
  }
}

/** Cookie mutation endpoint; W07's exact origin/CSRF and atomic limits are supplied by the route adapter. */
export function createDownloadIssuanceHandler<Principal>(
  dependencies: DownloadIssuanceHandlerDependencies<Principal>,
): (request: Request) => Promise<Response> {
  return async (request) => {
    const requestId = dependencies.resolveRequestId(request);
    const fail = async (
      failure: DownloadIssuanceFailure,
      options: Readonly<{
        releaseId?: string;
        retryAfterSeconds?: number;
      }> = {},
    ): Promise<Response> => {
      try {
        await dependencies.audit({
          requestId,
          outcome: failure === "dependency_unavailable" ? "failed" : "denied",
          reason: failure,
          ...(options.releaseId === undefined
            ? {}
            : { releaseId: options.releaseId }),
        });
      } catch {
        // Preserve a controlled no-store failure if supplemental audit delivery is unavailable.
      }
      return dependencies.toFailureResponse({
        failure,
        requestId,
        ...(options.retryAfterSeconds === undefined
          ? {}
          : { retryAfterSeconds: options.retryAfterSeconds }),
      });
    };

    if (request.method.toUpperCase() !== "POST") {
      return new Response(null, {
        status: 405,
        headers: { Allow: "POST", "Cache-Control": "private, no-store" },
      });
    }
    let url: URL;
    try {
      url = new URL(request.url);
    } catch {
      return fail("invalid_request");
    }
    if (url.username !== "" || url.password !== "" || url.search !== "")
      return fail("invalid_request");
    try {
      if (dependencies.evaluateSensitiveRequest(request) !== "allowed")
        return fail("invalid_request");
      if (!dependencies.verifyMutationOrigin(request))
        return fail("origin_denied");
    } catch {
      return fail("dependency_unavailable");
    }
    if (
      request.headers
        .get("content-type")
        ?.split(";", 1)[0]
        ?.trim()
        .toLowerCase() !== "application/json"
    ) {
      return fail("invalid_request");
    }
    const contentLength = Number(request.headers.get("content-length"));
    if (
      Number.isFinite(contentLength) &&
      contentLength > MAX_ISSUANCE_BODY_BYTES
    )
      return fail("invalid_request");

    let rawBody: string;
    try {
      rawBody = await request.text();
    } catch {
      return fail("invalid_request");
    }
    if (Buffer.byteLength(rawBody, "utf8") > MAX_ISSUANCE_BODY_BYTES)
      return fail("invalid_request");
    let parsed: unknown;
    try {
      parsed = JSON.parse(rawBody) as unknown;
    } catch {
      return fail("invalid_request");
    }
    const input = parseInput(parsed);
    if (input === null) return fail("invalid_request");

    let principal: Awaited<
      ReturnType<typeof dependencies.resolveCurrentPrincipal>
    >;
    try {
      principal = await dependencies.resolveCurrentPrincipal(request);
    } catch {
      return fail("dependency_unavailable", { releaseId: input.releaseId });
    }
    if (principal.state !== "authenticated") {
      return fail(
        principal.state === "degraded"
          ? "dependency_unavailable"
          : "authentication_required",
        { releaseId: input.releaseId },
      );
    }
    let rateLimit: Awaited<
      ReturnType<typeof dependencies.consumeIssuanceRateLimit>
    >;
    try {
      rateLimit = await dependencies.consumeIssuanceRateLimit({
        request,
        principal: principal.principal,
        releaseId: input.releaseId,
      });
    } catch {
      return fail("dependency_unavailable", { releaseId: input.releaseId });
    }
    if (!rateLimit.allowed) {
      return fail("rate_limited", {
        releaseId: input.releaseId,
        retryAfterSeconds: rateLimit.retryAfterSeconds,
      });
    }

    let issued: IssuedAccountDownload;
    try {
      issued = await dependencies.issue(principal.principal, input);
      assertSafeIssuedNavigation(issued);
    } catch {
      return fail("dependency_unavailable", { releaseId: input.releaseId });
    }
    const headers = new Headers({
      "Cache-Control": "private, no-store, max-age=0, must-revalidate",
      "CDN-Cache-Control": "no-store",
      "Content-Type": "application/json; charset=utf-8",
      Expires: "0",
      Pragma: "no-cache",
      "Referrer-Policy": "no-referrer",
      Vary: "Cookie, Authorization",
      "Vercel-CDN-Cache-Control": "no-store",
      "X-Content-Type-Options": "nosniff",
      "X-Robots-Tag": "noindex, nofollow, noarchive, nosnippet",
    });
    if (issued.result.state === "issued" && issued.grant !== undefined) {
      headers.append(
        "Set-Cookie",
        serializeDownloadGrantCookie(issued.grant, dependencies.now()),
      );
    }
    if (
      issued.result.state === "degraded" &&
      issued.result.retryAfterSeconds !== undefined
    ) {
      headers.set(
        "Retry-After",
        String(Math.ceil(issued.result.retryAfterSeconds)),
      );
    }
    try {
      await dependencies.audit({
        requestId,
        outcome:
          issued.result.state === "issued"
            ? "succeeded"
            : issued.result.state === "degraded"
              ? "failed"
              : "denied",
        reason: issued.result.state === "issued" ? "allowed" : "not_issued",
        releaseId: input.releaseId,
      });
    } catch {
      return fail("dependency_unavailable", { releaseId: input.releaseId });
    }
    return new Response(JSON.stringify(issued.result), {
      status: responseStatus(issued.result),
      headers,
    });
  };
}
