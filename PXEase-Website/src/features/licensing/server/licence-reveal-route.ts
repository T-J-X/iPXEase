// cspell:words nosniff

import { enforceLicensingServerOnly } from "./only";
enforceLicensingServerOnly();

import { getSensitiveResponsePolicy } from "@/lib/security/cache-policy";
import { verifyBrowserMutation, verifySameOriginMutationIntent } from "@/lib/security/origin";
import {
  mapSecurityFailure,
  problemActionResult,
  type SecurityFailure,
} from "@/lib/security/safe-problem";

import type { RevealLicenceKeyHttpResponse } from "../public/reveal-licence-key-http-contract";
import { getLicensingHttpRuntime } from "./licensing-http-runtime";
import { getPrincipalLicensingApplication } from "./licensing-runtime";
import { readBoundedUtf8Body } from "./read-bounded-body";

const MAXIMUM_REQUEST_BYTES = 1_024;

export async function handleLicenceRevealRequest(request: Request): Promise<Response> {
  const runtime = getLicensingHttpRuntime();
  const requestId = await runtime.getRequestId();
  const origin = verifyBrowserMutation({
    method: request.method,
    headers: request.headers,
    trustedOrigins: runtime.trustedOrigins,
    csrf: verifySameOriginMutationIntent(request.headers),
    allowHttpLocalhost: runtime.allowHttpLocalhost,
  });
  if (!origin.allowed) {
    return problemResponse(
      origin.reason === "csrf_unverified" ? "invalid_request" : "forbidden",
      requestId,
    );
  }

  if (!(await hasEmptyJsonBody(request))) {
    return problemResponse("invalid_request", requestId);
  }

  const result = await getPrincipalLicensingApplication().revealLicenceKey();
  if (result.state === "revealed") {
    const body: RevealLicenceKeyHttpResponse = {
      state: "revealed",
      requestId: result.requestId,
      licenceId: result.licenceId,
      key: result.key,
      revealedAt: result.revealedAt,
      displayUntil: result.displayUntil,
    };
    return jsonResponse(body, 200, result.responsePolicy.headers);
  }

  return jsonResponse(
    {
      state: result.state,
      requestId: result.requestId,
      problem: result.problem,
    } satisfies RevealLicenceKeyHttpResponse,
    result.problem.status,
    getSensitiveResponsePolicy("licence_secret").headers,
  );
}

async function hasEmptyJsonBody(request: Request): Promise<boolean> {
  const contentLengthHeader = request.headers.get("content-length");
  if (contentLengthHeader !== null) {
    const contentLength = Number(contentLengthHeader);
    if (
      !Number.isInteger(contentLength) ||
      contentLength < 0 ||
      contentLength > MAXIMUM_REQUEST_BYTES
    ) {
      return false;
    }
  }

  let rawBody: string;
  try {
    rawBody = await readBoundedUtf8Body(request.body, MAXIMUM_REQUEST_BYTES);
  } catch {
    return false;
  }
  try {
    const parsed: unknown = JSON.parse(rawBody);
    return (
      typeof parsed === "object" &&
      parsed !== null &&
      !Array.isArray(parsed) &&
      Object.keys(parsed).length === 0
    );
  } catch {
    return false;
  }
}

function problemResponse(
  failure: Extract<SecurityFailure, "invalid_request" | "forbidden">,
  requestId: string,
): Response {
  const result = problemActionResult(mapSecurityFailure(failure, requestId));
  if (result.state === "success") throw new Error("A security problem unexpectedly succeeded");
  return jsonResponse(
    {
      state: result.state,
      requestId: result.requestId,
      problem: result.problem,
    } satisfies RevealLicenceKeyHttpResponse,
    result.problem.status,
    getSensitiveResponsePolicy("licence_secret").headers,
  );
}

function jsonResponse(
  body: RevealLicenceKeyHttpResponse,
  status: number,
  policyHeaders: Readonly<Record<string, string>>,
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...policyHeaders,
      "Content-Type": "application/json; charset=utf-8",
      "X-Content-Type-Options": "nosniff",
    },
  });
}
