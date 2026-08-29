// @vitest-environment node
// cspell:words ipxease testonlyorganisationsubject testonlyprincipalsubject
// oxlint-disable vitest/require-mock-type-parameters -- Interface assignment type-checks these local application-port doubles.
// oxlint-disable typescript/unbound-method -- Vitest spy assertions intentionally inspect interface methods.

import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

import type { AuthorizationPrincipal } from "@/lib/security/authorize";
import type { SecurityAuditContext } from "@/lib/security/audit";
import { asOpaqueRateLimitSubject, type RateLimitRequest } from "@/lib/security/rate-limit";

import {
  TEST_LICENCE_ID,
  TEST_MACHINE_ID,
  TEST_NOW,
  TEST_ONLY_RAW_LICENCE_KEY,
  TEST_POLICY_IDS,
  testEntitlement,
  testLicenceProjection,
} from "../__fixtures__/keygen";
import {
  createPrincipalLicensingApplication,
  type PrincipalLicensingDependencies,
} from "../application/principal-licensing-service";
import type {
  DownloadEntitlementProjection,
  PrincipalDeviceRecord,
  PrincipalLicenceRecord,
} from "../application/principal-licensing-ports";
import type { LicenceDeviceSummary, MaskedLicenceSummary } from "../domain/licensing-types";
import { KeygenAmbiguousWriteError, KeygenRequestError } from "../server/keygen/errors";
import { createSensitiveLicenceKey } from "../server/keygen/sensitive-licence-key";

const PERSONAL_PRINCIPAL: AuthorizationPrincipal = {
  kind: "browser_session",
  subjectId: "user_test_0001",
  sessionId: "session_test_0001",
};

const SUMMARY: MaskedLicenceSummary = {
  licenceId: "licence_local_0001",
  plan: "pro",
  state: "active",
  maskedKey: "••••‑••••‑ABC123",
  issuedAt: "2026-08-29T11:00:00.000Z",
  expiresAt: "2027-08-29T11:30:00.000Z",
  updateCoverageEndsAt: null,
  maxDevices: 5,
  activeDevices: 1,
  offlineAccess: false,
  provisioningMessage: null,
  lastReconciledAt: "2026-08-29T11:59:00.000Z",
};

const DEVICE: LicenceDeviceSummary = {
  deviceId: "device_local_0001",
  label: "Test Mac",
  platform: "macos",
  architecture: "arm64",
  activatedAt: "2026-08-29T11:00:00.000Z",
  lastSeenAt: "2026-08-29T11:59:00.000Z",
  status: "active",
  isCurrentDevice: true,
};

function licenceRecord(overrides: Partial<PrincipalLicenceRecord> = {}): PrincipalLicenceRecord {
  return {
    licenceId: SUMMARY.licenceId,
    owner: { kind: "user", id: PERSONAL_PRINCIPAL.subjectId },
    authorization: {
      ownerSubjectId: PERSONAL_PRINCIPAL.subjectId,
      assignedSubjectId: PERSONAL_PRINCIPAL.subjectId,
    },
    externalLicenceId: TEST_LICENCE_ID,
    summary: SUMMARY,
    ...overrides,
  };
}

function deviceRecord(overrides: Partial<PrincipalDeviceRecord> = {}): PrincipalDeviceRecord {
  return {
    licenceId: SUMMARY.licenceId,
    owner: { kind: "user", id: PERSONAL_PRINCIPAL.subjectId },
    authorization: { ownerSubjectId: PERSONAL_PRINCIPAL.subjectId },
    device: DEVICE,
    externalMachineId: TEST_MACHINE_ID,
    ...overrides,
  };
}

function downloadProjection(
  overrides: Partial<DownloadEntitlementProjection> = {},
): DownloadEntitlementProjection {
  return {
    licenceId: SUMMARY.licenceId,
    owner: { kind: "user", id: PERSONAL_PRINCIPAL.subjectId },
    authorization: { assignedSubjectId: PERSONAL_PRINCIPAL.subjectId },
    entitlement: testEntitlement("pro"),
    compatibility: {
      productCodes: ["ipxease"],
      releaseChannels: ["stable"],
      architectures: ["arm64", "x86_64"],
      maximumMajorVersion: null,
      updateCoverageEndsAt: null,
    },
    freshness: {
      source: "keygen_reconciled_projection",
      status: "fresh",
      observedAt: "2026-08-29T11:59:00.000Z",
      staleAfter: "2026-08-29T12:05:00.000Z",
    },
    ...overrides,
  };
}

function dependencies(
  overrides: Partial<PrincipalLicensingDependencies> = {},
): PrincipalLicensingDependencies & {
  readonly auditEvents: SecurityAuditContext[];
} {
  const auditEvents: SecurityAuditContext[] = [];
  const base: PrincipalLicensingDependencies = {
    security: {
      getRequestId: async () => "request_licensing_00000001",
      verifySensitiveTransport: async () => ({ allowed: true }),
      getRateLimitSubjects: async () => ({
        principal: asOpaqueRateLimitSubject("h1_testonlyprincipalsubject00000000000000000"),
        organisation: asOpaqueRateLimitSubject("h1_testonlyorganisationsubject00000000000000"),
      }),
      resolveCurrentPrincipal: async () => ({
        authenticated: true,
        context: {
          principal: PERSONAL_PRINCIPAL,
          assurance: {
            primaryAuthenticatedAt: TEST_NOW.getTime() - 60_000,
            mfaAuthenticatedAt: TEST_NOW.getTime() - 30_000,
            mfaEnrolled: true,
            risk: "normal",
          },
        },
      }),
    },
    rateLimits: {
      consume: vi.fn(async (requests: readonly RateLimitRequest[]) =>
        requests.map((request) => ({
          key: request.key,
          allowed: true,
          remaining: 10,
          retryAfterSeconds: null,
        })),
      ),
    },
    audit: {
      emit: vi.fn(async (event) => {
        auditEvents.push(event);
      }),
    },
    readStore: {
      readCurrentLicenceForPrincipal: vi.fn(async () => licenceRecord()),
      listDevicesForPrincipal: vi.fn(async () => ({
        authorization: { ownerSubjectId: PERSONAL_PRINCIPAL.subjectId },
        devices: [DEVICE],
      })),
      readDeviceForPrincipal: vi.fn(async () => deviceRecord()),
    },
    downloadStore: {
      readForPrincipal: vi.fn(async () => downloadProjection()),
    },
    rotationStore: {
      claim: vi.fn(async () => ({ status: "busy" as const })),
      recordSuccessor: vi.fn(async () => undefined),
      complete: vi.fn(async () => SUMMARY),
      queue: vi.fn(async () => undefined),
      markManualReview: vi.fn(async () => undefined),
    },
    revocationStore: {
      claim: vi.fn(async () => ({ status: "busy" as const })),
      complete: vi.fn(async () => undefined),
      queue: vi.fn(async () => undefined),
      markManualReview: vi.fn(async () => undefined),
    },
    deactivationStore: {
      claim: vi.fn(async () => ({ status: "busy" as const })),
      complete: vi.fn(async () => undefined),
      queue: vi.fn(async () => undefined),
    },
    gateway: {
      retrieveSensitiveLicenceKey: vi.fn(async () =>
        createSensitiveLicenceKey(TEST_ONLY_RAW_LICENCE_KEY),
      ),
      findLicenceByProvisioningKey: vi.fn(async () => []),
      createLicence: vi.fn(async () => testLicenceProjection()),
      revokeLicence: vi.fn(async () => undefined),
      deactivateMachine: vi.fn(async () => undefined),
      checkOutLicenceFile: vi.fn(async () => ({
        certificate: "test-only-vendor-signed-material".repeat(4),
        algorithm: "base64+ed25519" as const,
        includedRelationships: ["entitlements", "product", "policy"],
        issuedAt: "2026-08-29T11:59:00.000Z",
        expiresAt: "2026-08-30T11:59:00.000Z",
        entitlementEndsAt: "2027-08-29T11:30:00.000Z",
        ttlSeconds: 86_400,
      })),
    },
    environmentCode: "sandbox",
    policyIds: TEST_POLICY_IDS,
    createAuditEventId: () => "audit_licensing_00000001",
    now: () => TEST_NOW,
    random: () => 0,
  };
  return Object.assign({ ...base, ...overrides }, { auditEvents });
}

describe("principal-scoped read models", () => {
  it("represents no licence as a normal nullable/absent success", async () => {
    const deps = dependencies({
      readStore: {
        readCurrentLicenceForPrincipal: vi.fn(async () => null),
        listDevicesForPrincipal: vi.fn(async () => null),
        readDeviceForPrincipal: vi.fn(async () => null),
      },
    });
    const app = createPrincipalLicensingApplication(deps);
    await expect(app.getMaskedLicenceSummary()).resolves.toMatchObject({
      state: "success",
      data: {
        summary: null,
        capabilities: {
          canReveal: false,
          canRotate: false,
          canRevoke: false,
        },
      },
    });
    await expect(app.listLicenceDevices()).resolves.toMatchObject({
      state: "success",
      data: { licence: "absent", devices: [] },
    });
  });

  it("keeps authorised actions available when no key suffix has been disclosed", async () => {
    const deps = dependencies({
      readStore: {
        readCurrentLicenceForPrincipal: vi.fn(async () =>
          licenceRecord({ summary: { ...SUMMARY, maskedKey: null } }),
        ),
        listDevicesForPrincipal: vi.fn(async () => null),
        readDeviceForPrincipal: vi.fn(async () => null),
      },
    });

    await expect(
      createPrincipalLicensingApplication(deps).getMaskedLicenceSummary(),
    ).resolves.toMatchObject({
      state: "success",
      data: {
        summary: { maskedKey: null },
        capabilities: {
          canReveal: true,
          canRotate: true,
          canRevoke: true,
        },
      },
    });
  });

  it("does not rotate a Trial before its first-activation expiry is known", async () => {
    const deps = dependencies({
      readStore: {
        readCurrentLicenceForPrincipal: vi.fn(async () =>
          licenceRecord({
            summary: {
              ...SUMMARY,
              plan: "trial",
              expiresAt: null,
              maxDevices: 1,
            },
          }),
        ),
        listDevicesForPrincipal: vi.fn(async () => null),
        readDeviceForPrincipal: vi.fn(async () => null),
      },
    });

    await expect(
      createPrincipalLicensingApplication(deps).getMaskedLicenceSummary(),
    ).resolves.toMatchObject({
      state: "success",
      data: {
        capabilities: {
          canReveal: true,
          canRotate: false,
          canRevoke: true,
        },
      },
    });
  });

  it("projects distinct reveal, rotate, and revoke capabilities", async () => {
    const cases = [
      { role: "owner", canManage: true },
      { role: "admin", canManage: false },
      { role: "member", canManage: false },
    ] as const;
    await Promise.all(
      cases.map(async (item) => {
        const principal: AuthorizationPrincipal = {
          kind: "browser_session",
          subjectId: `user_${item.role}_0001`,
          sessionId: `session_${item.role}_0001`,
          organisationId: "organisation_0001",
          role: item.role,
        };
        const deps = dependencies({
          security: {
            ...dependencies().security,
            resolveCurrentPrincipal: async () => ({
              authenticated: true,
              context: {
                principal,
                assurance: {
                  primaryAuthenticatedAt: TEST_NOW.getTime(),
                  mfaAuthenticatedAt: TEST_NOW.getTime(),
                  mfaEnrolled: true,
                  risk: "normal",
                },
              },
            }),
          },
          readStore: {
            ...dependencies().readStore,
            readCurrentLicenceForPrincipal: vi.fn(async () =>
              licenceRecord({
                owner: { kind: "organisation", id: "organisation_0001" },
                authorization: {
                  organisationId: "organisation_0001",
                  ...(item.role === "member" ? { assignedSubjectId: principal.subjectId } : {}),
                },
              }),
            ),
          },
        });
        const result = await createPrincipalLicensingApplication(deps).getMaskedLicenceSummary();
        expect(result).toMatchObject({
          state: "success",
          data: {
            capabilities: {
              canReveal: true,
              canRotate: item.canManage,
              canRevoke: item.canManage,
            },
          },
        });
      }),
    );
  });

  it("fails rotation closed during past-due grace while retaining reveal", async () => {
    const deps = dependencies({
      readStore: {
        ...dependencies().readStore,
        readCurrentLicenceForPrincipal: vi.fn(async () =>
          licenceRecord({
            summary: { ...SUMMARY, state: "past_due_grace" },
          }),
        ),
      },
    });
    await expect(
      createPrincipalLicensingApplication(deps).getMaskedLicenceSummary(),
    ).resolves.toMatchObject({
      state: "success",
      data: {
        capabilities: {
          canReveal: true,
          canRotate: false,
          canRevoke: true,
        },
      },
    });
    await expect(
      createPrincipalLicensingApplication(deps).rotateLicenceKey({
        requestKey: "rotation-request-00000001",
      }),
    ).resolves.toMatchObject({ state: "conflict" });
    expect(deps.rotationStore.claim).not.toHaveBeenCalled();
  });

  it("binds organisation links to the principal resolved at the read boundary", async () => {
    const principal: AuthorizationPrincipal = {
      kind: "browser_session",
      subjectId: "user_owner_0002",
      sessionId: "session_owner_0002",
      organisationId: "organisation_0002",
      role: "owner",
    };
    const deps = dependencies({
      security: {
        ...dependencies().security,
        resolveCurrentPrincipal: async () => ({
          authenticated: true,
          context: {
            principal,
            assurance: {
              primaryAuthenticatedAt: TEST_NOW.getTime(),
              mfaAuthenticatedAt: TEST_NOW.getTime(),
              mfaEnrolled: true,
              risk: "normal",
            },
          },
        }),
      },
      readStore: {
        readCurrentLicenceForPrincipal: vi.fn(async () =>
          licenceRecord({
            owner: { kind: "organisation", id: "organisation_0002" },
            authorization: { organisationId: "organisation_0002" },
          }),
        ),
        listDevicesForPrincipal: vi.fn(async () => ({
          authorization: { organisationId: "organisation_0002" },
          devices: [DEVICE],
        })),
        readDeviceForPrincipal: vi.fn(async () => null),
      },
    });

    await expect(
      createPrincipalLicensingApplication(deps).getOrganisationLicensingLinks(),
    ).resolves.toMatchObject({
      state: "success",
      data: {
        organisationId: "organisation_0002",
        links: {
          licence: "/account/licence",
          devices: "/account/devices",
        },
      },
    });
  });

  it("does not grant licensing links to the billing role", async () => {
    const billing: AuthorizationPrincipal = {
      kind: "browser_session",
      subjectId: "user_billing_0001",
      sessionId: "session_billing_0001",
      organisationId: "organisation_0001",
      role: "billing",
    };
    const deps = dependencies({
      security: {
        ...dependencies().security,
        resolveCurrentPrincipal: async () => ({
          authenticated: true,
          context: {
            principal: billing,
            assurance: {
              primaryAuthenticatedAt: TEST_NOW.getTime(),
              mfaEnrolled: false,
              risk: "normal",
            },
          },
        }),
      },
      readStore: {
        readCurrentLicenceForPrincipal: vi.fn(async () =>
          licenceRecord({
            owner: { kind: "organisation", id: "organisation_0001" },
            authorization: { organisationId: "organisation_0001" },
          }),
        ),
        listDevicesForPrincipal: vi.fn(async () => ({
          authorization: { organisationId: "organisation_0001" },
          devices: [DEVICE],
        })),
        readDeviceForPrincipal: vi.fn(async () => null),
      },
    });
    await expect(
      createPrincipalLicensingApplication(deps).getOrganisationLicensingLinks(),
    ).resolves.toMatchObject({
      state: "success",
      data: { organisationId: "organisation_0001", links: {} },
    });
  });

  it("maps a member assignment mismatch to the same unavailable outcome", async () => {
    const member: AuthorizationPrincipal = {
      kind: "browser_session",
      subjectId: "user_member_0001",
      sessionId: "session_member_0001",
      organisationId: "organisation_0001",
      role: "member",
    };
    const baseSecurity = dependencies().security;
    const deps = dependencies({
      security: {
        ...baseSecurity,
        resolveCurrentPrincipal: async () => ({
          authenticated: true,
          context: {
            principal: member,
            assurance: {
              primaryAuthenticatedAt: TEST_NOW.getTime(),
              mfaAuthenticatedAt: TEST_NOW.getTime(),
              mfaEnrolled: true,
              risk: "normal",
            },
          },
        }),
      },
      readStore: {
        ...dependencies().readStore,
        readCurrentLicenceForPrincipal: vi.fn(async () =>
          licenceRecord({
            owner: { kind: "organisation", id: "organisation_0001" },
            authorization: {
              organisationId: "organisation_0001",
              assignedSubjectId: "different_member",
            },
          }),
        ),
      },
    });
    const result = await createPrincipalLicensingApplication(deps).getMaskedLicenceSummary();
    expect(result).toMatchObject({
      state: "access_denied",
      problem: { code: "resource_unavailable" },
    });
  });
});

describe("reveal and mutation policy", () => {
  it.each([
    [
      "fresh_auth_required",
      {
        primaryAuthenticatedAt: TEST_NOW.getTime() - 16 * 60_000,
        mfaAuthenticatedAt: TEST_NOW.getTime() - 16 * 60_000,
        mfaEnrolled: true,
        risk: "normal" as const,
      },
    ],
    [
      "mfa_required",
      {
        primaryAuthenticatedAt: TEST_NOW.getTime() - 60_000,
        mfaEnrolled: true,
        risk: "normal" as const,
      },
    ],
  ] as const)("returns typed %s without retrieving the key", async (state, assurance) => {
    const baseSecurity = dependencies().security;
    const deps = dependencies({
      security: {
        ...baseSecurity,
        resolveCurrentPrincipal: async () => ({
          authenticated: true,
          context: { principal: PERSONAL_PRINCIPAL, assurance },
        }),
      },
    });
    const result = await createPrincipalLicensingApplication(deps).revealLicenceKey();
    expect(result.state).toBe(state);
    expect(deps.gateway.retrieveSensitiveLicenceKey).not.toHaveBeenCalled();
  });

  it("returns the key only in the dedicated ephemeral no-store result", async () => {
    const deps = dependencies();
    const result = await createPrincipalLicensingApplication(deps).revealLicenceKey();
    expect(result).toMatchObject({
      state: "revealed",
      key: TEST_ONLY_RAW_LICENCE_KEY,
      displayUntil: "2026-08-29T12:01:00.000Z",
      responsePolicy: {
        kind: "licence_secret",
        browserPersistenceAllowed: false,
        responseBodyLoggingAllowed: false,
      },
    });
    expect(JSON.stringify(SUMMARY)).not.toContain(TEST_ONLY_RAW_LICENCE_KEY);
    expect(deps.auditEvents).toContainEqual(
      expect.objectContaining({
        event: "licence.reveal",
        outcome: "succeeded",
        mfaSatisfied: true,
      }),
    );
  });

  it("returns a canonical rate-limited interruption before key lookup", async () => {
    const deps = dependencies({
      rateLimits: {
        consume: vi.fn(async (requests: readonly RateLimitRequest[]) =>
          requests.map((request) => ({
            key: request.key,
            allowed: false,
            remaining: 0,
            retryAfterSeconds: 9,
          })),
        ),
      },
    });
    const result = await createPrincipalLicensingApplication(deps).revealLicenceKey();
    expect(result).toMatchObject({
      state: "rate_limited",
      problem: { retryAfterSeconds: 9 },
    });
    expect(deps.gateway.retrieveSensitiveLicenceKey).not.toHaveBeenCalled();
  });

  it("moves a wrong-policy rotation successor to manual review before revoke", async () => {
    const deps = dependencies({
      rotationStore: {
        claim: vi.fn(async () => ({
          status: "acquired" as const,
          operationId: "operation_rotation_0001",
          current: licenceRecord(),
          entitlement: testEntitlement("pro"),
        })),
        recordSuccessor: vi.fn(async () => undefined),
        complete: vi.fn(async () => SUMMARY),
        queue: vi.fn(async () => undefined),
        markManualReview: vi.fn(async () => undefined),
      },
      gateway: {
        ...dependencies().gateway,
        findLicenceByProvisioningKey: vi.fn(async () => [
          testLicenceProjection({
            externalPolicyId: TEST_POLICY_IDS.personal,
          }),
        ]),
      },
    });
    const result = await createPrincipalLicensingApplication(deps).rotateLicenceKey({
      requestKey: "rotation-request-00000001",
    });
    expect(result.state).toBe("conflict");
    expect(deps.rotationStore.markManualReview).toHaveBeenCalledWith(
      expect.objectContaining({ reason: "successor_policy_mismatch" }),
    );
    expect(deps.gateway.revokeLicence).not.toHaveBeenCalled();
  });

  it("preserves the bounded Trial expiry when creating a rotation successor", async () => {
    const entitlement = testEntitlement("trial");
    const deps = dependencies({
      readStore: {
        readCurrentLicenceForPrincipal: vi.fn(async () =>
          licenceRecord({
            summary: {
              ...SUMMARY,
              plan: "trial",
              maxDevices: 1,
              expiresAt: entitlement.validUntil,
            },
          }),
        ),
        listDevicesForPrincipal: vi.fn(async () => null),
        readDeviceForPrincipal: vi.fn(async () => null),
      },
      rotationStore: {
        claim: vi.fn(async () => ({
          status: "acquired" as const,
          operationId: "operation_rotation_0001",
          current: licenceRecord(),
          entitlement,
        })),
        recordSuccessor: vi.fn(async () => undefined),
        complete: vi.fn(async () => SUMMARY),
        queue: vi.fn(async () => undefined),
        markManualReview: vi.fn(async () => undefined),
      },
      gateway: {
        ...dependencies().gateway,
        findLicenceByProvisioningKey: vi.fn(async () => []),
        createLicence: vi.fn(async () =>
          testLicenceProjection({
            externalPolicyId: TEST_POLICY_IDS.trial,
            expiresAt: entitlement.validUntil,
            maxDevices: 1,
          }),
        ),
      },
    });

    await createPrincipalLicensingApplication(deps).rotateLicenceKey({
      requestKey: "rotation-request-00000001",
    });

    expect(deps.gateway.createLicence).toHaveBeenCalledWith(
      expect.objectContaining({
        plan: "trial",
        expiresAt: entitlement.validUntil,
      }),
    );
  });

  it("uses the current W07 state/data.outcome mutation shape", async () => {
    const deps = dependencies({
      revocationStore: {
        claim: vi.fn(async () => ({
          status: "duplicate" as const,
          disposition: "already_revoked" as const,
        })),
        complete: vi.fn(async () => undefined),
        queue: vi.fn(async () => undefined),
        markManualReview: vi.fn(async () => undefined),
      },
    });
    await expect(
      createPrincipalLicensingApplication(deps).revokeLicence({
        requestKey: "revocation-request-0000001",
      }),
    ).resolves.toMatchObject({
      state: "success",
      data: { outcome: "already_revoked" },
    });
  });

  it("commits rotation, notification, and success audit atomically", async () => {
    const deps = dependencies({
      rotationStore: {
        claim: vi.fn(async () => ({
          status: "acquired" as const,
          operationId: "operation_rotation_0001",
          current: licenceRecord(),
          entitlement: testEntitlement("pro"),
        })),
        recordSuccessor: vi.fn(async () => undefined),
        complete: vi.fn(async () => SUMMARY),
        queue: vi.fn(async () => undefined),
        markManualReview: vi.fn(async () => undefined),
      },
      gateway: {
        ...dependencies().gateway,
        findLicenceByProvisioningKey: vi.fn(async () => [testLicenceProjection()]),
      },
    });
    await expect(
      createPrincipalLicensingApplication(deps).rotateLicenceKey({
        requestKey: "rotation-request-00000001",
      }),
    ).resolves.toMatchObject({
      state: "success",
      data: { outcome: "rotated" },
    });
    expect(deps.rotationStore.complete).toHaveBeenCalledWith(
      expect.objectContaining({
        operationId: "operation_rotation_0001",
        notification: expect.objectContaining({
          eventKey: "operation_rotation_0001",
          event: "licence_rotated",
        }),
        audit: expect.objectContaining({
          event: "licence.rotate",
          outcome: "succeeded",
        }),
      }),
    );
  });

  it("queues an ambiguous revocation for reconciliation", async () => {
    const deps = dependencies({
      revocationStore: {
        claim: vi.fn(async () => ({
          status: "acquired" as const,
          operationId: "operation_revocation_0001",
          current: licenceRecord(),
        })),
        complete: vi.fn(async () => undefined),
        queue: vi.fn(async () => undefined),
        markManualReview: vi.fn(async () => undefined),
      },
      gateway: {
        ...dependencies().gateway,
        revokeLicence: vi.fn(async () => {
          throw new KeygenAmbiguousWriteError(null);
        }),
      },
    });
    await createPrincipalLicensingApplication(deps).revokeLicence({
      requestKey: "revocation-request-0000001",
    });
    expect(deps.revocationStore.queue).toHaveBeenCalledWith({
      operationId: "operation_revocation_0001",
      reason: "ambiguous_revoke",
      retryAt: "2026-08-29T12:00:30.000Z",
    });
    expect(deps.revocationStore.markManualReview).not.toHaveBeenCalled();
  });

  it("preserves provider Retry-After when queueing a principal revocation", async () => {
    const deps = dependencies({
      revocationStore: {
        claim: vi.fn(async () => ({
          status: "acquired" as const,
          operationId: "operation_revocation_0001",
          current: licenceRecord(),
        })),
        complete: vi.fn(async () => undefined),
        queue: vi.fn(async () => undefined),
        markManualReview: vi.fn(async () => undefined),
      },
      gateway: {
        ...dependencies().gateway,
        revokeLicence: vi.fn(async () => {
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
    await expect(
      createPrincipalLicensingApplication(deps).revokeLicence({
        requestKey: "revocation-request-0000001",
      }),
    ).resolves.toMatchObject({
      state: "error",
      problem: { retryAfterSeconds: 600 },
    });
    expect(deps.revocationStore.queue).toHaveBeenCalledWith({
      operationId: "operation_revocation_0001",
      reason: "vendor_unavailable",
      retryAt: "2026-08-29T12:10:00.000Z",
    });
  });

  it("queues an ambiguous device deactivation for reconciliation", async () => {
    const deps = dependencies({
      deactivationStore: {
        claim: vi.fn(async () => ({
          status: "acquired" as const,
          operationId: "operation_deactivation_0001",
          device: deviceRecord(),
        })),
        complete: vi.fn(async () => undefined),
        queue: vi.fn(async () => undefined),
      },
      gateway: {
        ...dependencies().gateway,
        deactivateMachine: vi.fn(async () => {
          throw new KeygenAmbiguousWriteError(null);
        }),
      },
    });

    await createPrincipalLicensingApplication(deps).deactivateLicenceDevice({
      deviceId: DEVICE.deviceId,
      requestKey: "deactivation-request-00001",
    });

    expect(deps.deactivationStore.queue).toHaveBeenCalledWith({
      operationId: "operation_deactivation_0001",
      reason: "ambiguous_deactivation",
      retryAt: "2026-08-29T12:00:30.000Z",
    });
    expect(deps.deactivationStore.complete).not.toHaveBeenCalled();
  });

  it("commits revocation and deactivation side effects atomically", async () => {
    const revocation = dependencies({
      revocationStore: {
        claim: vi.fn(async () => ({
          status: "acquired" as const,
          operationId: "operation_revocation_0001",
          current: licenceRecord(),
        })),
        complete: vi.fn(async () => undefined),
        queue: vi.fn(async () => undefined),
        markManualReview: vi.fn(async () => undefined),
      },
    });
    await createPrincipalLicensingApplication(revocation).revokeLicence({
      requestKey: "revocation-request-0000001",
    });
    expect(revocation.revocationStore.complete).toHaveBeenCalledWith(
      expect.objectContaining({
        notification: expect.objectContaining({ event: "licence_revoked" }),
        audit: expect.objectContaining({
          event: "licence.revoke",
          outcome: "succeeded",
        }),
      }),
    );

    const deactivation = dependencies({
      deactivationStore: {
        claim: vi.fn(async () => ({
          status: "acquired" as const,
          operationId: "operation_deactivation_0001",
          device: deviceRecord(),
        })),
        complete: vi.fn(async () => undefined),
        queue: vi.fn(async () => undefined),
      },
    });
    await createPrincipalLicensingApplication(deactivation).deactivateLicenceDevice({
      deviceId: DEVICE.deviceId,
      requestKey: "deactivation-request-00001",
    });
    expect(deactivation.deactivationStore.complete).toHaveBeenCalledWith(
      expect.objectContaining({
        notification: expect.objectContaining({ event: "device_deactivated" }),
        audit: expect.objectContaining({
          event: "device.deactivate",
          outcome: "succeeded",
        }),
      }),
    );
  });
});

describe("download entitlement projection", () => {
  it.each([
    ["active", "eligible", true],
    ["refunded", "revoked", false],
    ["chargeback_hold", "revoked", false],
    ["paid_provisioning", "ineligible", false],
  ] as const)(
    "maps %s to %s without client-supplied authority",
    async (state, decision, canDownload) => {
      const deps = dependencies({
        downloadStore: {
          readForPrincipal: vi.fn(async () =>
            downloadProjection({
              entitlement: testEntitlement("pro", { state }),
            }),
          ),
        },
      });
      await expect(
        createPrincipalLicensingApplication(deps).getDownloadEntitlement(),
      ).resolves.toMatchObject({
        state: "success",
        data: { entitlement: { decision, canDownload } },
      });
    },
  );

  it("fails stale authority closed as degraded", async () => {
    const deps = dependencies({
      downloadStore: {
        readForPrincipal: vi.fn(async () =>
          downloadProjection({
            freshness: {
              source: "bounded_signed_lease",
              status: "stale_bounded",
              observedAt: "2026-08-29T11:00:00.000Z",
              staleAfter: "2026-08-29T11:30:00.000Z",
            },
          }),
        ),
      },
    });
    await expect(
      createPrincipalLicensingApplication(deps).getDownloadEntitlement(),
    ).resolves.toMatchObject({
      state: "success",
      data: {
        entitlement: {
          decision: "degraded",
          canDownload: false,
          reason: "stale_projection",
        },
      },
    });
  });

  it("rejects a projection whose owner and authorisation facts disagree", async () => {
    const deps = dependencies({
      downloadStore: {
        readForPrincipal: vi.fn(async () =>
          downloadProjection({
            owner: { kind: "user", id: "different_owner" },
          }),
        ),
      },
    });
    await expect(
      createPrincipalLicensingApplication(deps).getDownloadEntitlement(),
    ).rejects.toThrow("Download entitlement ownership is inconsistent");
  });
});
