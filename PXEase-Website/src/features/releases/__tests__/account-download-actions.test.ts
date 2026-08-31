// @vitest-environment node

/* oxlint-disable typescript/no-unsafe-type-assertion -- Tamper tests deliberately cross the typed Server Action boundary. */

import { beforeEach, describe, expect, it, vi } from "vitest";

import type { CurrentAuthPrincipalResult } from "@/features/auth/public/principal";
import type { AuthorizationPrincipal } from "@/lib/security/authorize";

import {
  createFakeReleaseRuntime,
  type FakeReleaseRuntimeControls,
} from "../__fixtures__/release-runtime-fixture";
import { createAvailableReleaseFixture } from "../__fixtures__/release-fixtures";
import type { DownloadEntitlementDecision } from "../application/account-download-service";
import type { ReleaseCatalogueSnapshot } from "../domain/release-selection";
import type { IssueAccountDownloadInput } from "../public/account-downloads";
import type { ReleaseRuntime } from "../server/release-runtime";

const mocks = vi.hoisted(() => ({
  cookieSet: vi.fn<(name: string, value: string, options: unknown) => void>(),
  cookies: vi.fn<() => Promise<{ set: (name: string, value: string, options: unknown) => void }>>(),
  getCurrentDownloadEntitlementDecision: vi.fn<() => Promise<DownloadEntitlementDecision>>(),
  getReleaseRuntime: vi.fn<() => Promise<ReleaseRuntime | null>>(),
  getVerifiedReleaseCatalogue:
    vi.fn<(runtime: ReleaseRuntime) => Promise<ReleaseCatalogueSnapshot>>(),
  headers: vi.fn<() => Promise<Headers>>(),
  resolveCurrentAuthPrincipal: vi.fn<() => Promise<CurrentAuthPrincipalResult>>(),
}));

vi.mock("server-only", () => ({}));
vi.mock("next/headers", () => ({ cookies: mocks.cookies, headers: mocks.headers }));
vi.mock("@/features/auth/public/principal", () => ({
  resolveCurrentAuthPrincipal: mocks.resolveCurrentAuthPrincipal,
}));
vi.mock("../integrations/licensing-entitlement", () => ({
  getCurrentDownloadEntitlementDecision: mocks.getCurrentDownloadEntitlementDecision,
}));
vi.mock("../server/release-runtime", () => ({ getReleaseRuntime: mocks.getReleaseRuntime }));
vi.mock("../server/verified-release-catalogue", () => ({
  getVerifiedReleaseCatalogue: mocks.getVerifiedReleaseCatalogue,
}));

import {
  getCurrentAccountDownload,
  issueAccountDownload,
} from "../public/account-download-actions";

const NOW = new Date("2026-08-29T11:00:00.000Z");
const RELEASE = createAvailableReleaseFixture();
const CATALOGUE = Object.freeze({
  currentReleaseId: RELEASE.releaseId,
  manifests: Object.freeze([RELEASE]),
});

const PERSONAL_PRINCIPAL = Object.freeze({
  kind: "browser_session" as const,
  subjectId: "subject-download-test",
  sessionId: "session-download-test",
});

function authenticated(
  principal: AuthorizationPrincipal = PERSONAL_PRINCIPAL,
): Extract<CurrentAuthPrincipalResult, { state: "authenticated" }> {
  return Object.freeze({
    state: "authenticated",
    principal,
    emailVerified: true,
    assurance: Object.freeze({
      primaryAuthenticatedAt: NOW.getTime(),
      mfaEnrolled: false,
      risk: "normal",
    }),
  });
}

function eligibleEntitlement(): Extract<DownloadEntitlementDecision, { state: "eligible" }> {
  return Object.freeze({
    state: "eligible",
    entitlementState: "active",
    productCodes: Object.freeze(["ipxease"]),
    channels: Object.freeze(["stable"] as const),
    architectures: Object.freeze(["arm64"] as const),
    maximumMajorVersion: 1,
    updateCoverageEndsAt: "2027-08-29T00:00:00.000Z",
    ownerRelationship: Object.freeze({ owner: "user", relationship: "self" }),
    freshness: Object.freeze({
      source: "keygen_reconciled_projection",
      status: "fresh",
      observedAt: "2026-08-29T10:59:00.000Z",
      staleAfter: "2026-08-29T11:59:00.000Z",
    }),
  });
}

function createRuntime(
  controls: FakeReleaseRuntimeControls,
  options: Readonly<{
    allowHttpLocalhost?: boolean;
    trustedOrigins?: readonly string[];
  }> = {},
): ReleaseRuntime {
  return createFakeReleaseRuntime(controls, {
    catalogueSnapshot: CATALOGUE,
    now: NOW,
    ...options,
  });
}

function mutationHeaders(origin = "https://account.ipxease.test"): Headers {
  return new Headers({
    "Content-Type": "application/json",
    Origin: origin,
    "Sec-Fetch-Site": "same-origin",
  });
}

function validIssueInput(): IssueAccountDownloadInput {
  return Object.freeze({
    releaseId: RELEASE.releaseId,
    target: Object.freeze({ architecture: "arm64", macOSVersion: "15.0.0" }),
  });
}

beforeEach(() => {
  vi.clearAllMocks();
  const controls: FakeReleaseRuntimeControls = {
    auditEvents: [],
    auditFails: false,
    rateAllowed: true,
    retryAfterSeconds: 17,
  };
  mocks.resolveCurrentAuthPrincipal.mockResolvedValue(authenticated());
  mocks.getCurrentDownloadEntitlementDecision.mockResolvedValue(eligibleEntitlement());
  mocks.getVerifiedReleaseCatalogue.mockResolvedValue(CATALOGUE);
  mocks.getReleaseRuntime.mockResolvedValue(createRuntime(controls));
  mocks.headers.mockResolvedValue(mutationHeaders());
  mocks.cookies.mockResolvedValue({ set: mocks.cookieSet });
});

describe("configured account download query", () => {
  it.each([
    null,
    [],
    { principalId: "client-controlled" },
    { target: [] },
    { target: { architecture: "universal", macOSVersion: "15.0.0" } },
    { target: { architecture: "arm64", macOSVersion: "15" } },
    { target: { architecture: "arm64", macOSVersion: "15.0.0", ownerId: "tampered" } },
  ])("degrades malformed or authority-bearing input %#", async (input) => {
    await expect(getCurrentAccountDownload(input as never)).resolves.toEqual({
      state: "degraded",
      canRequestDownload: false,
    });
    expect(mocks.resolveCurrentAuthPrincipal).not.toHaveBeenCalled();
  });

  it.each([
    ["anonymous", "authentication-required"],
    ["expired", "authentication-required"],
    ["verification_required", "access-denied"],
  ] as const)("maps %s principals to %s", async (state, reason) => {
    mocks.resolveCurrentAuthPrincipal.mockResolvedValueOnce({ state });
    await expect(getCurrentAccountDownload()).resolves.toEqual({
      state: "ineligible",
      reason,
      canRequestDownload: false,
    });
  });

  it("fails closed for degraded principal and runtime resolution", async () => {
    mocks.resolveCurrentAuthPrincipal.mockResolvedValueOnce({
      state: "degraded",
      requestId: "request-principal-degraded",
    });
    await expect(getCurrentAccountDownload()).resolves.toEqual({
      state: "degraded",
      canRequestDownload: false,
    });

    mocks.getReleaseRuntime.mockResolvedValueOnce(null);
    await expect(getCurrentAccountDownload()).resolves.toEqual({
      state: "degraded",
      canRequestDownload: false,
    });

    mocks.resolveCurrentAuthPrincipal.mockRejectedValueOnce(new Error("synthetic auth outage"));
    await expect(getCurrentAccountDownload()).resolves.toEqual({
      state: "degraded",
      canRequestDownload: false,
    });
  });

  it("returns minimal approved metadata without storage identity", async () => {
    const result = await getCurrentAccountDownload({
      target: { architecture: "arm64", macOSVersion: "15.0.0" },
    });
    expect(result).toEqual(
      expect.objectContaining({
        state: "available",
        canRequestDownload: true,
        release: expect.objectContaining({ releaseId: RELEASE.releaseId }),
      }),
    );
    expect(JSON.stringify(result)).not.toMatch(/objectKey|objectVersion|token|credential/iu);
  });
});

describe("configured account download issuance", () => {
  it.each([
    {},
    { releaseId: "" },
    { releaseId: "bad release" },
    { releaseId: RELEASE.releaseId, ownerId: "client-controlled" },
    { releaseId: RELEASE.releaseId, target: { architecture: "arm64", macOSVersion: "15" } },
  ])("degrades malformed issuance input %#", async (input) => {
    await expect(issueAccountDownload(input as IssueAccountDownloadInput)).resolves.toEqual({
      state: "degraded",
      canRequestDownload: false,
    });
    expect(mocks.resolveCurrentAuthPrincipal).not.toHaveBeenCalled();
  });

  it("re-resolves and rejects an anonymous principal", async () => {
    mocks.resolveCurrentAuthPrincipal.mockResolvedValueOnce({ state: "anonymous" });
    await expect(issueAccountDownload(validIssueInput())).resolves.toEqual({
      state: "ineligible",
      reason: "authentication-required",
      canRequestDownload: false,
    });
  });

  it("audits and denies speculative or cross-origin issuance", async () => {
    const controls: FakeReleaseRuntimeControls = {
      auditEvents: [],
      auditFails: false,
      rateAllowed: true,
      retryAfterSeconds: 17,
    };
    mocks.getReleaseRuntime.mockResolvedValue(createRuntime(controls));
    mocks.headers.mockResolvedValueOnce(
      new Headers({ ...Object.fromEntries(mutationHeaders()), Purpose: "prefetch" }),
    );
    await expect(issueAccountDownload(validIssueInput())).resolves.toEqual({
      state: "ineligible",
      reason: "access-denied",
      canRequestDownload: false,
    });
    expect(controls.auditEvents).toHaveLength(1);

    mocks.headers.mockResolvedValueOnce(mutationHeaders("https://attacker.invalid"));
    await expect(issueAccountDownload(validIssueInput())).resolves.toEqual({
      state: "ineligible",
      reason: "access-denied",
      canRequestDownload: false,
    });
    expect(controls.auditEvents).toHaveLength(2);
  });

  it("includes organisation and native authentication context only in server-side audit", async () => {
    const controls: FakeReleaseRuntimeControls = {
      auditEvents: [],
      auditFails: false,
      rateAllowed: true,
      retryAfterSeconds: 17,
    };
    mocks.getReleaseRuntime.mockResolvedValue(createRuntime(controls));
    mocks.resolveCurrentAuthPrincipal.mockResolvedValueOnce(
      authenticated(
        Object.freeze({
          ...PERSONAL_PRINCIPAL,
          organisationId: "organisation-download-test",
          role: "member" as const,
        }),
      ),
    );
    mocks.headers.mockResolvedValueOnce(mutationHeaders("https://attacker.invalid"));
    await issueAccountDownload(validIssueInput());
    expect(controls.auditEvents[0]).toEqual(
      expect.objectContaining({ organisationId: "organisation-download-test" }),
    );

    mocks.resolveCurrentAuthPrincipal.mockResolvedValueOnce(
      authenticated(
        Object.freeze({
          kind: "native_oauth" as const,
          subjectId: "subject-native-test",
          sessionId: "session-native-test",
          scopes: Object.freeze(["account:read" as const]),
        }),
      ),
    );
    mocks.headers.mockResolvedValueOnce(
      new Headers({ ...Object.fromEntries(mutationHeaders()), Purpose: "prefetch" }),
    );
    await issueAccountDownload(validIssueInput());
    expect(controls.auditEvents[1]).toEqual(
      expect.objectContaining({ authenticationMethod: "native_oauth" }),
    );
  });

  it("returns retry guidance when the canonical distributed limiter denies issuance", async () => {
    const controls: FakeReleaseRuntimeControls = {
      auditEvents: [],
      auditFails: false,
      rateAllowed: false,
      retryAfterSeconds: 17.2,
    };
    mocks.getReleaseRuntime.mockResolvedValue(createRuntime(controls));
    await expect(issueAccountDownload(validIssueInput())).resolves.toEqual({
      state: "degraded",
      retryAfterSeconds: 18,
      canRequestDownload: false,
    });
    expect(controls.auditEvents).toHaveLength(1);
    expect(mocks.cookieSet).not.toHaveBeenCalled();
  });

  it("issues only same-origin navigation and stores the grant in a hardened cookie", async () => {
    const result = await issueAccountDownload(validIssueInput());
    expect(result).toEqual(
      expect.objectContaining({
        state: "issued",
        href: `/api/releases/artifacts/${RELEASE.releaseId}`,
      }),
    );
    expect(JSON.stringify(result)).not.toMatch(/v1\.[A-Za-z0-9_-]{43}/u);
    expect(mocks.cookieSet).toHaveBeenCalledWith(
      "__Host-ipxease-download",
      expect.stringMatching(/^v1\.[A-Za-z0-9_-]{43}$/u),
      expect.objectContaining({
        httpOnly: true,
        path: "/",
        sameSite: "strict",
        secure: true,
      }),
    );
  });

  it("supports explicitly enabled local HTTP only in the development adapter", async () => {
    const controls: FakeReleaseRuntimeControls = {
      auditEvents: [],
      auditFails: false,
      rateAllowed: true,
      retryAfterSeconds: 17,
    };
    const runtime = createRuntime(controls, {
      allowHttpLocalhost: true,
      trustedOrigins: ["http://localhost:3000"],
    });
    mocks.getReleaseRuntime.mockResolvedValue(runtime);
    mocks.headers.mockResolvedValue(mutationHeaders("http://localhost:3000"));
    await expect(issueAccountDownload(validIssueInput())).resolves.toEqual(
      expect.objectContaining({ state: "issued" }),
    );
  });

  it("fails closed before setting a cookie when audit or response storage fails", async () => {
    const controls: FakeReleaseRuntimeControls = {
      auditEvents: [],
      auditFails: true,
      rateAllowed: true,
      retryAfterSeconds: 17,
    };
    mocks.getReleaseRuntime.mockResolvedValue(createRuntime(controls));
    await expect(issueAccountDownload(validIssueInput())).resolves.toEqual({
      state: "degraded",
      canRequestDownload: false,
    });
    expect(mocks.cookieSet).not.toHaveBeenCalled();

    controls.auditFails = false;
    mocks.cookies.mockRejectedValueOnce(new Error("synthetic cookie outage"));
    await expect(issueAccountDownload(validIssueInput())).resolves.toEqual({
      state: "degraded",
      canRequestDownload: false,
    });
  });

  it("does not issue a grant for a tampered release selection", async () => {
    await expect(
      issueAccountDownload({ ...validIssueInput(), releaseId: "release-other" }),
    ).resolves.toEqual({
      state: "ineligible",
      reason: "access-denied",
      canRequestDownload: false,
    });
    expect(mocks.cookieSet).not.toHaveBeenCalled();
  });
});
