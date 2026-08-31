// @vitest-environment node
// oxlint-disable vitest/require-mock-type-parameters -- Dynamic runtime isolation and stream doubles are checked through their public interfaces.

import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

import {
  KeygenRequestError,
  isKeygenRecoverableFailure,
  mapKeygenFailure,
} from "../server/keygen/errors";
import {
  KeygenOutboundPolicyError,
  createKeygenOutboundGuard,
} from "../server/keygen/outbound-guard";
import {
  LicensingBodyReadError,
  readBoundedBodyBytes,
  readBoundedUtf8Body,
} from "../server/read-bounded-body";

function keygenUrl(path = "/v1/accounts/00000000-0000-4000-8000-000000000001/licenses") {
  return new URL(`https://api.keygen.sh${path}`);
}

function streamOf(...chunks: readonly Uint8Array[]): ReadableStream<Uint8Array> {
  return new ReadableStream<Uint8Array>({
    start(controller) {
      for (const chunk of chunks) controller.enqueue(chunk);
      controller.close();
    },
  });
}

function keygenFailure(
  kind: "timeout" | "unavailable" | "cancelled",
  retryable: boolean,
): KeygenRequestError {
  return new KeygenRequestError({
    kind,
    status: null,
    vendorCodes: [],
    requestId: null,
    retryable,
    retryAfterSeconds: null,
  });
}

describe("safe Keygen failure classification", () => {
  it.each([
    [["MACHINE_LIMIT_EXCEEDED"], null, "activation_limit", false],
    [["TOO_MANY_MACHINES"], null, "activation_limit", false],
    [["FINGERPRINT_TAKEN"], null, "fingerprint_conflict", false],
    [["MACHINE_FINGERPRINT_TAKEN"], null, "fingerprint_conflict", false],
    [[], 401, "authentication", false],
    [[], 403, "forbidden", false],
    [[], 404, "not_found", false],
    [[], 409, "conflict", false],
    [[], 422, "conflict", false],
    [[], 429, "rate_limited", true],
    [[], 500, "unavailable", true],
    [[], null, "unknown", false],
  ] as const)("maps provider codes=%j status=%s", (codes, status, kind, retryable) => {
    expect(mapKeygenFailure(status, codes)).toEqual({ kind, retryable });
  });

  it("treats timeout and unavailable work as durable reconciliation candidates", () => {
    expect(isKeygenRecoverableFailure(keygenFailure("timeout", false))).toBe(true);
    expect(isKeygenRecoverableFailure(keygenFailure("unavailable", false))).toBe(true);
    expect(isKeygenRecoverableFailure(keygenFailure("cancelled", true))).toBe(false);
    expect(isKeygenRecoverableFailure(new Error("test-only non-provider failure"))).toBe(false);
  });

  it.each([null, "", "x".repeat(1_025)])(
    "drops unusable provider request identity %s",
    (requestId) => {
      const error = new KeygenRequestError({
        kind: "unknown",
        status: null,
        vendorCodes: [],
        requestId,
        retryable: false,
        retryAfterSeconds: null,
      });
      expect(error.requestId).toBeNull();
    },
  );
});

describe("bounded licensing body reads", () => {
  it.each([-1, 1.5, Number.MAX_SAFE_INTEGER + 1])(
    "rejects invalid byte limit %s",
    async (limit) => {
      await expect(readBoundedBodyBytes(null, limit)).rejects.toThrow(TypeError);
    },
  );

  it("handles absent and sequential bodies without changing bytes", async () => {
    await expect(readBoundedBodyBytes(null, 0)).resolves.toEqual(new Uint8Array());
    await expect(
      readBoundedUtf8Body(
        streamOf(new TextEncoder().encode("bounded "), new TextEncoder().encode("body")),
        12,
      ),
    ).resolves.toBe("bounded body");
  });

  it("cancels an oversized body and preserves the size classification", async () => {
    const cancel = vi.fn(async () => {
      throw new Error("test-only cancellation failure");
    });
    const body = new ReadableStream<Uint8Array>({
      pull(controller) {
        controller.enqueue(new Uint8Array([1, 2, 3]));
      },
      cancel,
    });
    await expect(readBoundedBodyBytes(body, 2)).rejects.toMatchObject({
      code: "BODY_TOO_LARGE",
    });
    expect(cancel).toHaveBeenCalledOnce();
  });

  it("normalises stream and UTF-8 decoder failures", async () => {
    const failed = new ReadableStream<Uint8Array>({
      pull() {
        throw new Error("test-only stream failure");
      },
    });
    await expect(readBoundedBodyBytes(failed, 10)).rejects.toMatchObject({
      code: "BODY_STREAM_FAILED",
    });
    await expect(readBoundedUtf8Body(streamOf(new Uint8Array([0xff])), 1)).rejects.toMatchObject({
      code: "BODY_ENCODING_INVALID",
    });
  });

  it("rejects a pre-aborted body read with a stable public code", async () => {
    const controller = new AbortController();
    controller.abort();
    await expect(
      readBoundedBodyBytes(streamOf(new Uint8Array([1])), 1, controller.signal),
    ).rejects.toEqual(
      expect.objectContaining<Partial<LicensingBodyReadError>>({
        code: "BODY_ABORTED",
      }),
    );
  });
});

describe("Keygen outbound allow-list", () => {
  it("allows only the canonical origin, account path, and public DNS result", async () => {
    const resolveAddresses = vi.fn(async () => ["203.0.113.10"]);
    const guard = createKeygenOutboundGuard({
      resolveAddresses,
      isPublicAddress: () => true,
    });
    await expect(guard.assertAllowed(keygenUrl())).resolves.toBeUndefined();
    expect(resolveAddresses).toHaveBeenCalledWith("api.keygen.sh", undefined);
  });

  it.each([
    new URL("https://example.test/v1/accounts/00000000-0000-4000-8000-000000000001"),
    keygenUrl("/v1/users"),
  ])("rejects a lexically untrusted destination %s", async (url) => {
    const guard = createKeygenOutboundGuard({
      resolveAddresses: vi.fn(async () => ["203.0.113.10"]),
      isPublicAddress: () => true,
    });
    await expect(guard.assertAllowed(url)).rejects.toBeInstanceOf(KeygenOutboundPolicyError);
  });

  it("fails closed for cancellation, resolver failure, and non-public answers", async () => {
    const aborted = new AbortController();
    aborted.abort();
    const publicGuard = createKeygenOutboundGuard({
      resolveAddresses: vi.fn(async () => ["203.0.113.10"]),
      isPublicAddress: () => true,
    });
    await expect(publicGuard.assertAllowed(keygenUrl(), aborted.signal)).rejects.toBeInstanceOf(
      KeygenOutboundPolicyError,
    );

    const failedResolver = createKeygenOutboundGuard({
      resolveAddresses: vi.fn(async () => {
        throw new Error("test-only resolver failure");
      }),
      isPublicAddress: () => true,
    });
    await expect(failedResolver.assertAllowed(keygenUrl())).rejects.toBeInstanceOf(
      KeygenOutboundPolicyError,
    );

    const privateAnswer = createKeygenOutboundGuard({
      resolveAddresses: vi.fn(async () => ["127.0.0.1"]),
      isPublicAddress: () => false,
    });
    await expect(privateAnswer.assertAllowed(keygenUrl())).rejects.toBeInstanceOf(
      KeygenOutboundPolicyError,
    );
  });

  it("rechecks cancellation after DNS resolution", async () => {
    const controller = new AbortController();
    const guard = createKeygenOutboundGuard({
      resolveAddresses: vi.fn(async () => {
        controller.abort();
        return ["203.0.113.10"];
      }),
      isPublicAddress: () => true,
    });
    await expect(guard.assertAllowed(keygenUrl(), controller.signal)).rejects.toBeInstanceOf(
      KeygenOutboundPolicyError,
    );
  });
});

describe("licensing HTTP composition runtime", () => {
  it("fails closed, freezes installed origins, permits the same value, and rejects replacement", async () => {
    vi.resetModules();
    const runtime = await import("../server/licensing-http-runtime");
    expect(() => runtime.getLicensingHttpRuntime()).toThrow("has not been installed");

    const installed = {
      trustedOrigins: ["https://app.ipxease.test"],
      allowHttpLocalhost: false,
      getRequestId: async () => "request_runtime_0001",
    };
    runtime.installLicensingHttpRuntime(installed);
    const resolved = runtime.getLicensingHttpRuntime();
    expect(resolved).not.toBe(installed);
    expect(Object.isFrozen(resolved)).toBe(true);
    expect(Object.isFrozen(resolved.trustedOrigins)).toBe(true);
    expect(await resolved.getRequestId()).toBe("request_runtime_0001");

    runtime.installLicensingHttpRuntime(resolved);
    expect(() =>
      runtime.installLicensingHttpRuntime({
        ...installed,
        getRequestId: async () => "request_runtime_0002",
      }),
    ).toThrow("already installed");
  });
});
