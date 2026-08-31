// @vitest-environment node
// cspell:words ipxease
// oxlint-disable vitest/require-mock-type-parameters -- Fetch callback signatures are checked through the client boundary.
// oxlint-disable typescript/no-unsafe-type-assertion -- Fetch has host-specific overloads that the test adapters deliberately narrow.
// oxlint-disable typescript/no-unnecessary-type-assertion -- Explicit fetch casts document the injected platform boundary.
// oxlint-disable typescript/no-base-to-string -- The asserted request body is known to be the JSON string produced by the client.

import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

import {
  TEST_ACCOUNT_ID,
  TEST_ENVIRONMENT_ID,
  TEST_LICENCE_ID,
  TEST_MACHINE_ID,
  TEST_NOW,
  TEST_ONLY_RAW_LICENCE_KEY,
  TEST_POLICY_IDS,
  TEST_PRODUCT_ID,
  signedJsonResponse,
  testKeygenConfig,
  testKeylessLicenceResource,
  testLicenceResource,
  testMachineResource,
  testPolicyResource,
} from "../__fixtures__/keygen";
import { KeygenAmbiguousWriteError } from "../server/keygen/errors";
import {
  KeygenConfigurationNotValidatedError,
  KeygenLicensingGateway,
} from "../server/keygen/gateway";
import { KeygenHttpClient } from "../server/keygen/http-client";
import {
  KeygenOutboundPolicyError,
  createKeygenOutboundGuard,
  type KeygenOutboundGuard,
} from "../server/keygen/outbound-guard";
import { keygenLicenceDocumentSchema } from "../server/keygen/schemas";

const allowedOutboundGuard: KeygenOutboundGuard = {
  assertAllowed: vi.fn(async () => undefined),
};

function targetOf(input: RequestInfo | URL): string {
  const url = new URL(typeof input === "string" ? input : input instanceof URL ? input : input.url);
  return `${url.pathname}${url.search}`;
}

function clientWith(
  fetchImplementation: typeof fetch,
  overrides: Readonly<{
    wait?: (milliseconds: number) => Promise<void>;
    guard?: KeygenOutboundGuard;
    timeoutMs?: number;
    maxResponseBytes?: number;
  }> = {},
): KeygenHttpClient {
  return new KeygenHttpClient(
    testKeygenConfig({
      maxResponseBytes: overrides.maxResponseBytes ?? 1_024,
      timeoutMs: overrides.timeoutMs ?? 1_000,
    }),
    {
      outboundGuard: overrides.guard ?? allowedOutboundGuard,
      fetch: fetchImplementation,
      now: () => TEST_NOW,
      random: () => 0,
      wait: overrides.wait ?? (async () => undefined),
    },
  );
}

function configurationResource(
  input: RequestInfo | URL,
  overrides: Readonly<{ driftProAuthentication?: boolean }> = {},
): unknown {
  const pathname = new URL(
    typeof input === "string" ? input : input instanceof URL ? input : input.url,
  ).pathname;
  if (pathname.endsWith(`/environments/${TEST_ENVIRONMENT_ID}`)) {
    return {
      data: {
        id: TEST_ENVIRONMENT_ID,
        type: "environments",
        attributes: {
          name: "IPXEase sandbox",
          code: "sandbox",
          isolationStrategy: "ISOLATED",
          created: "2026-08-29T11:00:00.000Z",
          updated: "2026-08-29T11:30:00.000Z",
        },
      },
    };
  }
  if (pathname.endsWith(`/products/${TEST_PRODUCT_ID}`)) {
    return {
      data: {
        id: TEST_PRODUCT_ID,
        type: "products",
        attributes: {
          name: "IPXEase",
          code: "ipxease",
          metadata: {},
          created: "2026-08-29T11:00:00.000Z",
          updated: "2026-08-29T11:30:00.000Z",
        },
      },
    };
  }
  for (const plan of ["trial", "personal", "pro", "business"] as const) {
    if (pathname.endsWith(`/policies/${TEST_POLICY_IDS[plan]}`)) {
      return {
        data: testPolicyResource(
          plan,
          plan === "pro" && overrides.driftProAuthentication
            ? { authenticationStrategy: "NONE" }
            : {},
        ),
      };
    }
  }
  return null;
}

async function validatedGateway(
  operation: (input: RequestInfo | URL, init?: RequestInit) => Promise<Response>,
  input: Readonly<{
    now?: () => Date;
    driftProAuthentication?: boolean;
  }> = {},
): Promise<
  Readonly<{
    gateway: KeygenLicensingGateway;
    fetchMock: ReturnType<typeof vi.fn>;
  }>
> {
  const fetchMock = vi.fn(async (requestInput: RequestInfo | URL, init?: RequestInit) => {
    const configuration = configurationResource(requestInput, input);
    if (configuration !== null) {
      return signedJsonResponse({
        method: "GET",
        requestTarget: targetOf(requestInput),
        body: configuration,
      });
    }
    return operation(requestInput, init);
  });
  return {
    gateway: await KeygenLicensingGateway.createValidated(
      testKeygenConfig(),
      clientWith(fetchMock as typeof fetch),
      input.now ?? (() => TEST_NOW),
    ),
    fetchMock,
  };
}

function createdProLicence() {
  return testKeylessLicenceResource({
    expiry: "2027-08-29T12:00:00.000Z",
    maxMachines: 5,
    metadata: {
      ipxeaseProvisioningKey: "ipxease:sandbox:entitlement:entitlement_1",
      ipxeaseEntitlementId: "entitlement_1",
      ipxeaseOwnerKind: "user",
      ipxeaseOwnerReference: "user_1",
      ipxeaseSourceVersion: "projection_1",
    },
  });
}

describe("Keygen HTTP client", () => {
  it("sends the frozen API headers and verifies a signed response", async () => {
    const fetchMock = vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      const headers = new Headers(init?.headers);
      expect(headers.get("authorization")).toBe("Bearer test-only-environment-token-00000000");
      expect(headers.get("keygen-version")).toBe("1.8");
      expect(headers.get("keygen-environment")).toBe("sandbox");
      expect(init?.redirect).toBe("manual");
      expect(init?.credentials).toBe("omit");
      return signedJsonResponse({
        method: "GET",
        requestTarget: targetOf(input),
        body: { data: testKeylessLicenceResource() },
      });
    });
    const result = await clientWith(fetchMock as typeof fetch).request({
      method: "GET",
      path: `/licenses/${TEST_LICENCE_ID}`,
      schema: keygenLicenceDocumentSchema,
    });
    expect(result.data.id).toBe(TEST_LICENCE_ID);
    expect(fetchMock).toHaveBeenCalledOnce();
  });

  it("retries a bounded 503 GET but does not weaken signature verification", async () => {
    const waits: number[] = [];
    let calls = 0;
    const fetchMock = vi.fn(async (input: RequestInfo | URL) => {
      calls += 1;
      if (calls === 1) {
        return new Response(
          JSON.stringify({
            errors: [{ code: "TEMPORARY_PROVIDER_FAILURE" }],
          }),
          {
            status: 503,
            headers: {
              "Content-Type": "application/vnd.api+json",
              "Retry-After": "1",
            },
          },
        );
      }
      return signedJsonResponse({
        method: "GET",
        requestTarget: targetOf(input),
        body: { data: testKeylessLicenceResource() },
      });
    });
    await clientWith(fetchMock as typeof fetch, {
      timeoutMs: 5_000,
      wait: async (milliseconds) => {
        waits.push(milliseconds);
      },
    }).request({
      method: "GET",
      path: `/licenses/${TEST_LICENCE_ID}`,
      schema: keygenLicenceDocumentSchema,
    });
    expect(calls).toBe(2);
    expect(waits).toEqual([1_000]);
  });

  it.each([
    ["unsigned success", () => new Response("{}", { status: 200 }), "signature_invalid"],
    [
      "redirect",
      () =>
        new Response(null, {
          status: 302,
          headers: { Location: "https://example.invalid/" },
        }),
      "invalid_response",
    ],
  ])("rejects a %s response", async (_label, response, expectedKind) => {
    const client = clientWith(vi.fn(async () => response()) as unknown as typeof fetch);
    await expect(
      client.request({
        method: "GET",
        path: `/licenses/${TEST_LICENCE_ID}`,
        schema: keygenLicenceDocumentSchema,
        retry: "never",
      }),
    ).rejects.toMatchObject({ kind: expectedKind, retryable: false });
  });

  it("cancels a chunked response as soon as the byte limit is exceeded", async () => {
    let cancelled = false;
    const body = new ReadableStream<Uint8Array>({
      start(controller) {
        controller.enqueue(new Uint8Array(800));
        controller.enqueue(new Uint8Array(800));
      },
      cancel() {
        cancelled = true;
      },
    });
    const client = clientWith(
      vi.fn(async () => new Response(body, { status: 200 })) as unknown as typeof fetch,
    );
    await expect(
      client.request({
        method: "GET",
        path: "/licenses",
        schema: keygenLicenceDocumentSchema,
        retry: "never",
      }),
    ).rejects.toMatchObject({ kind: "invalid_response" });
    expect(cancelled).toBe(true);
  });

  it("rejects a private DNS result before fetch", async () => {
    const guard = createKeygenOutboundGuard({
      resolveAddresses: async () => ["127.0.0.1"],
      isPublicAddress: () => false,
    });
    await expect(
      guard.assertAllowed(new URL(`https://api.keygen.sh/v1/accounts/${TEST_ACCOUNT_ID}/licenses`)),
    ).rejects.toBeInstanceOf(KeygenOutboundPolicyError);
  });

  it("rejects a pre-aborted caller without starting provider work", async () => {
    const fetchMock = vi.fn(async () => new Response(null, { status: 204 }));
    const controller = new AbortController();
    controller.abort();
    await expect(
      clientWith(fetchMock as typeof fetch).request({
        method: "GET",
        path: "/licenses",
        schema: keygenLicenceDocumentSchema,
        signal: controller.signal,
      }),
    ).rejects.toMatchObject({ kind: "cancelled", retryable: false });
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("treats caller cancellation as non-retryable during fetch", async () => {
    const fetchMock = vi.fn(
      async (_input: RequestInfo | URL, init?: RequestInit) =>
        new Promise<Response>((_resolve, reject) => {
          init?.signal?.addEventListener(
            "abort",
            () => reject(new DOMException("Aborted", "AbortError")),
            { once: true },
          );
        }),
    );
    const controller = new AbortController();
    const request = clientWith(fetchMock as unknown as typeof fetch).request({
      method: "GET",
      path: "/licenses",
      schema: keygenLicenceDocumentSchema,
      signal: controller.signal,
    });
    await vi.waitFor(() => expect(fetchMock).toHaveBeenCalledOnce());
    controller.abort();
    await expect(request).rejects.toMatchObject({
      kind: "cancelled",
      retryable: false,
    });
    expect(fetchMock).toHaveBeenCalledOnce();
  });

  it("applies the absolute deadline while a response body is stalled", async () => {
    const body = new ReadableStream<Uint8Array>({
      pull: () => new Promise<never>(() => undefined),
    });
    const fetchMock = vi.fn(async () => new Response(body, { status: 200 }));
    const client = new KeygenHttpClient(
      testKeygenConfig({ timeoutMs: 250, maxResponseBytes: 1_024 }),
      {
        outboundGuard: allowedOutboundGuard,
        fetch: fetchMock as typeof fetch,
        now: () => TEST_NOW,
        random: () => 0,
      },
    );
    await expect(
      client.request({
        method: "GET",
        path: `/licenses/${TEST_LICENCE_ID}`,
        schema: keygenLicenceDocumentSchema,
      }),
    ).rejects.toMatchObject({ kind: "timeout", retryable: false });
    expect(fetchMock).toHaveBeenCalledOnce();
  });

  it("applies the absolute deadline when an injected fetch ignores cancellation", async () => {
    const fetchMock = vi.fn(async () => new Promise<Response>(() => undefined));
    const client = new KeygenHttpClient(
      testKeygenConfig({ timeoutMs: 250, maxResponseBytes: 1_024 }),
      {
        outboundGuard: allowedOutboundGuard,
        fetch: fetchMock as unknown as typeof fetch,
        now: () => TEST_NOW,
        random: () => 0,
      },
    );

    await expect(
      client.request({
        method: "GET",
        path: `/licenses/${TEST_LICENCE_ID}`,
        schema: keygenLicenceDocumentSchema,
      }),
    ).rejects.toMatchObject({ kind: "timeout", retryable: false });
    expect(fetchMock).toHaveBeenCalledOnce();
  });

  it("does not shorten a provider Retry-After beyond the request deadline", async () => {
    const waits: number[] = [];
    const fetchMock = vi.fn(
      async () =>
        new Response(JSON.stringify({ errors: [{ code: "RATE_LIMIT_EXCEEDED" }] }), {
          status: 429,
          headers: {
            "Content-Type": "application/vnd.api+json",
            "Retry-After": "600",
          },
        }),
    );
    await expect(
      clientWith(fetchMock as typeof fetch, {
        wait: async (milliseconds) => {
          waits.push(milliseconds);
        },
      }).request({
        method: "GET",
        path: "/licenses",
        schema: keygenLicenceDocumentSchema,
      }),
    ).rejects.toMatchObject({
      kind: "rate_limited",
      retryAfterSeconds: 600,
    });
    expect(fetchMock).toHaveBeenCalledOnce();
    expect(waits).toEqual([]);
  });
});

describe("Keygen licensing gateway", () => {
  it("rejects mutations from an unattested read-only gateway", async () => {
    const fetchMock = vi.fn(async () => new Response(null, { status: 204 }));
    const gateway = new KeygenLicensingGateway(
      testKeygenConfig(),
      clientWith(fetchMock as typeof fetch),
      () => TEST_NOW,
    );
    await expect(
      gateway.revokeLicence(TEST_LICENCE_ID, "operation_unvalidated_0001"),
    ).rejects.toBeInstanceOf(KeygenConfigurationNotValidatedError);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("fails the mutation-capable factory closed on blocking policy drift", async () => {
    const operation = vi.fn(async () => new Response(null, { status: 204 }));
    await expect(
      validatedGateway(operation, { driftProAuthentication: true }),
    ).rejects.toBeInstanceOf(KeygenConfigurationNotValidatedError);
    expect(operation).not.toHaveBeenCalled();
  });

  it("expires the configuration attestation before a later mutation", async () => {
    let nowMilliseconds = TEST_NOW.getTime();
    const operation = vi.fn(async () => new Response(null, { status: 204 }));
    const { gateway } = await validatedGateway(operation, {
      now: () => new Date(nowMilliseconds),
    });
    expect(gateway.validatedConfigurationVersion).toMatch(/^sha256:[a-f0-9]{64}$/u);
    nowMilliseconds += 5 * 60 * 1_000 + 1;
    await expect(
      gateway.revokeLicence(TEST_LICENCE_ID, "operation_stale_00000001"),
    ).rejects.toBeInstanceOf(KeygenConfigurationNotValidatedError);
    expect(operation).not.toHaveBeenCalled();
  });

  it("projects only a suffix and never returns the raw key in ordinary reads", async () => {
    const fetchMock = vi.fn(async (input: RequestInfo | URL) =>
      signedJsonResponse({
        method: "GET",
        requestTarget: targetOf(input),
        body: { data: testKeylessLicenceResource() },
      }),
    );
    const gateway = new KeygenLicensingGateway(
      testKeygenConfig(),
      clientWith(fetchMock as typeof fetch),
      () => TEST_NOW,
    );
    const projection = await gateway.retrieveLicence(TEST_LICENCE_ID);
    expect(projection.keySuffix).toBeNull();
    expect(JSON.stringify(projection)).not.toContain(TEST_ONLY_RAW_LICENCE_KEY);
  });

  it("creates with deterministic IPXEase metadata and the exact plan policy", async () => {
    const fetchMock = vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      expect(
        new URL(typeof input === "string" ? input : input.toString()).searchParams.get(
          "fields[licenses]",
        ),
      ).not.toContain("key");
      expect(new Headers(init?.headers).get("idempotency-key")).toBe("operation_create_00000001");
      const requestBody = JSON.parse(String(init?.body)) as {
        data: {
          attributes: { metadata: Record<string, string> };
          relationships: { policy: { data: { id: string } } };
        };
      };
      expect(requestBody.data.attributes.metadata).toEqual({
        ipxeaseProvisioningKey: "ipxease:sandbox:entitlement:entitlement_1",
        ipxeaseEntitlementId: "entitlement_1",
        ipxeaseOwnerKind: "user",
        ipxeaseOwnerReference: "user_1",
        ipxeaseSourceVersion: "projection_1",
      });
      expect(requestBody.data.relationships.policy.data.id).toBe(TEST_POLICY_IDS.pro);
      return signedJsonResponse({
        method: "POST",
        requestTarget: targetOf(input),
        body: { data: createdProLicence() },
      });
    });
    const { gateway } = await validatedGateway(fetchMock);
    await expect(
      gateway.createLicence({
        plan: "pro",
        provisioningKey: "ipxease:sandbox:entitlement:entitlement_1",
        entitlementId: "entitlement_1",
        owner: { kind: "user", id: "user_1" },
        sourceVersion: "projection_1",
        expiresAt: "2027-08-29T12:00:00.000Z",
        maxDevices: 5,
        idempotencyKey: "operation_create_00000001",
      }),
    ).resolves.toMatchObject({
      externalPolicyId: TEST_POLICY_IDS.pro,
      keySuffix: null,
    });
  });

  it("rejects a created licence attached to a different launch policy", async () => {
    const wrongPolicy = {
      ...createdProLicence(),
      relationships: {
        ...createdProLicence().relationships,
        policy: {
          data: { type: "policies", id: TEST_POLICY_IDS.personal },
        },
      },
    };
    const fetchMock = vi.fn(async (input: RequestInfo | URL) =>
      signedJsonResponse({
        method: "POST",
        requestTarget: targetOf(input),
        body: { data: wrongPolicy },
      }),
    );
    const { gateway } = await validatedGateway(fetchMock);
    await expect(
      gateway.createLicence({
        plan: "pro",
        provisioningKey: "ipxease:sandbox:entitlement:entitlement_1",
        entitlementId: "entitlement_1",
        owner: { kind: "user", id: "user_1" },
        sourceVersion: "projection_1",
        expiresAt: "2027-08-29T12:00:00.000Z",
        maxDevices: 5,
        idempotencyKey: "operation_create_00000001",
      }),
    ).rejects.toMatchObject({
      kind: "invalid_response",
      vendorCodes: ["RESOURCE_ATTRIBUTE_MISMATCH"],
    });
  });

  it("maps an ambiguous create transport failure without retrying the POST", async () => {
    const fetchMock = vi.fn(async () => {
      throw new TypeError("simulated network loss");
    });
    const { gateway } = await validatedGateway(fetchMock);
    await expect(
      gateway.createLicence({
        plan: "pro",
        provisioningKey: "ipxease:sandbox:entitlement:entitlement_1",
        entitlementId: "entitlement_1",
        owner: { kind: "user", id: "user_1" },
        sourceVersion: "projection_1",
        expiresAt: "2027-08-29T12:00:00.000Z",
        maxDevices: 5,
        idempotencyKey: "operation_create_00000001",
      }),
    ).rejects.toBeInstanceOf(KeygenAmbiguousWriteError);
    expect(fetchMock).toHaveBeenCalledOnce();
  });

  it.each([
    ["revocation", "licence"],
    ["deactivation", "machine"],
  ] as const)(
    "maps an ambiguous %s transport failure for durable reconciliation",
    async (_operationName, resource) => {
      const operation = vi.fn(async () => {
        throw new TypeError("simulated terminal connection loss");
      });
      const { gateway } = await validatedGateway(operation);

      const result =
        resource === "licence"
          ? gateway.revokeLicence(TEST_LICENCE_ID, "operation_revoke_00000001")
          : gateway.deactivateMachine(
              "00000000-0000-4000-8000-000000000052",
              "operation_deactivate_00001",
            );

      await expect(result).rejects.toBeInstanceOf(KeygenAmbiguousWriteError);
      expect(operation).toHaveBeenCalledTimes(3);
    },
  );

  it("returns only verified vendor-signed offline material within the requested bound", async () => {
    const fetchMock = vi.fn(async (input: RequestInfo | URL) =>
      signedJsonResponse({
        method: "POST",
        requestTarget: targetOf(input),
        body: {
          data: {
            id: "00000000-0000-4000-8000-000000000071",
            type: "license-files",
            attributes: {
              certificate: "VENDOR-SIGNED-OFFLINE-MATERIAL-".repeat(3),
              algorithm: "base64+ed25519",
              includes: ["entitlements", "product", "policy"],
              ttl: 3_600,
              issued: "2026-08-29T11:59:00.000Z",
              expiry: "2026-08-29T12:59:00.000Z",
            },
          },
        },
      }),
    );
    const { gateway } = await validatedGateway(fetchMock);
    await expect(
      gateway.checkOutLicenceFile({
        externalLicenceId: TEST_LICENCE_ID,
        ttlSeconds: 3_600,
        notAfter: "2026-08-29T13:00:00.000Z",
        idempotencyKey: "operation_checkout_0000001",
        algorithm: "base64+ed25519",
      }),
    ).resolves.toMatchObject({
      algorithm: "base64+ed25519",
      ttlSeconds: 3_600,
      includedRelationships: ["entitlements", "product", "policy"],
    });
  });

  it("rejects an offline response with a different algorithm or expanded TTL", async () => {
    const fetchMock = vi.fn(async (input: RequestInfo | URL) =>
      signedJsonResponse({
        method: "POST",
        requestTarget: targetOf(input),
        body: {
          data: {
            id: "00000000-0000-4000-8000-000000000071",
            type: "license-files",
            attributes: {
              certificate: "VENDOR-SIGNED-OFFLINE-MATERIAL-".repeat(3),
              algorithm: "aes-256-gcm+ed25519",
              includes: ["entitlements", "product", "policy"],
              ttl: 7_200,
              issued: "2026-08-29T11:59:00.000Z",
              expiry: "2026-08-29T13:59:00.000Z",
            },
          },
        },
      }),
    );
    const { gateway } = await validatedGateway(fetchMock);
    await expect(
      gateway.checkOutLicenceFile({
        externalLicenceId: TEST_LICENCE_ID,
        ttlSeconds: 3_600,
        notAfter: "2026-08-29T13:00:00.000Z",
        idempotencyKey: "operation_checkout_0000001",
      }),
    ).rejects.toMatchObject({
      kind: "invalid_response",
      vendorCodes: ["OFFLINE_MATERIAL_INVALID"],
    });
  });

  it("isolates sensitive key retrieval from ordinary keyless projections", async () => {
    const fetchMock = vi.fn(async (input: RequestInfo | URL) =>
      signedJsonResponse({
        method: "GET",
        requestTarget: targetOf(input),
        body: { data: testLicenceResource() },
      }),
    );
    const gateway = new KeygenLicensingGateway(
      testKeygenConfig(),
      clientWith(fetchMock as typeof fetch),
      () => TEST_NOW,
    );
    const key = await gateway.retrieveSensitiveLicenceKey(TEST_LICENCE_ID);
    expect(key.expose((value) => value)).toBe(TEST_ONLY_RAW_LICENCE_KEY);
    expect(() => key.expose((value) => value)).toThrow("already been consumed");
    expect(targetOf(fetchMock.mock.calls[0]![0] as RequestInfo | URL)).toContain("key");
  });

  it("finds only metadata-bound licences and rejects mismatched provisioning metadata", async () => {
    const provisioningKey = "ipxease:sandbox:entitlement:lookup_1";
    const resource = testKeylessLicenceResource({
      metadata: { ipxeaseProvisioningKey: provisioningKey },
    });
    const fetchMock = vi.fn(async (input: RequestInfo | URL) =>
      signedJsonResponse({
        method: "GET",
        requestTarget: targetOf(input),
        body: { data: [resource] },
      }),
    );
    const gateway = new KeygenLicensingGateway(
      testKeygenConfig(),
      clientWith(fetchMock as typeof fetch),
      () => TEST_NOW,
    );
    await expect(gateway.findLicenceByProvisioningKey(provisioningKey)).resolves.toHaveLength(1);
    const query = new URLSearchParams(
      targetOf(fetchMock.mock.calls[0]![0] as RequestInfo | URL).split("?", 2)[1],
    );
    expect(query.get("fields[licenses]")?.split(",")).not.toContain("key");

    const mismatch = new KeygenLicensingGateway(
      testKeygenConfig(),
      clientWith(
        vi.fn(async (input: RequestInfo | URL) =>
          signedJsonResponse({
            method: "GET",
            requestTarget: targetOf(input),
            body: {
              data: [
                testKeylessLicenceResource({
                  metadata: { ipxeaseProvisioningKey: "different-key" },
                }),
              ],
            },
          }),
        ) as typeof fetch,
      ),
      () => TEST_NOW,
    );
    await expect(mismatch.findLicenceByProvisioningKey(provisioningKey)).rejects.toMatchObject({
      vendorCodes: ["RESOURCE_METADATA_MISMATCH"],
    });
  });

  it("updates, suspends, and reinstates through attested idempotent mutations", async () => {
    const operation = vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      const target = targetOf(input);
      if (init?.method === "PATCH") {
        return signedJsonResponse({
          method: "PATCH",
          requestTarget: target,
          body: {
            data: testKeylessLicenceResource({
              expiry: "2028-08-29T12:00:00.000Z",
              maxMachines: 6,
            }),
          },
        });
      }
      const suspended = target.includes("/actions/suspend");
      return signedJsonResponse({
        method: "POST",
        requestTarget: target,
        body: { data: testKeylessLicenceResource({ suspended }) },
      });
    });
    const { gateway } = await validatedGateway(operation);
    await expect(
      gateway.updateLicence({
        externalLicenceId: TEST_LICENCE_ID,
        expiresAt: "2028-08-29T12:00:00.000Z",
        maxDevices: 6,
        idempotencyKey: "operation_update_00000001",
      }),
    ).resolves.toMatchObject({ maxDevices: 6, expiresAt: "2028-08-29T12:00:00.000Z" });
    await expect(
      gateway.suspendLicence(TEST_LICENCE_ID, "operation_suspend_0000001"),
    ).resolves.toMatchObject({ suspended: true });
    await expect(
      gateway.reinstateLicence(TEST_LICENCE_ID, "operation_reinstate_00001"),
    ).resolves.toMatchObject({ suspended: false });
  });

  it("maps an ambiguous licence action and rejects a contradictory action response", async () => {
    const unavailable = vi.fn(async () => {
      throw new TypeError("test-only action connection loss");
    });
    const ambiguous = await validatedGateway(unavailable);
    await expect(
      ambiguous.gateway.suspendLicence(TEST_LICENCE_ID, "operation_suspend_0000001"),
    ).rejects.toBeInstanceOf(KeygenAmbiguousWriteError);

    const contradictory = await validatedGateway(async (input) =>
      signedJsonResponse({
        method: "POST",
        requestTarget: targetOf(input),
        body: { data: testKeylessLicenceResource({ suspended: false }) },
      }),
    );
    await expect(
      contradictory.gateway.suspendLicence(TEST_LICENCE_ID, "operation_suspend_0000002"),
    ).rejects.toMatchObject({ vendorCodes: ["RESOURCE_ATTRIBUTE_MISMATCH"] });
  });

  it("lists, retrieves, and fingerprint-filters verified machine projections", async () => {
    const operation = vi.fn(async (input: RequestInfo | URL) => {
      const target = targetOf(input);
      return signedJsonResponse({
        method: "GET",
        requestTarget: target,
        body: target.includes("/machines/")
          ? { data: testMachineResource() }
          : { data: [testMachineResource(), testMachineResource({ fingerprint: "other" })] },
      });
    });
    const gateway = new KeygenLicensingGateway(
      testKeygenConfig(),
      clientWith(operation as typeof fetch),
      () => TEST_NOW,
    );
    await expect(gateway.listMachines(TEST_LICENCE_ID)).resolves.toHaveLength(2);
    await expect(gateway.retrieveMachine(TEST_MACHINE_ID)).resolves.toMatchObject({
      externalMachineId: TEST_MACHINE_ID,
      architecture: "arm64",
    });
    await expect(
      gateway.findMachineByFingerprint(TEST_LICENCE_ID, "test-only-device-fingerprint"),
    ).resolves.toHaveLength(1);
  });

  it("rejects pagination and machine relationship tampering", async () => {
    const paginated = new KeygenLicensingGateway(
      testKeygenConfig(),
      clientWith(
        vi.fn(async (input: RequestInfo | URL) =>
          signedJsonResponse({
            method: "GET",
            requestTarget: targetOf(input),
            body: {
              data: Array.from({ length: 100 }, (_, index) => ({
                ...testMachineResource(),
                id: `00000000-0000-4000-8000-${String(index + 100).padStart(12, "0")}`,
              })),
            },
          }),
        ) as typeof fetch,
        { maxResponseBytes: 100_000 },
      ),
      () => TEST_NOW,
    );
    await expect(paginated.listMachines(TEST_LICENCE_ID)).rejects.toMatchObject({
      vendorCodes: ["PAGINATION_REQUIRED"],
    });

    const wrongRelationship = {
      ...testMachineResource(),
      relationships: {
        license: {
          data: { type: "licenses", id: "00000000-0000-4000-8000-000000000099" },
        },
      },
    };
    const tampered = new KeygenLicensingGateway(
      testKeygenConfig(),
      clientWith(
        vi.fn(async (input: RequestInfo | URL) =>
          signedJsonResponse({
            method: "GET",
            requestTarget: targetOf(input),
            body: { data: [wrongRelationship] },
          }),
        ) as typeof fetch,
      ),
      () => TEST_NOW,
    );
    await expect(tampered.listMachines(TEST_LICENCE_ID)).rejects.toMatchObject({
      vendorCodes: ["RESOURCE_RELATIONSHIP_MISMATCH"],
    });
  });

  it("activates a pseudonymous machine with both explicit and absent architecture", async () => {
    const fingerprint = "A".repeat(43);
    const operation = vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      const body = JSON.parse(String(init?.body)) as {
        data: { attributes: { name: string; platform: string; metadata: Record<string, string> } };
      };
      const architecture = body.data.attributes.metadata.architecture;
      return signedJsonResponse({
        method: "POST",
        requestTarget: targetOf(input),
        body: {
          data: testMachineResource({
            fingerprint,
            name: body.data.attributes.name,
            platform: body.data.attributes.platform,
            metadata: architecture === undefined ? {} : { architecture },
          }),
        },
      });
    });
    const { gateway } = await validatedGateway(operation);
    await expect(
      gateway.activateMachine({
        externalLicenceId: TEST_LICENCE_ID,
        fingerprintPseudonym: fingerprint,
        label: "Bound Mac",
        platform: "macos",
        architecture: "arm64",
        idempotencyKey: "operation_activate_0000001",
      }),
    ).resolves.toMatchObject({ label: "Bound Mac", architecture: "arm64" });
    await expect(
      gateway.activateMachine({
        externalLicenceId: TEST_LICENCE_ID,
        fingerprintPseudonym: fingerprint,
        label: "Bound Mac",
        platform: "macos",
        architecture: null,
        idempotencyKey: "operation_activate_0000002",
      }),
    ).resolves.toMatchObject({ architecture: null });
  });

  it.each([
    ["licence ID", { externalLicenceId: "invalid" }],
    ["fingerprint", { fingerprintPseudonym: "raw-fingerprint" }],
    ["label", { label: "" }],
    ["platform", { platform: "macos\nforged" }],
    ["architecture", { architecture: "x".repeat(65) }],
  ] as const)("rejects invalid activation %s before provider work", async (_label, override) => {
    const operation = vi.fn(async () => new Response(null, { status: 204 }));
    const { gateway } = await validatedGateway(operation);
    await expect(
      gateway.activateMachine({
        externalLicenceId: TEST_LICENCE_ID,
        fingerprintPseudonym: "A".repeat(43),
        label: "Test Mac",
        platform: "macos",
        architecture: "arm64",
        idempotencyKey: "operation_activate_invalid_1",
        ...override,
      }),
    ).rejects.toBeInstanceOf(TypeError);
    expect(operation).not.toHaveBeenCalled();
  });

  it("rejects malformed update fields and a clock that moves before attestation", async () => {
    let nowMilliseconds = TEST_NOW.getTime();
    const operation = vi.fn(async () => new Response(null, { status: 204 }));
    const { gateway } = await validatedGateway(operation, {
      now: () => new Date(nowMilliseconds),
    });
    await expect(
      gateway.updateLicence({
        externalLicenceId: "invalid",
        expiresAt: null,
        maxDevices: 5,
        idempotencyKey: "operation_invalid_update_1",
      }),
    ).rejects.toBeInstanceOf(TypeError);
    await expect(
      gateway.updateLicence({
        externalLicenceId: TEST_LICENCE_ID,
        expiresAt: "invalid",
        maxDevices: 5,
        idempotencyKey: "operation_invalid_update_2",
      }),
    ).rejects.toBeInstanceOf(TypeError);
    await expect(
      gateway.updateLicence({
        externalLicenceId: TEST_LICENCE_ID,
        expiresAt: null,
        maxDevices: 0,
        idempotencyKey: "operation_invalid_update_3",
      }),
    ).rejects.toBeInstanceOf(TypeError);
    nowMilliseconds -= 60_001;
    await expect(
      gateway.revokeLicence(TEST_LICENCE_ID, "operation_clock_rollback_1"),
    ).rejects.toBeInstanceOf(KeygenConfigurationNotValidatedError);
    expect(operation).not.toHaveBeenCalled();
  });

  it.each([
    [3_599, "2026-08-29T13:00:00.000Z", "base64+ed25519"],
    [2_592_001, "2026-09-30T12:00:00.000Z", "base64+ed25519"],
    [3_600.5, "2026-08-29T13:00:00.000Z", "base64+ed25519"],
    [3_600, "invalid", "base64+ed25519"],
    [3_600, "2026-08-29T12:59:59.000Z", "base64+ed25519"],
    [3_600, "2026-08-29T13:00:00.000Z", "invalid-algorithm"],
  ] as const)(
    "rejects invalid offline request ttl=%s bound=%s algorithm=%s",
    async (ttl, bound, algorithm) => {
      const operation = vi.fn(async () => new Response(null, { status: 204 }));
      const { gateway } = await validatedGateway(operation);
      await expect(
        gateway.checkOutLicenceFile({
          externalLicenceId: TEST_LICENCE_ID,
          ttlSeconds: ttl,
          notAfter: bound,
          idempotencyKey: "operation_invalid_checkout_1",
          algorithm: algorithm as "base64+ed25519",
        }),
      ).rejects.toBeInstanceOf(TypeError);
      expect(operation).not.toHaveBeenCalled();
    },
  );

  it.each([
    ["missing include", { includes: ["entitlements", "product"] }],
    ["future issue", { issued: "2026-08-29T12:06:00.000Z" }],
    ["expired", { expiry: "2026-08-29T11:59:59.000Z" }],
    ["past entitlement", { expiry: "2026-08-29T13:01:00.000Z" }],
    ["expanded TTL", { ttl: 7_200 }],
  ] as const)("rejects offline response with %s", async (_label, override) => {
    const operation = vi.fn(async (input: RequestInfo | URL) =>
      signedJsonResponse({
        method: "POST",
        requestTarget: targetOf(input),
        body: {
          data: {
            id: "00000000-0000-4000-8000-000000000071",
            type: "license-files",
            attributes: {
              certificate: "VENDOR-SIGNED-OFFLINE-MATERIAL-".repeat(3),
              algorithm: "base64+ed25519",
              includes: ["entitlements", "product", "policy"],
              ttl: 3_600,
              issued: "2026-08-29T11:59:00.000Z",
              expiry: "2026-08-29T12:59:00.000Z",
              ...override,
            },
          },
        },
      }),
    );
    const { gateway } = await validatedGateway(operation);
    await expect(
      gateway.checkOutLicenceFile({
        externalLicenceId: TEST_LICENCE_ID,
        ttlSeconds: 3_600,
        notAfter: "2026-08-29T13:00:00.000Z",
        idempotencyKey: "operation_invalid_material_1",
      }),
    ).rejects.toMatchObject({ vendorCodes: ["OFFLINE_MATERIAL_INVALID"] });
  });
});
