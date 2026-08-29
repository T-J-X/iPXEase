import {
  createRequestId,
  requestIdResponseHeaders,
  type RequestId,
} from "./request-id";
import { verifySchedulerRequest } from "./scheduler-auth";
import { emitStructuredLog, type StructuredLogWriter } from "./structured-log";

export interface SchedulerLeaseStore {
  /** Must atomically persist nonce replay state and acquire the global drain lease. */
  readonly tryAcquire: (input: {
    readonly leaseDurationMs: number;
    readonly nonceDigest: string;
    readonly triggeredAt: Date;
  }) => Promise<
    | { readonly status: "acquired"; readonly leaseId: string }
    | { readonly status: "busy" }
    | { readonly status: "replay" }
  >;
  readonly finish: (input: {
    readonly leaseId: string;
    readonly outcome: "failed" | "succeeded";
    readonly finishedAt: Date;
  }) => Promise<void>;
}

export interface DurableJobDrainer {
  /** W05 owns the durable claim/SKIP LOCKED and reconciliation implementation. */
  readonly drain: (input: {
    readonly maxJobs: number;
    readonly signal: AbortSignal;
  }) => Promise<{
    readonly failed: number;
    readonly processed: number;
    readonly remaining: number;
  }>;
}

export interface SchedulerDependencies {
  readonly drainer: DurableJobDrainer;
  readonly leaseStore: SchedulerLeaseStore;
  readonly schedule: (work: () => Promise<void>) => void;
  readonly secret: string;
  readonly logWriter?: StructuredLogWriter;
  readonly now?: () => Date;
}

function response(
  status: number,
  requestId: RequestId,
  state: string,
): Response {
  const headers = requestIdResponseHeaders(requestId);
  headers.set("cache-control", "no-store, max-age=0");
  return Response.json({ status: state, requestId }, { status, headers });
}

async function readEmptyBody(request: Request): Promise<boolean> {
  if (!request.body) return true;

  const reader = request.body.getReader();
  try {
    const first = await reader.read();
    return first.done === true;
  } catch {
    return false;
  } finally {
    await reader.cancel().catch(() => undefined);
  }
}

export async function handleScheduledDrain(
  request: Request,
  dependencies: SchedulerDependencies,
): Promise<Response> {
  const requestId = createRequestId();
  const contentLengthHeader = request.headers.get("content-length");
  const contentLength =
    contentLengthHeader === null ? 0 : Number(contentLengthHeader);
  if (
    !Number.isSafeInteger(contentLength) ||
    contentLength !== 0 ||
    !(await readEmptyBody(request))
  ) {
    return response(400, requestId, "rejected");
  }

  const auth = verifySchedulerRequest({
    body: "",
    headers: {
      nonce: request.headers.get("x-ipxease-nonce"),
      signature: request.headers.get("x-ipxease-signature"),
      timestamp: request.headers.get("x-ipxease-timestamp"),
    },
    method: request.method,
    path: new URL(request.url).pathname,
    secret: dependencies.secret,
  });

  if (!auth.authorized) {
    emitStructuredLog(
      {
        component: "scheduler",
        event: "request_rejected",
        outcome: "rejected",
        requestId,
        errorCode: "scheduler_rejected",
      },
      dependencies.logWriter,
    );
    return response(
      auth.reason === "misconfigured" ? 503 : 401,
      requestId,
      "rejected",
    );
  }

  let lease: Awaited<ReturnType<SchedulerLeaseStore["tryAcquire"]>>;
  try {
    lease = await dependencies.leaseStore.tryAcquire({
      leaseDurationMs: 55_000,
      nonceDigest: auth.nonceDigest,
      triggeredAt: (dependencies.now ?? (() => new Date()))(),
    });
  } catch {
    return response(503, requestId, "unavailable");
  }

  if (lease.status === "replay") return response(409, requestId, "rejected");
  if (lease.status === "busy")
    return response(202, requestId, "already_running");

  const work = async () => {
    const controller = new AbortController();
    const timer = setTimeout(
      () => controller.abort("scheduler-deadline"),
      50_000,
    );
    let outcome: "failed" | "succeeded" = "failed";

    try {
      emitStructuredLog(
        {
          component: "scheduler",
          event: "job_drain_started",
          outcome: "accepted",
          requestId,
        },
        dependencies.logWriter,
      );
      const result = await dependencies.drainer.drain({
        maxJobs: 100,
        signal: controller.signal,
      });
      outcome = result.failed === 0 ? "succeeded" : "failed";
      emitStructuredLog(
        {
          component: "scheduler",
          event: "job_drain_finished",
          outcome,
          requestId,
          count: result.processed,
          ...(outcome === "failed"
            ? { errorCode: "dependency_unavailable" }
            : {}),
        },
        dependencies.logWriter,
      );
    } catch {
      emitStructuredLog(
        {
          component: "scheduler",
          event: "job_drain_finished",
          outcome: "failed",
          requestId,
          errorCode: "dependency_unavailable",
        },
        dependencies.logWriter,
      );
    } finally {
      clearTimeout(timer);
      try {
        await dependencies.leaseStore.finish({
          leaseId: lease.leaseId,
          outcome,
          finishedAt: (dependencies.now ?? (() => new Date()))(),
        });
      } catch {
        emitStructuredLog(
          {
            component: "scheduler",
            event: "job_lease_finish_failed",
            outcome: "failed",
            requestId,
            errorCode: "dependency_unavailable",
          },
          dependencies.logWriter,
        );
        // The lease expires durably; another trigger can recover after expiry.
      }
    }
  };

  try {
    dependencies.schedule(work);
  } catch {
    try {
      await dependencies.leaseStore.finish({
        leaseId: lease.leaseId,
        outcome: "failed",
        finishedAt: (dependencies.now ?? (() => new Date()))(),
      });
    } catch {
      emitStructuredLog(
        {
          component: "scheduler",
          event: "job_lease_finish_failed",
          outcome: "failed",
          requestId,
          errorCode: "dependency_unavailable",
        },
        dependencies.logWriter,
      );
      // The durable lease still expires and permits a later recovery attempt.
    }
    return response(503, requestId, "unavailable");
  }

  // A scheduler trigger is only evidence that durable work was accepted.
  return response(202, requestId, "accepted");
}
