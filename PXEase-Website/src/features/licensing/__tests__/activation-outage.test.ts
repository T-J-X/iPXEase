// @vitest-environment node
// cspell:words pseudonymize
// oxlint-disable vitest/require-mock-type-parameters -- Interface assignment type-checks these local test doubles.
// oxlint-disable typescript/unbound-method -- Vitest spy assertions intentionally inspect interface methods.
// oxlint-disable typescript/no-unsafe-type-assertion -- Synthetic branded digest is fixed test data.

import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

import type { Sha256Digest } from "@/contracts/shared";
import {
  LICENSING_RETRY_DELAY_FALLBACK_SECONDS,
  LICENSING_RETRY_DELAY_MAX_SECONDS,
} from "@/contracts/gateways/licensing-repository";

import { TEST_LICENCE_ID, TEST_NOW, testMachineProjection } from "../__fixtures__/keygen";
import {
  activateDevice,
  pseudonymizeFingerprint,
  type ActivationGateway,
  type ActivationRequest,
  type ActivationStore,
} from "../application/activation-lifecycle";
import { deriveKeygenRetryAt } from "../application/keygen-retry-schedule";
import { decideExistingAccess, type SignedLeaseState } from "../domain/outage-grace";
import { KeygenAmbiguousWriteError, KeygenRequestError } from "../server/keygen/errors";

const PSEUDONYM_SECRET = "test-only-pseudonym-secret-at-least-32-bytes";
const PAYLOAD_DIGEST =
  "1111111111111111111111111111111111111111111111111111111111111111" as Sha256Digest;

function request(overrides: Partial<ActivationRequest> = {}): ActivationRequest {
  return {
    requestKey: "activation-request-00000001",
    localLicenceId: TEST_LICENCE_ID,
    externalLicenceId: TEST_LICENCE_ID,
    actor: { kind: "system", component: "licensing-test" },
    environment: "sandbox",
    fingerprint: "test-only-device-fingerprint",
    label: "Test Mac",
    platform: "macos",
    architecture: "arm64",
    ...overrides,
  };
}

function activationFakes(
  input: Readonly<{
    store?: Partial<ActivationStore>;
    gateway?: Partial<ActivationGateway>;
  }> = {},
) {
  const store: ActivationStore = {
    claim: vi.fn(async () => ({
      status: "acquired" as const,
      operationId: "operation_00000001",
      payloadDigest: PAYLOAD_DIGEST,
    })),
    getDurableClaim: vi.fn(async () => undefined),
    complete: vi.fn(async () => undefined),
    completeDenied: vi.fn(async () => undefined),
    queue: vi.fn(async () => undefined),
    markManualReview: vi.fn(async () => undefined),
    ...input.store,
  };
  const gateway: ActivationGateway = {
    activateMachine: vi.fn(async () => testMachineProjection()),
    findMachineByFingerprint: vi.fn(async () => []),
    ...input.gateway,
  };
  return {
    store,
    gateway,
    pseudonymSecret: PSEUDONYM_SECRET,
    now: () => TEST_NOW,
    random: () => 0,
  };
}

describe("durable Keygen retry scheduling", () => {
  it("honours provider minimums and adds bounded positive jitter", () => {
    const error = new KeygenRequestError({
      kind: "rate_limited",
      status: 429,
      vendorCodes: [],
      requestId: null,
      retryable: true,
      retryAfterSeconds: 600,
    });
    expect(deriveKeygenRetryAt(error, { now: () => TEST_NOW, random: () => 0.5 })).toBe(
      "2026-08-29T12:10:00.125Z",
    );
  });

  it("uses the canonical fallback and caps excessive provider delays", () => {
    expect(
      deriveKeygenRetryAt(new KeygenAmbiguousWriteError(null), {
        now: () => TEST_NOW,
        random: () => 0,
      }),
    ).toBe(
      new Date(TEST_NOW.getTime() + LICENSING_RETRY_DELAY_FALLBACK_SECONDS * 1_000).toISOString(),
    );
    expect(
      deriveKeygenRetryAt(
        new KeygenRequestError({
          kind: "rate_limited",
          status: 429,
          vendorCodes: [],
          requestId: null,
          retryable: true,
          retryAfterSeconds: 86_400,
        }),
        { now: () => TEST_NOW, random: () => 0.999 },
      ),
    ).toBe(new Date(TEST_NOW.getTime() + LICENSING_RETRY_DELAY_MAX_SECONDS * 1_000).toISOString());
  });

  it.each([0, -1, Number.NaN, Number.POSITIVE_INFINITY])(
    "uses the canonical fallback for an invalid provider delay %s",
    (retryAfterSeconds) => {
      const retryAt = deriveKeygenRetryAt(
        new KeygenRequestError({
          kind: "rate_limited",
          status: 429,
          vendorCodes: [],
          requestId: null,
          retryable: true,
          retryAfterSeconds,
        }),
        { now: () => TEST_NOW, random: () => 0 },
      );
      expect(retryAt).toBe("2026-08-29T12:00:30.000Z");
    },
  );

  it("fails closed on invalid scheduling dependencies", () => {
    expect(() =>
      deriveKeygenRetryAt(null, {
        now: () => new Date("invalid"),
        random: () => 0,
      }),
    ).toThrow("clock");
    for (const random of [Number.NaN, -0.1, 1]) {
      expect(() =>
        deriveKeygenRetryAt(null, { now: () => TEST_NOW, random: () => random }),
      ).toThrow("random");
    }
  });
});

describe("activation lifecycle", () => {
  it("persists only a deterministic pseudonym after successful activation", async () => {
    const dependencies = activationFakes();
    const result = await activateDevice(dependencies, request());
    expect(result.status).toBe("activated");
    const claim = vi.mocked(dependencies.store.claim).mock.calls[0]?.[0];
    expect(claim?.payload.device.deviceBindingPseudonym).toMatch(/^[A-Za-z0-9_-]{43}$/u);
    expect(JSON.stringify(claim)).not.toContain("test-only-device-fingerprint");
    expect(dependencies.gateway.activateMachine).toHaveBeenCalledWith(
      expect.objectContaining({
        fingerprintPseudonym: claim?.payload.device.deviceBindingPseudonym,
        idempotencyKey: "operation_00000001:activate",
      }),
    );
  });

  it("returns the same successful projection for an idempotent duplicate", async () => {
    const machine = testMachineProjection();
    const dependencies = activationFakes({
      store: {
        claim: vi.fn(async () => ({
          status: "duplicate" as const,
          outcome: { status: "activated" as const, machine },
        })),
      },
    });
    await expect(activateDevice(dependencies, request())).resolves.toEqual({
      status: "duplicate",
      machine,
    });
    expect(dependencies.gateway.activateMachine).not.toHaveBeenCalled();
  });

  it("replays a terminal denied duplicate without provider work", async () => {
    const dependencies = activationFakes({
      store: {
        claim: vi.fn(async () => ({
          status: "duplicate" as const,
          outcome: { status: "limit_reached" as const },
        })),
      },
    });
    await expect(activateDevice(dependencies, request())).resolves.toEqual({
      status: "limit_reached",
    });
    expect(dependencies.gateway.activateMachine).not.toHaveBeenCalled();
  });

  it("queues an in-flight duplicate without provider work", async () => {
    const dependencies = activationFakes({
      store: { claim: vi.fn(async () => ({ status: "busy" as const })) },
    });
    await expect(activateDevice(dependencies, request())).resolves.toEqual({
      status: "queued",
      reason: "busy",
    });
    expect(dependencies.gateway.activateMachine).not.toHaveBeenCalled();
  });

  it("rejects reuse of an idempotency key with a different payload", async () => {
    const dependencies = activationFakes({
      store: {
        claim: vi.fn(async () => ({ status: "payload_mismatch" as const })),
      },
    });
    await expect(activateDevice(dependencies, request())).resolves.toEqual({
      status: "request_conflict",
    });
    expect(dependencies.gateway.activateMachine).not.toHaveBeenCalled();
  });

  it("queues a whole-operation timeout without retrying in the request", async () => {
    const activate = vi.fn(async () => {
      throw new KeygenRequestError({
        kind: "timeout",
        status: null,
        vendorCodes: [],
        requestId: null,
        retryable: false,
        retryAfterSeconds: null,
      });
    });
    const dependencies = activationFakes({
      gateway: { activateMachine: activate },
    });
    await expect(activateDevice(dependencies, request())).resolves.toEqual({
      status: "queued",
      reason: "vendor_unavailable",
    });
    expect(activate).toHaveBeenCalledOnce();
    expect(dependencies.store.queue).toHaveBeenCalledWith({
      operationId: "operation_00000001",
      reason: "vendor_unavailable",
      retryAt: "2026-08-29T12:00:30.000Z",
    });
  });

  it("preserves a provider Retry-After delay at the durable activation handoff", async () => {
    const dependencies = activationFakes({
      gateway: {
        activateMachine: vi.fn(async () => {
          throw new KeygenRequestError({
            kind: "rate_limited",
            status: 429,
            vendorCodes: [],
            requestId: null,
            retryable: true,
            retryAfterSeconds: 600,
          });
        }),
      },
    });
    await expect(activateDevice(dependencies, request())).resolves.toEqual({
      status: "queued",
      reason: "vendor_unavailable",
    });
    expect(dependencies.store.queue).toHaveBeenCalledWith({
      operationId: "operation_00000001",
      reason: "vendor_unavailable",
      retryAt: "2026-08-29T12:10:00.000Z",
    });
  });

  it.each([
    ["activation_limit", "limit_reached"],
    ["fingerprint_conflict", "fingerprint_conflict"],
  ] as const)("atomically records the terminal %s race outcome", async (kind, outcome) => {
    const dependencies = activationFakes({
      gateway: {
        activateMachine: vi.fn(async () => {
          throw new KeygenRequestError({
            kind,
            status: 422,
            vendorCodes: [],
            requestId: null,
            retryable: false,
            retryAfterSeconds: null,
          });
        }),
      },
    });
    await expect(activateDevice(dependencies, request())).resolves.toEqual({
      status: outcome,
    });
    expect(dependencies.store.completeDenied).toHaveBeenCalledWith({
      operationId: "operation_00000001",
      outcome,
    });
  });

  it("recovers one machine after an ambiguous timeout", async () => {
    const machine = testMachineProjection();
    const dependencies = activationFakes({
      gateway: {
        activateMachine: vi.fn(async () => {
          throw new KeygenAmbiguousWriteError("request_ambiguous");
        }),
        findMachineByFingerprint: vi.fn(async () => [machine]),
      },
    });
    await expect(activateDevice(dependencies, request())).resolves.toEqual({
      status: "activated",
      machine,
    });
    expect(dependencies.store.complete).toHaveBeenCalledOnce();
  });

  it("moves multiple matching machines to manual review", async () => {
    const dependencies = activationFakes({
      gateway: {
        activateMachine: vi.fn(async () => {
          throw new KeygenAmbiguousWriteError("request_ambiguous");
        }),
        findMachineByFingerprint: vi.fn(async () => [
          testMachineProjection(),
          testMachineProjection({
            externalMachineId: "00000000-0000-4000-8000-000000000099",
          }),
        ]),
      },
    });
    await expect(activateDevice(dependencies, request())).resolves.toEqual({
      status: "manual_review",
    });
    expect(dependencies.store.markManualReview).toHaveBeenCalledWith(
      expect.objectContaining({
        externalMachineIds: expect.arrayContaining(["00000000-0000-4000-8000-000000000099"]),
      }),
    );
  });

  it("queues an unresolved ambiguous activation without a second write", async () => {
    const activate = vi.fn(async () => {
      throw new KeygenAmbiguousWriteError("request_ambiguous");
    });
    const dependencies = activationFakes({
      gateway: {
        activateMachine: activate,
        findMachineByFingerprint: vi.fn(async () => []),
      },
    });
    await expect(activateDevice(dependencies, request())).resolves.toEqual({
      status: "queued",
      reason: "ambiguous_activation",
    });
    expect(activate).toHaveBeenCalledOnce();
    expect(dependencies.store.queue).toHaveBeenCalledWith({
      operationId: "operation_00000001",
      reason: "ambiguous_activation",
      retryAt: "2026-08-29T12:00:30.000Z",
    });
  });

  it("rejects device tampering before the gateway call", async () => {
    const dependencies = activationFakes();
    await expect(
      activateDevice(dependencies, request({ label: "Injected\nlabel", requestKey: "too-short" })),
    ).rejects.toBeInstanceOf(TypeError);
    expect(dependencies.gateway.activateMachine).not.toHaveBeenCalled();
  });

  it.each([
    ["external ID", { externalLicenceId: "invalid" }],
    ["local ID", { localLicenceId: "invalid" }],
    ["empty fingerprint", { fingerprint: "" }],
    ["oversized fingerprint", { fingerprint: "x".repeat(4_097) }],
    ["platform", { platform: "linux" as "macos" }],
    ["architecture", { architecture: "arm64\nforged" }],
    ["empty label", { label: "" }],
  ])("rejects invalid activation %s authority before provider work", async (_label, override) => {
    const dependencies = activationFakes();
    await expect(activateDevice(dependencies, request(override))).rejects.toBeInstanceOf(TypeError);
    expect(dependencies.gateway.activateMachine).not.toHaveBeenCalled();
  });

  it("rejects a short pseudonym secret and rethrows terminal vendor failures", async () => {
    expect(() => pseudonymizeFingerprint("too-short", TEST_LICENCE_ID, "fingerprint")).toThrow(
      "at least 32 bytes",
    );

    const terminal = new KeygenRequestError({
      kind: "forbidden",
      status: 403,
      vendorCodes: [],
      requestId: null,
      retryable: false,
      retryAfterSeconds: null,
    });
    const dependencies = activationFakes({
      gateway: {
        activateMachine: vi.fn(async () => {
          throw terminal;
        }),
      },
    });
    await expect(activateDevice(dependencies, request())).rejects.toBe(terminal);
  });

  it("binds the pseudonym to both licence and fingerprint", () => {
    const first = pseudonymizeFingerprint(PSEUDONYM_SECRET, TEST_LICENCE_ID, "fingerprint-a");
    expect(pseudonymizeFingerprint(PSEUDONYM_SECRET, TEST_LICENCE_ID, "fingerprint-a")).toBe(first);
    expect(
      pseudonymizeFingerprint(
        PSEUDONYM_SECRET,
        "00000000-0000-4000-8000-000000000099",
        "fingerprint-a",
      ),
    ).not.toBe(first);
  });
});

const NOW = new Date("2026-08-29T12:00:00.000Z");
const lease: SignedLeaseState = {
  issuedAt: "2026-08-29T10:00:00.000Z",
  expiresAt: "2026-08-29T13:00:00.000Z",
  signedGraceEndsAt: "2026-08-29T14:00:00.000Z",
  lastTrustedWallClockAt: "2026-08-29T11:59:00.000Z",
  entitlementState: "active",
};

describe("outage and signed-grace state machine", () => {
  it("allows full capabilities only after successful online validation", () => {
    expect(
      decideExistingAccess({
        now: NOW,
        vendorReachable: true,
        onlineValidationSucceeded: true,
        lease: null,
      }),
    ).toMatchObject({
      status: "online",
      allowNewActivation: true,
      allowPrivilegeElevation: true,
    });
  });

  it("fails closed when the reachable authority rejects validation", () => {
    expect(
      decideExistingAccess({
        now: NOW,
        vendorReachable: true,
        onlineValidationSucceeded: false,
        lease,
      }),
    ).toEqual({
      status: "online_validation_failed",
      allowExistingCapabilities: false,
      allowNewActivation: false,
      allowPrivilegeElevation: false,
      recheckAt: null,
    });
  });

  it("permits existing bounded offline use but never activation or elevation", () => {
    expect(
      decideExistingAccess({
        now: NOW,
        vendorReachable: false,
        onlineValidationSucceeded: false,
        lease,
      }),
    ).toMatchObject({
      status: "bounded_offline",
      allowExistingCapabilities: true,
      allowNewActivation: false,
      allowPrivilegeElevation: false,
    });
  });

  it("honours only a signed grace boundary after lease expiry", () => {
    expect(
      decideExistingAccess({
        now: new Date("2026-08-29T13:30:00.000Z"),
        vendorReachable: false,
        onlineValidationSucceeded: false,
        lease,
      }).status,
    ).toBe("signed_grace");
    expect(
      decideExistingAccess({
        now: new Date("2026-08-29T14:00:01.000Z"),
        vendorReachable: false,
        onlineValidationSucceeded: false,
        lease,
      }).status,
    ).toBe("lease_expired");
  });

  it.each([
    [new Date("invalid"), lease, "clock_invalid"],
    [NOW, { ...lease, lastTrustedWallClockAt: "2026-08-29T12:02:00.000Z" }, "clock_rollback"],
    [NOW, { ...lease, entitlementState: "revoked" as const }, "entitlement_terminal"],
  ] as const)("denies invalid clock/terminal state as %s", (now, value, status) => {
    expect(
      decideExistingAccess({
        now,
        vendorReachable: false,
        onlineValidationSucceeded: false,
        lease: value,
      }).status,
    ).toBe(status);
  });
});
