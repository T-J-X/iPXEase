import { after } from "next/server";

import { getSchedulerDependencies } from "@/lib/observability/scheduler-dependencies.server";
import { handleScheduledDrain } from "@/lib/observability/scheduler";
import {
  createRequestId,
  requestIdResponseHeaders,
} from "@/lib/observability/request-id";

export const dynamic = "force-dynamic";
export const revalidate = 0;
export const runtime = "nodejs";

export async function POST(request: Request): Promise<Response> {
  const dependencies = getSchedulerDependencies();
  if (!dependencies) {
    const requestId = createRequestId();
    const headers = requestIdResponseHeaders(requestId);
    headers.set("cache-control", "no-store, max-age=0");
    return Response.json(
      { status: "unavailable", requestId },
      { status: 503, headers },
    );
  }

  return handleScheduledDrain(request, {
    ...dependencies,
    schedule: (work) => after(work),
  });
}
