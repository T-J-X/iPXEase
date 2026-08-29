import {
  createRequestId,
  requestIdResponseHeaders,
} from "@/lib/observability/request-id";

export const dynamic = "force-dynamic";
export const revalidate = 0;

function livenessResponse(body: boolean): Response {
  const requestId = createRequestId();
  const headers = requestIdResponseHeaders(requestId);
  headers.set("cache-control", "no-store, max-age=0");

  return body
    ? Response.json({ status: "alive", requestId }, { status: 200, headers })
    : new Response(null, { status: 200, headers });
}

export function GET(): Response {
  return livenessResponse(true);
}

export function HEAD(): Response {
  return livenessResponse(false);
}
