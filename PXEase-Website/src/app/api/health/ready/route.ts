import { runReadinessChecks } from "@/lib/observability/health";
import { getReadinessProbes } from "@/lib/observability/readiness-checks.server";
import {
  createRequestId,
  requestIdResponseHeaders,
} from "@/lib/observability/request-id";
import { emitStructuredLog } from "@/lib/observability/structured-log";

export const dynamic = "force-dynamic";
export const revalidate = 0;

export async function GET(): Promise<Response> {
  const requestId = createRequestId();
  const result = await runReadinessChecks(getReadinessProbes());
  const ready = result.status !== "not-ready";
  const headers = requestIdResponseHeaders(requestId);
  headers.set("cache-control", "no-store, max-age=0");

  emitStructuredLog({
    component: "health",
    event: "readiness_checked",
    outcome:
      result.status === "ready"
        ? "succeeded"
        : result.status === "degraded"
          ? "degraded"
          : "failed",
    requestId,
    count: result.checks.length,
    ...(ready ? {} : { errorCode: "readiness_failed" }),
  });

  return Response.json(
    {
      status: result.status === "not-ready" ? "not_ready" : result.status,
      requestId,
    },
    { status: ready ? 200 : 503, headers },
  );
}
