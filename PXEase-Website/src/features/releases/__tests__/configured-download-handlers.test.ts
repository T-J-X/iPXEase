// @vitest-environment node
// cspell:words pseudonymize

import { beforeEach, describe, expect, it, vi } from "vitest";

import type { CurrentAuthPrincipalResult } from "@/features/auth/public/principal";
import type { AuthorizationPrincipal } from "@/lib/security/authorize";

import {
  FakeDownloadGrantRepository,
  FakeReleaseArtifactAccess,
} from "../__fixtures__/fake-release-infrastructure";
import {
  createFakeReleaseRuntime,
  type FakeReleaseRuntimeControls,
} from "../__fixtures__/release-runtime-fixture";
import {
  createAvailableReleaseFixture,
  TEST_ARTIFACT_BYTES,
} from "../__fixtures__/release-fixtures";
import type { DownloadEntitlementDecision } from "../application/account-download-service";
import { DOWNLOAD_GRANT_COOKIE_NAME } from "../authorization/download-grants";
import type { ReleaseCatalogueSnapshot } from "../domain/release-selection";
import type { ReleaseRuntime } from "../server/release-runtime";

const mocks = vi.hoisted(() => ({
  getCurrentDownloadEntitlementDecision: vi.fn<() => Promise<DownloadEntitlementDecision>>(),
  getReleaseRuntime: vi.fn<() => Promise<ReleaseRuntime | null>>(),
  getVerifiedReleaseCatalogue:
    vi.fn<(runtime: ReleaseRuntime) => Promise<ReleaseCatalogueSnapshot>>(),
  resolveCurrentAuthPrincipal: vi.fn<() => Promise<CurrentAuthPrincipalResult>>(),
}));

vi.mock("server-only", () => ({}));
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
  handleConfiguredArtifactDownload,
  handleConfiguredDownloadIssuance,
} from "../server/configured-download-handlers";

const NOW = new Date("2026-08-29T11:00:00.000Z");
const RELEASE = createAvailableReleaseFixture();
const CATALOGUE = Object.freeze({
  currentReleaseId: RELEASE.releaseId,
  manifests: Object.freeze([RELEASE]),
});
const PRINCIPAL = Object.freeze({
  kind: "browser_session" as const,
  subjectId: "subject-configured-test",
  sessionId: "session-configured-test",
});

function authenticated(
  principal: AuthorizationPrincipal = PRINCIPAL,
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

function eligibleEntitlement(
  ownerRelationship: Extract<
    DownloadEntitlementDecision,
    { state: "eligible" }
  >["ownerRelationship"] = Object.freeze({ owner: "user", relationship: "self" }),
): Extract<DownloadEntitlementDecision, { state: "eligible" }> {
  return Object.freeze({
    state: "eligible",
    entitlementState: "active",
    productCodes: Object.freeze(["ipxease"]),
    channels: Object.freeze(["stable"] as const),
    architectures: Object.freeze(["arm64"] as const),
    maximumMajorVersion: 1,
    updateCoverageEndsAt: "2027-08-29T00:00:00.000Z",
    ownerRelationship,
    freshness: Object.freeze({
      source: "keygen_reconciled_projection",
      status: "fresh",
      observedAt: "2026-08-29T10:59:00.000Z",
      staleAfter: "2026-08-29T11:59:00.000Z",
    }),
  });
}

function issuanceRequest(
  options: Readonly<{
    body?: string;
    headers?: Readonly<Record<string, string>>;
    method?: string;
    url?: string;
  }> = {},
): Request {
  return new Request(options.url ?? "https://account.ipxease.test/api/releases/downloads", {
    method: options.method ?? "POST",
    headers: {
      "Content-Type": "application/json",
      Origin: "https://account.ipxease.test",
      "Sec-Fetch-Site": "same-origin",
      "x-ipxease-mutation": "v1",
      ...options.headers,
    },
    ...(options.method === "GET"
      ? {}
      : { body: options.body ?? JSON.stringify({ releaseId: RELEASE.releaseId }) }),
  });
}

function cookieFrom(response: Response): string {
  const value = response.headers.get("set-cookie");
  if (value === null) throw new Error("Synthetic issuance did not set a grant cookie");
  const pair = value.split(";", 1)[0];
  if (pair === undefined) throw new Error("Synthetic grant cookie is malformed");
  return pair;
}

let controls: FakeReleaseRuntimeControls;
let grants: FakeDownloadGrantRepository;
let artifacts: FakeReleaseArtifactAccess;
let runtime: ReleaseRuntime;

function resetRuntime(
  options: Readonly<{
    pseudonymizeRateLimitSubject?: ReleaseRuntime["pseudonymizeRateLimitSubject"];
    trustedOrigins?: readonly string[];
  }> = {},
) {
  controls = {
    auditEvents: [],
    auditFails: false,
    rateAllowed: true,
    retryAfterSeconds: 19,
  };
  grants = new FakeDownloadGrantRepository();
  artifacts = new FakeReleaseArtifactAccess(() => NOW);
  artifacts.seed(RELEASE.artifact, TEST_ARTIFACT_BYTES);
  runtime = createFakeReleaseRuntime(controls, {
    catalogueSnapshot: CATALOGUE,
    grantRepository: grants,
    artifactAccess: artifacts,
    now: NOW,
    ...(options.trustedOrigins === undefined ? {} : { trustedOrigins: options.trustedOrigins }),
    ...(options.pseudonymizeRateLimitSubject === undefined
      ? {}
      : { pseudonymizeRateLimitSubject: options.pseudonymizeRateLimitSubject }),
  });
  mocks.getReleaseRuntime.mockResolvedValue(runtime);
}

beforeEach(() => {
  vi.clearAllMocks();
  resetRuntime();
  mocks.resolveCurrentAuthPrincipal.mockResolvedValue(authenticated());
  mocks.getCurrentDownloadEntitlementDecision.mockResolvedValue(eligibleEntitlement());
  mocks.getVerifiedReleaseCatalogue.mockResolvedValue(CATALOGUE);
});

describe("configured download composition", () => {
  it("issues a grant and reauthorises GET, HEAD and resumable Range transfers", async () => {
    const issuance = await handleConfiguredDownloadIssuance(issuanceRequest());
    expect(issuance.status).toBe(201);
    const issued = await issuance.json();
    expect(issued).toEqual(
      expect.objectContaining({
        state: "issued",
        href: `/api/releases/artifacts/${RELEASE.releaseId}`,
      }),
    );
    expect(JSON.stringify(issued)).not.toMatch(/v1\.[A-Za-z0-9_-]{43}/u);
    const cookie = cookieFrom(issuance);
    expect(cookie).toMatch(new RegExp(`^${DOWNLOAD_GRANT_COOKIE_NAME}=v1\\.`, "u"));

    const full = await handleConfiguredArtifactDownload(
      new Request(`https://account.ipxease.test/api/releases/artifacts/${RELEASE.releaseId}`, {
        headers: { Cookie: cookie },
      }),
      RELEASE.releaseId,
    );
    expect(full.status).toBe(200);
    expect(new Uint8Array(await full.arrayBuffer())).toEqual(TEST_ARTIFACT_BYTES);

    const head = await handleConfiguredArtifactDownload(
      new Request(`https://account.ipxease.test/api/releases/artifacts/${RELEASE.releaseId}`, {
        method: "HEAD",
        headers: { Cookie: cookie },
      }),
      RELEASE.releaseId,
    );
    expect(head.status).toBe(200);
    expect(await head.text()).toBe("");

    const partial = await handleConfiguredArtifactDownload(
      new Request(`https://account.ipxease.test/api/releases/artifacts/${RELEASE.releaseId}`, {
        headers: { Cookie: cookie, Range: "bytes=2-4" },
      }),
      RELEASE.releaseId,
    );
    expect(partial.status).toBe(206);
    expect(partial.headers.get("content-range")).toBe("bytes 2-4/7");
    expect(new Uint8Array(await partial.arrayBuffer())).toEqual(TEST_ARTIFACT_BYTES.slice(2, 5));

    expect(mocks.resolveCurrentAuthPrincipal).toHaveBeenCalledTimes(4);
    expect(mocks.getCurrentDownloadEntitlementDecision).toHaveBeenCalledTimes(4);
    expect(
      controls.auditEvents.filter((event) => event.event === "download.transfer"),
    ).toHaveLength(3);
  });

  it("fails closed with private problem responses when runtime composition is unavailable", async () => {
    mocks.getReleaseRuntime.mockResolvedValue(null);
    const issue = await handleConfiguredDownloadIssuance(issuanceRequest());
    expect(issue.status).toBe(503);
    expect(issue.headers.get("cache-control")).toContain("private, no-store");
    expect(issue.headers.get("referrer-policy")).toBe("no-referrer");

    const get = await handleConfiguredArtifactDownload(
      new Request("https://account.ipxease.test/api/releases/artifacts/release-test"),
      "release-test",
    );
    expect(get.status).toBe(503);
    await expect(get.json()).resolves.toEqual(
      expect.objectContaining({ code: "temporarily_unavailable" }),
    );

    const head = await handleConfiguredArtifactDownload(
      new Request("https://account.ipxease.test/api/releases/artifacts/release-test", {
        method: "HEAD",
      }),
      "release-test",
    );
    expect(head.status).toBe(503);
    expect(await head.text()).toBe("");
  });

  it("converts unexpected composition failures into controlled unavailable responses", async () => {
    mocks.getReleaseRuntime.mockRejectedValue(new Error("synthetic composition outage"));
    expect((await handleConfiguredDownloadIssuance(issuanceRequest())).status).toBe(503);
    expect(
      (
        await handleConfiguredArtifactDownload(
          new Request("https://account.ipxease.test/api/releases/artifacts/release-test"),
          "release-test",
        )
      ).status,
    ).toBe(503);

    resetRuntime({
      pseudonymizeRateLimitSubject: () => {
        throw new Error("synthetic HMAC outage");
      },
    });
    expect((await handleConfiguredDownloadIssuance(issuanceRequest())).status).toBe(503);
  });

  it("enforces Fetch Metadata, custom CSRF intent and exact trusted origin", async () => {
    const prefetch = await handleConfiguredDownloadIssuance(
      issuanceRequest({ headers: { Purpose: "prefetch" } }),
    );
    expect(prefetch.status).toBe(400);

    const missingIntent = await handleConfiguredDownloadIssuance(
      issuanceRequest({ headers: { "x-ipxease-mutation": "missing" } }),
    );
    expect(missingIntent.status).toBe(403);

    const attacker = await handleConfiguredDownloadIssuance(
      issuanceRequest({ headers: { Origin: "https://attacker.invalid" } }),
    );
    expect(attacker.status).toBe(403);
    expect(controls.auditEvents).toEqual(
      expect.arrayContaining([
        expect.objectContaining({ event: "download.issue", reason: "origin_denied" }),
      ]),
    );
  });

  it.each([
    ["anonymous", 401],
    ["expired", 401],
    ["verification_required", 401],
    ["degraded", 503],
  ] as const)("maps %s issuance principals to %i", async (state, status) => {
    mocks.resolveCurrentAuthPrincipal.mockResolvedValueOnce(
      state === "degraded" ? { state, requestId: "request-auth-degraded" } : { state },
    );
    expect((await handleConfiguredDownloadIssuance(issuanceRequest())).status).toBe(status);
  });

  it("applies the canonical atomic issuance and transfer rate limits", async () => {
    controls.rateAllowed = false;
    controls.retryAfterSeconds = 19.2;
    const issue = await handleConfiguredDownloadIssuance(issuanceRequest());
    expect(issue.status).toBe(429);
    expect(issue.headers.get("retry-after")).toBe("20");

    const transfer = await handleConfiguredArtifactDownload(
      new Request(`https://account.ipxease.test/api/releases/artifacts/${RELEASE.releaseId}`),
      RELEASE.releaseId,
    );
    expect(transfer.status).toBe(429);
    expect(transfer.headers.get("retry-after")).toBe("20");
  });

  it("authorises and audits the exact active organisation", async () => {
    const organisationId = "organisation-configured-test";
    const principal = Object.freeze({
      ...PRINCIPAL,
      organisationId,
      role: "member" as const,
    });
    mocks.resolveCurrentAuthPrincipal.mockResolvedValue(authenticated(principal));
    mocks.getCurrentDownloadEntitlementDecision.mockResolvedValue(
      eligibleEntitlement(
        Object.freeze({
          owner: "organisation",
          relationship: "verified_member",
          organisationId,
          membershipRequired: true,
        }),
      ),
    );
    const response = await handleConfiguredDownloadIssuance(issuanceRequest());
    expect(response.status).toBe(201);
    expect(controls.auditEvents).toContainEqual(
      expect.objectContaining({
        event: "download.issue",
        organisationId,
        authenticationMethod: "session",
      }),
    );
  });

  it("denies native OAuth at the browser-cookie object boundary", async () => {
    mocks.resolveCurrentAuthPrincipal.mockResolvedValue(
      authenticated(
        Object.freeze({
          kind: "native_oauth" as const,
          subjectId: "subject-native-configured",
          sessionId: "session-native-configured",
          scopes: Object.freeze(["account:read" as const]),
        }),
      ),
    );
    const response = await handleConfiguredDownloadIssuance(issuanceRequest());
    expect(response.status).toBe(403);
    expect(controls.auditEvents).toContainEqual(
      expect.objectContaining({ authenticationMethod: "native_oauth" }),
    );
  });

  it("denies transfer without a cookie and expires a malformed cookie", async () => {
    const missing = await handleConfiguredArtifactDownload(
      new Request(`https://account.ipxease.test/api/releases/artifacts/${RELEASE.releaseId}`),
      RELEASE.releaseId,
    );
    expect(missing.status).toBe(404);
    expect(missing.headers.get("set-cookie")).toBeNull();

    const malformed = await handleConfiguredArtifactDownload(
      new Request(`https://account.ipxease.test/api/releases/artifacts/${RELEASE.releaseId}`, {
        headers: { Cookie: `${DOWNLOAD_GRANT_COOKIE_NAME}=tampered` },
      }),
      RELEASE.releaseId,
    );
    expect(malformed.status).toBe(404);
    expect(malformed.headers.get("set-cookie")).toContain("Max-Age=0");
  });

  it("fails closed when entitlement or audit dependencies degrade", async () => {
    const issued = await handleConfiguredDownloadIssuance(issuanceRequest());
    const cookie = cookieFrom(issued);
    mocks.getCurrentDownloadEntitlementDecision.mockResolvedValueOnce({
      state: "degraded",
      retryAfterSeconds: 23,
    });
    const degraded = await handleConfiguredArtifactDownload(
      new Request(`https://account.ipxease.test/api/releases/artifacts/${RELEASE.releaseId}`, {
        headers: { Cookie: cookie },
      }),
      RELEASE.releaseId,
    );
    expect(degraded.status).toBe(503);
    expect(degraded.headers.get("retry-after")).toBe("23");

    controls.auditFails = true;
    const auditFailure = await handleConfiguredDownloadIssuance(issuanceRequest());
    expect(auditFailure.status).toBe(503);
  });

  it("rejects invalid release IDs and query-bearing transfer URLs before entitlement lookup", async () => {
    const invalidId = await handleConfiguredArtifactDownload(
      new Request("https://account.ipxease.test/api/releases/artifacts/bad"),
      "bad release",
    );
    expect(invalidId.status).toBe(400);

    const query = await handleConfiguredArtifactDownload(
      new Request(
        `https://account.ipxease.test/api/releases/artifacts/${RELEASE.releaseId}?token=tampered`,
      ),
      RELEASE.releaseId,
    );
    expect(query.status).toBe(400);
    expect(mocks.getCurrentDownloadEntitlementDecision).not.toHaveBeenCalled();
  });
});
