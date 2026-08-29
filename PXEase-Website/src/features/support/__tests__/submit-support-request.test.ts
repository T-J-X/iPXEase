import { describe, expect, it } from "vitest";

import type { PersistSupportRequestResult, SupportRepository } from "@/contracts/gateways/support";

import {
  createSupportActionFixture,
  syntheticLocale,
  syntheticPersistedSupportRequest,
  validSupportFormData,
} from "../__fixtures__/support-action-seams";
import { executeSupportSubmission } from "../submit-support-request";

// cspell:ignore noarchive

describe("executeSupportSubmission", () => {
  it("persists an allowlisted command and enqueues a minimal acknowledgement", async () => {
    const fixture = createSupportActionFixture();

    const result = await executeSupportSubmission(
      fixture.dependencies,
      undefined,
      validSupportFormData(),
    );

    expect(result).toMatchObject({
      state: "success",
      data: {
        outcome: "accepted",
        supportReference: "SUP-SYNTHETIC-0001",
        confirmation: "queued",
      },
    });
    expect(fixture.commands).toHaveLength(1);
    expect(fixture.commands[0]).toMatchObject({
      category: "security",
      contactEmail: "amina@example.test",
      subject: "Security concern",
      consentToReply: true,
      idempotencyKey: "synthetic_submission_0001",
    });
    expect(fixture.enqueuedIntents).toEqual([
      expect.objectContaining({
        kind: "support_acknowledgement",
        recipient: {
          address: "amina@example.test",
          displayName: "Mina Shah",
        },
        presentation: {
          supportReference: "SUP-SYNTHETIC-0001",
          categoryLabel: "Security concern",
        },
      }),
    ]);
    expect(fixture.enqueuedIntents[0]).not.toHaveProperty("message");
    expect(fixture.enqueuedIntents[0]).not.toHaveProperty("requestId");
    expect(fixture.dedupeKeys).toEqual(["synthetic_submission_0001"]);
    expect(fixture.enqueuedIntents).toHaveLength(1);
    expect(fixture.appliedPolicies[0]).toMatchObject({
      kind: "security_action",
      headers: {
        "Cache-Control": "private, no-store, max-age=0, must-revalidate",
        "X-Robots-Tag": "noindex, nofollow, noarchive, nosnippet",
      },
      prefetchAllowed: false,
      analyticsPayloadAllowed: false,
      responseBodyLoggingAllowed: false,
    });
    expect(fixture.auditEvents[0]).toMatchObject({
      event: "support.submit",
      outcome: "succeeded",
      reason: "allowed",
      targetType: "support_request",
      targetId: "SUP-SYNTHETIC-0001",
      networkKey: "h1_synthetic_network_subject_0001",
    });
    expect(fixture.rateLimitRequests.map(({ dimension }) => dimension)).toEqual([
      "network",
      "account",
      "global",
    ]);
    expect(fixture.rateLimitIdentityInputs).toEqual([
      { submittedAccountIdentifier: "amina@example.test" },
    ]);
    expect(fixture.rateLimitIdentityInputs[0]).not.toHaveProperty("message");
    const auditJson = JSON.stringify(fixture.auditEvents);
    expect(auditJson).not.toContain("amina@example.test");
    expect(auditJson).not.toContain("unexpected public behavior");
  });

  it("rejects unverified CSRF evidence before validation or persistence", async () => {
    const fixture = createSupportActionFixture({
      async resolveRequestContext(requestId) {
        return {
          principal: { kind: "anonymous", requestId },
          locale: syntheticLocale,
          method: "POST",
          headers: new Headers({
            origin: "https://ipxease.test",
            "sec-fetch-site": "same-origin",
          }),
          trustedOrigins: ["https://ipxease.test"],
          csrf: { mechanism: "next_server_action", verified: false },
        };
      },
    });

    const result = await executeSupportSubmission(
      fixture.dependencies,
      undefined,
      validSupportFormData(),
    );

    expect(result).toMatchObject({
      state: "access_denied",
      problem: { code: "access_denied" },
    });
    expect(fixture.commands).toHaveLength(0);
  });

  it("rejects prefetch before origin, validation, or persistence", async () => {
    const fixture = createSupportActionFixture({
      async resolveRequestContext(requestId) {
        return {
          principal: { kind: "anonymous", requestId },
          locale: syntheticLocale,
          method: "POST",
          headers: new Headers({
            origin: "https://ipxease.test",
            purpose: "prefetch",
            "sec-fetch-site": "same-origin",
          }),
          trustedOrigins: ["https://ipxease.test"],
          csrf: { mechanism: "next_server_action", verified: true },
        };
      },
    });

    const result = await executeSupportSubmission(
      fixture.dependencies,
      undefined,
      validSupportFormData(),
    );

    expect(result).toMatchObject({
      state: "error",
      problem: { code: "invalid_request" },
    });
    expect(fixture.commands).toHaveLength(0);
  });

  it("fails closed before validation when the browser origin is denied", async () => {
    const fixture = createSupportActionFixture({
      async resolveRequestContext(requestId) {
        return {
          principal: { kind: "anonymous", requestId },
          locale: syntheticLocale,
          method: "POST",
          headers: new Headers({
            origin: "https://attacker.example",
            "sec-fetch-site": "cross-site",
          }),
          trustedOrigins: ["https://ipxease.test"],
          csrf: { mechanism: "next_server_action", verified: true },
        };
      },
    });

    const result = await executeSupportSubmission(
      fixture.dependencies,
      undefined,
      validSupportFormData(),
    );

    expect(result).toMatchObject({
      state: "access_denied",
      problem: { code: "access_denied" },
    });
    expect(fixture.commands).toHaveLength(0);
    expect(fixture.enqueuedIntents).toHaveLength(0);
  });

  it("blocks storage and delivery without an approved privacy record", async () => {
    const fixture = createSupportActionFixture({
      privacyCollectionApproved: async () => false,
    });

    const result = await executeSupportSubmission(
      fixture.dependencies,
      undefined,
      validSupportFormData(),
    );

    expect(result).toMatchObject({
      state: "error",
      problem: { code: "temporarily_unavailable" },
    });
    expect(fixture.commands).toHaveLength(0);
    expect(fixture.enqueuedIntents).toHaveLength(0);
  });

  it("returns field errors without persistence or telemetry payloads", async () => {
    const fixture = createSupportActionFixture();
    const formData = validSupportFormData();
    formData.set("email", "not-an-email");

    const result = await executeSupportSubmission(fixture.dependencies, undefined, formData);

    expect(result.state).toBe("validation_error");
    if (result.state !== "validation_error") throw new Error("Expected validation errors");
    expect(result.fieldErrors.email).toBeDefined();
    expect(fixture.commands).toHaveLength(0);
    expect(fixture.reports).toHaveLength(0);
  });

  it("silently accepts the honeypot path without storing or sending", async () => {
    const fixture = createSupportActionFixture();
    const formData = validSupportFormData();
    formData.set("company", "Synthetic Bot Company");

    const result = await executeSupportSubmission(fixture.dependencies, undefined, formData);

    expect(result).toMatchObject({
      state: "success",
      data: { outcome: "accepted", confirmation: "delayed" },
    });
    if (result.state !== "success") throw new Error("Expected a generic accepted response");
    expect(result.data).not.toHaveProperty("supportReference");
    expect(fixture.commands).toHaveLength(0);
    expect(fixture.enqueuedIntents).toHaveLength(0);
  });

  it("enforces the distributed support rate limit", async () => {
    const fixture = createSupportActionFixture({
      rateLimitStore: {
        async consume(requests) {
          return requests.map((entry) => ({
            key: entry.key,
            allowed: false,
            remaining: 0,
            retryAfterSeconds: 600,
          }));
        },
      },
    });

    const result = await executeSupportSubmission(
      fixture.dependencies,
      undefined,
      validSupportFormData(),
    );

    expect(result).toMatchObject({
      state: "rate_limited",
      problem: { code: "rate_limited", retryAfterSeconds: 600 },
    });
    expect(fixture.commands).toHaveLength(0);
    expect(fixture.reports[0]).toMatchObject({
      code: "support_submission_failed",
      component: "support",
      routeClass: "support-sensitive",
    });
  });

  it("replays a stable duplicate reference without another acknowledgement", async () => {
    let createCalls = 0;
    let enqueueCalls = 0;
    const duplicate: PersistSupportRequestResult = {
      disposition: "duplicate",
      request: syntheticPersistedSupportRequest,
    };
    const supportRepository: SupportRepository = {
      async create() {
        createCalls += 1;
        return duplicate;
      },
      async markDeletionPending() {},
    };
    const fixture = createSupportActionFixture({
      supportRepository,
      enqueueEmailIntent: async () => {
        enqueueCalls += 1;
        return {
          deduplicated: true,
          outboxJobId: "synthetic_outbox_job_0001",
        };
      },
    });

    const result = await executeSupportSubmission(
      fixture.dependencies,
      undefined,
      validSupportFormData(),
    );

    expect(result).toMatchObject({
      state: "success",
      data: {
        supportReference: "SUP-SYNTHETIC-0001",
        confirmation: "already-recorded",
      },
    });
    expect(createCalls).toBe(1);
    expect(fixture.dedupeKeys).toEqual([]);
    expect(enqueueCalls).toBe(0);
  });

  it("keeps an accepted request accepted when acknowledgement enqueue fails", async () => {
    const fixture = createSupportActionFixture({
      enqueueEmailIntent: async () => {
        throw new Error("synthetic outage");
      },
    });

    const result = await executeSupportSubmission(
      fixture.dependencies,
      undefined,
      validSupportFormData(),
    );

    expect(result).toMatchObject({
      state: "success",
      data: {
        supportReference: "SUP-SYNTHETIC-0001",
        confirmation: "delayed",
      },
    });
    expect(fixture.reports[0]).toMatchObject({
      code: "support_submission_failed",
      component: "support",
      routeClass: "support-sensitive",
    });
    expect(JSON.stringify(fixture.reports)).not.toContain("amina@example.test");
    expect(JSON.stringify(fixture.reports)).not.toContain("unexpected public behavior");
  });

  it("keeps an accepted request accepted when audit delivery fails", async () => {
    const fixture = createSupportActionFixture({
      auditSink: {
        async emit() {
          throw new Error("synthetic audit outage with amina@example.test");
        },
      },
    });

    const result = await executeSupportSubmission(
      fixture.dependencies,
      undefined,
      validSupportFormData(),
    );

    expect(result).toMatchObject({ state: "success" });
    expect(fixture.reports).toHaveLength(1);
    expect(JSON.stringify(fixture.reports)).not.toContain("amina@example.test");
  });

  it("returns one generic state when persistence fails", async () => {
    const supportRepository: SupportRepository = {
      async create() {
        throw new Error("synthetic database detail");
      },
      async markDeletionPending() {},
    };
    const fixture = createSupportActionFixture({
      supportRepository,
    });

    const result = await executeSupportSubmission(
      fixture.dependencies,
      undefined,
      validSupportFormData(),
    );

    expect(result).toMatchObject({
      state: "error",
      problem: { code: "temporarily_unavailable" },
    });
    expect(JSON.stringify(result)).not.toContain("synthetic database detail");
    expect(fixture.enqueuedIntents).toHaveLength(0);
  });
});
