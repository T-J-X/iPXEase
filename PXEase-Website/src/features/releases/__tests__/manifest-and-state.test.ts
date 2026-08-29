/* oxlint-disable typescript/no-unsafe-type-assertion */

import { describe, expect, it } from "vitest";

import {
  createAvailableReleaseFixture,
  createCandidateReleaseFixture,
} from "../__fixtures__/release-fixtures";
import {
  validateReleaseManifest,
  type ManifestValidationCode,
} from "../domain/manifest-validation";
import {
  selectCurrentCompatibleRelease,
  selectCurrentPublicRelease,
  selectPublicReleaseById,
} from "../domain/release-selection";
import {
  planReleaseRollback,
  ReleaseTransitionError,
  transitionRelease,
} from "../domain/release-state-machine";

interface MutableFixture extends Record<string, unknown> {
  state: string;
  publishedAt?: string;
  updatedAt: string;
  knownLimitationIds: string[];
  artifact: {
    contentType: string;
    sizeBytes: number;
    architectures: string[];
  };
  evidence?: {
    signing: { certificateType: string };
    notarization: { ticketStapled: boolean; logSha256: string };
    build: { reference: { path: string } };
    approval: {
      releaseReviewerId: string;
      securityReviewerId: string;
      approvedPayloadSha256: string;
    };
    installation: {
      testedTargets: Array<{ macOSVersion: string; architecture: string }>;
    };
    sparkle: { appcastUrl: string };
  };
}

function mutableFixture(): MutableFixture {
  return structuredClone(
    createCandidateReleaseFixture(),
  ) as unknown as MutableFixture;
}

const manifestFailureCases: readonly Readonly<
  [string, (value: MutableFixture) => void, ManifestValidationCode]
>[] = [
  [
    "missing evidence",
    (value) => {
      value.state = "available";
      value.publishedAt = value.updatedAt;
      delete value.evidence;
    },
    "missing_release_evidence",
  ],
  [
    "non-Developer ID signature",
    (value) => {
      value.evidence!.signing.certificateType = "Apple Development";
    },
    "invalid_value",
  ],
  [
    "unstapled notarization",
    (value) => {
      value.evidence!.notarization.ticketStapled = false;
    },
    "invalid_value",
  ],
  [
    "notarization log substitution",
    (value) => {
      value.evidence!.notarization.logSha256 = "f".repeat(64);
    },
    "invalid_identity_binding",
  ],
  [
    "artifact content-type substitution",
    (value) => {
      value.artifact.contentType = "text/html";
    },
    "invalid_value",
  ],
  [
    "artifact size substitution",
    (value) => {
      value.artifact.sizeBytes += 1;
    },
    "invalid_identity_binding",
  ],
  [
    "architecture substitution",
    (value) => {
      value.artifact.architectures = ["x86_64"];
    },
    "invalid_identity_binding",
  ],
  [
    "unsupported clean-install target",
    (value) => {
      value.evidence!.installation.testedTargets[0] = {
        macOSVersion: "15.0.0",
        architecture: "x86_64",
      };
    },
    "invalid_identity_binding",
  ],
  [
    "claim changed after approval",
    (value) => {
      value.knownLimitationIds.push("limitation-added-after-approval");
    },
    "invalid_identity_binding",
  ],
  [
    "traversal evidence path",
    (value) => {
      value.evidence!.build.reference.path = "../native/private.json";
    },
    "invalid_format",
  ],
  [
    "same release and security reviewer",
    (value) => {
      value.evidence!.approval.securityReviewerId =
        value.evidence!.approval.releaseReviewerId;
    },
    "inconsistent_release_evidence",
  ],
  [
    "credentialled appcast",
    (value) => {
      value.evidence!.sparkle.appcastUrl =
        "https://user:secret@updates.ipxease.test/appcast.xml";
    },
    "invalid_format",
  ],
];

describe("release manifest publication gate", () => {
  it("accepts complete synthetic candidate and available fixtures", () => {
    expect(validateReleaseManifest(createCandidateReleaseFixture()).valid).toBe(
      true,
    );
    expect(validateReleaseManifest(createAvailableReleaseFixture()).valid).toBe(
      true,
    );
  });

  it.each(manifestFailureCases)("rejects %s", (_name, mutate, expectedCode) => {
    const fixture = mutableFixture();
    mutate(fixture);
    const result = validateReleaseManifest(fixture);
    expect(result.valid).toBe(false);
    if (result.valid)
      throw new Error("Synthetic invalid manifest was accepted");
    expect(result.issues.some((issue) => issue.code === expectedCode)).toBe(
      true,
    );
  });

  it("rejects unknown manifest fields instead of silently accepting drift", () => {
    const fixture = mutableFixture();
    fixture.unreviewedProof = true;
    const result = validateReleaseManifest(fixture);
    expect(result.valid).toBe(false);
    if (result.valid) throw new Error("Manifest field drift was accepted");
    expect(result.issues).toContainEqual(
      expect.objectContaining({ code: "unknown_field" }),
    );
  });
});

describe("release state machine", () => {
  it("publishes only a fully evidenced candidate", () => {
    const available = transitionRelease(
      createCandidateReleaseFixture(),
      "available",
      {
        at: "2026-08-29T10:30:00.000Z",
      },
    );
    expect(available.state).toBe("available");
    expect(available.revision).toBe(2);
    expect(available.publishedAt).toBe("2026-08-29T10:30:00.000Z");
  });

  it("supports pause and resume while recall remains terminal", () => {
    const available = createAvailableReleaseFixture();
    const paused = transitionRelease(available, "paused", {
      at: "2026-08-29T11:00:00.000Z",
      notice: {
        noticeId: "notice.pause.test",
        reasonCode: "verification_review",
      },
    });
    expect(paused.state).toBe("paused");
    expect(paused.pause?.noticeId).toBe("notice.pause.test");

    const resumed = transitionRelease(paused, "available", {
      at: "2026-08-29T11:30:00.000Z",
    });
    expect(resumed.state).toBe("available");
    expect(resumed.pause).toBeUndefined();

    const recalled = transitionRelease(resumed, "recalled", {
      at: "2026-08-29T12:00:00.000Z",
      notice: { noticeId: "notice.recall.test", reasonCode: "security_review" },
    });
    expect(() =>
      transitionRelease(recalled, "available", {
        at: "2026-08-29T12:30:00.000Z",
      }),
    ).toThrow(ReleaseTransitionError);
  });

  it("plans an atomic rollback without reviving a recalled predecessor", () => {
    const predecessor = createAvailableReleaseFixture({
      releaseId: "release-test-0",
      predecessorReleaseId: undefined,
      artifact: {
        ...createAvailableReleaseFixture().artifact,
        metadata: {
          ...createAvailableReleaseFixture().artifact.metadata,
          releaseId: "release-test-0",
        },
      },
    });
    const current = createAvailableReleaseFixture({
      predecessorReleaseId: predecessor.releaseId,
    });
    const plan = planReleaseRollback(current, predecessor, {
      at: "2026-08-29T12:00:00.000Z",
      disposition: "recall",
      notice: {
        noticeId: "notice.rollback.test",
        reasonCode: "rollback_required",
      },
    });
    expect(plan.releaseToDeactivate.state).toBe("recalled");
    expect(plan.releaseToRestore.state).toBe("available");
    expect(plan.newCurrentReleaseId).toBe(predecessor.releaseId);

    const recalledPredecessor = transitionRelease(predecessor, "recalled", {
      at: "2026-08-29T12:00:00.000Z",
      notice: { noticeId: "notice.old.recall", reasonCode: "security_review" },
    });
    expect(() =>
      planReleaseRollback(current, recalledPredecessor, {
        at: "2026-08-29T12:30:00.000Z",
        disposition: "pause",
        notice: {
          noticeId: "notice.rollback.blocked",
          reasonCode: "rollback_required",
        },
      }),
    ).toThrow(ReleaseTransitionError);
  });
});

describe("explicit current and compatibility selection", () => {
  it("never infers a public release from an upload when the pointer is absent", () => {
    const available = createAvailableReleaseFixture();
    expect(
      selectCurrentPublicRelease({
        currentReleaseId: null,
        manifests: [available],
      }),
    ).toEqual({
      state: "degraded",
      reason: "missing_current_release",
    });
    expect(
      selectCurrentPublicRelease({ currentReleaseId: null, manifests: [] }),
    ).toEqual({ state: "prelaunch" });
  });

  it("selects the newest compatible approved release no later than current", () => {
    const currentArtifact = createAvailableReleaseFixture().artifact;
    const current = createAvailableReleaseFixture({
      releaseId: "release-test-2",
      version: "2.0.0",
      buildVersion: "200",
      releaseNotesSlug: "2.0.0",
      publishedAt: "2026-08-29T12:00:00.000Z",
      updatedAt: "2026-08-29T12:00:00.000Z",
      artifact: {
        ...currentArtifact,
        objectKey: currentArtifact.objectKey.replace("/1.0.0/", "/2.0.0/"),
        architectures: ["arm64"],
        metadata: {
          ...currentArtifact.metadata,
          releaseId: "release-test-2",
          version: "2.0.0",
        },
      },
    });
    const older = createAvailableReleaseFixture({
      compatibility: { macOS: { minimum: "14.0.0", maximum: "14.9.9" } },
    });
    const result = selectCurrentCompatibleRelease(
      { currentReleaseId: current.releaseId, manifests: [older, current] },
      { architecture: "arm64", macOSVersion: "14.6.0" },
    );
    expect(result.state).toBe("available");
    if (result.state !== "available")
      throw new Error("Compatible fallback release was not selected");
    expect(result.manifest.releaseId).toBe(older.releaseId);
  });

  it("does not expose draft/candidate release IDs", () => {
    expect(
      selectPublicReleaseById(
        {
          currentReleaseId: null,
          manifests: [createCandidateReleaseFixture()],
        },
        "release-test-1",
      ),
    ).toEqual({ state: "unavailable" });
  });
});
