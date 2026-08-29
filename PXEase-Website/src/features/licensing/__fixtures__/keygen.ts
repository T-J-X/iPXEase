import { Buffer } from "node:buffer";
import { createHash, createPrivateKey, sign } from "node:crypto";

import type { KeygenConfig } from "../server/keygen/config";
import { parseKeygenConfig } from "../server/keygen/config";
import type {
  EntitlementProjection,
  KeygenLicenceProjection,
  LicencePlan,
} from "../domain/licensing-types";
import type { KeygenMachineProjection } from "../server/keygen/gateway";
import type {
  KeygenLicenceResource,
  KeygenMachineResource,
  KeygenPolicyResource,
  KeygenSensitiveLicenceResource,
} from "../server/keygen/schemas";
import { createKeygenDigestHeader, createKeygenSigningData } from "../server/keygen/signatures";

export const TEST_ACCOUNT_ID = "00000000-0000-4000-8000-000000000001";
export const TEST_PRODUCT_ID = "00000000-0000-4000-8000-000000000002";
export const TEST_ENVIRONMENT_ID = "00000000-0000-4000-8000-000000000003";
export const TEST_LICENCE_ID = "00000000-0000-4000-8000-000000000004";
export const TEST_MACHINE_ID = "00000000-0000-4000-8000-000000000005";
export const TEST_POLICY_IDS = Object.freeze({
  trial: "00000000-0000-4000-8000-000000000011",
  personal: "00000000-0000-4000-8000-000000000012",
  pro: "00000000-0000-4000-8000-000000000013",
  business: "00000000-0000-4000-8000-000000000014",
});

export const TEST_NOW = new Date("2026-08-29T12:00:00.000Z");
export const TEST_HTTP_DATE = "Sat, 29 Aug 2026 12:00:00 GMT";
export const TEST_KEYGEN_PUBLIC_KEY =
  "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a";
export const TEST_ONLY_RAW_LICENCE_KEY = "TESTONLY-KEYGEN-LICENCE-ABC123";

const TEST_KEYGEN_PRIVATE_SEED = "9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60";
const ED25519_PKCS8_PREFIX = Buffer.from("302e020100300506032b657004220420", "hex");
const TEST_KEYGEN_PRIVATE_KEY = createPrivateKey({
  key: Buffer.concat([ED25519_PKCS8_PREFIX, Buffer.from(TEST_KEYGEN_PRIVATE_SEED, "hex")]),
  format: "der",
  type: "pkcs8",
});

export function testKeygenConfig(overrides: Partial<KeygenConfig> = {}): KeygenConfig {
  return parseKeygenConfig({
    mode: "sandbox",
    accountId: TEST_ACCOUNT_ID,
    productId: TEST_PRODUCT_ID,
    environmentId: TEST_ENVIRONMENT_ID,
    environmentCode: "sandbox",
    environmentToken: "test-only-environment-token-00000000",
    policyIds: TEST_POLICY_IDS,
    signatureAlgorithm: "ed25519",
    signaturePublicKey: TEST_KEYGEN_PUBLIC_KEY,
    webhookHost: "app.ipxease.test",
    webhookPath: "/api/webhooks/keygen",
    liveMutationsEnabled: false,
    timeoutMs: 1_000,
    maxResponseBytes: 1_048_576,
    ...overrides,
  });
}

export function signedKeygenHeaders(
  input: Readonly<{
    method: string;
    requestTarget: string;
    host: string;
    body: string | Uint8Array;
    date?: string;
  }>,
): Headers {
  const rawBody =
    typeof input.body === "string" ? Buffer.from(input.body, "utf8") : Buffer.from(input.body);
  const date = input.date ?? TEST_HTTP_DATE;
  const digest = createKeygenDigestHeader(rawBody);
  const signingData = createKeygenSigningData({
    method: input.method,
    requestTarget: input.requestTarget,
    host: input.host,
    date,
    digest,
  });
  const signature = sign(null, Buffer.from(signingData, "utf8"), TEST_KEYGEN_PRIVATE_KEY).toString(
    "base64",
  );
  return new Headers({
    Date: date,
    Digest: digest,
    "Keygen-Signature": [
      `keyid="${TEST_ACCOUNT_ID}"`,
      'algorithm="ed25519"',
      `signature="${signature}"`,
      'headers="(request-target) host date digest"',
    ].join(","),
  });
}

export function signedJsonResponse(
  input: Readonly<{
    method: string;
    requestTarget: string;
    body: unknown;
    status?: number;
  }>,
): Response {
  const body = JSON.stringify(input.body);
  const headers = signedKeygenHeaders({
    method: input.method,
    requestTarget: input.requestTarget,
    host: "api.keygen.sh",
    body,
  });
  headers.set("Content-Type", "application/vnd.api+json");
  return new Response(body, { status: input.status ?? 200, headers });
}

export function testLicenceResource(
  overrides: Partial<KeygenSensitiveLicenceResource["attributes"]> = {},
): KeygenSensitiveLicenceResource {
  return {
    id: TEST_LICENCE_ID,
    type: "licenses",
    attributes: {
      name: "IPXEase test licence",
      key: TEST_ONLY_RAW_LICENCE_KEY,
      expiry: "2027-08-29T12:00:00.000Z",
      status: "ACTIVE",
      protected: true,
      suspended: false,
      scheme: "ED25519_SIGN",
      strict: true,
      floating: false,
      maxMachines: 5,
      metadata: {},
      created: "2026-08-29T11:00:00.000Z",
      updated: "2026-08-29T11:30:00.000Z",
      ...overrides,
    },
    relationships: {
      account: { data: { type: "accounts", id: TEST_ACCOUNT_ID } },
      product: { data: { type: "products", id: TEST_PRODUCT_ID } },
      policy: { data: { type: "policies", id: TEST_POLICY_IDS.pro } },
    },
  };
}

export function testKeylessLicenceResource(
  overrides: Partial<KeygenLicenceResource["attributes"]> = {},
): KeygenLicenceResource {
  return {
    id: TEST_LICENCE_ID,
    type: "licenses",
    attributes: {
      name: "IPXEase test licence",
      expiry: "2027-08-29T12:00:00.000Z",
      status: "ACTIVE",
      protected: true,
      suspended: false,
      scheme: "ED25519_SIGN",
      strict: true,
      floating: false,
      maxMachines: 5,
      metadata: {},
      created: "2026-08-29T11:00:00.000Z",
      updated: "2026-08-29T11:30:00.000Z",
      ...overrides,
    },
    relationships: {
      account: { data: { type: "accounts", id: TEST_ACCOUNT_ID } },
      product: { data: { type: "products", id: TEST_PRODUCT_ID } },
      policy: { data: { type: "policies", id: TEST_POLICY_IDS.pro } },
    },
  };
}

export function testMachineResource(
  overrides: Partial<KeygenMachineResource["attributes"]> = {},
): KeygenMachineResource {
  return {
    id: TEST_MACHINE_ID,
    type: "machines",
    attributes: {
      fingerprint: "test-only-device-fingerprint",
      name: "Test Mac",
      platform: "macos",
      lastHeartbeat: "2026-08-29T11:55:00.000Z",
      metadata: { architecture: "arm64" },
      created: "2026-08-29T11:00:00.000Z",
      updated: "2026-08-29T11:55:00.000Z",
      ...overrides,
    },
    relationships: {
      license: { data: { type: "licenses", id: TEST_LICENCE_ID } },
    },
  };
}

export function testPolicyResource(
  plan: LicencePlan,
  overrides: Partial<KeygenPolicyResource["attributes"]> = {},
): KeygenPolicyResource {
  const maxMachines = { trial: 1, personal: 2, pro: 5, business: 10 }[plan];
  return {
    id: TEST_POLICY_IDS[plan],
    type: "policies",
    attributes: {
      name: `IPXEase ${plan}`,
      duration: plan === "personal" ? null : plan === "trial" ? 1_209_600 : 31_536_000,
      strict: true,
      floating: false,
      protected: true,
      maxMachines,
      requireVersionScope: plan === "personal",
      requireCheckIn: false,
      machineUniquenessStrategy: "UNIQUE_PER_POLICY",
      expirationStrategy: "REVOKE_ACCESS",
      expirationBasis: plan === "trial" ? "FROM_FIRST_ACTIVATION" : "FROM_CREATION",
      overageStrategy: "NO_OVERAGE",
      authenticationStrategy: "TOKEN",
      scheme: "ED25519_SIGN",
      metadata: {},
      created: "2026-08-29T11:00:00.000Z",
      updated: "2026-08-29T11:30:00.000Z",
      ...overrides,
    },
    relationships: {
      product: { data: { type: "products", id: TEST_PRODUCT_ID } },
    },
  };
}

export function testEntitlement(
  plan: LicencePlan = "pro",
  overrides: Partial<EntitlementProjection> = {},
): EntitlementProjection {
  return {
    entitlementId: "entitlement_test_0001",
    sourceEventId: "event_test_0001",
    sourceOccurredAt: "2026-08-29T11:30:00.000Z",
    sourceVersion: "projection_1",
    owner:
      plan === "business"
        ? { kind: "organisation", id: "organisation_test_0001" }
        : { kind: "user", id: "user_test_0001" },
    plan,
    state: "active",
    validFrom: "2026-08-29T11:30:00.000Z",
    validUntil: plan === "personal" ? null : "2027-08-29T11:30:00.000Z",
    currentMajorVersion: plan === "personal" ? 1 : null,
    maxDevices: { trial: 1, personal: 2, pro: 5, business: 10 }[plan],
    offlineAccess: plan === "business",
    ...overrides,
  };
}

export function testLicenceProjection(
  overrides: Partial<KeygenLicenceProjection> = {},
): KeygenLicenceProjection {
  return {
    externalLicenceId: TEST_LICENCE_ID,
    externalPolicyId: TEST_POLICY_IDS.pro,
    keySuffix: "ABC123",
    status: "ACTIVE",
    suspended: false,
    expiresAt: "2027-08-29T11:30:00.000Z",
    maxDevices: 5,
    createdAt: "2026-08-29T11:00:00.000Z",
    updatedAt: "2026-08-29T11:30:00.000Z",
    ...overrides,
  };
}

export function testMachineProjection(
  overrides: Partial<KeygenMachineProjection> = {},
): KeygenMachineProjection {
  return {
    externalMachineId: TEST_MACHINE_ID,
    externalLicenceId: TEST_LICENCE_ID,
    label: "Test Mac",
    platform: "macos",
    architecture: "arm64",
    activatedAt: "2026-08-29T11:00:00.000Z",
    lastSeenAt: "2026-08-29T11:55:00.000Z",
    updatedAt: "2026-08-29T11:55:00.000Z",
    ...overrides,
  };
}

export function sha256(value: string): string {
  return createHash("sha256").update(value, "utf8").digest("hex");
}
// cspell:words ipxease keyid TESTONLY
