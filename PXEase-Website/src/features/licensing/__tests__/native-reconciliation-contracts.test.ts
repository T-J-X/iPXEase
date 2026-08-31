// @vitest-environment node
// cspell:words ipxease
// oxlint-disable vitest/require-mock-type-parameters -- Interface assignment type-checks these local reconciliation doubles.
// oxlint-disable unicorn/consistent-function-scoping -- The helper is colocated with the reconciliation scenarios it serves.

import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

import {
  TEST_LICENCE_ID,
  TEST_NOW,
  TEST_ONLY_RAW_LICENCE_KEY,
  testLicenceProjection,
  testMachineProjection,
} from "../__fixtures__/keygen";
import {
  reconcileKeygenLicence,
  type KeygenReconciliationGateway,
  type KeygenReconciliationStore,
} from "../application/reconcile-keygen";
import {
  NATIVE_LICENSING_API_ENABLED,
  nativeActivationRequestSchema,
  nativeLicenceDtoSchema,
} from "../public/native-licence-contract";
import {
  ORGANISATION_MEMBER_DEVICE_DEACTIVATION_JOB_CONTRACT,
  type OrganisationMemberDeviceDeactivationJobV1,
} from "../public/organisation-licensing-consequences";
import { KeygenRequestError } from "../server/keygen/errors";
import { disabledNativeLicensingResponse } from "../server/native-licensing-disabled";

describe("future native boundary", () => {
  it("remains disabled with a private no-store 404", async () => {
    expect(NATIVE_LICENSING_API_ENABLED).toBe(false);
    const response = disabledNativeLicensingResponse();
    expect(response.status).toBe(404);
    expect(response.headers.get("cache-control")).toContain("private, no-store");
    expect(await response.text()).toBe("");
  });

  it("accepts only a masked licence DTO and rejects raw-key extensions", () => {
    const dto = {
      version: 1,
      licence: {
        id: "licence_local_0001",
        plan: "pro",
        state: "active",
        maskedKey: "••••‑••••‑ABC123",
        expiresAt: "2027-08-29T12:00:00.000Z",
        maximumMajorVersion: null,
        maxDevices: 5,
        activeDevices: 1,
        offlineAccess: false,
        reconciledAt: "2026-08-29T12:00:00.000Z",
      },
    };
    expect(nativeLicenceDtoSchema.safeParse(dto).success).toBe(true);
    expect(
      nativeLicenceDtoSchema.safeParse({
        ...dto,
        licence: { ...dto.licence, key: TEST_ONLY_RAW_LICENCE_KEY },
      }).success,
    ).toBe(false);
  });

  it("rejects client-supplied principal or vendor authority", () => {
    const request = {
      requestKey: "activation-request-00000001",
      fingerprint: "test-only-fingerprint",
      device: {
        label: "Test Mac",
        platform: "macos",
        architecture: "arm64",
      },
    };
    expect(nativeActivationRequestSchema.safeParse(request).success).toBe(true);
    expect(
      nativeActivationRequestSchema.safeParse({
        ...request,
        principalId: "user_1",
        keygenLicenceId: TEST_LICENCE_ID,
      }).success,
    ).toBe(false);
    expect(
      nativeActivationRequestSchema.safeParse({
        ...request,
        device: { ...request.device, platform: "windows" },
      }).success,
    ).toBe(false);
  });
});

describe("organisation consequence outbox contract", () => {
  it("carries only local references to the W17 worker", () => {
    const job: OrganisationMemberDeviceDeactivationJobV1 = {
      contract: ORGANISATION_MEMBER_DEVICE_DEACTIVATION_JOB_CONTRACT,
      kind: "deactivate_device",
      licenceId: "licence_local_0001",
      activationId: "activation_local_0001",
      membershipId: "membership_local_0001",
      consequenceRevision: "revision_0001",
      idempotencyKey: "idempotency_0001",
      requestedAt: TEST_NOW.toISOString(),
    };
    const serialised = JSON.stringify(job);
    expect(serialised).not.toMatch(/keygen|licence[_-]?key|fingerprint/iu);
    expect(job.contract).toBe("ipxease.organisation-member-device-deactivation.v1");
  });
});

describe("authoritative reconciliation", () => {
  function stores(): KeygenReconciliationStore & {
    acquireFence: ReturnType<typeof vi.fn>;
    applyAuthoritativeSnapshot: ReturnType<typeof vi.fn>;
    markVendorRevoked: ReturnType<typeof vi.fn>;
  } {
    return {
      acquireFence: vi.fn(async () => "fence_00000001"),
      applyAuthoritativeSnapshot: vi.fn(async () => "applied" as const),
      markVendorRevoked: vi.fn(async () => "applied" as const),
    };
  }

  it("applies the licence and machine snapshot together", async () => {
    const store = stores();
    const gateway: KeygenReconciliationGateway = {
      retrieveLicence: vi.fn(async () => testLicenceProjection()),
      listMachines: vi.fn(async () => [testMachineProjection()]),
    };
    await expect(
      reconcileKeygenLicence(
        { gateway, store, now: () => TEST_NOW },
        { externalLicenceId: TEST_LICENCE_ID, reason: "webhook" },
      ),
    ).resolves.toBe("reconciled");
    expect(store.applyAuthoritativeSnapshot).toHaveBeenCalledWith(
      expect.objectContaining({
        fenceToken: "fence_00000001",
        externalLicenceId: TEST_LICENCE_ID,
        reason: "webhook",
        reconciledAt: TEST_NOW.toISOString(),
      }),
    );
  });

  it("marks a missing licence revoked without making a machine-list call", async () => {
    const store = stores();
    const listMachines = vi.fn(async () => [testMachineProjection()]);
    const gateway: KeygenReconciliationGateway = {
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
      listMachines,
    };
    await expect(
      reconcileKeygenLicence(
        { gateway, store, now: () => TEST_NOW },
        { externalLicenceId: TEST_LICENCE_ID, reason: "scheduled" },
      ),
    ).resolves.toBe("revoked");
    expect(listMachines).not.toHaveBeenCalled();
    expect(store.markVendorRevoked).toHaveBeenCalledOnce();
  });

  it("does not let a stale reconciliation overwrite a newer fenced snapshot", async () => {
    const store = stores();
    vi.mocked(store.applyAuthoritativeSnapshot).mockResolvedValueOnce("stale_fence");
    const gateway: KeygenReconciliationGateway = {
      retrieveLicence: vi.fn(async () => testLicenceProjection()),
      listMachines: vi.fn(async () => [testMachineProjection()]),
    };
    await expect(
      reconcileKeygenLicence(
        { gateway, store, now: () => TEST_NOW },
        { externalLicenceId: TEST_LICENCE_ID, reason: "scheduled" },
      ),
    ).resolves.toBe("stale_fence");
  });

  it("does not mark revoked when only the machine listing is unavailable", async () => {
    const store = stores();
    const unavailable = new KeygenRequestError({
      kind: "unavailable",
      status: 503,
      vendorCodes: [],
      requestId: null,
      retryable: true,
      retryAfterSeconds: 2,
    });
    const gateway: KeygenReconciliationGateway = {
      retrieveLicence: vi.fn(async () => testLicenceProjection()),
      listMachines: vi.fn(async () => {
        throw unavailable;
      }),
    };
    await expect(
      reconcileKeygenLicence(
        { gateway, store, now: () => TEST_NOW },
        { externalLicenceId: TEST_LICENCE_ID, reason: "ambiguous_write" },
      ),
    ).rejects.toBe(unavailable);
    expect(store.markVendorRevoked).not.toHaveBeenCalled();
  });

  it("preserves a stale revocation fence and rethrows non-not-found retrieval failures", async () => {
    const stale = stores();
    vi.mocked(stale.markVendorRevoked).mockResolvedValueOnce("stale_fence");
    const missing = new KeygenRequestError({
      kind: "not_found",
      status: 404,
      vendorCodes: [],
      requestId: null,
      retryable: false,
      retryAfterSeconds: null,
    });
    await expect(
      reconcileKeygenLicence(
        {
          gateway: {
            retrieveLicence: vi.fn(async () => {
              throw missing;
            }),
            listMachines: vi.fn(async () => []),
          },
          store: stale,
          now: () => TEST_NOW,
        },
        { externalLicenceId: TEST_LICENCE_ID, reason: "scheduled" },
      ),
    ).resolves.toBe("stale_fence");

    const unavailable = new KeygenRequestError({
      kind: "unavailable",
      status: 503,
      vendorCodes: [],
      requestId: null,
      retryable: true,
      retryAfterSeconds: 5,
    });
    await expect(
      reconcileKeygenLicence(
        {
          gateway: {
            retrieveLicence: vi.fn(async () => {
              throw unavailable;
            }),
            listMachines: vi.fn(async () => []),
          },
          store: stores(),
          now: () => TEST_NOW,
        },
        { externalLicenceId: TEST_LICENCE_ID, reason: "scheduled" },
      ),
    ).rejects.toBe(unavailable);
  });
});
