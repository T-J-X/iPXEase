/* oxlint-disable typescript/no-unsafe-type-assertion */

import { Buffer } from "node:buffer";

import {
  buildImmutableArtifactKey,
  computeReleaseApprovalPayloadSha256,
  type ReleaseEvidence,
  type ReleaseManifest,
} from "../domain/release-manifest";

type ReleaseManifestFixtureOverrides = {
  [Key in keyof ReleaseManifest]?: ReleaseManifest[Key] | undefined;
};

const ARTIFACT_SHA256 =
  "27cf9fff035dbc922b4fe2acc8c17ec4bc41ecb8abfaf7fcd499f59b11d14062";
const SOURCE_COMMIT = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";
const NOTARIZATION_LOG_SHA256 =
  "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc";

function reference(
  name: string,
  sha256 = "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd",
  reviewerId = "reviewer-native",
) {
  return Object.freeze({
    path: `release-evidence/1.0.0/${name}.json`,
    sha256,
    observedAt: "2026-08-29T09:00:00.000Z",
    sourceCommit: SOURCE_COMMIT,
    reviewerId,
  });
}

/** Synthetic, test-only evidence. It is not native release proof. */
export function createCandidateReleaseFixture(
  overrides: ReleaseManifestFixtureOverrides = {},
): ReleaseManifest {
  const releaseId = "release-test-1";
  const version = "1.0.0";
  const fileName = "IPXEase-1.0.0.dmg";
  const sizeBytes = 7;
  const contentType = "application/x-apple-diskimage" as const;
  const artifact = Object.freeze({
    objectKey: buildImmutableArtifactKey(
      "stable",
      version,
      ARTIFACT_SHA256,
      fileName,
    ),
    objectVersionId: "test-object-version-1",
    fileName,
    contentType,
    sizeBytes,
    sha256: ARTIFACT_SHA256,
    architectures: Object.freeze(["arm64"] as const),
    metadata: Object.freeze({
      releaseId,
      version,
      sha256: ARTIFACT_SHA256,
      contentType,
      sizeBytes: String(sizeBytes),
    }),
  });
  const fixture: ReleaseManifest = {
    schemaVersion: 1,
    releaseId,
    revision: 1,
    channel: "stable",
    version,
    buildVersion: "100",
    state: "candidate",
    createdAt: "2026-08-29T08:00:00.000Z",
    updatedAt: "2026-08-29T10:00:00.000Z",
    predecessorReleaseId: "release-test-0",
    releaseNotesSlug: version,
    knownLimitationIds: Object.freeze(["limitation-test-only"]),
    eligibility: Object.freeze({
      productKeys: Object.freeze(["ipxease"]),
      entitlementStates: Object.freeze(["active"] as const),
    }),
    compatibility: Object.freeze({
      macOS: Object.freeze({ minimum: "15.0.0", maximum: "27.0.0" }),
    }),
    artifact,
    evidence: Object.freeze({
      build: Object.freeze({
        sourceCommit: SOURCE_COMMIT,
        sourceTree: "clean",
        configuration: "release",
        hostMacOSBuild: "26A000-test",
        xcodeVersion: "27.0-test",
        sdkBuild: "27A000-test",
        reference: reference("build"),
      }),
      architecture: Object.freeze({
        architectures: Object.freeze(["arm64"] as const),
        universal2: false,
        artifactSha256: ARTIFACT_SHA256,
        reference: reference("architecture"),
      }),
      signing: Object.freeze({
        certificateType: "Developer ID Application",
        identity:
          "Developer ID Application: Test Release Identity (ABCDE12345)",
        teamId: "ABCDE12345",
        designatedRequirement:
          "identifier com.example.ipxease and anchor apple generic",
        hardenedRuntime: true,
        secureTimestamp: true,
        nestedCodeVerified: true,
        artifactSha256: ARTIFACT_SHA256,
        reference: reference("signing"),
      }),
      notarization: Object.freeze({
        status: "accepted",
        submissionId: "notary-test-1",
        logSha256: NOTARIZATION_LOG_SHA256,
        ticketStapled: true,
        stapleValidated: true,
        artifactSha256: ARTIFACT_SHA256,
        reference: reference("notarization", NOTARIZATION_LOG_SHA256),
      }),
      gatekeeper: Object.freeze({
        assessment: "accepted",
        artifactSha256: ARTIFACT_SHA256,
        reference: reference("gatekeeper"),
      }),
      sparkle: Object.freeze({
        frameworkVersion: "2.9.6",
        appcastUrl: "https://updates.ipxease.test/appcast.xml",
        appcastSha256:
          "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee",
        enclosureLength: sizeBytes,
        edSignature: Buffer.alloc(64).toString("base64"),
        artifactSha256: ARTIFACT_SHA256,
        reference: reference("sparkle"),
      }),
      installation: Object.freeze({
        cleanMachine: true,
        installed: true,
        launched: true,
        testedTargets: Object.freeze([
          Object.freeze({ macOSVersion: "15.0.0", architecture: "arm64" }),
          Object.freeze({ macOSVersion: "27.0.0", architecture: "arm64" }),
        ]),
        artifactSha256: ARTIFACT_SHA256,
        reference: reference("installation"),
      }),
      malwareScan: Object.freeze({
        verdict: "clean",
        engine: "Synthetic test scanner",
        definitionsAt: "2026-08-29T08:30:00.000Z",
        artifactSha256: ARTIFACT_SHA256,
        reference: reference("malware"),
      }),
      approval: Object.freeze({
        releaseReviewerId: "reviewer-release",
        securityReviewerId: "reviewer-security",
        approvedAt: "2026-08-29T09:30:00.000Z",
        approvedPayloadSha256: "0".repeat(64),
      }),
    }),
  };
  const merged = { ...fixture, ...overrides } as Record<string, unknown>;
  for (const [key, value] of Object.entries(overrides)) {
    if (value === undefined) delete merged[key];
  }
  let mergedManifest = merged as unknown as ReleaseManifest;
  if (
    mergedManifest.evidence !== undefined &&
    !Object.prototype.hasOwnProperty.call(overrides, "evidence")
  ) {
    const versions = [
      mergedManifest.compatibility.macOS.minimum,
      ...(mergedManifest.compatibility.macOS.maximum === undefined ||
      mergedManifest.compatibility.macOS.maximum ===
        mergedManifest.compatibility.macOS.minimum
        ? []
        : [mergedManifest.compatibility.macOS.maximum]),
    ];
    const evidence: ReleaseEvidence = Object.freeze({
      ...mergedManifest.evidence,
      installation: Object.freeze({
        ...mergedManifest.evidence.installation,
        testedTargets: Object.freeze(
          mergedManifest.artifact.architectures.flatMap((architecture) =>
            versions.map((macOSVersion) =>
              Object.freeze({ macOSVersion, architecture }),
            ),
          ),
        ),
      }),
    });
    mergedManifest = { ...mergedManifest, evidence };
  }
  if (mergedManifest.evidence !== undefined) {
    mergedManifest = {
      ...mergedManifest,
      evidence: Object.freeze({
        ...mergedManifest.evidence,
        approval: Object.freeze({
          ...mergedManifest.evidence.approval,
          approvedPayloadSha256:
            computeReleaseApprovalPayloadSha256(mergedManifest),
        }),
      }),
    };
  }
  return Object.freeze(mergedManifest);
}

export function createAvailableReleaseFixture(
  overrides: ReleaseManifestFixtureOverrides = {},
): ReleaseManifest {
  return createCandidateReleaseFixture({
    revision: 2,
    state: "available",
    updatedAt: "2026-08-29T10:30:00.000Z",
    publishedAt: "2026-08-29T10:30:00.000Z",
    ...overrides,
  });
}

export const TEST_ARTIFACT_BYTES = new Uint8Array([
  0x49, 0x50, 0x58, 0x45, 0x61, 0x73, 0x65,
]);
