import { enforceLicensingServerOnly } from "./only";
enforceLicensingServerOnly();

import { createKeygenWebhookRoute } from "../webhooks/keygen-webhook-route";
import type { KeygenWebhookStore } from "../webhooks/keygen-webhook";
import type { KeygenConfig } from "./keygen/config";
import type { SecurityAuditSink } from "@/lib/security/audit";
import type { AtomicRateLimitStore, RateLimitSubjects } from "@/lib/security/rate-limit";

let handler: ((request: Request) => Promise<Response>) | null = null;

export function installKeygenWebhookRoute(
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
): void {
  if (handler !== null) throw new Error("The Keygen webhook route is already installed");
  handler = createKeygenWebhookRoute(dependencies);
}

export function handleKeygenWebhookRequest(request: Request): Promise<Response> {
  if (handler === null) {
    return Promise.resolve(
      new Response(null, {
        status: 503,
        headers: {
          "Cache-Control": "no-store",
          "Retry-After": "5",
        },
      }),
    );
  }
  return handler(request);
}
