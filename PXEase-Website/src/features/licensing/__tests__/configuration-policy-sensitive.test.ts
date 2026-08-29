// @vitest-environment node
// oxlint-disable unicorn/consistent-function-scoping -- The policy snapshot factory is scoped to its scenario group.
// oxlint-disable vitest/require-to-throw-message -- These cases assert schema rejection rather than public error copy.

import { inspect } from "node:util";

import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

import {
  TEST_ACCOUNT_ID,
  TEST_ENVIRONMENT_ID,
  TEST_KEYGEN_PUBLIC_KEY,
  TEST_ONLY_RAW_LICENCE_KEY,
  TEST_POLICY_IDS,
  TEST_PRODUCT_ID,
  testKeygenConfig,
  testPolicyResource,
} from "../__fixtures__/keygen";
import {
  KeygenLiveMutationDisabledError,
  assertKeygenMutationAllowed,
  loadKeygenConfig,
  parseKeygenConfig,
} from "../server/keygen/config";
import { KeygenRequestError } from "../server/keygen/errors";
import { validateKeygenConfiguration } from "../server/keygen/policy-validation";
import {
  createSensitiveLicenceKey,
  maskLicenceKeySuffix,
} from "../server/keygen/sensitive-licence-key";

describe("Keygen configuration", () => {
  it("deep-freezes policy IDs and keeps the environment token non-enumerable", () => {
    const config = testKeygenConfig();

    expect(config.environmentToken).toBe("test-only-environment-token-00000000");
    expect(Object.keys(config)).not.toContain("environmentToken");
    expect(JSON.stringify(config)).not.toContain("environment-token");
    expect(Object.isFrozen(config)).toBe(true);
    expect(Object.isFrozen(config.policyIds)).toBe(true);
  });

  it("rejects environment crossover and duplicate plan policies", () => {
    expect(() => testKeygenConfig({ mode: "live", environmentCode: "sandbox" })).toThrow();
    expect(() => testKeygenConfig({ mode: "sandbox", environmentCode: "production" })).toThrow();
    expect(() =>
      testKeygenConfig({
        policyIds: { ...TEST_POLICY_IDS, pro: TEST_POLICY_IDS.personal },
      }),
    ).toThrow();
  });

  it("requires an explicit live-mutation switch", () => {
    const live = testKeygenConfig({
      mode: "live",
      environmentCode: "production",
    });
    expect(() => assertKeygenMutationAllowed(live)).toThrow(KeygenLiveMutationDisabledError);
    expect(() =>
      assertKeygenMutationAllowed(
        testKeygenConfig({
          mode: "live",
          environmentCode: "production",
          liveMutationsEnabled: true,
        }),
      ),
    ).not.toThrow();
  });

  it("rejects malformed Ed25519 keys at the configuration boundary", () => {
    const input = {
      ...testKeygenConfig(),
      environmentToken: "test-only-environment-token-00000000",
      signaturePublicKey: "not-a-public-key",
    };
    expect(() => parseKeygenConfig(input)).toThrow();
  });

  it("loads safe operational defaults while keeping every authority identifier explicit", () => {
    const config = loadKeygenConfig({
      NODE_ENV: "test",
      KEYGEN_MODE: "sandbox",
      KEYGEN_ACCOUNT_ID: TEST_ACCOUNT_ID,
      KEYGEN_PRODUCT_ID: TEST_PRODUCT_ID,
      KEYGEN_ENVIRONMENT_ID: TEST_ENVIRONMENT_ID,
      KEYGEN_ENVIRONMENT_CODE: "sandbox",
      KEYGEN_ENVIRONMENT_TOKEN: "test-only-environment-token-00000000",
      KEYGEN_TRIAL_POLICY_ID: TEST_POLICY_IDS.trial,
      KEYGEN_PERSONAL_POLICY_ID: TEST_POLICY_IDS.personal,
      KEYGEN_PRO_POLICY_ID: TEST_POLICY_IDS.pro,
      KEYGEN_BUSINESS_POLICY_ID: TEST_POLICY_IDS.business,
      KEYGEN_SIGNATURE_PUBLIC_KEY: TEST_KEYGEN_PUBLIC_KEY,
      KEYGEN_WEBHOOK_HOST: "app.ipxease.test",
    });

    expect(config).toMatchObject({
      signatureAlgorithm: "ed25519",
      webhookPath: "/api/webhooks/keygen",
      liveMutationsEnabled: false,
      timeoutMs: 5_000,
      maxResponseBytes: 1_048_576,
    });
  });
});

describe("launch policy validation", () => {
  const snapshot = () => ({
    environment: {
      id: TEST_ENVIRONMENT_ID,
      type: "environments" as const,
      attributes: {
        name: "IPXEase sandbox",
        code: "sandbox",
        isolationStrategy: "ISOLATED" as const,
        created: "2026-08-29T11:00:00.000Z",
        updated: "2026-08-29T11:30:00.000Z",
      },
    },
    productId: TEST_PRODUCT_ID,
    productName: "IPXEase",
    productUpdatedAt: "2026-08-29T11:30:00.000Z",
    policies: {
      trial: testPolicyResource("trial"),
      personal: testPolicyResource("personal"),
      pro: testPolicyResource("pro"),
      business: testPolicyResource("business"),
    },
  });

  it("accepts the exact Trial/Personal/Pro/Business launch policies", () => {
    const result = validateKeygenConfiguration(
      testKeygenConfig(),
      snapshot(),
      new Date("2026-08-29T12:00:00.000Z"),
    );
    expect(result).toMatchObject({ valid: true, drifts: [] });
  });

  it("blocks product branding and every launch-authority policy drift", () => {
    const candidate = snapshot();
    candidate.productName = "Different product";
    candidate.policies.pro = testPolicyResource("pro", {
      maxMachines: 25,
      authenticationStrategy: "NONE",
      floating: true,
      requireCheckIn: true,
      machineUniquenessStrategy: "UNIQUE_PER_LICENSE",
      expirationBasis: "FROM_FIRST_VALIDATION",
    });
    const result = validateKeygenConfiguration(testKeygenConfig(), candidate);
    expect(result.valid).toBe(false);
    expect(result.drifts.map((drift) => drift.field)).toEqual(
      expect.arrayContaining([
        "product.name",
        "maxMachines",
        "authenticationStrategy",
        "floating",
        "requireCheckIn",
        "machineUniquenessStrategy",
        "expirationBasis",
      ]),
    );
  });

  it("blocks a policy relationship with the wrong provider resource type", () => {
    const candidate = snapshot();
    candidate.policies.pro = {
      ...candidate.policies.pro,
      relationships: {
        product: {
          data: { type: "accounts", id: TEST_PRODUCT_ID },
        },
      },
    };

    const result = validateKeygenConfiguration(testKeygenConfig(), candidate);

    expect(result.valid).toBe(false);
    expect(result.drifts).toContainEqual(
      expect.objectContaining({ field: "product.type", severity: "blocking" }),
    );
  });

  it("requires isolated environments in both sandbox and live mode", () => {
    const base = snapshot();
    const candidate = {
      ...base,
      environment: {
        ...base.environment,
        attributes: {
          ...base.environment.attributes,
          isolationStrategy: "SHARED" as const,
          code: "production",
        },
      },
    };

    const result = validateKeygenConfiguration(
      testKeygenConfig({
        mode: "live",
        environmentCode: "production",
        liveMutationsEnabled: true,
      }),
      candidate,
    );

    expect(result.valid).toBe(false);
    expect(result.drifts).toContainEqual(
      expect.objectContaining({
        severity: "blocking",
        field: "environment.isolationStrategy",
      }),
    );
  });

  it("reports unsigned optional Business offline configuration as advisory", () => {
    const candidate = snapshot();
    candidate.policies.business = testPolicyResource("business", {
      scheme: null,
    });
    const result = validateKeygenConfiguration(testKeygenConfig(), candidate);
    expect(result.valid).toBe(true);
    expect(result.drifts).toContainEqual(
      expect.objectContaining({ severity: "advisory", field: "scheme" }),
    );
  });
});

describe("secret-safe values and errors", () => {
  it("redacts every implicit representation and allows one explicit consumption", () => {
    const secret = createSensitiveLicenceKey(TEST_ONLY_RAW_LICENCE_KEY);
    expect(secret.suffix).toBe("ABC123");
    expect(String(secret)).toBe("[REDACTED LICENCE KEY]");
    expect(JSON.stringify(secret)).toBe('"[REDACTED LICENCE KEY]"');
    expect(inspect(secret)).toBe("[REDACTED LICENCE KEY]");
    expect(secret.expose((key) => key.slice(-6))).toBe("ABC123");
    expect(() => secret.expose((key) => key)).toThrow(
      "Sensitive licence key has already been consumed",
    );
  });

  it("masks only a validated suffix", () => {
    expect(maskLicenceKeySuffix("ABC123")).toBe("••••‑••••‑ABC123");
    expect(() => maskLicenceKeySuffix(TEST_ONLY_RAW_LICENCE_KEY)).toThrow();
  });

  it("drops hostile vendor codes and request IDs from serialisable errors", () => {
    const error = new KeygenRequestError({
      kind: "conflict",
      status: 409,
      vendorCodes: ["MACHINE_LIMIT_EXCEEDED", TEST_ONLY_RAW_LICENCE_KEY, "line\nbreak"],
      requestId: `request:${TEST_ONLY_RAW_LICENCE_KEY}`,
      retryable: false,
      retryAfterSeconds: null,
    });
    const serialised = JSON.stringify(error);
    expect(serialised).toContain("MACHINE_LIMIT_EXCEEDED");
    expect(serialised).not.toContain(TEST_ONLY_RAW_LICENCE_KEY);
    expect(error.requestId).toMatch(/^h1_[A-Za-z0-9_-]{43}$/u);
  });
});
