import { enforceLicensingServerOnly } from "../server/only";
enforceLicensingServerOnly();

import {
  createAuditContext,
  type SecurityAuditContext,
  type SecurityAuditSink,
} from "@/lib/security/audit";
import {
  consumeRateLimit,
  type AtomicRateLimitStore,
  type RateLimitDecision,
  RateLimitStoreError,
  type RateLimitSubjects,
} from "@/lib/security/rate-limit";

import type { KeygenConfig } from "../server/keygen/config";
import { LicensingBodyReadError, readBoundedBodyBytes } from "../server/read-bounded-body";
import {
  KeygenWebhookVerificationError,
  verifyAndSanitizeKeygenWebhook,
  type KeygenWebhookStore,
  type VerifiedKeygenWebhookReceipt,
} from "./keygen-webhook";

const WEBHOOK_ACKNOWLEDGEMENT_DEADLINE_MS = 4_500;

export function createKeygenWebhookRoute(
  dependencies: Readonly<{
    config: KeygenConfig;
    store: KeygenWebhookStore;
    rateLimits: AtomicRateLimitStore;
    audit: SecurityAuditSink;
    getRateLimitSubjects(): Promise<RateLimitSubjects>;
    getRequestId(): Promise<string>;
    createAuditEventId(): string;
    now: () => Date;
  }>,
): (request: Request) => Promise<Response> {
  return async function keygenWebhookRoute(request: Request): Promise<Response> {
    const deadline = createWebhookDeadline();
    try {
      const requestId = await deadline.wait(dependencies.getRequestId());
      if (request.method !== "POST") {
        if (
          !(await tryAuditWebhook(
            dependencies,
            requestId,
            "webhook.reject",
            "origin_denied",
            deadline,
          ))
        ) {
          return webhookResponse(503, "5");
        }
        return webhookResponse(405, undefined, { Allow: "POST" });
      }

      let rateSubjects: RateLimitSubjects;
      try {
        rateSubjects = await deadline.wait(dependencies.getRateLimitSubjects());
        const rateDecision = await deadline.wait(
          consumeKeygenWebhookRateLimitDimension(dependencies.rateLimits, rateSubjects, "network"),
        );
        if (!rateDecision.allowed) {
          if (
            !(await tryAuditWebhook(
              dependencies,
              requestId,
              "webhook.reject",
              "rate_limited",
              deadline,
            ))
          ) {
            return webhookResponse(503, "5");
          }
          return webhookResponse(429, String(rateDecision.retryAfterSeconds));
        }
      } catch {
        await tryAuditWebhook(
          dependencies,
          requestId,
          "webhook.reject",
          "dependency_failure",
          deadline,
        );
        return webhookResponse(503, "5");
      }

      const contentLength = Number(request.headers.get("content-length") ?? "0");
      if (Number.isFinite(contentLength) && contentLength > 1_000_000) {
        if (
          !(await tryAuditWebhook(
            dependencies,
            requestId,
            "webhook.reject",
            "signature_invalid",
            deadline,
          ))
        ) {
          return webhookResponse(503, "5");
        }
        return webhookResponse(413);
      }

      let rawBody: Uint8Array;
      let requestTarget: string;
      try {
        rawBody = await readBoundedBodyBytes(request.body, 1_000_000, deadline.signal);
        const url = new URL(request.url);
        requestTarget = `${url.pathname}${url.search}`;
      } catch (error) {
        if (
          !(await tryAuditWebhook(
            dependencies,
            requestId,
            "webhook.reject",
            "signature_invalid",
            deadline,
          ))
        ) {
          return webhookResponse(503, "5");
        }
        return webhookResponse(
          error instanceof LicensingBodyReadError && error.code === "BODY_TOO_LARGE" ? 413 : 400,
        );
      }

      let receipt: VerifiedKeygenWebhookReceipt;
      try {
        receipt = verifyAndSanitizeKeygenWebhook(
          dependencies.config,
          {
            rawBody,
            contentType: request.headers.get("content-type"),
            dateHeader: request.headers.get("date"),
            digestHeader: request.headers.get("digest"),
            signatureHeader: request.headers.get("keygen-signature"),
            requestTarget,
          },
          dependencies.now(),
        );
      } catch (error) {
        if (error instanceof KeygenWebhookVerificationError) {
          if (
            !(await tryAuditWebhook(
              dependencies,
              requestId,
              "webhook.reject",
              "signature_invalid",
              deadline,
            ))
          ) {
            return webhookResponse(503, "5");
          }
          return webhookResponse(400);
        }
        await tryAuditWebhook(
          dependencies,
          requestId,
          "webhook.reject",
          "dependency_failure",
          deadline,
        );
        return webhookResponse(503, "5");
      }

      try {
        const rateDecision = await deadline.wait(
          consumeKeygenWebhookRateLimitDimension(dependencies.rateLimits, rateSubjects, "provider"),
        );
        if (!rateDecision.allowed) {
          if (
            !(await tryAuditWebhook(
              dependencies,
              requestId,
              "webhook.reject",
              "rate_limited",
              deadline,
            ))
          ) {
            return webhookResponse(503, "5");
          }
          return webhookResponse(429, String(rateDecision.retryAfterSeconds));
        }
      } catch {
        await tryAuditWebhook(
          dependencies,
          requestId,
          "webhook.reject",
          "dependency_failure",
          deadline,
        );
        return webhookResponse(503, "5");
      }

      try {
        const acceptanceAudit = createWebhookAcceptanceAudit(dependencies, requestId);
        const disposition = await deadline.wait(
          dependencies.store.persistReceiptAndEnqueueReconciliation(
            { receipt, acceptanceAudit },
            deadline.signal,
          ),
        );
        if (disposition === "conflict") {
          if (
            !(await tryAuditWebhook(
              dependencies,
              requestId,
              "webhook.reject",
              "conflict",
              deadline,
            ))
          ) {
            return webhookResponse(503, "5");
          }
          return webhookResponse(409);
        }
        return webhookResponse(204);
      } catch {
        await tryAuditWebhook(
          dependencies,
          requestId,
          "webhook.reject",
          "dependency_failure",
          deadline,
        );
        return webhookResponse(503, "5");
      }
    } catch {
      return webhookResponse(503, "5");
    } finally {
      deadline.dispose();
    }
  };
}

/**
 * The canonical webhook policy has network and provider counters. Consume them
 * separately so unsigned traffic is bounded without touching Keygen's verified
 * provider identity bucket.
 */
async function consumeKeygenWebhookRateLimitDimension(
  store: AtomicRateLimitStore,
  subjects: RateLimitSubjects,
  dimension: "network" | "provider",
): Promise<RateLimitDecision> {
  const scopedStore: AtomicRateLimitStore = {
    async consume(requests) {
      const hasExpectedPolicyShape =
        requests.length === 2 &&
        requests.filter((request) => request.dimension === "network").length === 1 &&
        requests.filter((request) => request.dimension === "provider").length === 1;
      if (!hasExpectedPolicyShape) {
        throw new RateLimitStoreError("Unexpected Keygen webhook rate-limit policy shape");
      }
      const selected = requests.filter((request) => request.dimension === dimension);

      const selectedResults = await store.consume(selected);
      if (selectedResults.length !== selected.length) {
        throw new RateLimitStoreError("Rate-limit storage returned an invalid result set");
      }
      const selectedResult = selectedResults[0]!;

      return requests.map((request) =>
        request.dimension === dimension
          ? selectedResult
          : {
              key: request.key,
              allowed: true,
              remaining: Number.MAX_SAFE_INTEGER,
              retryAfterSeconds: null,
            },
      );
    },
  };

  return consumeRateLimit(scopedStore, "webhook.keygen", subjects);
}

async function tryAuditWebhook(
  dependencies: Readonly<{
    audit: SecurityAuditSink;
    createAuditEventId(): string;
    now: () => Date;
  }>,
  requestId: string,
  event: "webhook.accept" | "webhook.reject",
  reason:
    | "allowed"
    | "origin_denied"
    | "rate_limited"
    | "signature_invalid"
    | "conflict"
    | "dependency_failure",
  deadline: WebhookDeadline,
): Promise<boolean> {
  try {
    await deadline.wait(
      dependencies.audit.emit(
        createAuditContext({
          eventId: dependencies.createAuditEventId(),
          requestId,
          event,
          outcome:
            event === "webhook.accept"
              ? "succeeded"
              : reason === "dependency_failure"
                ? "failed"
                : "denied",
          reason,
          targetType: "webhook",
          authenticationMethod: "webhook_signature",
          occurredAt: dependencies.now(),
        }),
      ),
    );
    return true;
  } catch {
    return false;
  }
}

function createWebhookAcceptanceAudit(
  dependencies: Readonly<{
    createAuditEventId(): string;
    now: () => Date;
  }>,
  requestId: string,
): SecurityAuditContext {
  return createAuditContext({
    eventId: dependencies.createAuditEventId(),
    requestId,
    event: "webhook.accept",
    outcome: "succeeded",
    reason: "allowed",
    targetType: "webhook",
    authenticationMethod: "webhook_signature",
    occurredAt: dependencies.now(),
  });
}

interface WebhookDeadline {
  readonly signal: AbortSignal;
  wait<T>(operation: Promise<T>): Promise<T>;
  dispose(): void;
}

function createWebhookDeadline(): WebhookDeadline {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), WEBHOOK_ACKNOWLEDGEMENT_DEADLINE_MS);
  return {
    signal: controller.signal,
    wait<T>(operation: Promise<T>): Promise<T> {
      if (controller.signal.aborted) {
        return Promise.reject(new Error("Webhook acknowledgement deadline"));
      }
      return new Promise<T>((resolve, reject) => {
        const onAbort = () => reject(new Error("Webhook acknowledgement deadline"));
        controller.signal.addEventListener("abort", onAbort, { once: true });
        operation.then(
          (value) => {
            controller.signal.removeEventListener("abort", onAbort);
            resolve(value);
          },
          (error: unknown) => {
            controller.signal.removeEventListener("abort", onAbort);
            reject(error);
          },
        );
      });
    },
    dispose(): void {
      clearTimeout(timeout);
    },
  };
}

function webhookResponse(
  status: number,
  retryAfter?: string,
  extraHeaders: Readonly<Record<string, string>> = {},
): Response {
  return new Response(null, {
    status,
    headers: {
      "Cache-Control": "no-store",
      ...(retryAfter === undefined ? {} : { "Retry-After": retryAfter }),
      ...extraHeaders,
    },
  });
}
