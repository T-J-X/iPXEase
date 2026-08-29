// @vitest-environment node
// cspell:words ipxease testonlynetworksubject
// oxlint-disable vitest/require-mock-type-parameters -- Interface assignment type-checks these local route/store doubles.
// oxlint-disable typescript/unbound-method -- Vitest spy assertions intentionally inspect interface methods.
// oxlint-disable unicorn/consistent-function-scoping -- Route fixtures remain local to the route scenario group.
// oxlint-disable no-await-in-loop -- Authentic webhook deliveries are intentionally submitted in a defined out-of-order sequence.

import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

import { asOpaqueRateLimitSubject } from "@/lib/security/rate-limit";
import type { RateLimitRequest } from "@/lib/security/rate-limit";
import { createAuditContext, type SecurityAuditContext } from "@/lib/security/audit";

import {
  TEST_ACCOUNT_ID,
  TEST_ENVIRONMENT_ID,
  TEST_LICENCE_ID,
  TEST_MACHINE_ID,
  TEST_NOW,
  TEST_ONLY_RAW_LICENCE_KEY,
  sha256,
  signedKeygenHeaders,
  testKeygenConfig,
} from "../__fixtures__/keygen";
import {
  KeygenWebhookVerificationError,
  processKeygenWebhook,
  verifyAndSanitizeKeygenWebhook,
  type KeygenWebhookStore,
} from "../webhooks/keygen-webhook";
import { createKeygenWebhookRoute } from "../webhooks/keygen-webhook-route";

const IDEMPOTENCY_TOKEN = "test_only_keygen_idempotency_token_0000000000000001";
const PROVIDER_EVENT_ID = "00000000-0000-4000-8000-000000000061";

function webhookBody(
  input: Readonly<{
    event?: "license.updated" | "machine.updated";
    providerEventId?: string;
    environmentId?: string;
    idempotencyToken?: string;
    occurredAt?: string;
    resourceUpdatedAt?: string;
    omitResourceUpdatedAt?: boolean;
    resourceType?: string;
    relatedLicence?: { readonly type: string; readonly id: string } | null;
    payloadText?: string;
    includeRawKey?: boolean;
  }> = {},
): string {
  const event = input.event ?? "license.updated";
  const machine = event.startsWith("machine.");
  const resourceType = input.resourceType ?? (machine ? "machines" : "licenses");
  const payload = {
    data: {
      id: machine ? TEST_MACHINE_ID : TEST_LICENCE_ID,
      type: resourceType,
      attributes: {
        ...(input.omitResourceUpdatedAt
          ? {}
          : { updated: input.resourceUpdatedAt ?? "2026-08-29T11:59:00.000Z" }),
        ...(input.includeRawKey ? { key: TEST_ONLY_RAW_LICENCE_KEY } : {}),
      },
      ...(machine
        ? {
            relationships: {
              license: {
                data:
                  input.relatedLicence === undefined
                    ? { type: "licenses", id: TEST_LICENCE_ID }
                    : input.relatedLicence,
              },
            },
          }
        : {}),
    },
  };
  return JSON.stringify({
    data: {
      id: input.providerEventId ?? PROVIDER_EVENT_ID,
      type: "webhook-events",
      meta: {
        idempotencyToken: input.idempotencyToken ?? IDEMPOTENCY_TOKEN,
      },
      attributes: {
        event,
        payload: input.payloadText ?? JSON.stringify(payload),
        created: input.occurredAt ?? "2026-08-29T11:59:00.000Z",
        updated: input.occurredAt ?? "2026-08-29T11:59:00.000Z",
      },
      relationships: {
        account: {
          data: { type: "accounts", id: TEST_ACCOUNT_ID },
        },
        environment: {
          data: {
            type: "environments",
            id: input.environmentId ?? TEST_ENVIRONMENT_ID,
          },
        },
      },
    },
  });
}

function signedInput(body: string, now: Date = TEST_NOW) {
  const headers = signedKeygenHeaders({
    method: "POST",
    requestTarget: "/api/webhooks/keygen",
    host: "app.ipxease.test",
    body,
  });
  return {
    input: {
      rawBody: new TextEncoder().encode(body),
      contentType: "application/vnd.api+json",
      dateHeader: headers.get("date"),
      digestHeader: headers.get("digest"),
      signatureHeader: headers.get("keygen-signature"),
      requestTarget: "/api/webhooks/keygen",
      acceptanceAudit: acceptanceAudit(now),
    },
    now,
    headers,
  };
}

function acceptanceAudit(now: Date = TEST_NOW): SecurityAuditContext {
  return createAuditContext({
    eventId: "audit_webhook_accept_00000001",
    requestId: "request_webhook_00000001",
    event: "webhook.accept",
    outcome: "succeeded",
    reason: "allowed",
    targetType: "webhook",
    authenticationMethod: "webhook_signature",
    occurredAt: now,
  });
}

describe("Keygen webhook verification", () => {
  it("verifies raw bytes before returning a minimal redacted receipt", () => {
    const body = webhookBody({ includeRawKey: true });
    const signed = signedInput(body);
    const receipt = verifyAndSanitizeKeygenWebhook(testKeygenConfig(), signed.input, signed.now);

    expect(receipt).toMatchObject({
      provider: "keygen",
      providerEventId: PROVIDER_EVENT_ID,
      eventType: "license.updated",
      resourceId: TEST_LICENCE_ID,
      reconciliationLicenceId: TEST_LICENCE_ID,
      rawBodySha256: sha256(body),
    });
    expect(receipt.idempotencyTokenSha256).toBe(sha256(IDEMPOTENCY_TOKEN));
    expect(JSON.stringify(receipt)).not.toContain(TEST_ONLY_RAW_LICENCE_KEY);
    expect(JSON.stringify(receipt)).not.toContain(IDEMPOTENCY_TOKEN);
  });

  it("derives the licence reconciliation target for machine events", () => {
    const body = webhookBody({ event: "machine.updated" });
    const signed = signedInput(body);
    expect(
      verifyAndSanitizeKeygenWebhook(testKeygenConfig(), signed.input, signed.now)
        .reconciliationLicenceId,
    ).toBe(TEST_LICENCE_ID);
  });

  it.each([
    ["empty", new Uint8Array(), "WEBHOOK_BODY_SIZE_INVALID"],
    ["oversized", new Uint8Array(1_000_001), "WEBHOOK_BODY_SIZE_INVALID"],
  ] as const)("rejects a %s body before signature work", (_label, rawBody, code) => {
    const signed = signedInput(webhookBody());
    expect(() =>
      verifyAndSanitizeKeygenWebhook(testKeygenConfig(), { ...signed.input, rawBody }, signed.now),
    ).toThrowError(expect.objectContaining({ code }));
  });

  it("requires an accepted media type and exact configured request target", () => {
    const signed = signedInput(webhookBody());
    expect(() =>
      verifyAndSanitizeKeygenWebhook(
        testKeygenConfig(),
        { ...signed.input, contentType: "text/plain" },
        signed.now,
      ),
    ).toThrowError(expect.objectContaining({ code: "WEBHOOK_CONTENT_TYPE_INVALID" }));
    expect(() =>
      verifyAndSanitizeKeygenWebhook(
        testKeygenConfig(),
        { ...signed.input, requestTarget: "/api/webhooks/other" },
        signed.now,
      ),
    ).toThrowError(expect.objectContaining({ code: "WEBHOOK_TARGET_INVALID" }));
  });

  it.each([
    ["invalid JSON", "{{", "WEBHOOK_JSON_INVALID"],
    ["invalid envelope", JSON.stringify({ data: {} }), "WEBHOOK_ENVELOPE_INVALID"],
    ["invalid payload JSON", webhookBody({ payloadText: "{{" }), "WEBHOOK_PAYLOAD_JSON_INVALID"],
    ["invalid payload shape", webhookBody({ payloadText: "{}" }), "WEBHOOK_PAYLOAD_INVALID"],
    [
      "event/resource mismatch",
      webhookBody({ resourceType: "machines" }),
      "WEBHOOK_RESOURCE_TYPE_MISMATCH",
    ],
    [
      "licence relationship type",
      webhookBody({
        event: "machine.updated",
        relatedLicence: {
          type: "accounts",
          id: TEST_LICENCE_ID,
        },
      }),
      "WEBHOOK_LICENCE_RELATIONSHIP_INVALID",
    ],
    [
      "future resource timestamp",
      webhookBody({ resourceUpdatedAt: "2026-08-29T12:05:01.000Z" }),
      "WEBHOOK_TIMESTAMP_IN_FUTURE",
    ],
  ] as const)("rejects %s with a stable verification class", (_label, body, code) => {
    const signed = signedInput(body);
    expect(() =>
      verifyAndSanitizeKeygenWebhook(testKeygenConfig(), signed.input, signed.now),
    ).toThrowError(expect.objectContaining({ code }));
  });

  it("accepts JSON parameters while keeping an unbound machine reconciliation-safe", () => {
    const body = webhookBody({
      event: "machine.updated",
      relatedLicence: null,
      omitResourceUpdatedAt: true,
    });
    const signed = signedInput(body);
    const receipt = verifyAndSanitizeKeygenWebhook(
      testKeygenConfig(),
      { ...signed.input, contentType: "application/json; charset=utf-8" },
      signed.now,
    );
    expect(receipt).toMatchObject({
      resourceUpdatedAt: null,
      reconciliationLicenceId: null,
    });
  });

  it.each([
    [
      "forged body",
      () => {
        const original = webhookBody();
        const signed = signedInput(original);
        return {
          ...signed,
          input: {
            ...signed.input,
            rawBody: new TextEncoder().encode(
              original.replace("license.updated", "license.revoked"),
            ),
          },
        };
      },
    ],
    ["replay", () => signedInput(webhookBody(), new Date("2026-08-29T12:05:01.000Z"))],
  ] as const)("rejects a %s", (_label, build) => {
    const signed = build();
    expect(() =>
      verifyAndSanitizeKeygenWebhook(testKeygenConfig(), signed.input, signed.now),
    ).toThrowError(expect.objectContaining({ code: "WEBHOOK_SIGNATURE_INVALID" }));
  });

  it("rejects cross-environment and future-dated events", () => {
    for (const body of [
      webhookBody({
        environmentId: "00000000-0000-4000-8000-000000000099",
      }),
      webhookBody({ occurredAt: "2026-08-29T12:05:01.000Z" }),
    ]) {
      const signed = signedInput(body);
      expect(() =>
        verifyAndSanitizeKeygenWebhook(testKeygenConfig(), signed.input, signed.now),
      ).toThrow(KeygenWebhookVerificationError);
    }
  });

  it("accepts an authentic older delivery for authoritative reconciliation", async () => {
    const receipts: string[] = [];
    const store: KeygenWebhookStore = {
      persistReceiptAndEnqueueReconciliation: vi.fn(async (input) => {
        receipts.push(input.receipt.resourceUpdatedAt ?? "missing");
        return "inserted" as const;
      }),
    };
    for (const resourceUpdatedAt of ["2026-08-29T11:59:00.000Z", "2026-08-29T10:00:00.000Z"]) {
      const body = webhookBody({
        providerEventId: resourceUpdatedAt.includes("10:00")
          ? "00000000-0000-4000-8000-000000000062"
          : PROVIDER_EVENT_ID,
        idempotencyToken: `${IDEMPOTENCY_TOKEN}_${receipts.length}`,
        resourceUpdatedAt,
      });
      const signed = signedInput(body);
      await processKeygenWebhook(
        { config: testKeygenConfig(), store, now: () => signed.now },
        signed.input,
      );
    }
    expect(receipts).toEqual(["2026-08-29T11:59:00.000Z", "2026-08-29T10:00:00.000Z"]);
  });

  it("returns duplicate only after the durable store deduplicates", async () => {
    const body = webhookBody();
    const signed = signedInput(body);
    const store: KeygenWebhookStore = {
      persistReceiptAndEnqueueReconciliation: vi.fn(async () => "duplicate" as const),
    };
    await expect(
      processKeygenWebhook(
        { config: testKeygenConfig(), store, now: () => signed.now },
        signed.input,
      ),
    ).resolves.toEqual({
      status: "duplicate",
      eventType: "license.updated",
    });
  });

  it("fails closed when a signed retry identity is reused with another payload", async () => {
    const body = webhookBody();
    const signed = signedInput(body);
    const store: KeygenWebhookStore = {
      persistReceiptAndEnqueueReconciliation: vi.fn(async () => "conflict" as const),
    };
    await expect(
      processKeygenWebhook(
        { config: testKeygenConfig(), store, now: () => signed.now },
        signed.input,
      ),
    ).resolves.toEqual({
      status: "conflict",
      eventType: "license.updated",
    });
  });

  it("deduplicates a Keygen retry token even when the provider event ID changes", async () => {
    const seenTokens = new Set<string>();
    const store: KeygenWebhookStore = {
      persistReceiptAndEnqueueReconciliation: vi.fn(async ({ receipt }) => {
        if (seenTokens.has(receipt.idempotencyTokenSha256)) {
          return "duplicate" as const;
        }
        seenTokens.add(receipt.idempotencyTokenSha256);
        return "inserted" as const;
      }),
    };
    const first = signedInput(webhookBody());
    const retry = signedInput(
      webhookBody({
        providerEventId: "00000000-0000-4000-8000-000000000062",
      }),
    );

    await expect(
      processKeygenWebhook(
        { config: testKeygenConfig(), store, now: () => first.now },
        first.input,
      ),
    ).resolves.toMatchObject({ status: "accepted" });
    await expect(
      processKeygenWebhook(
        { config: testKeygenConfig(), store, now: () => retry.now },
        retry.input,
      ),
    ).resolves.toMatchObject({ status: "duplicate" });
  });
});

describe("Keygen webhook route", () => {
  function routeDependencies(
    overrides: Readonly<{
      networkRateAllowed?: boolean;
      providerRateAllowed?: boolean;
      auditFailure?: boolean;
      store?: KeygenWebhookStore;
    }> = {},
  ) {
    const events: SecurityAuditContext[] = [];
    return {
      events,
      dependencies: {
        config: testKeygenConfig(),
        store:
          overrides.store ??
          ({
            persistReceiptAndEnqueueReconciliation: vi.fn(async () => "inserted" as const),
          } satisfies KeygenWebhookStore),
        rateLimits: {
          consume: vi.fn(async (requests: readonly RateLimitRequest[]) => {
            return requests.map((request) => {
              const allowed =
                request.dimension === "network"
                  ? (overrides.networkRateAllowed ?? true)
                  : (overrides.providerRateAllowed ?? true);
              return {
                key: request.key,
                allowed,
                remaining: allowed ? 10 : 0,
                retryAfterSeconds: allowed ? null : 7,
              };
            });
          }),
        },
        audit: {
          emit: vi.fn(async (event: SecurityAuditContext) => {
            if (overrides.auditFailure) throw new Error("audit unavailable");
            events.push(event);
          }),
        },
        getRateLimitSubjects: async () => ({
          network: asOpaqueRateLimitSubject("h1_testonlynetworksubject000000000000000000000"),
          provider: "keygen" as const,
        }),
        getRequestId: async () => "request_webhook_00000001",
        createAuditEventId: () => "audit_webhook_00000001",
        now: () => TEST_NOW,
      },
    };
  }

  function requestFor(body: string): Request {
    const signed = signedInput(body);
    const headers = new Headers(signed.headers);
    headers.set("Content-Type", "application/vnd.api+json");
    return new Request("https://app.ipxease.test/api/webhooks/keygen", {
      method: "POST",
      headers,
      body,
    });
  }

  it("atomically persists a redacted acceptance audit before acknowledging", async () => {
    const route = routeDependencies();
    const response = await createKeygenWebhookRoute(route.dependencies)(
      requestFor(webhookBody({ includeRawKey: true })),
    );
    expect(response.status).toBe(204);
    expect(response.headers.get("cache-control")).toBe("no-store");
    const persist = vi.mocked(route.dependencies.store.persistReceiptAndEnqueueReconciliation);
    expect(persist).toHaveBeenCalledWith(
      expect.objectContaining({
        receipt: expect.objectContaining({ provider: "keygen" }),
        acceptanceAudit: expect.objectContaining({
          event: "webhook.accept",
          outcome: "succeeded",
        }),
      }),
      expect.any(AbortSignal),
    );
    expect(route.events).toHaveLength(0);
    expect(JSON.stringify(persist.mock.calls)).not.toContain(TEST_ONLY_RAW_LICENCE_KEY);
  });

  it("rate-limits an authenticated provider before durable persistence", async () => {
    const store: KeygenWebhookStore = {
      persistReceiptAndEnqueueReconciliation: vi.fn(async () => "inserted" as const),
    };
    const route = routeDependencies({ providerRateAllowed: false, store });
    const response = await createKeygenWebhookRoute(route.dependencies)(requestFor(webhookBody()));
    expect(response.status).toBe(429);
    expect(response.headers.get("retry-after")).toBe("7");
    expect(store.persistReceiptAndEnqueueReconciliation).not.toHaveBeenCalled();
    expect(vi.mocked(route.dependencies.rateLimits.consume).mock.calls).toEqual([
      [expect.arrayContaining([expect.objectContaining({ dimension: "network" })])],
      [expect.arrayContaining([expect.objectContaining({ dimension: "provider" })])],
    ]);
  });

  it("bounds forged traffic before body and signature work without consuming provider quota", async () => {
    const store: KeygenWebhookStore = {
      persistReceiptAndEnqueueReconciliation: vi.fn(async () => "inserted" as const),
    };
    const route = routeDependencies({ networkRateAllowed: false, store });
    const response = await createKeygenWebhookRoute(route.dependencies)(
      new Request("https://app.ipxease.test/api/webhooks/keygen", {
        method: "POST",
        headers: { "Content-Length": "1000000" },
        body: new Uint8Array(1_000_000),
      }),
    );

    expect(response.status).toBe(429);
    expect(response.headers.get("retry-after")).toBe("7");
    expect(store.persistReceiptAndEnqueueReconciliation).not.toHaveBeenCalled();
    expect(route.events).toContainEqual(
      expect.objectContaining({ event: "webhook.reject", reason: "rate_limited" }),
    );
    expect(route.dependencies.rateLimits.consume).toHaveBeenCalledTimes(1);
    expect(vi.mocked(route.dependencies.rateLimits.consume).mock.calls[0]?.[0]).toEqual([
      expect.objectContaining({ dimension: "network" }),
    ]);
  });

  it("fails closed when the atomic receipt and audit transaction is unavailable", async () => {
    const route = routeDependencies({
      store: {
        persistReceiptAndEnqueueReconciliation: vi.fn(async () => {
          throw new Error("receipt transaction unavailable");
        }),
      },
    });
    const response = await createKeygenWebhookRoute(route.dependencies)(requestFor(webhookBody()));
    expect(response.status).toBe(503);
    expect(response.headers.get("retry-after")).toBe("5");
  });

  it("rejects a signed identity conflict without acknowledging it as a duplicate", async () => {
    const route = routeDependencies({
      store: {
        persistReceiptAndEnqueueReconciliation: vi.fn(async () => "conflict" as const),
      },
    });
    const response = await createKeygenWebhookRoute(route.dependencies)(requestFor(webhookBody()));
    expect(response.status).toBe(409);
    expect(route.events).toContainEqual(
      expect.objectContaining({
        event: "webhook.reject",
        outcome: "denied",
        reason: "conflict",
      }),
    );
  });

  it("rejects an oversized body from Content-Length before persistence", async () => {
    const route = routeDependencies();
    const request = requestFor(webhookBody());
    request.headers.set("Content-Length", "1000001");
    const response = await createKeygenWebhookRoute(route.dependencies)(request);
    expect(response.status).toBe(413);
  });

  it("does not reveal verification details to a forged sender", async () => {
    const body = webhookBody();
    const request = requestFor(body);
    const forged = new Request(request, {
      method: "POST",
      body: body.replace("license.updated", "license.revoked"),
    });
    const route = routeDependencies();
    const response = await createKeygenWebhookRoute(route.dependencies)(forged);
    expect(response.status).toBe(400);
    expect(await response.text()).toBe("");
    expect(route.events[0]).toMatchObject({
      event: "webhook.reject",
      reason: "signature_invalid",
    });
    expect(route.dependencies.rateLimits.consume).toHaveBeenCalledTimes(1);
    expect(vi.mocked(route.dependencies.rateLimits.consume).mock.calls[0]?.[0]).toEqual([
      expect.objectContaining({ dimension: "network" }),
    ]);
  });

  it("returns within the acknowledgement deadline when persistence stalls", async () => {
    vi.useFakeTimers();
    try {
      const route = routeDependencies({
        store: {
          persistReceiptAndEnqueueReconciliation: vi.fn(() => new Promise<never>(() => undefined)),
        },
      });
      const responsePromise = createKeygenWebhookRoute(route.dependencies)(
        requestFor(webhookBody()),
      );
      await vi.advanceTimersByTimeAsync(4_501);
      await expect(responsePromise).resolves.toMatchObject({ status: 503 });
    } finally {
      vi.useRealTimers();
    }
  });

  it("rejects non-POST methods with a no-store method contract", async () => {
    const route = routeDependencies();
    const response = await createKeygenWebhookRoute(route.dependencies)(
      new Request("https://app.ipxease.test/api/webhooks/keygen", { method: "GET" }),
    );
    expect(response.status).toBe(405);
    expect(response.headers.get("allow")).toBe("POST");
    expect(route.events).toContainEqual(
      expect.objectContaining({ event: "webhook.reject", reason: "origin_denied" }),
    );
  });

  it("fails closed when a rejection audit cannot be recorded", async () => {
    const route = routeDependencies({ auditFailure: true });
    const response = await createKeygenWebhookRoute(route.dependencies)(
      new Request("https://app.ipxease.test/api/webhooks/keygen", { method: "GET" }),
    );
    expect(response.status).toBe(503);
    expect(response.headers.get("retry-after")).toBe("5");
  });

  it("maps bounded stream failures and unannounced oversized bodies before verification", async () => {
    const route = routeDependencies();
    const failedStream = new ReadableStream<Uint8Array>({
      pull(controller) {
        controller.error(new Error("test-only request stream failure"));
      },
    });
    const failedRequest = new Request("https://app.ipxease.test/api/webhooks/keygen", {
      method: "POST",
      body: failedStream,
      duplex: "half",
    } as RequestInit);
    await expect(
      createKeygenWebhookRoute(route.dependencies)(failedRequest),
    ).resolves.toMatchObject({ status: 400 });

    const oversizedRequest = new Request("https://app.ipxease.test/api/webhooks/keygen", {
      method: "POST",
      body: new Uint8Array(1_000_001),
    });
    oversizedRequest.headers.delete("content-length");
    await expect(
      createKeygenWebhookRoute(route.dependencies)(oversizedRequest),
    ).resolves.toMatchObject({ status: 413 });
  });

  it("fails closed when verification dependencies or provider rate storage fail", async () => {
    const route = routeDependencies();
    const invalidClock = createKeygenWebhookRoute({
      ...route.dependencies,
      now: () => {
        throw new Error("test-only clock failure");
      },
    });
    await expect(invalidClock(requestFor(webhookBody()))).resolves.toMatchObject({ status: 503 });

    const unavailableRateStore = createKeygenWebhookRoute({
      ...route.dependencies,
      getRateLimitSubjects: async () => {
        throw new Error("test-only rate subject failure");
      },
    });
    await expect(unavailableRateStore(requestFor(webhookBody()))).resolves.toMatchObject({
      status: 503,
    });
  });

  it("fails closed when request identity or conflict auditing is unavailable", async () => {
    const route = routeDependencies();
    const missingIdentity = createKeygenWebhookRoute({
      ...route.dependencies,
      getRequestId: async () => {
        throw new Error("test-only request identity failure");
      },
    });
    await expect(missingIdentity(requestFor(webhookBody()))).resolves.toMatchObject({
      status: 503,
    });

    const conflict = routeDependencies({
      auditFailure: true,
      store: {
        persistReceiptAndEnqueueReconciliation: vi.fn(async () => "conflict" as const),
      },
    });
    await expect(
      createKeygenWebhookRoute(conflict.dependencies)(requestFor(webhookBody())),
    ).resolves.toMatchObject({ status: 503 });
  });
});
