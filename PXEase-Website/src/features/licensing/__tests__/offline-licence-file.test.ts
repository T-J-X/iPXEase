// @vitest-environment node
// cspell:words testonlyofflineorganisationsubject testonlyofflineprincipalsubject
// oxlint-disable vitest/require-mock-type-parameters -- Interface assignment type-checks these focused security and vendor doubles.
// oxlint-disable vitest/expect-expect -- The shared expectProblem helper owns the public-problem assertions for table-driven cases.

import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

import type { AuthorizationPrincipal } from "@/lib/security/authorize";
import type { AuthenticationAssurance } from "@/lib/security/fresh-auth";
import { asOpaqueRateLimitSubject, type RateLimitRequest } from "@/lib/security/rate-limit";

import {
  TEST_LICENCE_ID,
  TEST_NOW,
  testEntitlement,
  testLicenceProjection,
} from "../__fixtures__/keygen";
import {
  issueOfflineLicenceFile,
  type IssueOfflineLicenceFileResult,
} from "../application/issue-offline-licence-file";
import type {
  PrincipalKeygenGateway,
  PrincipalLicenceRecord,
} from "../application/principal-licensing-ports";
import type { MaskedLicenceSummary, SignedLicenceMaterial } from "../domain/licensing-types";
import { KeygenRequestError } from "../server/keygen/errors";

const REQUEST_ID = "request_offline_licence_0001";
const ORGANISATION_ID = "organisation_test_0001";
const PRINCIPAL: AuthorizationPrincipal = {
  kind: "browser_session",
  subjectId: "user_owner_0001",
  sessionId: "session_owner_0001",
  organisationId: ORGANISATION_ID,
  role: "owner",
};
const ASSURANCE: AuthenticationAssurance = {
  primaryAuthenticatedAt: TEST_NOW.getTime() - 30_000,
  mfaAuthenticatedAt: TEST_NOW.getTime() - 20_000,
  mfaEnrolled: true,
  risk: "normal",
};
const SUMMARY: MaskedLicenceSummary = {
  licenceId: "licence_local_0001",
  plan: "business",
  state: "active",
  maskedKey: "••••‑••••‑ABC123",
  issuedAt: "2026-08-29T11:00:00.000Z",
  expiresAt: "2026-08-29T14:00:00.000Z",
  updateCoverageEndsAt: null,
  maxDevices: 10,
  activeDevices: 1,
  offlineAccess: true,
  provisioningMessage: null,
  lastReconciledAt: "2026-08-29T11:59:00.000Z",
};
const MATERIAL: SignedLicenceMaterial = {
  certificate: "test-only-vendor-signed-material".repeat(4),
  algorithm: "base64+ed25519",
  includedRelationships: ["entitlements", "product", "policy"],
  issuedAt: "2026-08-29T12:00:00.000Z",
  expiresAt: "2026-08-29T13:00:00.000Z",
  entitlementEndsAt: "2026-08-29T14:00:00.000Z",
  ttlSeconds: 3_600,
};

type OfflineDependencies = Parameters<typeof issueOfflineLicenceFile>[0];

interface DependencyOptions {
  readonly assurance?: AuthenticationAssurance;
  readonly licence?: PrincipalLicenceRecord | null;
  readonly now?: () => Date;
  readonly principal?: AuthorizationPrincipal;
  readonly checkout?: PrincipalKeygenGateway["checkOutLicenceFile"];
}

function licenceRecord(
  input: Readonly<{
    summary?: MaskedLicenceSummary;
    owner?: PrincipalLicenceRecord["owner"];
    authorization?: PrincipalLicenceRecord["authorization"];
  }> = {},
): PrincipalLicenceRecord {
  return {
    licenceId: SUMMARY.licenceId,
    owner: input.owner ?? { kind: "organisation", id: ORGANISATION_ID },
    authorization: input.authorization ?? { organisationId: ORGANISATION_ID },
    externalLicenceId: TEST_LICENCE_ID,
    summary: input.summary ?? SUMMARY,
  };
}

function dependencies(options: DependencyOptions = {}): OfflineDependencies & {
  readonly audit: { emit: ReturnType<typeof vi.fn> };
  readonly checkout: ReturnType<typeof vi.fn>;
} {
  const checkout = vi.fn(
    options.checkout ??
      (async () => {
        return MATERIAL;
      }),
  );
  const audit = { emit: vi.fn(async () => undefined) };
  const gateway: PrincipalKeygenGateway = {
    retrieveSensitiveLicenceKey: async () => {
      throw new Error("not used by offline checkout");
    },
    findLicenceByProvisioningKey: async () => [],
    createLicence: async () => testLicenceProjection(),
    revokeLicence: async () => undefined,
    deactivateMachine: async () => undefined,
    checkOutLicenceFile: checkout,
  };
  const resolvedLicence = options.licence === undefined ? licenceRecord() : options.licence;
  return {
    security: {
      getRequestId: async () => REQUEST_ID,
      verifySensitiveTransport: async () => ({ allowed: true }),
      getRateLimitSubjects: async () => ({
        principal: asOpaqueRateLimitSubject("h1_testonlyofflineprincipalsubject0000000000000"),
        organisation: asOpaqueRateLimitSubject("h1_testonlyofflineorganisationsubject0000000000"),
      }),
      resolveCurrentPrincipal: async () => ({
        authenticated: true,
        context: {
          principal: options.principal ?? PRINCIPAL,
          assurance: options.assurance ?? ASSURANCE,
        },
      }),
    },
    rateLimits: {
      consume: vi.fn(async (requests: readonly RateLimitRequest[]) =>
        requests.map((request) => ({
          key: request.key,
          allowed: true,
          remaining: 9,
          retryAfterSeconds: null,
        })),
      ),
    },
    audit,
    createAuditEventId: () => "audit_offline_licence_0001",
    now: options.now ?? (() => TEST_NOW),
    store: {
      readCurrentLicenceForPrincipal: vi.fn(async () => resolvedLicence),
      listDevicesForPrincipal: vi.fn(async () => null),
      readDeviceForPrincipal: vi.fn(async () => null),
    },
    gateway,
    checkout,
  };
}

function expectProblem(
  result: IssueOfflineLicenceFileResult,
  code: "invalid_request" | "resource_unavailable" | "temporarily_unavailable" | "rate_limited",
): void {
  expect(result).toMatchObject({ problem: { code } });
}

describe("offline licence-file issuance", () => {
  it.each([3_599, 2_592_001, 3_600.5])(
    "rejects invalid TTL %s before storage",
    async (ttlSeconds) => {
      const deps = dependencies();
      const result = await issueOfflineLicenceFile(deps, { ttlSeconds });
      expectProblem(result, "invalid_request");
      expect(deps.checkout).not.toHaveBeenCalled();
    },
  );

  it("does not disclose whether a principal has no licence", async () => {
    const result = await issueOfflineLicenceFile(dependencies({ licence: null }), {
      ttlSeconds: 3_600,
    });
    expectProblem(result, "resource_unavailable");
  });

  it("maps cross-tenant licence authority to the same unavailable result", async () => {
    const result = await issueOfflineLicenceFile(
      dependencies({
        licence: licenceRecord({ authorization: { organisationId: "organisation_other_0001" } }),
      }),
      { ttlSeconds: 3_600 },
    );
    expectProblem(result, "resource_unavailable");
  });

  it.each([
    ["non-Business", { summary: { ...SUMMARY, plan: "pro" as const } }],
    ["personal owner", { owner: { kind: "user" as const, id: PRINCIPAL.subjectId } }],
    ["offline disabled", { summary: { ...SUMMARY, offlineAccess: false } }],
    ["degraded state", { summary: { ...SUMMARY, state: "past_due_grace" as const } }],
  ])("fails closed for %s material", async (_label, overrides) => {
    const result = await issueOfflineLicenceFile(
      dependencies({ licence: licenceRecord(overrides) }),
      { ttlSeconds: 3_600 },
    );
    expectProblem(result, "resource_unavailable");
  });

  it.each([
    ["fresh authentication", { ...ASSURANCE, primaryAuthenticatedAt: 0 }],
    [
      "MFA",
      {
        primaryAuthenticatedAt: TEST_NOW.getTime() - 20_000,
        mfaEnrolled: false,
        risk: "normal",
      },
    ],
  ] as const)("requires %s before vendor checkout", async (_label, assurance) => {
    const deps = dependencies({ assurance });
    const result = await issueOfflineLicenceFile(deps, { ttlSeconds: 3_600 });
    expect(result.state).toMatch(/fresh_auth_required|mfa_required/u);
    expect(deps.checkout).not.toHaveBeenCalled();
  });

  it.each([null, "not-a-time", "2026-08-29T12:59:59.000Z"])(
    "rejects an unusable entitlement end %s",
    async (expiresAt) => {
      const result = await issueOfflineLicenceFile(
        dependencies({
          licence: licenceRecord({ summary: { ...SUMMARY, expiresAt } }),
        }),
        { ttlSeconds: 3_600 },
      );
      expectProblem(result, "resource_unavailable");
    },
  );

  it("caps checkout to the paid entitlement end and forwards an approved algorithm", async () => {
    const deps = dependencies({
      licence: licenceRecord({
        summary: { ...SUMMARY, expiresAt: "2026-08-29T13:30:00.000Z" },
      }),
    });
    const result = await issueOfflineLicenceFile(deps, {
      ttlSeconds: 7_200,
      algorithm: "base64+rsa-sha256",
    });

    expect(result).toMatchObject({ state: "issued", material: MATERIAL });
    expect(deps.checkout).toHaveBeenCalledWith({
      externalLicenceId: TEST_LICENCE_ID,
      ttlSeconds: 5_400,
      notAfter: "2026-08-29T13:30:00.000Z",
      idempotencyKey: `${REQUEST_ID}:offline-checkout`,
      algorithm: "base64+rsa-sha256",
    });
    expect(deps.audit.emit).toHaveBeenCalledWith(
      expect.objectContaining({ event: "licence.reveal", outcome: "succeeded" }),
    );
  });

  it("omits an unspecified algorithm rather than inventing one", async () => {
    const deps = dependencies();
    await expect(issueOfflineLicenceFile(deps, { ttlSeconds: 3_600 })).resolves.toMatchObject({
      state: "issued",
    });
    expect(deps.checkout).toHaveBeenCalledWith(
      expect.not.objectContaining({ algorithm: expect.anything() }),
    );
  });

  it.each([
    ["rate_limited", 17, "rate_limited", { retryAfterSeconds: 17 }],
    ["unavailable", null, "temporarily_unavailable", {}],
  ] as const)(
    "maps recoverable %s failures without vendor detail",
    async (kind, retry, code, problem) => {
      const error = new KeygenRequestError({
        kind,
        status: kind === "rate_limited" ? 429 : 503,
        vendorCodes: ["TEST_ONLY_VENDOR_DETAIL"],
        requestId: "vendor_request_0001",
        retryable: true,
        retryAfterSeconds: retry,
      });
      const deps = dependencies({
        checkout: async () => {
          throw error;
        },
      });
      const result = await issueOfflineLicenceFile(deps, { ttlSeconds: 3_600 });
      expectProblem(result, code);
      expect(result).toMatchObject({ problem });
      expect(JSON.stringify(result)).not.toContain("TEST_ONLY_VENDOR_DETAIL");
      expect(deps.audit.emit).toHaveBeenCalledWith(
        expect.objectContaining({ outcome: "failed", reason: "dependency_failure" }),
      );
    },
  );

  it("rethrows non-recoverable programming failures", async () => {
    const failure = new TypeError("test-only programming failure");
    await expect(
      issueOfflineLicenceFile(
        dependencies({
          checkout: async () => {
            throw failure;
          },
        }),
        { ttlSeconds: 3_600 },
      ),
    ).rejects.toBe(failure);
  });

  it("keeps Business policy facts aligned with provisioning fixtures", () => {
    expect(testEntitlement("business")).toMatchObject({
      owner: { kind: "organisation" },
      maxDevices: 10,
      offlineAccess: true,
    });
  });
});
