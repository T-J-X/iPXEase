// @vitest-environment node
// oxlint-disable vitest/require-mock-type-parameters -- Port assignments type-check the local durable-store doubles.
// oxlint-disable typescript/unbound-method -- Vitest assertions intentionally inspect interface methods.

import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

import {
  BILLING_ENTITLEMENT_CHANGED_V1,
  makeBillingEntitlementEventId,
  type BillingEntitlementEventV1,
} from "@/features/billing/public/billing-entitlement-event";

import { TEST_NOW, TEST_POLICY_IDS, testLicenceProjection } from "../__fixtures__/keygen";
import {
  processBillingEntitlementEvent,
  type BillingEntitlementDependencies,
} from "../application/process-billing-entitlement";
import { KeygenAmbiguousWriteError, KeygenRequestError } from "../server/keygen/errors";

function billingEvent(
  input: Readonly<{
    plan?: "personal" | "pro" | "business" | null;
    status?: BillingEntitlementEventV1["entitlement"]["status"];
    environment?: "sandbox" | "live";
    projectionVersion?: string;
  }> = {},
): BillingEntitlementEventV1 {
  const plan = input.plan === undefined ? "pro" : input.plan;
  const ownerKind = plan === "business" ? "organisation" : "account";
  const ownerId = plan === "business" ? "organisation_0001" : "user_0001";
  const environment = input.environment ?? "sandbox";
  const projectionVersion = input.projectionVersion ?? "1";
  const sourceEventId = `source_${projectionVersion}`;
  const eventId = makeBillingEntitlementEventId({
    environment,
    sourceEventId,
    ownerKind,
    ownerId,
    projectionVersion,
  });
  return {
    schemaVersion: 1,
    topic: BILLING_ENTITLEMENT_CHANGED_V1,
    eventId,
    idempotencyKey: eventId,
    occurredAt: "2026-08-29T11:30:00.000Z",
    owner: { kind: ownerKind, id: ownerId },
    entitlement: {
      id: `entitlement:${ownerKind}:${ownerId}`,
      status: input.status ?? "active",
      plan,
      billingTerm:
        plan === null
          ? null
          : plan === "personal"
            ? "one_time"
            : plan === "business"
              ? "annual"
              : "monthly",
      validFrom: "2026-08-29T11:30:00.000Z",
      accessExpiresAt: plan === null || plan === "personal" ? null : "2027-08-29T11:30:00.000Z",
      currentMajorVersion: plan === "personal" ? 1 : null,
      offlineEntitlement: plan === "business" ? "allowed" : "not_allowed",
      maxDevices: plan === null ? 0 : plan === "personal" ? 2 : plan === "pro" ? 5 : 10,
    },
    transition: {
      reason:
        input.status === "refunded"
          ? "refund"
          : input.status === "chargeback_hold"
            ? "chargeback"
            : "reconciliation",
      previousStatus: "active",
    },
    ordering: {
      projectionVersion,
      sourceOccurredAt: "2026-08-29T11:30:00.000Z",
      sourceResourceUpdatedAt: "2026-08-29T11:29:00.000Z",
      sourceEventId,
    },
    source: { provider: "paddle", environment },
    reconciliation: {
      cursor: `cursor_${projectionVersion}`,
      reconciledAt: "2026-08-29T11:31:00.000Z",
    },
  };
}

function dependencies(
  overrides: Partial<BillingEntitlementDependencies> = {},
): BillingEntitlementDependencies {
  const current = testLicenceProjection();
  return {
    billingEnvironment: "sandbox",
    environmentCode: "sandbox",
    policyIds: TEST_POLICY_IDS,
    now: () => TEST_NOW,
    random: () => 0,
    store: {
      claim: vi.fn(async () => ({ status: "duplicate" as const, current })),
      complete: vi.fn(async () => undefined),
      queueRetry: vi.fn(async () => undefined),
      markManualReview: vi.fn(async () => undefined),
    },
    terminalStore: {
      claimTerminal: vi.fn(async () => ({ status: "duplicate" as const })),
      completeTerminal: vi.fn(async () => undefined),
      queueTerminal: vi.fn(async () => undefined),
    },
    gateway: {
      findLicenceByProvisioningKey: vi.fn(async () => []),
      createLicence: vi.fn(async () => current),
      updateLicence: vi.fn(async () => current),
      suspendLicence: vi.fn(async () => ({ ...current, suspended: true })),
      reinstateLicence: vi.fn(async () => ({ ...current, suspended: false })),
      revokeLicence: vi.fn(async () => undefined),
    },
    ...overrides,
  };
}

describe("W16 paid-entitlement ingestion", () => {
  it("uses the sole W16 parser and preserves perpetual-major rights", async () => {
    const store = {
      claim: vi.fn(async () => ({
        status: "duplicate" as const,
        current: testLicenceProjection(),
      })),
      complete: vi.fn(async () => undefined),
      queueRetry: vi.fn(async () => undefined),
      markManualReview: vi.fn(async () => undefined),
    };
    const deps = dependencies({ store });
    await expect(
      processBillingEntitlementEvent(deps, billingEvent({ plan: "personal" })),
    ).resolves.toMatchObject({ status: "duplicate" });
    expect(store.claim).toHaveBeenCalledWith(
      expect.objectContaining({
        plan: "personal",
        owner: { kind: "user", id: "user_0001" },
        currentMajorVersion: 1,
        validUntil: null,
        maxDevices: 2,
      }),
    );
  });

  it("rejects an unknown event field before any durable claim", async () => {
    const deps = dependencies();
    await expect(
      processBillingEntitlementEvent(deps, {
        ...billingEvent(),
        clientAuthority: "forbidden",
      }),
    ).rejects.toBeInstanceOf(TypeError);
    expect(deps.store.claim).not.toHaveBeenCalled();
  });

  it.each(["refunded", "chargeback_hold"] as const)(
    "suspends existing access for %s",
    async (status) => {
      const current = testLicenceProjection();
      const store = {
        claim: vi.fn(async () => ({
          status: "acquired" as const,
          operationId: "operation_billing_0001",
          current,
        })),
        complete: vi.fn(async () => undefined),
        queueRetry: vi.fn(async () => undefined),
        markManualReview: vi.fn(async () => undefined),
      };
      const gateway = {
        ...dependencies().gateway,
        suspendLicence: vi.fn(async () => ({ ...current, suspended: true })),
      };
      const deps = dependencies({ store, gateway });
      await expect(
        processBillingEntitlementEvent(deps, billingEvent({ status })),
      ).resolves.toMatchObject({ status: "suspended" });
      expect(gateway.suspendLicence).toHaveBeenCalledWith(
        current.externalLicenceId,
        "operation_billing_0001:suspend",
      );
    },
  );

  it("applies a parsed null-plan revocation through the terminal store", async () => {
    const current = testLicenceProjection();
    const terminalStore = {
      claimTerminal: vi.fn(async () => ({
        status: "acquired" as const,
        operationId: "operation_terminal_0001",
        current,
      })),
      completeTerminal: vi.fn(async () => undefined),
      queueTerminal: vi.fn(async () => undefined),
    };
    const gateway = {
      ...dependencies().gateway,
      revokeLicence: vi.fn(async () => undefined),
    };
    const deps = dependencies({ terminalStore, gateway });
    await expect(
      processBillingEntitlementEvent(deps, billingEvent({ plan: null, status: "revoked" })),
    ).resolves.toMatchObject({
      status: "terminal_applied",
      disposition: "revoked",
    });
    expect(gateway.revokeLicence).toHaveBeenCalledWith(
      current.externalLicenceId,
      "operation_terminal_0001:revoke-terminal",
    );
  });

  it("queues an ambiguous terminal action with its durable parsed event", async () => {
    const current = testLicenceProjection();
    const terminalStore = {
      claimTerminal: vi.fn(async () => ({
        status: "acquired" as const,
        operationId: "operation_terminal_0001",
        current,
      })),
      completeTerminal: vi.fn(async () => undefined),
      queueTerminal: vi.fn(async () => undefined),
    };
    const deps = dependencies({
      terminalStore,
      gateway: {
        ...dependencies().gateway,
        revokeLicence: vi.fn(async () => {
          throw new KeygenAmbiguousWriteError(null);
        }),
      },
    });
    await expect(
      processBillingEntitlementEvent(deps, billingEvent({ plan: null, status: "revoked" })),
    ).resolves.toMatchObject({
      status: "terminal_queued",
      reason: "ambiguous_terminal_action",
    });
    expect(terminalStore.queueTerminal).toHaveBeenCalledWith(
      expect.objectContaining({
        operationId: "operation_terminal_0001",
        reason: "ambiguous_terminal_action",
        retryAt: "2026-08-29T12:00:30.000Z",
        event: expect.objectContaining({
          topic: BILLING_ENTITLEMENT_CHANGED_V1,
        }),
      }),
    );
  });

  it("rejects a producer environment mismatch", async () => {
    const deps = dependencies();
    await expect(
      processBillingEntitlementEvent(deps, billingEvent({ environment: "live" })),
    ).rejects.toThrow("Billing entitlement environment mismatch");
    expect(deps.store.claim).not.toHaveBeenCalled();
  });

  it("ignores pending payment before any durable or provider work", async () => {
    const deps = dependencies();
    await expect(
      processBillingEntitlementEvent(deps, billingEvent({ status: "pending_payment" })),
    ).resolves.toEqual({ status: "ignored_pending_payment" });
    expect(deps.store.claim).not.toHaveBeenCalled();
    expect(deps.terminalStore.claimTerminal).not.toHaveBeenCalled();
  });

  it("maps Business ownership to the canonical organisation provisioning authority", async () => {
    const store = {
      claim: vi.fn(async () => ({
        status: "duplicate" as const,
        current: testLicenceProjection(),
      })),
      complete: vi.fn(async () => undefined),
      queueRetry: vi.fn(async () => undefined),
      markManualReview: vi.fn(async () => undefined),
    };
    await processBillingEntitlementEvent(
      dependencies({ store }),
      billingEvent({ plan: "business" }),
    );
    expect(store.claim).toHaveBeenCalledWith(
      expect.objectContaining({
        owner: { kind: "organisation", id: "organisation_0001" },
        maxDevices: 10,
        offlineAccess: true,
      }),
    );
  });

  it.each([
    ["duplicate", { status: "terminal_duplicate" }],
    ["busy", { status: "terminal_queued", reason: "busy" }],
    ["out_of_order", { status: "ignored_out_of_order" }],
    ["payload_mismatch", { status: "manual_review", reason: "idempotency_payload_mismatch" }],
  ] as const)("maps terminal claim %s without provider work", async (status, expected) => {
    const terminalStore = {
      claimTerminal: vi.fn(async () => ({ status })),
      completeTerminal: vi.fn(async () => undefined),
      queueTerminal: vi.fn(async () => undefined),
    };
    const deps = dependencies({ terminalStore });
    await expect(
      processBillingEntitlementEvent(deps, billingEvent({ plan: null, status: "revoked" })),
    ).resolves.toEqual(expected);
    expect(deps.gateway.revokeLicence).not.toHaveBeenCalled();
  });

  it.each(["revoked", "manual_review"] as const)(
    "completes a %s terminal event locally when no vendor licence exists",
    async (status) => {
      const terminalStore = {
        claimTerminal: vi.fn(async () => ({
          status: "acquired" as const,
          operationId: "operation_terminal_empty_0001",
          current: null,
        })),
        completeTerminal: vi.fn(async () => undefined),
        queueTerminal: vi.fn(async () => undefined),
      };
      const deps = dependencies({ terminalStore });
      await expect(
        processBillingEntitlementEvent(deps, billingEvent({ plan: null, status })),
      ).resolves.toMatchObject({ status: "terminal_applied", disposition: status });
      expect(terminalStore.completeTerminal).toHaveBeenCalledWith(
        expect.objectContaining({ licence: null, disposition: status }),
      );
      expect(deps.gateway.revokeLicence).not.toHaveBeenCalled();
    },
  );

  it.each([false, true])(
    "applies manual review with current suspension=%s without granting access",
    async (alreadySuspended) => {
      const current = testLicenceProjection({ suspended: alreadySuspended });
      const terminalStore = {
        claimTerminal: vi.fn(async () => ({
          status: "acquired" as const,
          operationId: "operation_terminal_review_0001",
          current,
        })),
        completeTerminal: vi.fn(async () => undefined),
        queueTerminal: vi.fn(async () => undefined),
      };
      const gateway = {
        ...dependencies().gateway,
        suspendLicence: vi.fn(async () => ({ ...current, suspended: true })),
      };
      await expect(
        processBillingEntitlementEvent(
          dependencies({ terminalStore, gateway }),
          billingEvent({ plan: null, status: "manual_review" }),
        ),
      ).resolves.toMatchObject({ status: "terminal_applied", disposition: "manual_review" });
      expect(gateway.suspendLicence).toHaveBeenCalledTimes(alreadySuspended ? 0 : 1);
    },
  );

  it("queues recoverable terminal outages and rethrows non-recoverable failures", async () => {
    const current = testLicenceProjection();
    const terminalStore = {
      claimTerminal: vi.fn(async () => ({
        status: "acquired" as const,
        operationId: "operation_terminal_failure_0001",
        current,
      })),
      completeTerminal: vi.fn(async () => undefined),
      queueTerminal: vi.fn(async () => undefined),
    };
    const unavailable = new KeygenRequestError({
      kind: "unavailable",
      status: 503,
      vendorCodes: [],
      requestId: null,
      retryable: true,
      retryAfterSeconds: 5,
    });
    const recoverable = dependencies({
      terminalStore,
      gateway: {
        ...dependencies().gateway,
        revokeLicence: vi.fn(async () => {
          throw unavailable;
        }),
      },
    });
    await expect(
      processBillingEntitlementEvent(recoverable, billingEvent({ plan: null, status: "revoked" })),
    ).resolves.toEqual({ status: "terminal_queued", reason: "vendor_unavailable" });
    expect(terminalStore.queueTerminal).toHaveBeenCalledWith(
      expect.objectContaining({
        reason: "vendor_unavailable",
        retryAt: "2026-08-29T12:00:05.000Z",
      }),
    );

    const terminal = new TypeError("test-only terminal programming failure");
    const nonRecoverable = dependencies({
      terminalStore,
      gateway: {
        ...dependencies().gateway,
        revokeLicence: vi.fn(async () => {
          throw terminal;
        }),
      },
    });
    await expect(
      processBillingEntitlementEvent(
        nonRecoverable,
        billingEvent({ plan: null, status: "revoked", projectionVersion: "2" }),
      ),
    ).rejects.toBe(terminal);
  });
});
