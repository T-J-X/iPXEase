// @vitest-environment node

/* oxlint-disable typescript/no-unsafe-type-assertion -- Minimal synthetic W05 rows isolate W18 orchestration; canonical shape validation has its own exhaustive suite. */

import { beforeEach, describe, expect, it, vi } from "vitest";

import type { CurrentReleaseCatalogueDto, ReleaseManifestDto } from "@/contracts/releases";

import {
  createFakeReleaseRuntime,
  type FakeReleaseRuntimeControls,
} from "../__fixtures__/release-runtime-fixture";
import {
  createAvailableReleaseFixture,
  createCandidateReleaseFixture,
} from "../__fixtures__/release-fixtures";
import type { ReleaseManifest } from "../domain/release-manifest";
import { transitionRelease } from "../domain/release-state-machine";

const mocks = vi.hoisted(() => ({
  canonicalCatalogueMatchesReleaseSnapshot: vi.fn<(...input: unknown[]) => boolean>(),
  canonicalReleaseMatchesInternal: vi.fn<(...input: unknown[]) => boolean>(),
  validateCanonicalReleaseManifest: vi.fn<(...input: unknown[]) => { valid: boolean }>(),
  verifyCanonicalReleasePublicationContent: vi.fn<(...input: unknown[]) => string>(),
  verifyCanonicalReleaseStateNotice: vi.fn<(...input: unknown[]) => { state: string }>(),
}));

vi.mock("server-only", () => ({}));
vi.mock("../integrations/canonical-release-catalogue", async (importOriginal) => {
  const actual =
    await importOriginal<typeof import("../integrations/canonical-release-catalogue")>();
  return {
    ...actual,
    canonicalCatalogueMatchesReleaseSnapshot: mocks.canonicalCatalogueMatchesReleaseSnapshot,
    canonicalReleaseMatchesInternal: mocks.canonicalReleaseMatchesInternal,
  };
});
vi.mock("../integrations/canonical-release-validation", async (importOriginal) => {
  const actual =
    await importOriginal<typeof import("../integrations/canonical-release-validation")>();
  return {
    ...actual,
    validateCanonicalReleaseManifest: mocks.validateCanonicalReleaseManifest,
  };
});
vi.mock("../integrations/release-content", () => ({
  verifyCanonicalReleasePublicationContent: mocks.verifyCanonicalReleasePublicationContent,
  verifyCanonicalReleaseStateNotice: mocks.verifyCanonicalReleaseStateNotice,
}));

import { getVerifiedReleaseCatalogue } from "../server/verified-release-catalogue";

const NOW = new Date("2026-08-29T11:00:00.000Z");
const CURRENT_ID = "018f0000-0000-7000-8000-000000000018";
const HISTORICAL_ID = "018f0000-0000-7000-8000-000000000019";

function canonicalRelease(id: string): ReleaseManifestDto {
  return { id } as unknown as ReleaseManifestDto;
}

function canonicalCatalogue(id = CURRENT_ID): CurrentReleaseCatalogueDto {
  return {
    channel: "stable",
    revision: 1n,
    release: canonicalRelease(id),
    manifestDigest: "a".repeat(64),
    updatedAt: "2026-08-29T10:30:00.000Z",
  } as CurrentReleaseCatalogueDto;
}

function withReleaseId(releaseId: string): ReleaseManifest {
  const base = createAvailableReleaseFixture();
  return createAvailableReleaseFixture({
    releaseId,
    predecessorReleaseId: undefined,
    artifact: Object.freeze({
      ...base.artifact,
      metadata: Object.freeze({ ...base.artifact.metadata, releaseId }),
    }),
  });
}

function stateful(state: "paused" | "recalled", releaseId = CURRENT_ID): ReleaseManifest {
  const available = withReleaseId(releaseId);
  return transitionRelease(available, state, {
    at: "2026-08-29T10:45:00.000Z",
    notice: {
      noticeId: `notice-${state}-test`,
      reasonCode: state === "paused" ? "verification_review" : "security_review",
    },
  });
}

function controls(): FakeReleaseRuntimeControls {
  return { auditEvents: [], auditFails: false, rateAllowed: true, retryAfterSeconds: 10 };
}

beforeEach(() => {
  vi.clearAllMocks();
  mocks.canonicalCatalogueMatchesReleaseSnapshot.mockReturnValue(true);
  mocks.canonicalReleaseMatchesInternal.mockReturnValue(true);
  mocks.validateCanonicalReleaseManifest.mockReturnValue({ valid: true });
  mocks.verifyCanonicalReleasePublicationContent.mockReturnValue("verified");
  mocks.verifyCanonicalReleaseStateNotice.mockReturnValue({ state: "verified" });
});

describe("verified release catalogue composition", () => {
  it("accepts a canonical prelaunch projection with no manufactured release", async () => {
    const snapshot = Object.freeze({ currentReleaseId: null, manifests: Object.freeze([]) });
    const runtime = createFakeReleaseRuntime(controls(), {
      catalogueSnapshot: snapshot,
      now: NOW,
    });
    await expect(getVerifiedReleaseCatalogue(runtime)).resolves.toBe(snapshot);
    expect(mocks.verifyCanonicalReleasePublicationContent).not.toHaveBeenCalled();
  });

  it("rejects any adapter projection that does not bind to the exact W05 read", async () => {
    mocks.canonicalCatalogueMatchesReleaseSnapshot.mockReturnValueOnce(false);
    const runtime = createFakeReleaseRuntime(controls(), {
      canonicalCatalogue: canonicalCatalogue(),
      catalogueSnapshot: Object.freeze({ currentReleaseId: CURRENT_ID, manifests: [] }),
      now: NOW,
    });
    await expect(getVerifiedReleaseCatalogue(runtime)).rejects.toThrow(/projection failed/u);
  });

  it("skips draft/candidate rows rather than presenting them as published", async () => {
    const candidate = createCandidateReleaseFixture();
    const runtime = createFakeReleaseRuntime(controls(), {
      catalogueSnapshot: Object.freeze({
        currentReleaseId: null,
        manifests: Object.freeze([{ not: "a manifest" }, candidate]),
      }),
      now: NOW,
    });
    await expect(getVerifiedReleaseCatalogue(runtime)).resolves.toEqual(
      expect.objectContaining({ currentReleaseId: null }),
    );
    expect(mocks.verifyCanonicalReleasePublicationContent).not.toHaveBeenCalled();
  });

  it("verifies current publication content at the runtime clock", async () => {
    const current = withReleaseId(CURRENT_ID);
    const runtime = createFakeReleaseRuntime(controls(), {
      canonicalCatalogue: canonicalCatalogue(),
      catalogueSnapshot: Object.freeze({ currentReleaseId: CURRENT_ID, manifests: [current] }),
      now: NOW,
    });
    await expect(getVerifiedReleaseCatalogue(runtime)).resolves.toEqual(
      expect.objectContaining({ currentReleaseId: CURRENT_ID }),
    );
    expect(mocks.verifyCanonicalReleasePublicationContent).toHaveBeenCalledWith(current, NOW);
  });

  it("rejects unapproved publication content", async () => {
    mocks.verifyCanonicalReleasePublicationContent.mockReturnValueOnce("missing");
    const current = withReleaseId(CURRENT_ID);
    const runtime = createFakeReleaseRuntime(controls(), {
      canonicalCatalogue: canonicalCatalogue(),
      catalogueSnapshot: Object.freeze({ currentReleaseId: CURRENT_ID, manifests: [current] }),
      now: NOW,
    });
    await expect(getVerifiedReleaseCatalogue(runtime)).rejects.toThrow(/content is not approved/u);
  });

  it("requires every historical published row to have a canonical UUID identity", async () => {
    const current = withReleaseId(CURRENT_ID);
    const historical = withReleaseId("historical-not-a-uuid");
    const runtime = createFakeReleaseRuntime(controls(), {
      canonicalCatalogue: canonicalCatalogue(),
      catalogueSnapshot: Object.freeze({
        currentReleaseId: CURRENT_ID,
        manifests: [current, historical],
      }),
      now: NOW,
    });
    await expect(getVerifiedReleaseCatalogue(runtime)).rejects.toThrow(/no canonical identity/u);
  });

  it.each([
    ["missing", undefined, true, true],
    ["invalid", canonicalRelease(HISTORICAL_ID), false, true],
    ["mismatch", canonicalRelease(HISTORICAL_ID), true, false],
  ] as const)(
    "rejects a %s historical canonical binding",
    async (_label, canonicalHistorical, canonicalValid, matches) => {
      mocks.validateCanonicalReleaseManifest.mockReturnValue({ valid: canonicalValid });
      mocks.canonicalReleaseMatchesInternal.mockReturnValue(matches);
      const current = withReleaseId(CURRENT_ID);
      const historical = withReleaseId(HISTORICAL_ID);
      const canonicalReleases =
        canonicalHistorical === undefined
          ? new Map<string, ReleaseManifestDto>()
          : new Map([[HISTORICAL_ID, canonicalHistorical]]);
      const runtime = createFakeReleaseRuntime(controls(), {
        canonicalCatalogue: canonicalCatalogue(),
        canonicalReleases,
        catalogueSnapshot: Object.freeze({
          currentReleaseId: CURRENT_ID,
          manifests: [current, historical],
        }),
        now: NOW,
      });
      await expect(getVerifiedReleaseCatalogue(runtime)).rejects.toThrow(/canonical binding/u);
    },
  );

  it("accepts an independently validated historical binding", async () => {
    const current = withReleaseId(CURRENT_ID);
    const historical = withReleaseId(HISTORICAL_ID);
    const runtime = createFakeReleaseRuntime(controls(), {
      canonicalCatalogue: canonicalCatalogue(),
      canonicalReleases: new Map([[HISTORICAL_ID, canonicalRelease(HISTORICAL_ID)]]),
      catalogueSnapshot: Object.freeze({
        currentReleaseId: CURRENT_ID,
        manifests: [current, historical],
      }),
      now: NOW,
    });
    await expect(getVerifiedReleaseCatalogue(runtime)).resolves.toEqual(
      expect.objectContaining({ currentReleaseId: CURRENT_ID }),
    );
    expect(mocks.canonicalReleaseMatchesInternal).toHaveBeenCalledWith(
      expect.objectContaining({ id: HISTORICAL_ID }),
      historical,
    );
  });

  it.each(["paused", "recalled"] as const)(
    "requires the exact reviewed %s notice reference",
    async (state) => {
      const current = stateful(state);
      mocks.verifyCanonicalReleaseStateNotice.mockReturnValueOnce({ state: "mismatch" });
      const runtime = createFakeReleaseRuntime(controls(), {
        canonicalCatalogue: canonicalCatalogue(),
        catalogueSnapshot: Object.freeze({ currentReleaseId: CURRENT_ID, manifests: [current] }),
        now: NOW,
      });
      await expect(getVerifiedReleaseCatalogue(runtime)).rejects.toThrow(/notice is not approved/u);

      mocks.verifyCanonicalReleaseStateNotice.mockReturnValueOnce({ state: "verified" });
      await expect(getVerifiedReleaseCatalogue(runtime)).resolves.toEqual(
        expect.objectContaining({ currentReleaseId: CURRENT_ID }),
      );
      expect(mocks.verifyCanonicalReleaseStateNotice).toHaveBeenLastCalledWith(
        expect.objectContaining({ releaseId: CURRENT_ID, state }),
        NOW,
      );
    },
  );
});
