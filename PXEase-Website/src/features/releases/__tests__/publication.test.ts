import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

import { FakeReleaseArtifactAccess } from "../__fixtures__/fake-release-infrastructure";
import {
  createAvailableReleaseFixture,
  createCandidateReleaseFixture,
  TEST_ARTIFACT_BYTES,
} from "../__fixtures__/release-fixtures";
import {
  pauseRelease,
  publishRelease,
  recallRelease,
  rollbackRelease,
  type ReleaseCommandAudit,
  type ReleaseCommandStore,
  type ReleasePublicationDependencies,
} from "../application/release-publication";
import type { ReleaseManifest } from "../domain/release-manifest";

const NOW = new Date("2026-08-29T11:00:00.000Z");
const PRINCIPAL = Object.freeze({
  kind: "service" as const,
  actorId: "service-release-test",
});

class FakeReleaseCommandStore implements ReleaseCommandStore {
  readonly releases = new Map<string, ReleaseManifest>();
  readonly audits: ReleaseCommandAudit[] = [];
  currentReleaseId: string | null = null;
  revokedGrantReleaseIds: string[] = [];

  constructor(...releases: ReleaseManifest[]) {
    for (const release of releases)
      this.releases.set(release.releaseId, release);
  }

  async getById(releaseId: string): Promise<ReleaseManifest | null> {
    return this.releases.get(releaseId) ?? null;
  }

  async commitTransition(
    input: Parameters<ReleaseCommandStore["commitTransition"]>[0],
  ): Promise<"committed" | "conflict"> {
    const current = this.releases.get(input.manifest.releaseId);
    if (current?.revision !== input.expectedRevision) return "conflict";
    this.releases.set(input.manifest.releaseId, input.manifest);
    if (input.setCurrentReleaseId !== undefined)
      this.currentReleaseId = input.setCurrentReleaseId;
    if (input.revokeActiveDownloadGrants)
      this.revokedGrantReleaseIds.push(input.manifest.releaseId);
    this.audits.push(input.audit);
    return "committed";
  }

  async commitRollback(
    input: Parameters<ReleaseCommandStore["commitRollback"]>[0],
  ): Promise<"committed" | "conflict"> {
    const current = this.releases.get(input.plan.releaseToDeactivate.releaseId);
    const predecessor = this.releases.get(
      input.plan.releaseToRestore.releaseId,
    );
    if (
      this.currentReleaseId !== input.expectedCurrentReleaseId ||
      current?.revision !== input.expectedCurrentRevision ||
      predecessor?.revision !== input.expectedPredecessorRevision
    ) {
      return "conflict";
    }
    this.releases.set(
      input.plan.releaseToDeactivate.releaseId,
      input.plan.releaseToDeactivate,
    );
    this.releases.set(
      input.plan.releaseToRestore.releaseId,
      input.plan.releaseToRestore,
    );
    this.currentReleaseId = input.plan.newCurrentReleaseId;
    this.revokedGrantReleaseIds.push(
      input.revokeActiveDownloadGrantsForReleaseId,
    );
    this.audits.push(input.audit);
    return "committed";
  }

  async appendAudit(audit: ReleaseCommandAudit): Promise<void> {
    this.audits.push(audit);
  }
}

function dependencies(
  store: FakeReleaseCommandStore,
  artifacts: FakeReleaseArtifactAccess,
  options: Readonly<{
    authorized?: boolean;
    evidence?: "verified" | "missing" | "digest_mismatch";
    content?: "verified" | "missing" | "mismatch";
    notice?: "verified" | "missing" | "mismatch";
  }> = {},
): ReleasePublicationDependencies {
  let auditId = 0;
  return {
    store,
    artifactAccess: artifacts,
    evidenceVerifier: { verify: async () => options.evidence ?? "verified" },
    contentVerifier: {
      verify: async () => options.content ?? "verified",
      verifyNotice: async () => options.notice ?? "verified",
    },
    authorize: async () => options.authorized ?? true,
    now: () => NOW,
    generateAuditEventId: () => `audit-release-${++auditId}`,
  };
}

function command(release: ReleaseManifest) {
  return Object.freeze({
    principal: PRINCIPAL,
    requestId: "request-release-test",
    releaseId: release.releaseId,
    expectedRevision: release.revision,
  });
}

describe("release publication commands", () => {
  it("publishes only after retained evidence and immutable object gates pass", async () => {
    const candidate = createCandidateReleaseFixture();
    const store = new FakeReleaseCommandStore(candidate);
    const artifacts = new FakeReleaseArtifactAccess(() => NOW);
    artifacts.seed(candidate.artifact, TEST_ARTIFACT_BYTES);

    const result = await publishRelease(
      command(candidate),
      dependencies(store, artifacts),
    );
    expect(result.ok).toBe(true);
    if (!result.ok) throw new Error("Synthetic publication was rejected");
    expect(result.manifest.state).toBe("available");
    expect(store.currentReleaseId).toBe(candidate.releaseId);
    expect(store.audits).toContainEqual(
      expect.objectContaining({
        action: "release.publish",
        outcome: "succeeded",
      }),
    );
  });

  it.each([
    ["missing", "evidence_gate_failed"],
    ["digest_mismatch", "evidence_gate_failed"],
  ] as const)(
    "blocks publication when retained evidence is %s",
    async (evidence, reason) => {
      const candidate = createCandidateReleaseFixture();
      const store = new FakeReleaseCommandStore(candidate);
      const artifacts = new FakeReleaseArtifactAccess(() => NOW);
      artifacts.seed(candidate.artifact, TEST_ARTIFACT_BYTES);
      const result = await publishRelease(
        command(candidate),
        dependencies(store, artifacts, { evidence }),
      );
      expect(result).toEqual({ ok: false, reason });
      expect(store.currentReleaseId).toBeNull();
    },
  );

  it("blocks publication when the approved W03 release content does not match", async () => {
    const candidate = createCandidateReleaseFixture();
    const store = new FakeReleaseCommandStore(candidate);
    const artifacts = new FakeReleaseArtifactAccess(() => NOW);
    artifacts.seed(candidate.artifact, TEST_ARTIFACT_BYTES);
    await expect(
      publishRelease(
        command(candidate),
        dependencies(store, artifacts, { content: "mismatch" }),
      ),
    ).resolves.toEqual({ ok: false, reason: "content_gate_failed" });
    expect(store.currentReleaseId).toBeNull();
  });

  it("blocks publication on object substitution or outage", async () => {
    const candidate = createCandidateReleaseFixture();
    const store = new FakeReleaseCommandStore(candidate);
    const missingArtifacts = new FakeReleaseArtifactAccess(() => NOW);
    expect(
      await publishRelease(
        command(candidate),
        dependencies(store, missingArtifacts),
      ),
    ).toEqual({ ok: false, reason: "dependency_unavailable" });

    const substituted = new FakeReleaseArtifactAccess(() => NOW);
    substituted.seed(
      { ...candidate.artifact, contentType: "application/zip" },
      TEST_ARTIFACT_BYTES,
    );
    expect(
      await publishRelease(
        command(candidate),
        dependencies(new FakeReleaseCommandStore(candidate), substituted),
      ),
    ).toEqual({ ok: false, reason: "artifact_gate_failed" });
  });

  it("requires an authenticated byte read before publication", async () => {
    const candidate = createCandidateReleaseFixture();
    const store = new FakeReleaseCommandStore(candidate);
    const artifacts = new FakeReleaseArtifactAccess(() => NOW);
    artifacts.seed(candidate.artifact, TEST_ARTIFACT_BYTES);
    const read = vi
      .spyOn(artifacts, "read")
      .mockRejectedValueOnce(new Error("test authenticated read unavailable"));

    await expect(
      publishRelease(command(candidate), dependencies(store, artifacts)),
    ).resolves.toEqual({ ok: false, reason: "dependency_unavailable" });
    expect(read).toHaveBeenCalledWith(
      {
        objectKey: candidate.artifact.objectKey,
        objectVersionId: candidate.artifact.objectVersionId,
      },
      { start: 0, end: 0 },
    );
    expect(store.currentReleaseId).toBeNull();
  });

  it("requires explicit authority and records a denial without transitioning", async () => {
    const candidate = createCandidateReleaseFixture();
    const store = new FakeReleaseCommandStore(candidate);
    const artifacts = new FakeReleaseArtifactAccess(() => NOW);
    artifacts.seed(candidate.artifact, TEST_ARTIFACT_BYTES);
    expect(
      await publishRelease(
        command(candidate),
        dependencies(store, artifacts, { authorized: false }),
      ),
    ).toEqual({ ok: false, reason: "access_denied" });
    expect(store.releases.get(candidate.releaseId)?.state).toBe("candidate");
    expect(store.audits).toContainEqual(
      expect.objectContaining({ outcome: "denied" }),
    );
  });

  it("enforces optimistic revisions", async () => {
    const candidate = createCandidateReleaseFixture();
    const store = new FakeReleaseCommandStore(candidate);
    const artifacts = new FakeReleaseArtifactAccess(() => NOW);
    artifacts.seed(candidate.artifact, TEST_ARTIFACT_BYTES);
    expect(
      await publishRelease(
        { ...command(candidate), expectedRevision: 99 },
        dependencies(store, artifacts),
      ),
    ).toEqual({ ok: false, reason: "conflict" });
  });
});

describe("pause, recall and rollback commands", () => {
  it("pauses without revocation and recalls with new-link grant revocation", async () => {
    const available = createAvailableReleaseFixture();
    const pauseStore = new FakeReleaseCommandStore(available);
    const artifacts = new FakeReleaseArtifactAccess(() => NOW);
    artifacts.seed(available.artifact, TEST_ARTIFACT_BYTES);
    const paused = await pauseRelease(
      {
        ...command(available),
        noticeId: "notice-release-paused-verification-review",
        reasonCode: "verification_review",
      },
      dependencies(pauseStore, artifacts),
    );
    expect(paused.ok && paused.manifest.state).toBe("paused");
    expect(pauseStore.revokedGrantReleaseIds).toEqual([]);

    const recallStore = new FakeReleaseCommandStore(available);
    const recalled = await recallRelease(
      {
        ...command(available),
        noticeId: "notice-release-recalled-security-review",
        reasonCode: "security_review",
      },
      dependencies(recallStore, artifacts),
    );
    expect(recalled.ok && recalled.manifest.state).toBe("recalled");
    expect(recallStore.revokedGrantReleaseIds).toEqual([available.releaseId]);
  });

  it("blocks pause and recall until the exact notice has reviewed copy", async () => {
    const available = createAvailableReleaseFixture();
    const artifacts = new FakeReleaseArtifactAccess(() => NOW);
    const pauseStore = new FakeReleaseCommandStore(available);
    await expect(
      pauseRelease(
        {
          ...command(available),
          noticeId: "notice-release-paused-verification-review",
          reasonCode: "verification_review",
        },
        dependencies(pauseStore, artifacts, { notice: "missing" }),
      ),
    ).resolves.toEqual({ ok: false, reason: "content_gate_failed" });
    expect(pauseStore.releases.get(available.releaseId)?.state).toBe(
      "available",
    );

    const recallStore = new FakeReleaseCommandStore(available);
    await expect(
      recallRelease(
        {
          ...command(available),
          noticeId: "notice-release-recalled-security-review",
          reasonCode: "security_review",
        },
        dependencies(recallStore, artifacts, { notice: "mismatch" }),
      ),
    ).resolves.toEqual({ ok: false, reason: "content_gate_failed" });
    expect(recallStore.releases.get(available.releaseId)?.state).toBe(
      "available",
    );
  });

  it("atomically restores an approved predecessor and revokes current grants", async () => {
    const base = createAvailableReleaseFixture();
    const predecessor = createAvailableReleaseFixture({
      releaseId: "release-test-0",
      predecessorReleaseId: undefined,
      artifact: {
        ...base.artifact,
        metadata: { ...base.artifact.metadata, releaseId: "release-test-0" },
      },
    });
    const current = createAvailableReleaseFixture({
      predecessorReleaseId: predecessor.releaseId,
    });
    const store = new FakeReleaseCommandStore(current, predecessor);
    store.currentReleaseId = current.releaseId;
    const artifacts = new FakeReleaseArtifactAccess(() => NOW);
    artifacts.seed(predecessor.artifact, TEST_ARTIFACT_BYTES);

    const result = await rollbackRelease(
      {
        ...command(current),
        predecessorReleaseId: predecessor.releaseId,
        expectedPredecessorRevision: predecessor.revision,
        disposition: "recall",
        noticeId: "notice-release-recalled-rollback-required",
        reasonCode: "rollback_required",
      },
      dependencies(store, artifacts),
    );
    expect(result.ok).toBe(true);
    expect(store.currentReleaseId).toBe(predecessor.releaseId);
    expect(store.releases.get(current.releaseId)?.state).toBe("recalled");
    expect(store.revokedGrantReleaseIds).toEqual([current.releaseId]);
  });

  it("rejects rollback when the requested release is not the catalogue current release", async () => {
    const base = createAvailableReleaseFixture();
    const predecessor = createAvailableReleaseFixture({
      releaseId: "release-test-0",
      predecessorReleaseId: undefined,
      artifact: {
        ...base.artifact,
        metadata: { ...base.artifact.metadata, releaseId: "release-test-0" },
      },
    });
    const current = createAvailableReleaseFixture({
      predecessorReleaseId: predecessor.releaseId,
    });
    const store = new FakeReleaseCommandStore(current, predecessor);
    store.currentReleaseId = "release-different-current";
    const artifacts = new FakeReleaseArtifactAccess(() => NOW);
    artifacts.seed(predecessor.artifact, TEST_ARTIFACT_BYTES);

    await expect(
      rollbackRelease(
        {
          ...command(current),
          predecessorReleaseId: predecessor.releaseId,
          expectedPredecessorRevision: predecessor.revision,
          disposition: "recall",
          noticeId: "notice-release-recalled-rollback-required",
          reasonCode: "rollback_required",
        },
        dependencies(store, artifacts),
      ),
    ).resolves.toEqual({ ok: false, reason: "conflict" });
    expect(store.currentReleaseId).toBe("release-different-current");
    expect(store.releases.get(current.releaseId)?.state).toBe("available");
  });
});
