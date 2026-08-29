import { describe, expect, it } from "vitest";

import {
  createAvailableReleaseFixture,
  createCandidateReleaseFixture,
} from "../__fixtures__/release-fixtures";
import { buildImmutableArtifactKey, type ReleaseManifest } from "../domain/release-manifest";
import {
  isReleaseCompatible,
  selectCurrentCompatibleRelease,
  selectCurrentPublicRelease,
  selectPublicReleaseById,
} from "../domain/release-selection";
import {
  canTransitionRelease,
  evaluateCandidatePublication,
  planReleaseRollback,
  transitionRelease,
} from "../domain/release-state-machine";

const NOTICE = Object.freeze({
  noticeId: "notice-test-only",
  reasonCode: "verification_review",
});

function availableIdentity(
  releaseId: string,
  options: Readonly<{
    version?: string;
    publishedAt?: string;
    predecessorReleaseId?: string;
  }> = {},
): ReleaseManifest {
  const base = createAvailableReleaseFixture();
  const version = options.version ?? base.version;
  const publishedAt = options.publishedAt ?? base.publishedAt;
  return createAvailableReleaseFixture({
    releaseId,
    version,
    buildVersion: version.replaceAll(".", ""),
    releaseNotesSlug: version,
    predecessorReleaseId: options.predecessorReleaseId,
    publishedAt,
    updatedAt: publishedAt,
    artifact: {
      ...base.artifact,
      objectKey: buildImmutableArtifactKey(
        "stable",
        version,
        base.artifact.sha256,
        base.artifact.fileName,
      ),
      metadata: {
        ...base.artifact.metadata,
        releaseId,
        version,
      },
    },
  });
}

describe("release compatibility and explicit selection edges", () => {
  it("rejects malformed, non-available, architecture and version mismatches", () => {
    const available = createAvailableReleaseFixture();
    const paused = transitionRelease(available, "paused", {
      at: "2026-08-29T11:00:00.000Z",
      notice: NOTICE,
    });
    const armTarget = { architecture: "arm64" as const, macOSVersion: "15.0.0" };

    expect(isReleaseCompatible({ ...available, revision: 0 }, armTarget)).toBe(false);
    expect(isReleaseCompatible(paused, armTarget)).toBe(false);
    expect(isReleaseCompatible(available, { architecture: "x86_64", macOSVersion: "15.0.0" })).toBe(
      false,
    );
    expect(isReleaseCompatible(available, { ...armTarget, macOSVersion: "15" })).toBe(false);
    expect(isReleaseCompatible(available, { ...armTarget, macOSVersion: "14.9.9" })).toBe(false);
    expect(isReleaseCompatible(available, { ...armTarget, macOSVersion: "27.0.1" })).toBe(false);
  });

  it("accepts an open-ended compatible macOS range", () => {
    const release = createAvailableReleaseFixture({
      compatibility: { macOS: { minimum: "15.0.0" } },
    });
    expect(isReleaseCompatible(release, { architecture: "arm64", macOSVersion: "99.0.0" })).toBe(
      true,
    );
  });

  it("degrades for a missing, malformed or unpublished current pointer", () => {
    expect(
      selectCurrentPublicRelease({ currentReleaseId: "release-missing", manifests: [null, 1] }),
    ).toEqual({ state: "degraded", reason: "missing_current_release" });
    expect(
      selectCurrentPublicRelease({
        currentReleaseId: "release-invalid",
        manifests: [{ releaseId: "release-invalid" }],
      }),
    ).toEqual(expect.objectContaining({ state: "degraded", reason: "invalid_manifest" }));
    expect(
      selectCurrentPublicRelease({
        currentReleaseId: "release-test-1",
        manifests: [createCandidateReleaseFixture()],
      }),
    ).toEqual({ state: "degraded", reason: "current_release_not_public" });
  });

  it("preserves paused and recalled current states", () => {
    const available = createAvailableReleaseFixture();
    const paused = transitionRelease(available, "paused", {
      at: "2026-08-29T11:00:00.000Z",
      notice: NOTICE,
    });
    const recalled = transitionRelease(available, "recalled", {
      at: "2026-08-29T11:00:00.000Z",
      notice: NOTICE,
    });
    expect(
      selectCurrentCompatibleRelease(
        { currentReleaseId: paused.releaseId, manifests: [paused] },
        { architecture: "arm64", macOSVersion: "15.0.0" },
      ).state,
    ).toBe("paused");
    expect(
      selectCurrentCompatibleRelease(
        { currentReleaseId: recalled.releaseId, manifests: [recalled] },
        { architecture: "arm64", macOSVersion: "15.0.0" },
      ).state,
    ).toBe("recalled");
  });

  it("returns prelaunch, degraded and no-compatible states without guessing", () => {
    const available = createAvailableReleaseFixture();
    expect(
      selectCurrentCompatibleRelease(
        { currentReleaseId: null, manifests: [] },
        { architecture: "arm64", macOSVersion: "15.0.0" },
      ).state,
    ).toBe("prelaunch");
    expect(
      selectCurrentCompatibleRelease(
        { currentReleaseId: "release-missing", manifests: [] },
        { architecture: "arm64", macOSVersion: "15.0.0" },
      ).state,
    ).toBe("degraded");
    expect(
      selectCurrentCompatibleRelease(
        { currentReleaseId: available.releaseId, manifests: [available, { releaseId: "broken" }] },
        { architecture: "x86_64", macOSVersion: "15.0.0" },
      ).state,
    ).toBe("no-compatible");
  });

  it("sorts same-time compatible releases by version", () => {
    const publishedAt = "2026-08-29T12:00:00.000Z";
    const current = availableIdentity("release-current", { version: "2.0.0", publishedAt });
    const older = availableIdentity("release-older", { version: "1.9.0", publishedAt });
    const result = selectCurrentCompatibleRelease(
      { currentReleaseId: current.releaseId, manifests: [older, current] },
      { architecture: "arm64", macOSVersion: "15.0.0" },
    );
    expect(result.state).toBe("available");
    if (result.state !== "available") throw new Error("Synthetic compatible release was absent");
    expect(result.manifest.releaseId).toBe(current.releaseId);
  });

  it("filters releases published after the explicit current release", () => {
    const current = availableIdentity("release-current", {
      version: "1.0.0",
      publishedAt: "2026-08-29T11:00:00.000Z",
    });
    const future = availableIdentity("release-future", {
      version: "2.0.0",
      publishedAt: "2026-08-29T12:00:00.000Z",
    });
    const result = selectCurrentCompatibleRelease(
      { currentReleaseId: current.releaseId, manifests: [future, current] },
      { architecture: "arm64", macOSVersion: "15.0.0" },
    );
    expect(result.state).toBe("available");
    if (result.state !== "available") throw new Error("Synthetic current release was absent");
    expect(result.manifest.releaseId).toBe(current.releaseId);
  });

  it("keeps missing and malformed ID lookups indistinguishable from unavailable releases", () => {
    expect(selectPublicReleaseById({ currentReleaseId: null, manifests: [] }, "missing")).toEqual({
      state: "unavailable",
    });
    expect(
      selectPublicReleaseById(
        { currentReleaseId: null, manifests: [{ releaseId: "release-invalid" }] },
        "release-invalid",
      ),
    ).toEqual(expect.objectContaining({ state: "degraded", reason: "invalid_manifest" }));

    const available = createAvailableReleaseFixture();
    expect(
      selectPublicReleaseById(
        { currentReleaseId: available.releaseId, manifests: [available] },
        available.releaseId,
      ).state,
    ).toBe("available");
  });
});

describe("release transition and rollback edge decisions", () => {
  it("reports allowed and forbidden transitions", () => {
    expect(canTransitionRelease("draft", "candidate")).toBe(true);
    expect(canTransitionRelease("recalled", "available")).toBe(false);
  });

  it("rejects invalid manifests, transitions, timestamps and notice use", () => {
    const candidate = createCandidateReleaseFixture();
    const available = createAvailableReleaseFixture();
    expect(() =>
      transitionRelease({ ...candidate, revision: 0 }, "available", {
        at: "2026-08-29T11:00:00.000Z",
      }),
    ).toThrow(expect.objectContaining({ code: "invalid_manifest" }));
    expect(() => transitionRelease(available, "draft", { at: "2026-08-29T11:00:00.000Z" })).toThrow(
      expect.objectContaining({ code: "invalid_transition" }),
    );
    expect(() => transitionRelease(candidate, "available", { at: "not-a-date" })).toThrow(
      expect.objectContaining({ code: "invalid_transition_time" }),
    );
    expect(() =>
      transitionRelease(candidate, "available", { at: "2026-08-29T09:00:00.000Z" }),
    ).toThrow(expect.objectContaining({ code: "invalid_transition_time" }));
    expect(() =>
      transitionRelease(available, "paused", { at: "2026-08-29T11:00:00.000Z" }),
    ).toThrow(expect.objectContaining({ code: "notice_required" }));
    expect(() =>
      transitionRelease(candidate, "available", {
        at: "2026-08-29T11:00:00.000Z",
        notice: NOTICE,
      }),
    ).toThrow(expect.objectContaining({ code: "notice_not_allowed" }));
  });

  it("distinguishes candidate timing and evidence publication decisions", () => {
    const candidate = createCandidateReleaseFixture();
    expect(
      evaluateCandidatePublication(
        createAvailableReleaseFixture(),
        "2026-08-29T11:00:00.000Z",
        "2026-08-29T12:00:00.000Z",
      ),
    ).toEqual({ publishable: false, reason: "not_candidate" });
    expect(evaluateCandidatePublication(candidate, "invalid", "2026-08-29T12:00:00.000Z")).toEqual({
      publishable: false,
      reason: "future_publication",
    });
    expect(
      evaluateCandidatePublication(
        candidate,
        "2026-08-29T13:00:00.000Z",
        "2026-08-29T12:00:00.000Z",
      ),
    ).toEqual({ publishable: false, reason: "future_publication" });
    expect(
      evaluateCandidatePublication(
        candidate,
        "2026-08-29T11:00:00.000Z",
        "2026-08-29T12:00:00.000Z",
      ),
    ).toEqual({ publishable: true });

    const invalidCandidate = createCandidateReleaseFixture({
      artifact: { ...candidate.artifact, sizeBytes: 0 },
    });
    expect(
      evaluateCandidatePublication(
        invalidCandidate,
        "2026-08-29T11:00:00.000Z",
        "2026-08-29T12:00:00.000Z",
      ),
    ).toEqual(expect.objectContaining({ publishable: false, reason: "evidence_gate_failed" }));
  });

  it("classifies a next-state publication gate failure", () => {
    const candidate = createCandidateReleaseFixture({ updatedAt: "2026-08-29T08:30:00.000Z" });
    expect(() =>
      transitionRelease(candidate, "available", { at: "2026-08-29T09:00:00.000Z" }),
    ).toThrow(expect.objectContaining({ code: "publication_gate_failed" }));
  });

  it("rejects rollback identity mismatches and invalid current state", () => {
    const predecessor = availableIdentity("release-predecessor");
    const unrelated = availableIdentity("release-unrelated");
    const current = availableIdentity("release-current", {
      predecessorReleaseId: predecessor.releaseId,
    });
    expect(() =>
      planReleaseRollback(current, unrelated, {
        at: "2026-08-29T12:00:00.000Z",
        disposition: "pause",
        notice: NOTICE,
      }),
    ).toThrow(expect.objectContaining({ code: "invalid_manifest" }));

    const pausedCurrent = transitionRelease(current, "paused", {
      at: "2026-08-29T11:00:00.000Z",
      notice: NOTICE,
    });
    expect(() =>
      planReleaseRollback(pausedCurrent, predecessor, {
        at: "2026-08-29T12:00:00.000Z",
        disposition: "recall",
        notice: NOTICE,
      }),
    ).toThrow(expect.objectContaining({ code: "invalid_transition" }));
  });

  it("resumes a paused predecessor in the same rollback plan", () => {
    const predecessor = availableIdentity("release-predecessor");
    const pausedPredecessor = transitionRelease(predecessor, "paused", {
      at: "2026-08-29T11:00:00.000Z",
      notice: NOTICE,
    });
    const current = availableIdentity("release-current", {
      predecessorReleaseId: predecessor.releaseId,
    });
    const plan = planReleaseRollback(current, pausedPredecessor, {
      at: "2026-08-29T12:00:00.000Z",
      disposition: "pause",
      notice: NOTICE,
    });
    expect(plan.releaseToDeactivate.state).toBe("paused");
    expect(plan.releaseToRestore.state).toBe("available");
  });
});
