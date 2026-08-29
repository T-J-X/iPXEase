import {
  AUTH_RESPONSE_NO_STORE_POLICY,
  evaluateSensitiveRequest,
} from "@/lib/security/cache-policy";
import { createRequestId } from "@/lib/observability/request-id";
import { mapSecurityFailure, problemActionResult } from "@/lib/security/safe-problem";

import { getBetterAuthHttpRuntime } from "@/features/auth/server/better-auth-http-provider";
import { reviewAuthSetCookies } from "@/features/auth/server/cookie-policy";
import { authorizeBetterAuthHttpRequest } from "@/features/auth/server/route-policy";

export const dynamic = "force-dynamic";

const SAFE_HEADERS = Object.freeze({
  ...AUTH_RESPONSE_NO_STORE_POLICY.headers,
  "Referrer-Policy": "no-referrer",
  "X-Content-Type-Options": "nosniff",
});

function safeProblemResponse(
  failure: "forbidden" | "dependency_unavailable" | "internal",
  statusOverride?: number,
): Response {
  const problem = mapSecurityFailure(failure, createRequestId());
  const result = problemActionResult(problem);
  return Response.json(result, {
    status: statusOverride ?? problem.status,
    headers: SAFE_HEADERS,
  });
}

async function dispatch(request: Request): Promise<Response> {
  const sensitiveRequest = evaluateSensitiveRequest(request.headers);
  if (!sensitiveRequest.allowed) return safeProblemResponse("forbidden");

  let pathname: string;
  try {
    pathname = new URL(request.url).pathname;
  } catch {
    return safeProblemResponse("forbidden", 404);
  }
  const decision = authorizeBetterAuthHttpRequest(request.method, pathname);
  if (!decision.allowed) return safeProblemResponse("forbidden", 404);

  try {
    const runtime = await getBetterAuthHttpRuntime();
    if (runtime === null) return safeProblemResponse("dependency_unavailable");
    const authorization = await runtime.authorize(request, decision.endpoint);
    if (!authorization.allowed) {
      return Response.json(authorization.result, {
        status: authorization.result.problem.status,
        headers: SAFE_HEADERS,
      });
    }

    const response = await runtime.handle(request);
    const setCookies = response.headers.getSetCookie();
    reviewAuthSetCookies(setCookies);
    const headers = new Headers(response.headers);
    headers.delete("set-cookie");
    for (const setCookie of setCookies) headers.append("set-cookie", setCookie);
    for (const [name, value] of Object.entries(SAFE_HEADERS)) headers.set(name, value);
    return new Response(response.body, {
      status: response.status,
      statusText: response.statusText,
      headers,
    });
  } catch {
    return safeProblemResponse("internal");
  }
}

export const GET = dispatch;
export const POST = dispatch;
