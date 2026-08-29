// @vitest-environment node
// oxlint-disable typescript/no-unsafe-type-assertion -- Fixed synthetic UUIDs cross W05's branded test boundary.
// oxlint-disable vitest/require-mock-type-parameters -- Structural gateway fakes are checked through the adapter parameter type.

import { Buffer } from "node:buffer";

import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

import type {
  KeygenLicenceId,
  KeygenPolicyId,
  KeygenProvisionLicenceRequest,
} from "@/contracts/gateways/licensing";
import type { IsoDateTime, RequestId } from "@/contracts/shared";

import {
  TEST_LICENCE_ID,
  TEST_MACHINE_ID,
  TEST_NOW,
  TEST_ONLY_RAW_LICENCE_KEY,
  TEST_POLICY_IDS,
  testKeygenConfig,
  testLicenceProjection,
  testMachineProjection,
} from "../__fixtures__/keygen";
import { createCanonicalLicensingGateway } from "../server/keygen/canonical-licensing-gateway";
import { KeygenRequestError } from "../server/keygen/errors";
import { createSensitiveLicenceKey } from "../server/keygen/sensitive-licence-key";

const REQUEST_ID = "00000000-0000-4000-8000-000000000091" as RequestId;
const LICENCE_ID = TEST_LICENCE_ID as KeygenLicenceId;
const PRO_EXPIRES_AT = "2027-08-29T12:00:00.000Z" as IsoDateTime;
const TRIAL_EXPIRES_AT = "2026-09-12T12:00:00.000Z" as IsoDateTime;

type CanonicalPrimitive = Parameters<typeof createCanonicalLicensingGateway>[1];

function proProvisionRequest(): KeygenProvisionLicenceRequest {
  return {
    environment: "sandbox",
    policyId: TEST_POLICY_IDS.pro as KeygenPolicyId,
    provisioningKey: "ipxease:sandbox:entitlement:entitlement_1",
    activationLimit: 5,
    policy: {
      plan: "pro",
      use: "commercial",
      expiresAt: PRO_EXPIRES_AT,
      versionScope: { kind: "continuous" },
      offline: { mode: "none" },
    },
    requestId: REQUEST_ID,
  };
}

function provisionRequestFor(
  plan: "trial" | "personal" | "pro" | "business",
): KeygenProvisionLicenceRequest {
  if (plan === "trial") {
    return {
      environment: "sandbox",
      policyId: TEST_POLICY_IDS.trial as KeygenPolicyId,
      provisioningKey: "ipxease:sandbox:trial:trial_1",
      activationLimit: 1,
      policy: {
        plan: "trial",
        use: "evaluation",
        expiresAt: TRIAL_EXPIRES_AT,
        versionScope: { kind: "continuous" },
        updateCoverageEndsAt: TRIAL_EXPIRES_AT,
        offline: { mode: "none" },
      },
      requestId: REQUEST_ID,
    };
  }
  if (plan === "personal") {
    return {
      environment: "sandbox",
      policyId: TEST_POLICY_IDS.personal as KeygenPolicyId,
      provisioningKey: "ipxease:sandbox:entitlement:personal_1",
      activationLimit: 2,
      policy: {
        plan: "personal",
        use: "personal_non_commercial",
        versionScope: { kind: "current_major", majorVersion: 1 },
        updateCoverageEndsAt: PRO_EXPIRES_AT,
        offline: { mode: "none" },
      },
      requestId: REQUEST_ID,
    };
  }
  if (plan === "business") {
    return {
      environment: "sandbox",
      policyId: TEST_POLICY_IDS.business as KeygenPolicyId,
      provisioningKey: "ipxease:sandbox:entitlement:business_1",
      activationLimit: 10,
      policy: {
        plan: "business",
        use: "organisation_commercial",
        expiresAt: PRO_EXPIRES_AT,
        versionScope: { kind: "continuous" },
        offline: { mode: "signed_file_optional", maxOfflineSeconds: 86_400 },
      },
      requestId: REQUEST_ID,
    };
  }
  return proProvisionRequest();
}

function canonicalPrimitive(overrides: Partial<CanonicalPrimitive> = {}): CanonicalPrimitive {
  return {
    validatedConfigurationVersion: "configuration-v1",
    activateMachine: vi.fn(async () => testMachineProjection()),
    createCanonicalProvision: vi.fn(async () => testLicenceProjection()),
    deactivateMachine: vi.fn(async () => undefined),
    findLicenceByProvisioningKey: vi.fn(async () => []),
    listMachines: vi.fn(async () => [testMachineProjection()]),
    retrieveLicence: vi.fn(async () => testLicenceProjection()),
    retrieveMachine: vi.fn(async () => testMachineProjection()),
    retrieveSensitiveLicenceKey: vi.fn(async () =>
      createSensitiveLicenceKey(TEST_ONLY_RAW_LICENCE_KEY),
    ),
    revokeLicence: vi.fn(async () => undefined),
    updateLicence: vi.fn(async () => testLicenceProjection()),
    ...overrides,
  };
}

describe("canonical W05 licensing gateway adapter", () => {
  it("provisions from validated policy IDs without exposing secret material", async () => {
    const primitive = canonicalPrimitive();
    const gateway = createCanonicalLicensingGateway(testKeygenConfig(), primitive, () => TEST_NOW);

    const result = await gateway.provision(proProvisionRequest());

    expect(result).toMatchObject({
      disposition: "created",
      licence: {
        environment: "sandbox",
        licenceId: TEST_LICENCE_ID,
        policyId: TEST_POLICY_IDS.pro,
        status: "active",
        activationLimit: 5,
        activeActivationCount: 1,
      },
    });
    expect(primitive.createCanonicalProvision).toHaveBeenCalledWith({
      plan: "pro",
      provisioningKey: "ipxease:sandbox:entitlement:entitlement_1",
      expiresAt: "2027-08-29T12:00:00.000Z",
      maxDevices: 5,
      idempotencyKey: REQUEST_ID,
    });
    expect(JSON.stringify(result)).not.toContain(TEST_ONLY_RAW_LICENCE_KEY);
  });

  it("leaves Trial expiry to the first-activation policy", async () => {
    const primitive = canonicalPrimitive({
      createCanonicalProvision: vi.fn(async () =>
        testLicenceProjection({
          externalPolicyId: TEST_POLICY_IDS.trial,
          expiresAt: null,
          maxDevices: 1,
        }),
      ),
    });
    const gateway = createCanonicalLicensingGateway(testKeygenConfig(), primitive, () => TEST_NOW);
    await gateway.provision({
      environment: "sandbox",
      policyId: TEST_POLICY_IDS.trial as KeygenPolicyId,
      provisioningKey: "ipxease:sandbox:trial:trial_1",
      activationLimit: 1,
      policy: {
        plan: "trial",
        use: "evaluation",
        expiresAt: TRIAL_EXPIRES_AT,
        versionScope: { kind: "continuous" },
        updateCoverageEndsAt: TRIAL_EXPIRES_AT,
        offline: { mode: "none" },
      },
      requestId: REQUEST_ID,
    });

    expect(primitive.createCanonicalProvision).toHaveBeenCalledWith(
      expect.objectContaining({ expiresAt: null }),
    );
  });

  it("normalizes a hex device digest and rejects environment crossover", async () => {
    const primitive = canonicalPrimitive();
    const gateway = createCanonicalLicensingGateway(testKeygenConfig(), primitive, () => TEST_NOW);

    await gateway.activateMachine({
      environment: "sandbox",
      licenceId: LICENCE_ID,
      devicePublicId: "Test Mac",
      deviceBindingDigest: "11".repeat(32),
      architecture: "arm64",
      requestId: REQUEST_ID,
    });
    expect(primitive.activateMachine).toHaveBeenCalledWith(
      expect.objectContaining({
        externalLicenceId: TEST_LICENCE_ID,
        fingerprintPseudonym: Buffer.from("11".repeat(32), "hex").toString("base64url"),
      }),
    );

    await expect(gateway.getLicence("production", LICENCE_ID)).rejects.toThrow(
      "environment mismatch",
    );
  });

  it("returns a route-private secret handle that can be consumed only once", async () => {
    const gateway = createCanonicalLicensingGateway(
      testKeygenConfig(),
      canonicalPrimitive(),
      () => TEST_NOW,
    );
    const result = await gateway.retrieveOneTimeDisclosure("sandbox", LICENCE_ID, REQUEST_ID);
    expect(result.outcome).toBe("available");
    if (result.outcome !== "available") throw new Error("Expected disclosure");

    await expect(result.secret.consume(async (value) => value)).resolves.toBe(
      TEST_ONLY_RAW_LICENCE_KEY,
    );
    await expect(result.secret.consume(async (value) => value)).rejects.toThrow(
      "already been consumed",
    );
  });

  it("projects revocation without a post-revocation machine read", async () => {
    const listMachines = vi.fn(async () => {
      throw new Error("machine endpoint unavailable after revoke");
    });
    const primitive = canonicalPrimitive({ listMachines });
    const gateway = createCanonicalLicensingGateway(testKeygenConfig(), primitive, () => TEST_NOW);

    await expect(gateway.revokeLicence("sandbox", LICENCE_ID, REQUEST_ID)).resolves.toMatchObject({
      status: "revoked",
      activeActivationCount: 0,
    });
    expect(primitive.revokeLicence).toHaveBeenCalledWith(TEST_LICENCE_ID, REQUEST_ID);
    expect(listMachines).not.toHaveBeenCalled();
  });

  it("requires a validated configuration attestation", () => {
    expect(() =>
      createCanonicalLicensingGateway(
        testKeygenConfig(),
        canonicalPrimitive({ validatedConfigurationVersion: null }),
      ),
    ).toThrow("require validation");
  });

  it("rejects invalid policy capability combinations before provider work", async () => {
    const primitive = canonicalPrimitive();
    const gateway = createCanonicalLicensingGateway(testKeygenConfig(), primitive, () => TEST_NOW);
    const request = proProvisionRequest();

    await expect(
      gateway.provision({
        ...request,
        policy: {
          ...request.policy,
          offline: { mode: "bounded", maxOfflineSeconds: 3_600 },
        },
      }),
    ).rejects.toThrow("Invalid Pro licence policy semantics");
    expect(primitive.createCanonicalProvision).not.toHaveBeenCalled();
  });

  it("projects machine deactivation under the canonical identifiers", async () => {
    const primitive = canonicalPrimitive();
    const gateway = createCanonicalLicensingGateway(testKeygenConfig(), primitive, () => TEST_NOW);

    await expect(
      gateway.deactivateMachine(
        "sandbox",
        TEST_MACHINE_ID as Parameters<typeof gateway.deactivateMachine>[1],
        REQUEST_ID,
      ),
    ).resolves.toMatchObject({
      machineId: TEST_MACHINE_ID,
      status: "deactivated",
      deactivatedAt: TEST_NOW.toISOString(),
    });
  });

  it("updates drifted projections, leaves exact projections unchanged, and rejects duplicates", async () => {
    const unchangedPrimitive = canonicalPrimitive({
      findLicenceByProvisioningKey: vi.fn(async () => [
        testLicenceProjection({ expiresAt: PRO_EXPIRES_AT, maxDevices: 5 }),
      ]),
    });
    const unchanged = createCanonicalLicensingGateway(
      testKeygenConfig(),
      unchangedPrimitive,
      () => TEST_NOW,
    );
    await expect(unchanged.provision(proProvisionRequest())).resolves.toMatchObject({
      disposition: "unchanged",
    });
    expect(unchangedPrimitive.updateLicence).not.toHaveBeenCalled();

    const updatedPrimitive = canonicalPrimitive({
      findLicenceByProvisioningKey: vi.fn(async () => [
        testLicenceProjection({ expiresAt: PRO_EXPIRES_AT, maxDevices: 4 }),
      ]),
    });
    const updated = createCanonicalLicensingGateway(
      testKeygenConfig(),
      updatedPrimitive,
      () => TEST_NOW,
    );
    await expect(updated.provision(proProvisionRequest())).resolves.toMatchObject({
      disposition: "updated",
    });
    expect(updatedPrimitive.updateLicence).toHaveBeenCalledWith(
      expect.objectContaining({ maxDevices: 5, idempotencyKey: REQUEST_ID }),
    );

    const duplicatePrimitive = canonicalPrimitive({
      findLicenceByProvisioningKey: vi.fn(async () => [
        testLicenceProjection(),
        testLicenceProjection({ externalLicenceId: "00000000-0000-4000-8000-000000000099" }),
      ]),
    });
    await expect(
      createCanonicalLicensingGateway(testKeygenConfig(), duplicatePrimitive).findByProvisioningKey(
        "sandbox",
        "ipxease:sandbox:entitlement:duplicate_1",
      ),
    ).rejects.toMatchObject({ kind: "conflict" });
  });

  it("fails closed when an existing provision belongs to a different policy", async () => {
    const primitive = canonicalPrimitive({
      findLicenceByProvisioningKey: vi.fn(async () => [
        testLicenceProjection({ externalPolicyId: TEST_POLICY_IDS.personal }),
      ]),
    });
    const gateway = createCanonicalLicensingGateway(testKeygenConfig(), primitive, () => TEST_NOW);
    await expect(gateway.provision(proProvisionRequest())).rejects.toMatchObject({
      kind: "invalid_configuration",
      vendorCodes: ["RESOURCE_POLICY_MISMATCH"],
    });
    expect(primitive.updateLicence).not.toHaveBeenCalled();
  });

  it("projects optional lookup, licence lookup, and machine-list outcomes", async () => {
    const absentPrimitive = canonicalPrimitive({
      findLicenceByProvisioningKey: vi.fn(async () => []),
      retrieveLicence: vi.fn(async () => {
        throw new KeygenRequestError({
          kind: "not_found",
          status: 404,
          vendorCodes: [],
          requestId: null,
          retryable: false,
          retryAfterSeconds: null,
        });
      }),
    });
    const absent = createCanonicalLicensingGateway(
      testKeygenConfig(),
      absentPrimitive,
      () => TEST_NOW,
    );
    await expect(absent.findByProvisioningKey("sandbox", "missing_1")).resolves.toBeUndefined();
    await expect(absent.getLicence("sandbox", LICENCE_ID)).resolves.toBeUndefined();

    const primitive = canonicalPrimitive({
      findLicenceByProvisioningKey: vi.fn(async () => [testLicenceProjection()]),
      listMachines: vi.fn(async () => [
        testMachineProjection({ architecture: "future-architecture", lastSeenAt: null }),
      ]),
    });
    const gateway = createCanonicalLicensingGateway(testKeygenConfig(), primitive, () => TEST_NOW);
    await expect(gateway.findByProvisioningKey("sandbox", "existing_1")).resolves.toMatchObject({
      licenceId: TEST_LICENCE_ID,
    });
    await expect(gateway.listMachines("sandbox", LICENCE_ID)).resolves.toEqual([
      expect.objectContaining({ architecture: "unknown", status: "active" }),
    ]);
  });

  it.each([
    [false, "ACTIVE", "active"],
    [true, "ACTIVE", "suspended"],
    [false, "EXPIRED", "expired"],
    [false, "REVOKED", "revoked"],
    [false, "PENDING", "provisioning"],
    [false, "FUTURE", "manual_review"],
  ] as const)(
    "projects suspended=%s provider status %s as %s",
    async (suspended, status, expected) => {
      const primitive = canonicalPrimitive({
        retrieveLicence: vi.fn(async () => testLicenceProjection({ suspended, status })),
      });
      const gateway = createCanonicalLicensingGateway(
        testKeygenConfig(),
        primitive,
        () => TEST_NOW,
      );
      await expect(gateway.getLicence("sandbox", LICENCE_ID)).resolves.toMatchObject({
        status: expected,
      });
    },
  );

  it.each([
    "not_found",
    "authentication",
    "forbidden",
    "timeout",
    "unavailable",
    "rate_limited",
  ] as const)("maps disclosure failure %s without exposing provider detail", async (kind) => {
    const primitive = canonicalPrimitive({
      retrieveSensitiveLicenceKey: vi.fn(async () => {
        throw new KeygenRequestError({
          kind,
          status: kind === "not_found" ? 404 : 503,
          vendorCodes: ["TEST_ONLY_PROVIDER_DETAIL"],
          requestId: "provider_request_0001",
          retryable: kind === "timeout" || kind === "unavailable" || kind === "rate_limited",
          retryAfterSeconds: kind === "rate_limited" ? 11 : null,
        });
      }),
    });
    const gateway = createCanonicalLicensingGateway(testKeygenConfig(), primitive, () => TEST_NOW);
    const result = await gateway.retrieveOneTimeDisclosure("sandbox", LICENCE_ID, REQUEST_ID);
    expect(result).toEqual({
      outcome: "unavailable",
      reason:
        kind === "not_found"
          ? "not_found"
          : kind === "authentication" || kind === "forbidden"
            ? "provider_denied"
            : "temporarily_unavailable",
    });
    expect(JSON.stringify(result)).not.toContain("TEST_ONLY_PROVIDER_DETAIL");
  });

  it("rethrows disclosure and licence lookup failures outside the allowlist", async () => {
    const failure = new TypeError("test-only parser failure");
    const primitive = canonicalPrimitive({
      retrieveSensitiveLicenceKey: vi.fn(async () => {
        throw failure;
      }),
      retrieveLicence: vi.fn(async () => {
        throw failure;
      }),
    });
    const gateway = createCanonicalLicensingGateway(testKeygenConfig(), primitive, () => TEST_NOW);
    await expect(gateway.retrieveOneTimeDisclosure("sandbox", LICENCE_ID, REQUEST_ID)).rejects.toBe(
      failure,
    );
    await expect(gateway.getLicence("sandbox", LICENCE_ID)).rejects.toBe(failure);
  });

  it("accepts a canonical base64url binding and supplies a non-sensitive default label", async () => {
    const primitive = canonicalPrimitive();
    const gateway = createCanonicalLicensingGateway(testKeygenConfig(), primitive, () => TEST_NOW);
    const digest = "A".repeat(43);
    await gateway.activateMachine({
      environment: "sandbox",
      licenceId: LICENCE_ID,
      deviceBindingDigest: digest,
      architecture: "universal",
      requestId: REQUEST_ID,
    });
    expect(primitive.activateMachine).toHaveBeenCalledWith(
      expect.objectContaining({
        fingerprintPseudonym: digest,
        label: "IPXEase Mac",
        architecture: "universal",
      }),
    );
  });

  it.each([undefined, "invalid-digest"])(
    "rejects binding digest %s before activation",
    async (digest) => {
      const primitive = canonicalPrimitive();
      const gateway = createCanonicalLicensingGateway(
        testKeygenConfig(),
        primitive,
        () => TEST_NOW,
      );
      await expect(
        gateway.activateMachine({
          environment: "sandbox",
          licenceId: LICENCE_ID,
          ...(digest === undefined ? {} : { deviceBindingDigest: digest }),
          architecture: "arm64",
          requestId: REQUEST_ID,
        }),
      ).rejects.toThrow(/binding digest/u);
      expect(primitive.activateMachine).not.toHaveBeenCalled();
    },
  );

  it("rejects non-macOS machine projections and invalid provider identifiers", async () => {
    const nonMac = createCanonicalLicensingGateway(
      testKeygenConfig(),
      canonicalPrimitive({
        listMachines: vi.fn(async () => [testMachineProjection({ platform: "linux" })]),
      }),
      () => TEST_NOW,
    );
    await expect(nonMac.listMachines("sandbox", LICENCE_ID)).rejects.toMatchObject({
      kind: "invalid_response",
    });

    const invalidId = createCanonicalLicensingGateway(
      testKeygenConfig(),
      canonicalPrimitive({
        retrieveLicence: vi.fn(async () =>
          testLicenceProjection({ externalLicenceId: "not-a-provider-uuid" }),
        ),
      }),
      () => TEST_NOW,
    );
    await expect(invalidId.getLicence("sandbox", LICENCE_ID)).rejects.toThrow(
      "licence ID is invalid",
    );
  });

  it("rejects invalid request IDs and clocks before terminal provider mutation", async () => {
    const primitive = canonicalPrimitive();
    const gateway = createCanonicalLicensingGateway(testKeygenConfig(), primitive, () => TEST_NOW);
    await expect(
      gateway.revokeLicence("sandbox", LICENCE_ID, "not-a-request-id" as RequestId),
    ).rejects.toThrow("request ID is invalid");
    expect(primitive.revokeLicence).not.toHaveBeenCalled();

    const invalidClock = createCanonicalLicensingGateway(
      testKeygenConfig(),
      primitive,
      () => new Date(Number.NaN),
    );
    await expect(invalidClock.getLicence("sandbox", LICENCE_ID)).rejects.toThrow(
      "clock is invalid",
    );
  });

  it("accepts every valid launch policy, including bounded Business offline material", async () => {
    await Promise.all(
      (["trial", "personal", "pro", "business"] as const).map(async (plan) => {
        const primitive = canonicalPrimitive({
          createCanonicalProvision: vi.fn(async () =>
            testLicenceProjection({
              externalPolicyId: TEST_POLICY_IDS[plan],
              maxDevices: { trial: 1, personal: 2, pro: 5, business: 10 }[plan],
              expiresAt: plan === "trial" || plan === "personal" ? null : PRO_EXPIRES_AT,
            }),
          ),
        });
        const gateway = createCanonicalLicensingGateway(
          testKeygenConfig(),
          primitive,
          () => TEST_NOW,
        );
        await expect(gateway.provision(provisionRequestFor(plan))).resolves.toMatchObject({
          disposition: "created",
        });
      }),
    );
  });

  it.each([
    [
      "policy identity",
      { ...proProvisionRequest(), policyId: TEST_POLICY_IDS.personal as KeygenPolicyId },
      "provisioning policy mismatch",
    ],
    [
      "activation limit",
      { ...proProvisionRequest(), activationLimit: 4 },
      "provisioning policy mismatch",
    ],
    [
      "Trial use",
      {
        ...provisionRequestFor("trial"),
        policy: { ...provisionRequestFor("trial").policy, use: "commercial" },
      },
      "Invalid Trial",
    ],
    [
      "Trial offline",
      {
        ...provisionRequestFor("trial"),
        policy: {
          ...provisionRequestFor("trial").policy,
          offline: { mode: "bounded", maxOfflineSeconds: 3_600 },
        },
      },
      "Invalid Trial",
    ],
    [
      "Personal major",
      {
        ...provisionRequestFor("personal"),
        policy: {
          ...provisionRequestFor("personal").policy,
          versionScope: { kind: "current_major", majorVersion: 0 },
        },
      },
      "Invalid Personal",
    ],
    [
      "Personal offline",
      {
        ...provisionRequestFor("personal"),
        policy: {
          ...provisionRequestFor("personal").policy,
          offline: { mode: "bounded", maxOfflineSeconds: 3_600 },
        },
      },
      "Invalid Personal",
    ],
    [
      "Pro expiry",
      {
        ...proProvisionRequest(),
        policy: { ...proProvisionRequest().policy, expiresAt: "invalid" },
      },
      "Invalid Pro",
    ],
    [
      "Business offline mode",
      {
        ...provisionRequestFor("business"),
        policy: {
          ...provisionRequestFor("business").policy,
          offline: { mode: "bounded", maxOfflineSeconds: 3_600 },
        },
      },
      "Invalid Business",
    ],
    [
      "Business offline duration",
      {
        ...provisionRequestFor("business"),
        policy: {
          ...provisionRequestFor("business").policy,
          offline: { mode: "signed_file_optional", maxOfflineSeconds: 3_599 },
        },
      },
      "Invalid Business",
    ],
  ] as const)(
    "rejects invalid %s semantics before provider work",
    async (_label, rawRequest, message) => {
      const primitive = canonicalPrimitive();
      const gateway = createCanonicalLicensingGateway(
        testKeygenConfig(),
        primitive,
        () => TEST_NOW,
      );
      await expect(
        gateway.provision(rawRequest as unknown as KeygenProvisionLicenceRequest),
      ).rejects.toThrow(message);
      expect(primitive.createCanonicalProvision).not.toHaveBeenCalled();
    },
  );
});
