// @vitest-environment node

import { beforeEach, describe, expect, it, vi } from "vitest";

import type { ApprovedReleaseManifest } from "@/content/releases";

import { createFakeReleaseRuntime } from "../__fixtures__/release-runtime-fixture";
import { createAvailableReleaseFixture } from "../__fixtures__/release-fixtures";
import type { ReleaseCatalogueSnapshot } from "../domain/release-selection";
import type { ReleaseRuntime } from "../server/release-runtime";

const mocks = vi.hoisted(() => ({
  currentApprovedRelease: null as ApprovedReleaseManifest | null,
  getReleaseRuntime: vi.fn<() => Promise<ReleaseRuntime | null>>(),
  getVerifiedReleaseCatalogue:
    vi.fn<(runtime: ReleaseRuntime) => Promise<ReleaseCatalogueSnapshot>>(),
}));

vi.mock("server-only", () => ({}));
vi.mock("@/content/releases", async (importOriginal) => {
  const actual = await importOriginal<typeof import("@/content/releases")>();
  return {
    ...actual,
    get currentApprovedRelease() {
      return mocks.currentApprovedRelease;
    },
  };
});
vi.mock("../server/release-runtime", () => ({ getReleaseRuntime: mocks.getReleaseRuntime }));
vi.mock("../server/verified-release-catalogue", () => ({
  getVerifiedReleaseCatalogue: mocks.getVerifiedReleaseCatalogue,
}));

import { getCurrentRelease } from "../public/get-current-release";

const RELEASE = createAvailableReleaseFixture({
  knownLimitationIds: Object.freeze(["release-public-artifact-unapproved"]),
});
const SNAPSHOT = Object.freeze({
  currentReleaseId: RELEASE.releaseId,
  manifests: Object.freeze([RELEASE]),
});
const RUNTIME = createFakeReleaseRuntime(
  { auditEvents: [], auditFails: false, rateAllowed: true, retryAfterSeconds: 10 },
  { catalogueSnapshot: SNAPSHOT },
);

function approvedRelease(): ApprovedReleaseManifest {
  if (RELEASE.evidence === undefined || RELEASE.publishedAt === undefined) {
    throw new Error("Synthetic release is not published");
  }
  return Object.freeze({
    version: RELEASE.version,
    buildVersion: RELEASE.buildVersion,
    state: "available",
    publishedAt: RELEASE.publishedAt.slice(0, 10),
    compatibility: Object.freeze({
      macOS: Object.freeze({
        minimum: RELEASE.compatibility.macOS.minimum,
        ...(RELEASE.compatibility.macOS.maximum === undefined
          ? {}
          : { maximum: RELEASE.compatibility.macOS.maximum }),
      }),
    }),
    architectures: [...RELEASE.artifact.architectures],
    artifactObjectVersionId: RELEASE.artifact.objectVersionId,
    artifactSizeBytes: RELEASE.artifact.sizeBytes,
    artifactSha256: RELEASE.artifact.sha256,
    artifactContentType: RELEASE.artifact.contentType,
    appleTeamIdentity: RELEASE.evidence.signing.identity,
    notarisationEvidence: RELEASE.evidence.notarization.reference.path,
    releaseNotesSlug: RELEASE.releaseNotesSlug,
    knownLimitationIds: [
      "release-public-artifact-unapproved",
    ] satisfies ApprovedReleaseManifest["knownLimitationIds"],
    minimumEntitlement: RELEASE.eligibility.productKeys[0] ?? "missing",
    approvedBy: RELEASE.evidence.approval.releaseReviewerId,
    approvalDate: RELEASE.evidence.approval.approvedAt.slice(0, 10),
    rollbackPredecessor: RELEASE.predecessorReleaseId ?? null,
    gates: Object.freeze({
      hash: "passed",
      signing: "passed",
      notarisation: "passed",
      malwareScan: "passed",
      cleanInstallAndLaunch: "passed",
    }),
  });
}

beforeEach(() => {
  vi.clearAllMocks();
  mocks.currentApprovedRelease = null;
  mocks.getReleaseRuntime.mockResolvedValue(RUNTIME);
  mocks.getVerifiedReleaseCatalogue.mockResolvedValue(SNAPSHOT);
});

describe("configured current public release", () => {
  it("returns prelaunch without touching runtime while W03 approval is null", async () => {
    await expect(getCurrentRelease()).resolves.toEqual({ state: "prelaunch" });
    expect(mocks.getReleaseRuntime).not.toHaveBeenCalled();
  });

  it("returns only a byte-for-byte content-approved release projection", async () => {
    mocks.currentApprovedRelease = approvedRelease();
    await expect(getCurrentRelease()).resolves.toEqual(
      expect.objectContaining({
        state: "available",
        release: expect.objectContaining({ releaseId: RELEASE.releaseId }),
      }),
    );
  });

  it("degrades when runtime or verified catalogue composition is unavailable", async () => {
    mocks.currentApprovedRelease = approvedRelease();
    mocks.getReleaseRuntime.mockResolvedValueOnce(null);
    await expect(getCurrentRelease()).resolves.toEqual({ state: "degraded" });

    mocks.getVerifiedReleaseCatalogue.mockRejectedValueOnce(
      new Error("synthetic catalogue outage"),
    );
    await expect(getCurrentRelease()).resolves.toEqual({ state: "degraded" });
  });

  it.each([
    ["no selected release", () => ({ currentReleaseId: null, manifests: [] })],
    [
      "invalid selected release",
      () => ({
        currentReleaseId: RELEASE.releaseId,
        manifests: [{ releaseId: RELEASE.releaseId }],
      }),
    ],
  ] as const)("degrades for %s", async (_label, snapshot) => {
    mocks.currentApprovedRelease = approvedRelease();
    mocks.getVerifiedReleaseCatalogue.mockResolvedValueOnce(snapshot());
    await expect(getCurrentRelease()).resolves.toEqual({ state: "degraded" });
  });

  it.each([
    ["version", (value: ApprovedReleaseManifest) => ({ ...value, version: "2.0.0" })],
    ["build", (value: ApprovedReleaseManifest) => ({ ...value, buildVersion: "200" })],
    ["state", (value: ApprovedReleaseManifest) => ({ ...value, state: "paused" as const })],
    [
      "publication date",
      (value: ApprovedReleaseManifest) => ({ ...value, publishedAt: "2026-08-28" }),
    ],
    [
      "minimum macOS",
      (value: ApprovedReleaseManifest) => ({
        ...value,
        compatibility: { macOS: { ...value.compatibility.macOS, minimum: "14.0.0" } },
      }),
    ],
    [
      "maximum macOS",
      (value: ApprovedReleaseManifest) => ({
        ...value,
        compatibility: { macOS: { ...value.compatibility.macOS, maximum: "26.0.0" } },
      }),
    ],
    [
      "architectures",
      (value: ApprovedReleaseManifest) => ({
        ...value,
        architectures: ["x86_64" as const, "arm64" as const],
      }),
    ],
    [
      "object version",
      (value: ApprovedReleaseManifest) => ({ ...value, artifactObjectVersionId: "other-version" }),
    ],
    ["size", (value: ApprovedReleaseManifest) => ({ ...value, artifactSizeBytes: 8 })],
    ["hash", (value: ApprovedReleaseManifest) => ({ ...value, artifactSha256: "a".repeat(64) })],
    [
      "content type",
      (value: ApprovedReleaseManifest) => ({
        ...value,
        artifactContentType: "application/zip" as const,
      }),
    ],
    ["release note", (value: ApprovedReleaseManifest) => ({ ...value, releaseNotesSlug: "other" })],
    [
      "limitations",
      (value: ApprovedReleaseManifest) => ({
        ...value,
        knownLimitationIds: [
          "release-macos-support-range-unapproved" as const,
          "release-public-artifact-unapproved" as const,
        ],
      }),
    ],
    [
      "product eligibility",
      (value: ApprovedReleaseManifest) => ({ ...value, minimumEntitlement: "other-product" }),
    ],
    [
      "rollback predecessor",
      (value: ApprovedReleaseManifest) => ({ ...value, rollbackPredecessor: null }),
    ],
    [
      "signing identity",
      (value: ApprovedReleaseManifest) => ({ ...value, appleTeamIdentity: "other" }),
    ],
    [
      "notarisation",
      (value: ApprovedReleaseManifest) => ({ ...value, notarisationEvidence: "other" }),
    ],
    ["reviewer", (value: ApprovedReleaseManifest) => ({ ...value, approvedBy: "other" })],
    [
      "approval date",
      (value: ApprovedReleaseManifest) => ({ ...value, approvalDate: "2026-08-28" }),
    ],
  ] as const)("degrades on %s content approval mismatch", async (_label, mutate) => {
    mocks.currentApprovedRelease = Object.freeze(mutate(approvedRelease()));
    await expect(getCurrentRelease()).resolves.toEqual({ state: "degraded" });
  });

  it("requires the sole canonical product key", async () => {
    mocks.currentApprovedRelease = approvedRelease();
    const release = createAvailableReleaseFixture({
      ...RELEASE,
      eligibility: Object.freeze({
        ...RELEASE.eligibility,
        productKeys: Object.freeze(["ipxease", "additional-product"]),
      }),
    });
    mocks.getVerifiedReleaseCatalogue.mockResolvedValueOnce({
      currentReleaseId: release.releaseId,
      manifests: [release],
    });
    await expect(getCurrentRelease()).resolves.toEqual({ state: "degraded" });
  });
});
