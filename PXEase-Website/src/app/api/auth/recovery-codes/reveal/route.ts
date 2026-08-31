import { evaluateSensitiveRequest, PRIVATE_NO_STORE_HEADERS } from "@/lib/security/cache-policy";
import { createRequestId } from "@/lib/observability/request-id";
import { mapSecurityFailure, problemActionResult } from "@/lib/security/safe-problem";

import { getAuthApplication } from "@/features/auth/server/application-provider";

export const dynamic = "force-dynamic";

const RESPONSE_HEADERS = Object.freeze({
  ...PRIVATE_NO_STORE_HEADERS,
  "Content-Type": "application/json; charset=utf-8",
  "Referrer-Policy": "no-referrer",
  "X-Content-Type-Options": "nosniff",
});

export async function POST(request: Request): Promise<Response> {
  const sensitiveRequest = evaluateSensitiveRequest(request.headers);
  if (!sensitiveRequest.allowed) {
    const problem = mapSecurityFailure("forbidden", createRequestId());
    const result = problemActionResult(problem);
    return Response.json(result, {
      status: problem.status,
      headers: RESPONSE_HEADERS,
    });
  }

  try {
    const result = await (await getAuthApplication()).revealRecoveryCodes(request);
    const status =
      result.state === "revealed" || result.state === "status" ? 200 : result.problem.status;
    return Response.json(result, { status, headers: RESPONSE_HEADERS });
  } catch {
    const problem = mapSecurityFailure("dependency_unavailable", createRequestId());
    return Response.json(problemActionResult(problem), {
      status: problem.status,
      headers: RESPONSE_HEADERS,
    });
  }
}

export function GET(): Response {
  return new Response(null, {
    status: 405,
    headers: { ...RESPONSE_HEADERS, Allow: "POST" },
  });
}
