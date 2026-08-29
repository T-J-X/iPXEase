// @vitest-environment node
// cspell:words dtos

import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import type {
  PrincipalDownloadEntitlement,
  PrincipalDownloadEntitlementResult,
} from "@/features/licensing/public/licensing-dtos";
import { getSensitiveResponsePolicy } from "@/lib/security/cache-policy";
import { createAuthorizationPrincipal } from "@/lib/security/authorize";
import {
  mapSecurityFailure,
  problemActionResult,
  successActionResult,
} from "@/lib/security/safe-problem";

const mocks = vi.hoisted(() => ({
  getDownloadEntitlement: vi.fn<() => Promise<PrincipalDownloadEntitlementResult>>(),
}));

vi.mock("server-only", () => ({}));
vi.mock("@/features/licensing/public/get-download-entitlement", () => ({
  getDownloadEntitlement: mocks.getDownloadEntitlement,
}));

import { getCurrentDownloadEntitlementDecision } from "../integrations/licensing-entitlement";
import { authorizePrincipalForDownloadEntitlement } from "../integrations/security-authorization";

const NOW = new Date("2026-08-29T11:00:00.000Z");

function entitlement(
  overrides: Partial<PrincipalDownloadEntitlement> = {},
): PrincipalDownloadEntitlement {
  return Object.freeze({
    decision: "eligible",
    canDownload: true,
    reason: "active",
    licenceId: "licence-test-1",
    plan: "pro",
    state: "active",
    ownerRelationship: Object.freeze({ owner: "user", relationship: "self" }),
    compatibility: Object.freeze({
      productCodes: Object.freeze(["ipxease"]),
      releaseChannels: Object.freeze(["stable"]),
      architectures: Object.freeze(["arm64"]),
      maximumMajorVersion: 1,
      updateCoverageEndsAt: "2027-08-29T00:00:00.000Z",
    }),
    freshness: Object.freeze({
      source: "keygen_reconciled_projection",
      status: "fresh",
      observedAt: "2026-08-29T10:59:00.000Z",
      staleAfter: "2026-08-29T11:59:00.000Z",
    }),
    ...overrides,
  });
}

function successful(value: PrincipalDownloadEntitlement): PrincipalDownloadEntitlementResult {
  return successActionResult(
    Object.freeze({
      entitlement: value,
      responsePolicy: getSensitiveResponsePolicy("authorised_download"),
    }),
    "request-entitlement-test",
  );
}

function compatibility(
  overrides: Partial<PrincipalDownloadEntitlement["compatibility"]>,
): PrincipalDownloadEntitlement["compatibility"] {
  return Object.freeze({ ...entitlement().compatibility, ...overrides });
}

function freshness(
  overrides: Partial<PrincipalDownloadEntitlement["freshness"]>,
): PrincipalDownloadEntitlement["freshness"] {
  return Object.freeze({ ...entitlement().freshness, ...overrides });
}

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(NOW);
  mocks.getDownloadEntitlement.mockReset();
});

afterEach(() => vi.useRealTimers());

describe("canonical licensing entitlement adapter", () => {
  it("preserves a valid principal-scoped user entitlement", async () => {
    mocks.getDownloadEntitlement.mockResolvedValue(successful(entitlement()));
    await expect(getCurrentDownloadEntitlementDecision()).resolves.toEqual({
      state: "eligible",
      entitlementState: "active",
      productCodes: ["ipxease"],
      channels: ["stable"],
      architectures: ["arm64"],
      maximumMajorVersion: 1,
      updateCoverageEndsAt: "2027-08-29T00:00:00.000Z",
      ownerRelationship: { owner: "user", relationship: "self" },
      freshness: entitlement().freshness,
    });
  });

  it("preserves a valid freshly verified organisation entitlement", async () => {
    const organisation = entitlement({
      state: "cancel_scheduled",
      ownerRelationship: Object.freeze({
        owner: "organisation",
        relationship: "verified_member",
        organisationId: "organisation-test-1",
        membershipRequired: true,
      }),
      compatibility: compatibility({
        productCodes: Object.freeze(["ipxease", "ipxease-business"]),
        releaseChannels: Object.freeze(["stable", "beta"]),
        architectures: Object.freeze(["arm64", "x86_64"]),
        maximumMajorVersion: null,
        updateCoverageEndsAt: null,
      }),
      freshness: freshness({ source: "bounded_signed_lease" }),
    });
    mocks.getDownloadEntitlement.mockResolvedValue(successful(organisation));
    const result = await getCurrentDownloadEntitlementDecision();
    expect(result).toEqual(
      expect.objectContaining({
        state: "eligible",
        entitlementState: "cancel_scheduled",
        ownerRelationship: organisation.ownerRelationship,
      }),
    );
  });

  it.each([
    ["ineligible", "expired", "expired"],
    ["ineligible", "past_due", "no-entitlement"],
    ["revoked", "revoked", "revoked"],
  ] as const)("maps %s/%s to %s", async (decision, reason, expected) => {
    mocks.getDownloadEntitlement.mockResolvedValue(
      successful(
        entitlement({
          decision,
          canDownload: false,
          reason,
          state: decision === "revoked" ? "revoked" : "expired",
        }),
      ),
    );
    await expect(getCurrentDownloadEntitlementDecision()).resolves.toEqual({
      state: "ineligible",
      reason: expected,
    });
  });

  it("fails closed on a degraded W17 decision", async () => {
    mocks.getDownloadEntitlement.mockResolvedValue(
      successful(
        entitlement({
          decision: "degraded",
          canDownload: false,
          reason: "stale_projection",
        }),
      ),
    );
    await expect(getCurrentDownloadEntitlementDecision()).resolves.toEqual({ state: "degraded" });
  });

  it.each([undefined, 17] as const)(
    "fails closed on a non-success security result with retry %s",
    async (retryAfterSeconds) => {
      const problem = mapSecurityFailure(
        "dependency_unavailable",
        "request-entitlement-failure",
        retryAfterSeconds === undefined ? {} : { retryAfterSeconds },
      );
      mocks.getDownloadEntitlement.mockResolvedValue(problemActionResult(problem));
      await expect(getCurrentDownloadEntitlementDecision()).resolves.toEqual({
        state: "degraded",
        ...(retryAfterSeconds === undefined ? {} : { retryAfterSeconds }),
      });
    },
  );

  it.each([
    ["download denied", () => entitlement({ canDownload: false })],
    ["unsafe licence ID", () => entitlement({ licenceId: "bad licence" })],
    ["terminal state", () => entitlement({ state: "manual_review" })],
    ["empty products", () => entitlement({ compatibility: compatibility({ productCodes: [] }) })],
    [
      "unsafe product",
      () => entitlement({ compatibility: compatibility({ productCodes: ["Bad Product"] }) }),
    ],
    [
      "duplicate products",
      () => entitlement({ compatibility: compatibility({ productCodes: ["ipxease", "ipxease"] }) }),
    ],
    [
      "empty channels",
      () => entitlement({ compatibility: compatibility({ releaseChannels: [] }) }),
    ],
    [
      "unsupported channel",
      () => entitlement({ compatibility: compatibility({ releaseChannels: ["nightly"] }) }),
    ],
    [
      "duplicate channels",
      () =>
        entitlement({ compatibility: compatibility({ releaseChannels: ["stable", "stable"] }) }),
    ],
    [
      "empty architectures",
      () => entitlement({ compatibility: compatibility({ architectures: [] }) }),
    ],
    [
      "unsupported architecture",
      () => entitlement({ compatibility: compatibility({ architectures: ["universal"] }) }),
    ],
    [
      "duplicate architectures",
      () => entitlement({ compatibility: compatibility({ architectures: ["arm64", "arm64"] }) }),
    ],
    [
      "fractional maximum major",
      () => entitlement({ compatibility: compatibility({ maximumMajorVersion: 1.5 }) }),
    ],
    [
      "negative maximum major",
      () => entitlement({ compatibility: compatibility({ maximumMajorVersion: -1 }) }),
    ],
    [
      "invalid coverage date",
      () => entitlement({ compatibility: compatibility({ updateCoverageEndsAt: "invalid" }) }),
    ],
    ["stale status", () => entitlement({ freshness: freshness({ status: "stale_blocked" }) })],
    [
      "provisioning source",
      () => entitlement({ freshness: freshness({ source: "provisioning_projection" }) }),
    ],
    [
      "invalid observed time",
      () => entitlement({ freshness: freshness({ observedAt: "invalid" }) }),
    ],
    ["invalid stale time", () => entitlement({ freshness: freshness({ staleAfter: "invalid" }) })],
    [
      "reversed freshness",
      () =>
        entitlement({
          freshness: freshness({
            observedAt: "2026-08-29T12:00:00.000Z",
            staleAfter: "2026-08-29T11:30:00.000Z",
          }),
        }),
    ],
    [
      "future observation",
      () => entitlement({ freshness: freshness({ observedAt: "2026-08-29T11:01:00.000Z" }) }),
    ],
    [
      "expired projection",
      () => entitlement({ freshness: freshness({ staleAfter: NOW.toISOString() }) }),
    ],
    ["non-active reason", () => entitlement({ reason: "manual_review" })],
    [
      "unverified organisation relationship",
      () =>
        entitlement({
          ownerRelationship: Object.freeze({
            owner: "organisation",
            relationship: "verified_member",
            organisationId: "invalid organisation",
            membershipRequired: true,
          }),
        }),
    ],
  ] as const)("degrades a purported eligible entitlement with %s", async (_label, makeValue) => {
    mocks.getDownloadEntitlement.mockResolvedValue(successful(makeValue()));
    await expect(getCurrentDownloadEntitlementDecision()).resolves.toEqual({ state: "degraded" });
  });
});

describe("download object authorisation adapter", () => {
  const eligible = Object.freeze({
    state: "eligible" as const,
    entitlementState: "active" as const,
    productCodes: Object.freeze(["ipxease"]),
    channels: Object.freeze(["stable"] as const),
    architectures: Object.freeze(["arm64"] as const),
    maximumMajorVersion: 1,
    updateCoverageEndsAt: null,
    ownerRelationship: Object.freeze({ owner: "user" as const, relationship: "self" as const }),
    freshness: Object.freeze({
      source: "keygen_reconciled_projection" as const,
      status: "fresh" as const,
      observedAt: "2026-08-29T10:59:00.000Z",
      staleAfter: "2026-08-29T11:59:00.000Z",
    }),
  });

  it("authorises a personal browser session using the server-derived subject", () => {
    const principal = createAuthorizationPrincipal({
      kind: "browser_session",
      subjectId: "subject-test-1",
      sessionId: "session-test-1",
    });
    expect(authorizePrincipalForDownloadEntitlement(principal, eligible)).toEqual({
      subjectId: principal.subjectId,
      sessionId: principal.sessionId,
    });
  });

  it("authorises only the exact active organisation", () => {
    const principal = createAuthorizationPrincipal({
      kind: "browser_session",
      subjectId: "subject-test-1",
      sessionId: "session-test-1",
      organisationId: "organisation-test-1",
      role: "member",
    });
    const organisationEntitlement = Object.freeze({
      ...eligible,
      ownerRelationship: Object.freeze({
        owner: "organisation" as const,
        relationship: "verified_member" as const,
        organisationId: "organisation-test-1",
        membershipRequired: true as const,
      }),
    });
    expect(authorizePrincipalForDownloadEntitlement(principal, organisationEntitlement)).toEqual({
      subjectId: principal.subjectId,
      sessionId: principal.sessionId,
      organisationId: principal.organisationId,
    });
    expect(
      authorizePrincipalForDownloadEntitlement(
        principal,
        Object.freeze({
          ...organisationEntitlement,
          ownerRelationship: Object.freeze({
            ...organisationEntitlement.ownerRelationship,
            organisationId: "organisation-other",
          }),
        }),
      ),
    ).toBeNull();
  });

  it("rejects native OAuth and malformed permission contexts", () => {
    const native = createAuthorizationPrincipal({
      kind: "native_oauth",
      subjectId: "subject-test-1",
      sessionId: "session-test-1",
      scopes: ["account:read"],
    });
    expect(authorizePrincipalForDownloadEntitlement(native, eligible)).toBeNull();

    const organisation = createAuthorizationPrincipal({
      kind: "browser_session",
      subjectId: "subject-test-1",
      sessionId: "session-test-1",
      organisationId: "organisation-test-1",
      role: "billing",
    });
    expect(authorizePrincipalForDownloadEntitlement(organisation, eligible)).toBeNull();
  });
});
