// @vitest-environment node
// cspell:words ipxease
// oxlint-disable vitest/require-mock-type-parameters -- Interface assignment type-checks these local store and gateway doubles.
// oxlint-disable typescript/unbound-method -- Vitest spy assertions intentionally inspect interface methods.
// oxlint-disable vitest/require-to-throw-message -- The assertion verifies rejection of any invalid opaque reference.

import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

import {
  TEST_NOW,
  TEST_POLICY_IDS,
  testEntitlement,
  testLicenceProjection,
} from "../__fixtures__/keygen";
import {
  createProvisioningKey,
  provisionEntitlement,
  validateLaunchEntitlementPolicy,
  type LicenceProvisioningStore,
  type ProvisionEntitlementDependencies,
  type ProvisioningGateway,
} from "../application/provision-entitlement";
import { KeygenAmbiguousWriteError, KeygenRequestError } from "../server/keygen/errors";

function fakes(
  input: Readonly<{
    store?: Partial<LicenceProvisioningStore>;
    gateway?: Partial<ProvisioningGateway>;
  }> = {},
): ProvisionEntitlementDependencies {
  const store: LicenceProvisioningStore = {
    claim: vi.fn(async () => ({
      status: "acquired" as const,
      operationId: "operation_00000001",
      current: null,
    })),
    complete: vi.fn(async () => undefined),
    queueRetry: vi.fn(async () => undefined),
    markManualReview: vi.fn(async () => undefined),
    ...input.store,
  };
  const gateway: ProvisioningGateway = {
    findLicenceByProvisioningKey: vi.fn(async () => []),
    createLicence: vi.fn(async () => testLicenceProjection()),
    updateLicence: vi.fn(async () => testLicenceProjection()),
    suspendLicence: vi.fn(async () =>
      testLicenceProjection({ suspended: true, status: "SUSPENDED" }),
    ),
    reinstateLicence: vi.fn(async () =>
      testLicenceProjection({ suspended: false, status: "ACTIVE" }),
    ),
    revokeLicence: vi.fn(async () => undefined),
    ...input.gateway,
  };
  return {
    store,
    gateway,
    environmentCode: "sandbox",
    policyIds: TEST_POLICY_IDS,
    now: () => TEST_NOW,
    random: () => 0,
  };
}

describe("launch entitlement policy", () => {
  it.each(["trial", "personal", "pro", "business"] as const)(
    "accepts the exact %s rights",
    (plan) => {
      expect(validateLaunchEntitlementPolicy(testEntitlement(plan))).toBeNull();
    },
  );

  it.each([
    ["device_limit", testEntitlement("pro", { maxDevices: 25 })],
    [
      "owner_kind",
      testEntitlement("business", {
        owner: { kind: "user", id: "user_test_0001" },
      }),
    ],
    ["offline_access", testEntitlement("personal", { offlineAccess: true })],
    [
      "expiry",
      testEntitlement("personal", {
        validUntil: "2027-08-29T12:00:00.000Z",
      }),
    ],
    ["major_version", testEntitlement("personal", { currentMajorVersion: null })],
    [
      "expiry",
      testEntitlement("pro", {
        validUntil: "2026-08-29T11:00:00.000Z",
      }),
    ],
  ] as const)("fails closed on %s expansion", (reason, entitlement) => {
    expect(validateLaunchEntitlementPolicy(entitlement)).toBe(reason);
  });

  it("builds a stable environment-scoped provisioning key", () => {
    expect(createProvisioningKey("sandbox", "entitlement_0001")).toBe(
      "ipxease:sandbox:entitlement:entitlement_0001",
    );
    expect(() => createProvisioningKey("../live", "entitlement_0001")).toThrow();
  });
});

describe("entitlement provisioning lifecycle", () => {
  it("creates once and atomically completes the local projection", async () => {
    const dependencies = fakes();
    const entitlement = testEntitlement("pro");
    const result = await provisionEntitlement(dependencies, entitlement);

    expect(result.status).toBe("provisioned");
    expect(dependencies.gateway.createLicence).toHaveBeenCalledWith(
      expect.objectContaining({
        provisioningKey: "ipxease:sandbox:entitlement:entitlement_test_0001",
        plan: "pro",
        maxDevices: 5,
      }),
    );
    expect(dependencies.store.complete).toHaveBeenCalledWith(
      expect.objectContaining({ disposition: "active", entitlement }),
    );
  });

  it("leaves Trial expiry to the first successful activation", async () => {
    const dependencies = fakes();
    const entitlement = testEntitlement("trial");

    await provisionEntitlement(dependencies, entitlement);

    expect(dependencies.gateway.createLicence).toHaveBeenCalledWith(
      expect.objectContaining({
        plan: "trial",
        expiresAt: null,
      }),
    );
  });

  it("recovers an existing vendor licence instead of creating a duplicate", async () => {
    const existing = testLicenceProjection();
    const dependencies = fakes({
      gateway: {
        findLicenceByProvisioningKey: vi.fn(async () => [existing]),
      },
    });
    const result = await provisionEntitlement(dependencies, testEntitlement("pro"));
    expect(result).toMatchObject({ status: "updated", licence: existing });
    expect(dependencies.gateway.createLicence).not.toHaveBeenCalled();
  });

  it("retrieves after an ambiguous create and completes only one successor", async () => {
    const existing = testLicenceProjection();
    const find = vi
      .fn<ProvisioningGateway["findLicenceByProvisioningKey"]>()
      .mockResolvedValueOnce([])
      .mockResolvedValueOnce([existing]);
    const dependencies = fakes({
      gateway: {
        findLicenceByProvisioningKey: find,
        createLicence: vi.fn(async () => {
          throw new KeygenAmbiguousWriteError("request_ambiguous");
        }),
      },
    });
    const result = await provisionEntitlement(dependencies, testEntitlement("pro"));
    expect(result).toMatchObject({ status: "updated", licence: existing });
    expect(dependencies.store.queueRetry).not.toHaveBeenCalled();
  });

  it("queues an unresolved ambiguous create without issuing a second write", async () => {
    const find = vi
      .fn<ProvisioningGateway["findLicenceByProvisioningKey"]>()
      .mockResolvedValueOnce([])
      .mockResolvedValueOnce([]);
    const create = vi.fn(async () => {
      throw new KeygenAmbiguousWriteError("request_ambiguous");
    });
    const dependencies = fakes({
      gateway: { findLicenceByProvisioningKey: find, createLicence: create },
    });
    await expect(provisionEntitlement(dependencies, testEntitlement("pro"))).resolves.toEqual({
      status: "queued",
      reason: "ambiguous_create",
    });
    expect(create).toHaveBeenCalledOnce();
    expect(dependencies.store.queueRetry).toHaveBeenCalledWith(
      expect.objectContaining({
        reason: "ambiguous_create",
        retryAt: "2026-08-29T12:00:30.000Z",
      }),
    );
  });

  it("moves duplicate vendor matches to manual review", async () => {
    const dependencies = fakes({
      gateway: {
        findLicenceByProvisioningKey: vi.fn(async () => [
          testLicenceProjection(),
          testLicenceProjection({
            externalLicenceId: "00000000-0000-4000-8000-000000000099",
          }),
        ]),
      },
    });
    await expect(provisionEntitlement(dependencies, testEntitlement("pro"))).resolves.toEqual({
      status: "manual_review",
      reason: "duplicate_vendor_licences",
    });
    expect(dependencies.store.markManualReview).toHaveBeenCalledWith(
      expect.objectContaining({ reason: "duplicate_vendor_licences" }),
    );
  });

  it("rejects a recovered licence on the wrong plan policy", async () => {
    const dependencies = fakes({
      gateway: {
        findLicenceByProvisioningKey: vi.fn(async () => [
          testLicenceProjection({
            externalPolicyId: TEST_POLICY_IDS.personal,
          }),
        ]),
      },
    });
    await expect(provisionEntitlement(dependencies, testEntitlement("pro"))).resolves.toEqual({
      status: "manual_review",
      reason: "policy_mismatch:vendor_policy",
    });
    expect(dependencies.gateway.updateLicence).not.toHaveBeenCalled();
  });

  it.each(["refunded", "chargeback_hold"] as const)(
    "suspends existing access on %s",
    async (state) => {
      const current = testLicenceProjection();
      const dependencies = fakes({
        store: {
          claim: vi.fn(async () => ({
            status: "acquired" as const,
            operationId: "operation_00000001",
            current,
          })),
        },
      });
      const result = await provisionEntitlement(dependencies, testEntitlement("pro", { state }));
      expect(result.status).toBe("suspended");
      expect(dependencies.gateway.suspendLicence).toHaveBeenCalledWith(
        current.externalLicenceId,
        "operation_00000001:suspend",
      );
    },
  );

  it("records out-of-order events without touching Keygen", async () => {
    const dependencies = fakes({
      store: {
        claim: vi.fn(async () => ({ status: "out_of_order" as const })),
      },
    });
    await expect(provisionEntitlement(dependencies, testEntitlement("pro"))).resolves.toEqual({
      status: "ignored_out_of_order",
    });
    expect(dependencies.gateway.createLicence).not.toHaveBeenCalled();
  });

  it("queues retryable vendor outages and does not claim completion", async () => {
    const dependencies = fakes({
      gateway: {
        findLicenceByProvisioningKey: vi.fn(async () => {
          throw new KeygenRequestError({
            kind: "unavailable",
            status: 503,
            vendorCodes: [],
            requestId: "provider_request",
            retryable: true,
            retryAfterSeconds: 2,
          });
        }),
      },
    });
    await expect(provisionEntitlement(dependencies, testEntitlement("pro"))).resolves.toEqual({
      status: "queued",
      reason: "vendor_unavailable",
    });
    expect(dependencies.store.complete).not.toHaveBeenCalled();
    expect(dependencies.store.queueRetry).toHaveBeenCalledWith(
      expect.objectContaining({
        reason: "vendor_unavailable",
        retryAt: "2026-08-29T12:00:02.000Z",
      }),
    );
  });

  it.each([
    ["payload_mismatch", { status: "manual_review", reason: "idempotency_payload_mismatch" }],
    ["busy", { status: "queued", reason: "busy" }],
  ] as const)("maps a durable %s claim without provider work", async (status, expected) => {
    const dependencies = fakes({
      store: { claim: vi.fn(async () => ({ status })) },
    });
    await expect(provisionEntitlement(dependencies, testEntitlement("pro"))).resolves.toEqual(
      expected,
    );
    expect(dependencies.gateway.findLicenceByProvisioningKey).not.toHaveBeenCalled();
  });

  it.each([null, testLicenceProjection()] as const)(
    "replays a duplicate with current projection %s",
    async (current) => {
      const dependencies = fakes({
        store: { claim: vi.fn(async () => ({ status: "duplicate" as const, current })) },
      });
      await expect(provisionEntitlement(dependencies, testEntitlement("pro"))).resolves.toEqual({
        status: "duplicate",
        licence: current,
      });
      expect(dependencies.gateway.findLicenceByProvisioningKey).not.toHaveBeenCalled();
    },
  );

  it.each([null, testLicenceProjection()] as const)(
    "records source manual review with current projection %s",
    async (current) => {
      const dependencies = fakes({
        store: {
          claim: vi.fn(async () => ({
            status: "acquired" as const,
            operationId: "operation_manual_review_0001",
            current,
          })),
        },
      });
      await expect(
        provisionEntitlement(dependencies, testEntitlement("pro", { state: "manual_review" })),
      ).resolves.toEqual({ status: "manual_review", reason: "source_manual_review" });
      expect(dependencies.store.markManualReview).toHaveBeenCalledWith(
        expect.objectContaining({
          externalLicenceIds: current === null ? [] : [current.externalLicenceId],
        }),
      );
    },
  );

  it("handles terminal states without manufacturing a vendor licence", async () => {
    await Promise.all(
      (["refunded", "chargeback_hold", "expired", "revoked"] as const).map(async (state) => {
        const dependencies = fakes();
        await expect(
          provisionEntitlement(dependencies, testEntitlement("pro", { state })),
        ).resolves.toMatchObject({
          status: state === "revoked" ? "revoked" : "expired_without_licence",
          licence: null,
        });
        expect(dependencies.gateway.createLicence).not.toHaveBeenCalled();
      }),
    );
  });

  it("retains an already-suspended licence for a chargeback hold", async () => {
    const current = testLicenceProjection({ suspended: true, status: "SUSPENDED" });
    const dependencies = fakes({
      store: {
        claim: vi.fn(async () => ({
          status: "acquired" as const,
          operationId: "operation_suspended_0001",
          current,
        })),
      },
    });
    await expect(
      provisionEntitlement(dependencies, testEntitlement("pro", { state: "chargeback_hold" })),
    ).resolves.toEqual({ status: "suspended", licence: current });
    expect(dependencies.gateway.suspendLicence).not.toHaveBeenCalled();
  });

  it("updates drifted limits, reinstates paid access, and preserves the masked suffix", async () => {
    const current = testLicenceProjection({
      suspended: true,
      status: "SUSPENDED",
      maxDevices: 4,
      keySuffix: "ABC123",
    });
    const updated = testLicenceProjection({
      suspended: true,
      status: "SUSPENDED",
      maxDevices: 5,
      keySuffix: null,
    });
    const reinstated = testLicenceProjection({
      suspended: false,
      status: "ACTIVE",
      maxDevices: 5,
      keySuffix: null,
    });
    const dependencies = fakes({
      store: {
        claim: vi.fn(async () => ({
          status: "acquired" as const,
          operationId: "operation_refresh_0001",
          current,
        })),
      },
      gateway: {
        updateLicence: vi.fn(async () => updated),
        reinstateLicence: vi.fn(async () => reinstated),
      },
    });
    await expect(
      provisionEntitlement(dependencies, testEntitlement("pro", { state: "past_due_grace" })),
    ).resolves.toMatchObject({ status: "updated", licence: { keySuffix: "ABC123" } });
    expect(dependencies.gateway.updateLicence).toHaveBeenCalledOnce();
    expect(dependencies.gateway.reinstateLicence).toHaveBeenCalledOnce();
  });

  it("moves multiple post-timeout create matches to manual review", async () => {
    const find = vi
      .fn<ProvisioningGateway["findLicenceByProvisioningKey"]>()
      .mockResolvedValueOnce([])
      .mockResolvedValueOnce([
        testLicenceProjection(),
        testLicenceProjection({
          externalLicenceId: "00000000-0000-4000-8000-000000000099",
        }),
      ]);
    const dependencies = fakes({
      gateway: {
        findLicenceByProvisioningKey: find,
        createLicence: vi.fn(async () => {
          throw new KeygenAmbiguousWriteError("request_ambiguous");
        }),
      },
    });
    await expect(provisionEntitlement(dependencies, testEntitlement("pro"))).resolves.toEqual({
      status: "manual_review",
      reason: "duplicate_vendor_licences",
    });
  });

  it("queues an ambiguous revoke as a durable terminal action", async () => {
    const current = testLicenceProjection();
    const dependencies = fakes({
      store: {
        claim: vi.fn(async () => ({
          status: "acquired" as const,
          operationId: "operation_revoke_0001",
          current,
        })),
      },
      gateway: {
        revokeLicence: vi.fn(async () => {
          throw new KeygenAmbiguousWriteError("request_ambiguous");
        }),
      },
    });
    await expect(
      provisionEntitlement(dependencies, testEntitlement("pro", { state: "revoked" })),
    ).resolves.toEqual({ status: "queued", reason: "ambiguous_terminal_action" });
  });

  it.each([
    ["source time", { sourceOccurredAt: "invalid" }],
    ["valid from", { validFrom: "invalid" }],
    ["valid until", { validUntil: "invalid" }],
    ["fractional devices", { maxDevices: 5.5 }],
    ["zero devices", { maxDevices: 0 }],
    ["excess devices", { maxDevices: 10_001 }],
  ])("rejects invalid entitlement %s before durable claim", async (_label, override) => {
    const dependencies = fakes();
    await expect(
      provisionEntitlement(dependencies, testEntitlement("pro", override)),
    ).rejects.toBeInstanceOf(TypeError);
    expect(dependencies.store.claim).not.toHaveBeenCalled();
  });
});
