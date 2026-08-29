import { Buffer } from "node:buffer";

import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

import {
  FakeDownloadGrantRepository,
  FakeReleaseArtifactAccess,
  fakeStoredObject,
} from "../__fixtures__/fake-release-infrastructure";
import {
  createAvailableReleaseFixture,
  TEST_ARTIFACT_BYTES,
} from "../__fixtures__/release-fixtures";
import {
  DOWNLOAD_GRANT_COOKIE_NAME,
  issueDownloadGrant,
  serializeDownloadGrantCookie,
  validateDownloadGrant,
  type DownloadGrantRepository,
} from "../authorization/download-grants";
import { transitionRelease } from "../domain/release-state-machine";
import { createArtifactDownloadHandler } from "../http/artifact-download-handler";
import { createDownloadIssuanceHandler } from "../http/download-issuance-handler";
import {
  parseSingleByteRange,
  shouldApplyRequestedRange,
} from "../http/byte-range";
import {
  issueAccountDownloadGrant,
  queryAccountDownload,
  type AccountDownloadServiceDependencies,
  type DownloadEntitlementDecision,
} from "../application/account-download-service";
import { getNativeUpdaterContract } from "../public/native-updater";
import { getCurrentPublicRelease } from "../public/current-release";
import { verifyStoredArtifactMetadata } from "../storage/artifact-integrity";

const NOW = new Date("2026-08-29T11:00:00.000Z");
const AUTHORIZATION_PRINCIPAL = Object.freeze({
  kind: "browser_session" as const,
  subjectId: "subject-test",
  sessionId: "session-test",
});
const PRINCIPAL_SCOPE = Object.freeze({
  subjectId: "subject-test",
  sessionId: "session-test",
});
const FIXED_TOKEN = `v1.${"A".repeat(43)}`;
const FIXED_TOKEN_B = `v1.${"B".repeat(43)}`;

function issuanceRequest(url: string, body: unknown): Request {
  return new Request(url, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Origin: "https://attacker.invalid",
    },
    body: JSON.stringify(body),
  });
}

function eligibleEntitlement(): Extract<
  DownloadEntitlementDecision,
  { state: "eligible" }
> {
  return Object.freeze({
    state: "eligible",
    entitlementState: "active",
    productCodes: Object.freeze(["ipxease"] as const),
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

const authorizeTestPrincipal = () => PRINCIPAL_SCOPE;

describe("single byte range and resume semantics", () => {
  it.each([
    [null, { state: "full" }],
    [
      "bytes=0-2",
      {
        state: "partial",
        start: 0,
        end: 2,
        length: 3,
        contentRange: "bytes 0-2/7",
      },
    ],
    [
      "bytes=3-",
      {
        state: "partial",
        start: 3,
        end: 6,
        length: 4,
        contentRange: "bytes 3-6/7",
      },
    ],
    [
      "bytes=-2",
      {
        state: "partial",
        start: 5,
        end: 6,
        length: 2,
        contentRange: "bytes 5-6/7",
      },
    ],
    ["bytes=7-9", { state: "unsatisfiable", contentRange: "bytes */7" }],
    ["bytes=0-1,4-5", { state: "invalid" }],
    ["items=0-1", { state: "invalid" }],
  ] as const)("parses %s", (header, expected) => {
    expect(parseSingleByteRange(header, 7)).toEqual(expected);
  });

  it("honours strong ETags and second-precision HTTP dates only", () => {
    const lastModified = new Date("2026-08-29T11:00:00.900Z");
    expect(
      shouldApplyRequestedRange('"sha256-test"', '"sha256-test"', lastModified),
    ).toBe(true);
    expect(
      shouldApplyRequestedRange(
        'W/"sha256-test"',
        '"sha256-test"',
        lastModified,
      ),
    ).toBe(false);
    expect(
      shouldApplyRequestedRange(
        "Sat, 29 Aug 2026 11:00:00 GMT",
        '"sha256-test"',
        lastModified,
      ),
    ).toBe(true);
  });
});

describe("short-lived scoped grants", () => {
  it("stores only a digest and allows bounded same-scope resume replay", async () => {
    const repository = new FakeDownloadGrantRepository();
    const release = createAvailableReleaseFixture();
    const issued = await issueDownloadGrant(
      repository,
      PRINCIPAL_SCOPE,
      release,
      {
        now: NOW,
        ttlSeconds: 300,
        generateToken: () => FIXED_TOKEN,
      },
    );
    expect(issued.href).toBe(`/api/releases/artifacts/${release.releaseId}`);
    expect(issued.href).not.toContain(issued.token);
    expect(serializeDownloadGrantCookie(issued, NOW)).toContain(
      "Secure; HttpOnly; SameSite=Strict",
    );

    const first = await validateDownloadGrant(
      repository,
      issued.token,
      PRINCIPAL_SCOPE,
      release,
      { method: "GET", now: NOW },
    );
    const resumed = await validateDownloadGrant(
      repository,
      issued.token,
      PRINCIPAL_SCOPE,
      release,
      { method: "GET", now: new Date(NOW.getTime() + 299_000) },
    );
    expect(first.valid).toBe(true);
    expect(resumed.valid).toBe(true);
    if (!first.valid) throw new Error("Synthetic grant did not validate");
    expect(first.grant.tokenDigest).not.toBe(issued.token);
  });

  it("rejects a persisted grant whose exact method scope was altered", async () => {
    const repository = new FakeDownloadGrantRepository();
    const release = createAvailableReleaseFixture();
    const issued = await issueDownloadGrant(
      repository,
      PRINCIPAL_SCOPE,
      release,
      {
        now: NOW,
        generateToken: () => FIXED_TOKEN,
      },
    );
    const corruptedRepository: DownloadGrantRepository = {
      create: (record) => repository.create(record),
      reserveAccess: (input) => repository.reserveAccess(input),
      findByTokenDigest: async (digest) => {
        const record = await repository.findByTokenDigest(digest);
        return record === null
          ? null
          : Object.freeze({ ...record, allowedMethods: ["GET"] as const });
      },
    };
    expect(
      await validateDownloadGrant(
        corruptedRepository,
        issued.token,
        PRINCIPAL_SCOPE,
        release,
        { method: "GET", now: NOW },
      ),
    ).toEqual({ valid: false, reason: "method_mismatch" });
  });

  it("caps resumable replay with an atomic byte budget", async () => {
    const repository = new FakeDownloadGrantRepository();
    const release = createAvailableReleaseFixture();
    const issued = await issueDownloadGrant(
      repository,
      PRINCIPAL_SCOPE,
      release,
      {
        now: NOW,
        generateToken: () => FIXED_TOKEN,
      },
    );
    const validation = await validateDownloadGrant(
      repository,
      issued.token,
      PRINCIPAL_SCOPE,
      release,
      { method: "GET", now: NOW },
    );
    if (!validation.valid) throw new Error("Synthetic grant is invalid");
    for (let attempt = 0; attempt < 4; attempt += 1) {
      // oxlint-disable-next-line no-await-in-loop -- Replay reservations must advance atomically in order.
      await expect(
        repository.reserveAccess({
          tokenDigest: validation.grant.tokenDigest,
          method: "GET",
          requestedBytes: BigInt(release.artifact.sizeBytes),
          accessedAt: NOW.toISOString(),
        }),
      ).resolves.toEqual(expect.objectContaining({ outcome: "reserved" }));
    }
    await expect(
      repository.reserveAccess({
        tokenDigest: validation.grant.tokenDigest,
        method: "GET",
        requestedBytes: 1n,
        accessedAt: NOW.toISOString(),
      }),
    ).resolves.toEqual({
      outcome: "unavailable",
      reason: "byte_budget_exhausted",
    });
  });

  it("rejects expiry, principal/session/tenant replay, revocation and artifact substitution", async () => {
    const repository = new FakeDownloadGrantRepository();
    const release = createAvailableReleaseFixture();
    const organisationScope = Object.freeze({
      subjectId: "subject-test",
      sessionId: "session-test",
      organisationId: "organisation-test",
    });
    const issued = await issueDownloadGrant(
      repository,
      organisationScope,
      release,
      {
        now: NOW,
        ttlSeconds: 60,
        generateToken: () => FIXED_TOKEN,
      },
    );

    expect(
      await validateDownloadGrant(
        repository,
        issued.token,
        {
          ...organisationScope,
          sessionId: "session-other",
        },
        release,
        { method: "GET", now: NOW },
      ),
    ).toEqual({ valid: false, reason: "principal_mismatch" });
    expect(
      await validateDownloadGrant(
        repository,
        issued.token,
        {
          ...organisationScope,
          organisationId: "organisation-other",
        },
        release,
        { method: "GET", now: NOW },
      ),
    ).toEqual({ valid: false, reason: "principal_mismatch" });
    expect(
      await validateDownloadGrant(
        repository,
        issued.token,
        organisationScope,
        {
          ...release,
          artifact: {
            ...release.artifact,
            objectVersionId: "substituted-version",
          },
        },
        { method: "GET", now: NOW },
      ),
    ).toEqual({ valid: false, reason: "artifact_mismatch" });
    expect(
      await validateDownloadGrant(
        repository,
        issued.token,
        organisationScope,
        release,
        { method: "GET", now: new Date(NOW.getTime() + 60_000) },
      ),
    ).toEqual({ valid: false, reason: "expired" });

    await repository.revokeActiveForRelease(
      release.releaseId,
      NOW.toISOString(),
    );
    expect(
      await validateDownloadGrant(
        repository,
        issued.token,
        organisationScope,
        release,
        { method: "HEAD", now: NOW },
      ),
    ).toEqual({ valid: false, reason: "revoked" });
  });
});

describe("account and public release projections", () => {
  it("returns minimal metadata and never an object credential in the initial DTO", async () => {
    const release = createAvailableReleaseFixture();
    const dependencies: AccountDownloadServiceDependencies<
      typeof AUTHORIZATION_PRINCIPAL
    > = {
      authorizePrincipalForEntitlement: authorizeTestPrincipal,
      getEntitlementForCurrentPrincipal: async () => eligibleEntitlement(),
      getReleaseCatalogue: async () => ({
        currentReleaseId: release.releaseId,
        manifests: [release],
      }),
      grantRepository: new FakeDownloadGrantRepository(),
      now: () => NOW,
    };
    const result = await queryAccountDownload(
      AUTHORIZATION_PRINCIPAL,
      {},
      dependencies,
    );
    expect(result.state).toBe("available");
    expect(JSON.stringify(result)).not.toMatch(
      /objectKey|objectVersionId|token|signedUrl/iu,
    );
  });

  it("issues only a same-origin credential-free href while keeping the grant separate", async () => {
    const release = createAvailableReleaseFixture();
    const dependencies: AccountDownloadServiceDependencies<
      typeof AUTHORIZATION_PRINCIPAL
    > = {
      authorizePrincipalForEntitlement: authorizeTestPrincipal,
      getEntitlementForCurrentPrincipal: async () => eligibleEntitlement(),
      getReleaseCatalogue: async () => ({
        currentReleaseId: release.releaseId,
        manifests: [release],
      }),
      grantRepository: new FakeDownloadGrantRepository(),
      now: () => NOW,
    };
    const issued = await issueAccountDownloadGrant(
      AUTHORIZATION_PRINCIPAL,
      { releaseId: release.releaseId },
      dependencies,
    );
    expect(issued.result.state).toBe("issued");
    if (issued.result.state !== "issued")
      throw new Error("Synthetic download was not issued");
    expect(issued.result.href).toMatch(
      /^\/api\/releases\/artifacts\/[A-Za-z0-9._:-]+$/u,
    );
    expect(JSON.stringify(issued.result)).not.toContain(
      issued.grant?.token ?? "not-present",
    );
    expect(issued.grant?.token).toMatch(/^v1\./u);
  });

  it("fails closed for entitlement and release lifecycle states", async () => {
    const available = createAvailableReleaseFixture();
    const paused = transitionRelease(available, "paused", {
      at: "2026-08-29T11:30:00.000Z",
      notice: {
        noticeId: "notice.pause.test",
        reasonCode: "verification_review",
      },
    });
    const base = {
      authorizePrincipalForEntitlement: authorizeTestPrincipal,
      grantRepository: new FakeDownloadGrantRepository(),
      now: () => NOW,
    };
    expect(
      (
        await queryAccountDownload(
          AUTHORIZATION_PRINCIPAL,
          {},
          {
            ...base,
            getEntitlementForCurrentPrincipal: async () => ({
              state: "ineligible" as const,
              reason: "revoked" as const,
            }),
            getReleaseCatalogue: async () => ({
              currentReleaseId: available.releaseId,
              manifests: [available],
            }),
          },
        )
      ).state,
    ).toBe("ineligible");
    expect(
      (
        await queryAccountDownload(
          AUTHORIZATION_PRINCIPAL,
          {},
          {
            ...base,
            getEntitlementForCurrentPrincipal: async () =>
              eligibleEntitlement(),
            getReleaseCatalogue: async () => ({
              currentReleaseId: paused.releaseId,
              manifests: [paused],
            }),
          },
        )
      ).state,
    ).toBe("paused");
  });

  it("publishes updater metadata only for an available approved release", () => {
    expect(
      getNativeUpdaterContract(
        getCurrentPublicRelease({ currentReleaseId: null, manifests: [] }),
      ),
    ).toEqual({ contractVersion: 1, state: "disabled", reason: "prelaunch" });
    const release = createAvailableReleaseFixture();
    const updater = getNativeUpdaterContract(
      getCurrentPublicRelease({
        currentReleaseId: release.releaseId,
        manifests: [release],
      }),
    );
    expect(updater.state).toBe("available");
    expect(JSON.stringify(updater)).not.toMatch(
      /session|token|licen[cs]e|\?/iu,
    );
  });
});

describe("immutable object identity and authorised transfer", () => {
  it("writes a new version-addressed fake object and scopes internal signed URLs", async () => {
    const release = createAvailableReleaseFixture();
    const artifacts = new FakeReleaseArtifactAccess(() => NOW);
    const { objectVersionId: ignoredVersion, ...uploadIdentity } =
      release.artifact;
    void ignoredVersion;
    const stored = await artifacts.putImmutable({
      identity: uploadIdentity,
      body: TEST_ARTIFACT_BYTES,
    });
    expect(stored.objectVersionId).toBe("test-version-1");
    const signed = await artifacts.createInternalSignedGetUrl(
      { ...release.artifact, objectVersionId: stored.objectVersionId },
      { expiresInSeconds: 300 },
    );
    expect(signed.url).toMatch(
      /^https:\/\/objects\.ipxease\.test\/internal\//u,
    );
    expect(signed.expiresAt.toISOString()).toBe("2026-08-29T11:05:00.000Z");
    await expect(
      artifacts.putImmutable({
        identity: uploadIdentity,
        body: TEST_ARTIFACT_BYTES,
      }),
    ).rejects.toThrow("immutable key conflict");
    await expect(
      artifacts.createInternalSignedGetUrl(
        { ...release.artifact, objectVersionId: stored.objectVersionId },
        { expiresInSeconds: 601 },
      ),
    ).rejects.toThrow("lifetime is outside policy");
  });

  it("verifies exact size, type, hash, checksum and release metadata", async () => {
    const release = createAvailableReleaseFixture();
    const artifacts = new FakeReleaseArtifactAccess(() => NOW);
    artifacts.seed(release.artifact, TEST_ARTIFACT_BYTES);
    const metadata = await artifacts.head(release.artifact);
    expect(verifyStoredArtifactMetadata(release, metadata)).toEqual({
      valid: true,
    });
    expect(
      verifyStoredArtifactMetadata(release, {
        ...metadata,
        contentType: "text/html",
      }),
    ).toEqual({ valid: false, reason: "content_type_mismatch" });
    expect(
      verifyStoredArtifactMetadata(release, {
        ...metadata,
        sizeBytes: metadata.sizeBytes + 1,
      }),
    ).toEqual({ valid: false, reason: "size_mismatch" });
    expect(
      verifyStoredArtifactMetadata(release, {
        ...metadata,
        sha256: "f".repeat(64),
      }),
    ).toEqual({ valid: false, reason: "sha256_mismatch" });
    artifacts.substitute(
      release.artifact,
      fakeStoredObject(release.artifact, new Uint8Array(7)),
    );
    expect(
      verifyStoredArtifactMetadata(
        release,
        await artifacts.head(release.artifact),
      ),
    ).toEqual({ valid: false, reason: "checksum_mismatch" });
  });

  it("serves GET, HEAD and Range with no-store headers and reauthorises every attempt", async () => {
    const release = createAvailableReleaseFixture();
    const artifacts = new FakeReleaseArtifactAccess(() => NOW);
    artifacts.seed(release.artifact, TEST_ARTIFACT_BYTES);
    const grants = new FakeDownloadGrantRepository();
    const issued = await issueDownloadGrant(grants, PRINCIPAL_SCOPE, release, {
      now: NOW,
      generateToken: () => FIXED_TOKEN,
    });
    let authorizationChecks = 0;
    let entitlementChecks = 0;
    let rateLimitChecks = 0;
    const handler = createArtifactDownloadHandler({
      grantRepository: grants,
      artifactAccess: artifacts,
      resolveRequestId: () => "request-download-test",
      evaluateSensitiveRequest: () => "allowed",
      consumeTransferRateLimit: async () => {
        rateLimitChecks += 1;
        return { allowed: true };
      },
      resolveAndAuthorizePrincipal: async () => {
        authorizationChecks += 1;
        return {
          allowed: true,
          scope: PRINCIPAL_SCOPE,
          principal: AUTHORIZATION_PRINCIPAL,
        };
      },
      authorizeEntitlementObject: async () => true,
      getEntitlementForCurrentPrincipal: async () => {
        entitlementChecks += 1;
        return eligibleEntitlement();
      },
      getReleaseCatalogue: async () => ({
        currentReleaseId: release.releaseId,
        manifests: [release],
      }),
      toFailureResponse: ({ failure, retryAfterSeconds }) =>
        new Response(JSON.stringify({ failure }), {
          status:
            failure === "rate_limited"
              ? 429
              : failure === "dependency_unavailable"
                ? 503
                : 403,
          headers: {
            "Cache-Control": "private, no-store",
            ...(retryAfterSeconds === undefined
              ? {}
              : { "Retry-After": String(retryAfterSeconds) }),
          },
        }),
      audit: async () => {},
      now: () => NOW,
    });
    const cookie = serializeDownloadGrantCookie(issued, NOW).split(";")[0];
    if (cookie === undefined)
      throw new Error("Synthetic download cookie is missing");
    const url = `https://www.ipxease.test/api/releases/artifacts/${release.releaseId}`;

    const full = await handler(
      new Request(url, { headers: { Cookie: cookie } }),
      release.releaseId,
    );
    expect(full.status).toBe(200);
    expect(full.headers.get("Cache-Control")).toContain("no-store");
    expect(full.headers.get("Content-Disposition")).toContain("attachment");
    expect(Buffer.from(await full.arrayBuffer())).toEqual(
      Buffer.from(TEST_ARTIFACT_BYTES),
    );

    const head = await handler(
      new Request(url, { method: "HEAD", headers: { Cookie: cookie } }),
      release.releaseId,
    );
    expect(head.status).toBe(200);
    expect(head.headers.get("Content-Length")).toBe(
      String(TEST_ARTIFACT_BYTES.byteLength),
    );

    const partial = await handler(
      new Request(url, {
        headers: { Cookie: cookie, Range: "bytes=2-4" },
      }),
      release.releaseId,
    );
    expect(partial.status).toBe(206);
    expect(partial.headers.get("Content-Range")).toBe("bytes 2-4/7");
    expect(Buffer.from(await partial.arrayBuffer())).toEqual(
      Buffer.from(TEST_ARTIFACT_BYTES.slice(2, 5)),
    );
    expect(authorizationChecks).toBe(3);
    expect(entitlementChecks).toBe(3);
    expect(rateLimitChecks).toBe(3);
    const consumed = await validateDownloadGrant(
      grants,
      issued.token,
      PRINCIPAL_SCOPE,
      release,
      { method: "GET", now: NOW },
    );
    expect(consumed.valid).toBe(true);
    if (!consumed.valid) throw new Error("Synthetic grant did not validate");
    expect(consumed.grant.requestCount).toBe(3);
    expect(consumed.grant.bytesServed).toBe(10n);
  });

  it("rejects query credentials, expired grants, recalled state and stored-object substitution", async () => {
    const release = createAvailableReleaseFixture();
    const artifacts = new FakeReleaseArtifactAccess(() => NOW);
    artifacts.seed(release.artifact, TEST_ARTIFACT_BYTES);
    const grants = new FakeDownloadGrantRepository();
    const issued = await issueDownloadGrant(grants, PRINCIPAL_SCOPE, release, {
      now: new Date(NOW.getTime() - 600_000),
      ttlSeconds: 60,
      generateToken: () => FIXED_TOKEN,
    });
    let catalogueRelease = release;
    const handler = createArtifactDownloadHandler({
      grantRepository: grants,
      artifactAccess: artifacts,
      resolveRequestId: () => "request-download-deny",
      evaluateSensitiveRequest: () => "allowed",
      consumeTransferRateLimit: async () => ({ allowed: true }),
      resolveAndAuthorizePrincipal: async () => ({
        allowed: true,
        scope: PRINCIPAL_SCOPE,
        principal: AUTHORIZATION_PRINCIPAL,
      }),
      authorizeEntitlementObject: async () => true,
      getEntitlementForCurrentPrincipal: async () => eligibleEntitlement(),
      getReleaseCatalogue: async () => ({
        currentReleaseId: catalogueRelease.releaseId,
        manifests: [catalogueRelease],
      }),
      toFailureResponse: ({ failure }) =>
        new Response(JSON.stringify({ failure }), {
          status: failure === "integrity_failure" ? 503 : 403,
          headers: { "Cache-Control": "private, no-store" },
        }),
      audit: async () => {},
      now: () => NOW,
    });
    const cookie = `${DOWNLOAD_GRANT_COOKIE_NAME}=${issued.token}`;
    const base = `https://www.ipxease.test/api/releases/artifacts/${release.releaseId}`;

    const query = await handler(
      new Request(`${base}?token=${issued.token}`, {
        headers: { Cookie: cookie },
      }),
      release.releaseId,
    );
    expect(await query.text()).not.toContain(issued.token);

    const expired = await handler(
      new Request(base, { headers: { Cookie: cookie } }),
      release.releaseId,
    );
    expect(await expired.json()).toEqual({ failure: "grant_expired" });
    expect(expired.headers.get("Set-Cookie")).toContain("Max-Age=0");

    catalogueRelease = transitionRelease(release, "recalled", {
      at: "2026-08-29T11:30:00.000Z",
      notice: { noticeId: "notice.recall.test", reasonCode: "security_review" },
    });
    const recalled = await handler(
      new Request(base, { headers: { Cookie: cookie } }),
      release.releaseId,
    );
    expect(await recalled.json()).toEqual({ failure: "release_unavailable" });

    catalogueRelease = release;
    const fresh = await issueDownloadGrant(grants, PRINCIPAL_SCOPE, release, {
      now: NOW,
      generateToken: () => FIXED_TOKEN_B,
    });
    const freshCookie = `${DOWNLOAD_GRANT_COOKIE_NAME}=${fresh.token}`;
    artifacts.substitute(
      release.artifact,
      fakeStoredObject(
        {
          ...release.artifact,
          contentType: "application/zip",
        },
        TEST_ARTIFACT_BYTES,
      ),
    );
    const substituted = await handler(
      new Request(base, { headers: { Cookie: freshCookie } }),
      release.releaseId,
    );
    expect(await substituted.json()).toEqual({ failure: "integrity_failure" });
  });
});

describe("download issuance mutation boundary", () => {
  it("requires origin/rate policy and emits the grant only as an HttpOnly cookie", async () => {
    const release = createAvailableReleaseFixture();
    const grants = new FakeDownloadGrantRepository();
    const accountDependencies: AccountDownloadServiceDependencies<
      typeof AUTHORIZATION_PRINCIPAL
    > = {
      authorizePrincipalForEntitlement: authorizeTestPrincipal,
      getEntitlementForCurrentPrincipal: async () => eligibleEntitlement(),
      getReleaseCatalogue: async () => ({
        currentReleaseId: release.releaseId,
        manifests: [release],
      }),
      grantRepository: grants,
      now: () => NOW,
    };
    let rateChecks = 0;
    const handler = createDownloadIssuanceHandler({
      resolveRequestId: () => "request-issuance-test",
      evaluateSensitiveRequest: () => "allowed",
      verifyMutationOrigin: (request) =>
        request.headers.get("origin") === "https://www.ipxease.test" &&
        request.headers.get("sec-fetch-site") === "same-origin" &&
        request.headers.get("x-ipxease-mutation") === "v1",
      resolveCurrentPrincipal: async () => ({
        state: "authenticated",
        principal: AUTHORIZATION_PRINCIPAL,
      }),
      consumeIssuanceRateLimit: async () => {
        rateChecks += 1;
        return { allowed: true };
      },
      issue: (principal, input) =>
        issueAccountDownloadGrant(principal, input, accountDependencies),
      toFailureResponse: ({ failure }) =>
        new Response(JSON.stringify({ failure }), {
          status: failure === "rate_limited" ? 429 : 403,
          headers: { "Cache-Control": "private, no-store" },
        }),
      audit: async () => {},
      now: () => NOW,
    });
    const response = await handler(
      new Request("https://www.ipxease.test/api/releases/downloads", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Origin: "https://www.ipxease.test",
          "Sec-Fetch-Site": "same-origin",
          "X-IPXEase-Mutation": "v1",
        },
        body: JSON.stringify({ releaseId: release.releaseId }),
      }),
    );
    expect(response.status).toBe(201);
    expect(response.headers.get("Set-Cookie")).toMatch(
      new RegExp(`^${DOWNLOAD_GRANT_COOKIE_NAME}=v1\\.[A-Za-z0-9_-]{43};`, "u"),
    );
    const body = await response.text();
    expect(body).not.toMatch(/v1\.[A-Za-z0-9_-]{43}/u);
    expect(JSON.parse(body)).toEqual(
      expect.objectContaining({
        state: "issued",
        href: `/api/releases/artifacts/${release.releaseId}`,
      }),
    );
    const missingFetchMetadata = await handler(
      new Request("https://www.ipxease.test/api/releases/downloads", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Origin: "https://www.ipxease.test",
          "X-IPXEase-Mutation": "v1",
        },
        body: JSON.stringify({ releaseId: release.releaseId }),
      }),
    );
    expect(await missingFetchMetadata.json()).toEqual({
      failure: "origin_denied",
    });
    expect(rateChecks).toBe(1);
  });

  it("rejects query credentials, cross-origin policy failure and identity-field tamper", async () => {
    const release = createAvailableReleaseFixture();
    const createHandler = (originAllowed: boolean) =>
      createDownloadIssuanceHandler<string>({
        resolveRequestId: () => "request-issuance-deny",
        evaluateSensitiveRequest: () => "allowed",
        verifyMutationOrigin: () => originAllowed,
        resolveCurrentPrincipal: async () => ({
          state: "authenticated",
          principal: "server-principal",
        }),
        consumeIssuanceRateLimit: async () => ({ allowed: true }),
        issue: async () => {
          throw new Error("must not issue");
        },
        toFailureResponse: ({ failure }) =>
          new Response(JSON.stringify({ failure }), {
            status: 403,
            headers: { "Cache-Control": "private, no-store" },
          }),
        audit: async () => {},
        now: () => NOW,
      });
    const query = await createHandler(true)(
      issuanceRequest(
        `https://www.ipxease.test/api/releases/downloads?token=${FIXED_TOKEN}`,
        { releaseId: release.releaseId },
      ),
    );
    expect(await query.text()).not.toContain(FIXED_TOKEN);

    const origin = await createHandler(false)(
      issuanceRequest("https://www.ipxease.test/api/releases/downloads", {
        releaseId: release.releaseId,
      }),
    );
    expect(await origin.json()).toEqual({ failure: "origin_denied" });

    const tamper = await createHandler(true)(
      issuanceRequest("https://www.ipxease.test/api/releases/downloads", {
        releaseId: release.releaseId,
        subjectId: "victim",
      }),
    );
    expect(await tamper.json()).toEqual({ failure: "invalid_request" });
  });
});
