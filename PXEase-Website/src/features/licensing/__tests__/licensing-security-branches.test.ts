// @vitest-environment node
// cspell:words testonlysecurityorganisationsubject testonlysecurityprincipalsubject
// oxlint-disable vitest/require-mock-type-parameters -- Interface assignment type-checks the focused security doubles.

import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

import type { AuthorizationPrincipal } from "@/lib/security/authorize";
import { asOpaqueRateLimitSubject, type RateLimitRequest } from "@/lib/security/rate-limit";
import type { SecurityFailure } from "@/lib/security/safe-problem";

import { TEST_NOW } from "../__fixtures__/keygen";
import {
  authorizeLicensingObject,
  authorizeLicensingPermission,
  beginActionBoundary,
  beginReadBoundary,
  createLicensingOperationAuditIntent,
  isLicensingObjectAuthorized,
  requireLicensingStepUp,
  type LicensingOperationContext,
  type LicensingSecurityDependencies,
} from "../application/licensing-security";
import type { LicensingSessionResolution } from "../application/principal-licensing-ports";

const REQUEST_ID = "request_security_boundary_0001";
const PERSONAL: AuthorizationPrincipal = {
  kind: "browser_session",
  subjectId: "user_personal_0001",
  sessionId: "session_personal_0001",
};
const OWNER: AuthorizationPrincipal = {
  kind: "browser_session",
  subjectId: "user_owner_0001",
  sessionId: "session_owner_0001",
  organisationId: "organisation_0001",
  role: "owner",
};
const BILLING: AuthorizationPrincipal = {
  kind: "browser_session",
  subjectId: "user_billing_0001",
  sessionId: "session_billing_0001",
  organisationId: "organisation_0001",
  role: "billing",
};

interface SecurityOptions {
  readonly transportFailure?: SecurityFailure;
  readonly rateAllowed?: boolean;
  readonly rateThrows?: boolean;
  readonly resolution?: LicensingSessionResolution;
  readonly now?: () => Date;
}

function authenticated(principal: AuthorizationPrincipal = PERSONAL): LicensingSessionResolution {
  return {
    authenticated: true,
    context: {
      principal,
      assurance: {
        primaryAuthenticatedAt: TEST_NOW.getTime() - 30_000,
        mfaAuthenticatedAt: TEST_NOW.getTime() - 20_000,
        mfaEnrolled: true,
        risk: "normal",
      },
    },
  };
}

function dependencies(options: SecurityOptions = {}): LicensingSecurityDependencies & {
  readonly auditEvents: unknown[];
  readonly consume: ReturnType<typeof vi.fn>;
} {
  const auditEvents: unknown[] = [];
  const consume = vi.fn(async (requests: readonly RateLimitRequest[]) => {
    if (options.rateThrows === true) throw new Error("test-only rate store outage");
    return requests.map((request) => ({
      key: request.key,
      allowed: options.rateAllowed ?? true,
      remaining: options.rateAllowed === false ? 0 : 9,
      retryAfterSeconds: options.rateAllowed === false ? 23 : null,
    }));
  });
  return {
    security: {
      getRequestId: async () => REQUEST_ID,
      verifySensitiveTransport: async () =>
        options.transportFailure === undefined
          ? { allowed: true }
          : { allowed: false, failure: options.transportFailure },
      getRateLimitSubjects: async () => ({
        principal: asOpaqueRateLimitSubject("h1_testonlysecurityprincipalsubject000000000000"),
        organisation: asOpaqueRateLimitSubject("h1_testonlysecurityorganisationsubject000000000"),
      }),
      resolveCurrentPrincipal: async () => options.resolution ?? authenticated(),
    },
    rateLimits: { consume },
    audit: {
      emit: vi.fn(async (event) => {
        auditEvents.push(event);
      }),
    },
    createAuditEventId: () => "audit_security_boundary_0001",
    now: options.now ?? (() => TEST_NOW),
    auditEvents,
    consume,
  };
}

describe("licensing security boundaries", () => {
  it.each([
    ["forbidden", "origin_denied"],
    ["object_not_found_or_forbidden", "origin_denied"],
    ["invalid_request", "csrf_denied"],
    ["validation_failed", "csrf_denied"],
    ["rate_limited", "rate_limited"],
    ["dependency_unavailable", "dependency_failure"],
    ["internal", "internal_failure"],
  ] as const)("audits transport failure %s with a closed reason", async (failure, reason) => {
    const deps = dependencies({ transportFailure: failure });
    const result = await beginActionBoundary(deps, {
      responseKind: "licence_secret",
      rateLimitOperation: "licence.reveal",
      auditEvent: "licence.reveal",
    });
    expect(result.allowed).toBe(false);
    expect(deps.consume).not.toHaveBeenCalled();
    expect(deps.auditEvents).toContainEqual(expect.objectContaining({ outcome: "denied", reason }));
  });

  it("keeps read transport failures unaudited by the mutation event channel", async () => {
    const deps = dependencies({ transportFailure: "forbidden" });
    await expect(beginReadBoundary(deps, "account")).resolves.toMatchObject({ allowed: false });
    expect(deps.auditEvents).toEqual([]);
  });

  it("maps an exhausted atomic limiter and limiter outage without resolving a principal", async () => {
    const denied = dependencies({ rateAllowed: false });
    await expect(
      beginActionBoundary(denied, {
        responseKind: "account",
        rateLimitOperation: "device.deactivate",
        auditEvent: "device.deactivate",
      }),
    ).resolves.toMatchObject({
      allowed: false,
      result: { state: "rate_limited", problem: { retryAfterSeconds: 23 } },
    });
    expect(denied.auditEvents).toContainEqual(
      expect.objectContaining({ outcome: "denied", reason: "rate_limited" }),
    );

    const unavailable = dependencies({ rateThrows: true });
    await expect(
      beginActionBoundary(unavailable, {
        responseKind: "account",
        rateLimitOperation: "licence.rotate",
        auditEvent: "licence.rotate",
      }),
    ).resolves.toMatchObject({
      allowed: false,
      result: { problem: { code: "temporarily_unavailable" } },
    });
    expect(unavailable.auditEvents).toContainEqual(
      expect.objectContaining({ outcome: "failed", reason: "dependency_failure" }),
    );
  });

  it.each([
    ["unauthenticated", "authentication_required"],
    ["session_expired", "session_expired"],
  ] as const)("preserves the %s interruption", async (failure, reason) => {
    const deps = dependencies({
      resolution: { authenticated: false, failure },
    });
    const result = await beginActionBoundary(deps, {
      responseKind: "account",
      rateLimitOperation: "licence.reveal",
      auditEvent: "licence.reveal",
    });
    expect(result).toMatchObject({ allowed: false, result: { problem: { code: reason } } });
    expect(deps.auditEvents).toContainEqual(expect.objectContaining({ reason }));
  });

  it("freezes the verified principal for an allowed read", async () => {
    const result = await beginReadBoundary(
      dependencies({ resolution: authenticated(OWNER) }),
      "account",
    );
    expect(result).toMatchObject({
      allowed: true,
      context: { principal: { organisationId: "organisation_0001", role: "owner" } },
    });
    if (!result.allowed) throw new Error("Expected allowed read boundary");
    expect(Object.isFrozen(result.context.principal)).toBe(true);
  });
});

describe("licensing object, step-up, and audit policy", () => {
  const ownerContext: LicensingOperationContext = {
    requestId: REQUEST_ID,
    principal: OWNER,
    assurance: {
      primaryAuthenticatedAt: TEST_NOW.getTime() - 30_000,
      mfaAuthenticatedAt: TEST_NOW.getTime() - 20_000,
      mfaEnrolled: true,
      risk: "normal",
    },
  };

  it("maps permission and tenant denials to one public resource-unavailable result", async () => {
    const deps = dependencies();
    const permissionDenied = await authorizeLicensingObject(
      deps,
      { ...ownerContext, principal: BILLING },
      {
        permission: "licence:reveal",
        object: { organisationId: "organisation_0001" },
        auditEvent: "licence.reveal",
        targetType: "licence",
        targetId: "licence_local_0001",
      },
    );
    const tenantDenied = await authorizeLicensingObject(deps, ownerContext, {
      permission: "licence:read",
      object: { organisationId: "organisation_other_0001" },
      auditEvent: "licence.reveal",
    });
    expect(permissionDenied).toMatchObject({ problem: { code: "resource_unavailable" } });
    expect(tenantDenied).toMatchObject({ problem: { code: "resource_unavailable" } });
    expect(deps.auditEvents).toEqual(
      expect.arrayContaining([
        expect.objectContaining({ reason: "permission_denied" }),
        expect.objectContaining({ reason: "object_denied" }),
      ]),
    );
  });

  it("projects allowed and denied permissions without throwing policy details", async () => {
    expect(authorizeLicensingPermission(ownerContext, "licence:rotate")).toBeNull();
    expect(
      authorizeLicensingPermission({ ...ownerContext, principal: BILLING }, "licence:rotate"),
    ).toMatchObject({ problem: { code: "resource_unavailable" } });
    expect(
      isLicensingObjectAuthorized(ownerContext, "licence:read", {
        organisationId: "organisation_0001",
      }),
    ).toBe(true);
    expect(
      isLicensingObjectAuthorized(ownerContext, "licence:read", {
        organisationId: "organisation_other_0001",
      }),
    ).toBe(false);
    await expect(
      authorizeLicensingObject(dependencies(), ownerContext, {
        permission: "licence:read",
        object: { organisationId: "organisation_0001" },
      }),
    ).resolves.toBeNull();
  });

  it.each([
    [
      "fresh_auth_required",
      {
        primaryAuthenticatedAt: 0,
        mfaAuthenticatedAt: TEST_NOW.getTime() - 20_000,
        mfaEnrolled: true,
        risk: "normal" as const,
      },
    ],
    [
      "mfa_required",
      {
        primaryAuthenticatedAt: TEST_NOW.getTime() - 20_000,
        mfaEnrolled: false,
        risk: "normal" as const,
      },
    ],
  ] as const)("returns typed %s step-up denial", async (state, assurance) => {
    const deps = dependencies();
    const result = await requireLicensingStepUp(
      deps,
      { ...ownerContext, assurance },
      {
        operation: "licence.reveal",
        auditEvent: "licence.reveal",
        targetType: "licence",
        targetId: "licence_local_0001",
      },
    );
    expect(result).toMatchObject({ denied: true, result: { state } });
    expect(deps.auditEvents).toContainEqual(expect.objectContaining({ reason: state }));
  });

  it("returns assurance facts and creates a complete native audit intent", async () => {
    const deps = dependencies();
    await expect(
      requireLicensingStepUp(deps, ownerContext, {
        operation: "licence.rotate_or_revoke",
        auditEvent: "licence.rotate",
        targetType: "licence",
        targetId: "licence_local_0001",
      }),
    ).resolves.toMatchObject({ denied: false, mfaSatisfied: true, freshAgeSeconds: 30 });

    const nativeContext: LicensingOperationContext = {
      ...ownerContext,
      principal: {
        ...OWNER,
        kind: "native_oauth",
        scopes: ["licence:read", "device:manage"],
      },
    };
    expect(
      createLicensingOperationAuditIntent(deps, nativeContext, {
        event: "device.deactivate",
        outcome: "succeeded",
        reason: "allowed",
        targetType: "device",
        targetId: "device_local_0001",
        mfaSatisfied: true,
        freshAuthAgeSeconds: 30,
      }),
    ).toMatchObject({
      actorId: OWNER.subjectId,
      organisationId: "organisation_0001",
      authenticationMethod: "native_oauth",
      mfaSatisfied: true,
      freshAuthAgeSeconds: 30,
    });
  });

  it("rejects an invalid application clock before emitting security evidence", async () => {
    const deps = dependencies({ now: () => new Date(Number.NaN) });
    await expect(
      requireLicensingStepUp(deps, ownerContext, {
        operation: "licence.reveal",
        auditEvent: "licence.reveal",
        targetType: "licence",
        targetId: "licence_local_0001",
      }),
    ).rejects.toThrow("invalid time");
    expect(() =>
      createLicensingOperationAuditIntent(deps, ownerContext, {
        event: "licence.reveal",
        outcome: "succeeded",
        reason: "allowed",
        targetType: "licence",
        targetId: "licence_local_0001",
      }),
    ).toThrow("invalid time");
  });
});
