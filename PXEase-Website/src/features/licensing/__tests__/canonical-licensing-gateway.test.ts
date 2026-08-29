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
});
