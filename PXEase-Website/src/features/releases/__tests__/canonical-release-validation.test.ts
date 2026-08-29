/* oxlint-disable typescript/no-unsafe-type-assertion, typescript/no-unnecessary-type-assertion */

import { describe, expect, it } from "vitest";

import type {
  CurrentReleaseCatalogueDto,
  ReleaseEvidenceDto,
  ReleaseManifestDto,
} from "@/contracts/releases";

import { createAvailableReleaseFixture } from "../__fixtures__/release-fixtures";
import { canonicalCatalogueMatchesReleaseSnapshot } from "../integrations/canonical-release-catalogue";
import {
  computeCanonicalReleaseManifestDigest,
  validateCanonicalCurrentReleaseCatalogue,
  validateCanonicalReleaseManifest,
} from "../integrations/canonical-release-validation";

const HASH_A = "a".repeat(64);
const HASH_B = "b".repeat(64);
const HASH_C = "c".repeat(64);

/** Synthetic contract input only; it is not native release evidence. */
function canonicalManifestFixture(): ReleaseManifestDto {
  const unsigned = {
    id: "00000000-0000-4000-8000-000000000018",
    version: "1.0.0",
    build: "100",
    channel: "stable",
    state: "candidate",
    minimumMacOS: "15.0.0",
    maximumMacOS: "27.0.0",
    releaseNotesId: "release-note-test",
    knownLimitations: ["limitation-test-only"],
    eligibility: {
      productKeys: ["ipxease"],
      entitlementStates: ["active"],
    },
    artifacts: [
      {
        id: "00000000-0000-4000-8000-000000000019",
        immutableObjectKey:
          "releases/stable/1.0.0/" + HASH_A + "/IPXEase-1.0.0.dmg",
        versionId: "object-version-test",
        artifactKind: "dmg",
        fileName: "IPXEase-1.0.0.dmg",
        sizeBytes: 1_024n,
        contentType: "application/x-apple-diskimage",
        sha256: HASH_A,
        architectureBindings: [
          { architecture: "x86_64", sha256: HASH_B },
          { architecture: "arm64", sha256: HASH_C },
        ],
        provenance: {
          schemaVersion: 1,
          manifestDigest: HASH_B,
          sourceRepository: "internal/native",
          sourceCommit: "1".repeat(40),
          sourceTreeDigest: HASH_C,
          buildWorkflow: "native-release",
          buildRunId: "run-test",
          runnerImageDigest: HASH_B,
          xcodeVersion: "27.0",
          macosSdkVersion: "27.0",
          swiftVersion: "6.4",
          producedAt: "2026-08-29T09:00:00.000Z",
        },
        evidence: [
          {
            kind: "malware_scan_passed",
            passed: true,
            evidenceReference: "native/evidence/malware.json",
            evidenceDigest: HASH_B,
            verifiedAt: "2026-08-29T09:08:00.000Z",
            details: {
              engine: "synthetic-engine",
              engineVersion: "1",
              definitionsVersion: "1",
              scannedAt: "2026-08-29T09:07:00.000Z",
            },
          },
          {
            kind: "clean_machine_install_launch_passed",
            passed: true,
            evidenceReference: "native/evidence/install-x86.json",
            evidenceDigest: HASH_C,
            verifiedAt: "2026-08-29T09:07:00.000Z",
            details: {
              osVersion: "15.0.0",
              architecture: "x86_64",
              evidenceDigest: HASH_C,
            },
          },
          {
            kind: "artifact_digest_verified",
            passed: true,
            evidenceReference: "native/evidence/artifact.json",
            evidenceDigest: HASH_A,
            verifiedAt: "2026-08-29T09:00:00.000Z",
            details: { sha256: HASH_A },
          },
          {
            kind: "build_provenance_verified",
            passed: true,
            evidenceReference: "native/evidence/provenance.json",
            evidenceDigest: HASH_B,
            verifiedAt: "2026-08-29T09:01:00.000Z",
            details: { provenanceManifestDigest: HASH_B },
          },
          {
            kind: "architecture_binding_verified",
            passed: true,
            evidenceReference: "native/evidence/architectures.json",
            evidenceDigest: HASH_C,
            verifiedAt: "2026-08-29T09:02:00.000Z",
            details: { binarySlicesDigest: HASH_C },
          },
          {
            kind: "code_signature_verified",
            passed: true,
            evidenceReference: "native/evidence/signing.json",
            evidenceDigest: HASH_B,
            verifiedAt: "2026-08-29T09:03:00.000Z",
            details: {
              developerIdApplication: "Developer ID Application: IPXEase",
              teamId: "TEAMTEST01",
              designatedRequirement: "identifier test.ipxease.app",
              hardenedRuntime: true,
              secureTimestamp: true,
              nestedCodeVerified: true,
            },
          },
          {
            kind: "notarization_verified",
            passed: true,
            evidenceReference: "native/evidence/notarisation.json",
            evidenceDigest: HASH_C,
            verifiedAt: "2026-08-29T09:04:00.000Z",
            details: {
              submissionId: "submission-test",
              logDigest: HASH_B,
              ticketDigest: HASH_C,
              stapled: true,
            },
          },
          {
            kind: "gatekeeper_verified",
            passed: true,
            evidenceReference: "native/evidence/gatekeeper.json",
            evidenceDigest: HASH_B,
            verifiedAt: "2026-08-29T09:05:00.000Z",
            details: {
              assessmentType: "execute",
              authority: "Developer ID",
            },
          },
          {
            kind: "sparkle_update_verified",
            passed: true,
            evidenceReference: "native/evidence/sparkle.json",
            evidenceDigest: HASH_C,
            verifiedAt: "2026-08-29T09:06:00.000Z",
            details: {
              sparkleVersion: "2.8.0",
              appcastDigest: HASH_B,
              enclosureEd25519Signature: "synthetic-signature",
            },
          },
          {
            kind: "clean_machine_install_launch_passed",
            passed: true,
            evidenceReference: "native/evidence/install-arm.json",
            evidenceDigest: HASH_B,
            verifiedAt: "2026-08-29T09:07:00.000Z",
            details: {
              osVersion: "15.0.0",
              architecture: "arm64",
              evidenceDigest: HASH_B,
            },
          },
        ],
      },
    ],
    approvals: [],
    manifestCanonicalization: "ipxease.release-manifest.v1+jcs",
    manifestDigest: HASH_A,
  } as unknown as ReleaseManifestDto;
  const manifestDigest = computeCanonicalReleaseManifestDigest(unsigned);
  return {
    ...unsigned,
    manifestDigest,
    approvals: [
      {
        role: "release_reviewer",
        reviewerReference: "reviewer-release-test",
        approvedManifestDigest: manifestDigest,
        passed: true,
        approvedAt: "2026-08-29T09:10:00.000Z",
      },
      {
        role: "security_reviewer",
        reviewerReference: "reviewer-security-test",
        approvedManifestDigest: manifestDigest,
        passed: true,
        approvedAt: "2026-08-29T09:11:00.000Z",
      },
    ],
  } as unknown as ReleaseManifestDto;
}

function matchingCatalogueFixture() {
  const baseInternal = createAvailableReleaseFixture();
  const releaseId = "018f0000-0000-7000-8000-000000000018";
  const internal = createAvailableReleaseFixture({
    releaseId,
    predecessorReleaseId: undefined,
    artifact: {
      ...baseInternal.artifact,
      metadata: { ...baseInternal.artifact.metadata, releaseId },
    },
  });
  const internalEvidence = internal.evidence!;
  const baseCanonical = canonicalManifestFixture();
  const baseArtifact = baseCanonical.artifacts[0]!;
  const evidence = baseArtifact.evidence.flatMap<unknown>(
    (entry): unknown[] => {
      if (entry.kind === "clean_machine_install_launch_passed") return [];
      if (entry.kind === "artifact_digest_verified") {
        return [{ ...entry, details: { sha256: internal.artifact.sha256 } }];
      }
      if (entry.kind === "build_provenance_verified") {
        return [
          {
            ...entry,
            evidenceReference: internalEvidence.build.reference.path,
            evidenceDigest: internalEvidence.build.reference.sha256,
          },
        ];
      }
      if (entry.kind === "architecture_binding_verified") {
        return [
          {
            ...entry,
            evidenceReference: internalEvidence.architecture.reference.path,
            evidenceDigest: internalEvidence.architecture.reference.sha256,
          },
        ];
      }
      if (entry.kind === "code_signature_verified") {
        return [
          {
            ...entry,
            evidenceReference: internalEvidence.signing.reference.path,
            evidenceDigest: internalEvidence.signing.reference.sha256,
            details: {
              developerIdApplication: internalEvidence.signing.identity,
              teamId: internalEvidence.signing.teamId,
              designatedRequirement:
                internalEvidence.signing.designatedRequirement,
              hardenedRuntime: true,
              secureTimestamp: true,
              nestedCodeVerified: true,
            },
          },
        ];
      }
      if (entry.kind === "notarization_verified") {
        return [
          {
            ...entry,
            evidenceReference: internalEvidence.notarization.reference.path,
            evidenceDigest: internalEvidence.notarization.reference.sha256,
            details: {
              submissionId: internalEvidence.notarization.submissionId,
              logDigest: internalEvidence.notarization.logSha256,
              ticketDigest: HASH_C,
              stapled: true,
            },
          },
        ];
      }
      if (entry.kind === "gatekeeper_verified") {
        return [
          {
            ...entry,
            evidenceReference: internalEvidence.gatekeeper.reference.path,
            evidenceDigest: internalEvidence.gatekeeper.reference.sha256,
          },
        ];
      }
      if (entry.kind === "sparkle_update_verified") {
        return [
          {
            ...entry,
            evidenceReference: internalEvidence.sparkle.reference.path,
            evidenceDigest: internalEvidence.sparkle.reference.sha256,
            details: {
              sparkleVersion: internalEvidence.sparkle.frameworkVersion,
              appcastDigest: internalEvidence.sparkle.appcastSha256,
              enclosureEd25519Signature: internalEvidence.sparkle.edSignature,
            },
          },
        ];
      }
      return [
        {
          ...entry,
          evidenceReference: internalEvidence.malwareScan.reference.path,
          evidenceDigest: internalEvidence.malwareScan.reference.sha256,
          details: {
            ...entry.details,
            engine: internalEvidence.malwareScan.engine,
          },
        },
      ];
    },
  ) as unknown as ReleaseEvidenceDto[];
  evidence.push(
    ...(internalEvidence.installation.testedTargets.map((target) => ({
      kind: "clean_machine_install_launch_passed" as const,
      passed: true,
      evidenceReference: internalEvidence.installation.reference.path,
      evidenceDigest: internalEvidence.installation.reference.sha256,
      verifiedAt: internalEvidence.installation.reference.observedAt,
      details: {
        osVersion: target.macOSVersion,
        architecture: target.architecture,
        evidenceDigest: internalEvidence.installation.reference.sha256,
      },
    })) as unknown as ReleaseEvidenceDto[]),
  );
  const unsigned = {
    ...baseCanonical,
    id: releaseId,
    version: internal.version,
    build: internal.buildVersion,
    state: internal.state,
    releasedAt: internal.publishedAt,
    minimumMacOS: internal.compatibility.macOS.minimum,
    maximumMacOS: internal.compatibility.macOS.maximum,
    releaseNotesId: internal.releaseNotesSlug,
    knownLimitations: internal.knownLimitationIds,
    eligibility: internal.eligibility,
    artifacts: [
      {
        ...baseArtifact,
        immutableObjectKey: internal.artifact.objectKey,
        versionId: internal.artifact.objectVersionId,
        artifactKind: "dmg",
        fileName: internal.artifact.fileName,
        sizeBytes: BigInt(internal.artifact.sizeBytes),
        contentType: internal.artifact.contentType,
        sha256: internal.artifact.sha256,
        architectureBindings: internal.artifact.architectures.map(
          (architecture) => ({ architecture, sha256: HASH_B }),
        ),
        provenance: {
          ...baseArtifact.provenance,
          sourceCommit: internalEvidence.build.sourceCommit,
          xcodeVersion: internalEvidence.build.xcodeVersion,
          macosSdkVersion: internalEvidence.build.sdkBuild,
        },
        evidence,
      },
    ],
    approvals: [],
    predecessorReleaseId: undefined,
    predecessorVersion: undefined,
    manifestDigest: HASH_A,
    catalogueRevision: 1n,
  } as unknown as ReleaseManifestDto;
  const manifestDigest = computeCanonicalReleaseManifestDigest(unsigned);
  const canonical = {
    ...unsigned,
    manifestDigest,
    approvals: [
      {
        role: "release_reviewer",
        reviewerReference: internalEvidence.approval.releaseReviewerId,
        approvedManifestDigest: manifestDigest,
        passed: true,
        approvedAt: internalEvidence.approval.approvedAt,
      },
      {
        role: "security_reviewer",
        reviewerReference: internalEvidence.approval.securityReviewerId,
        approvedManifestDigest: manifestDigest,
        passed: true,
        approvedAt: internalEvidence.approval.approvedAt,
      },
    ],
  } as unknown as ReleaseManifestDto;
  const catalogue = {
    channel: "stable",
    revision: 1n,
    release: canonical,
    manifestDigest,
    updatedAt: internal.updatedAt,
  } as unknown as CurrentReleaseCatalogueDto;
  return { catalogue, internal };
}

describe("canonical W05 release validation", () => {
  it("accepts exact digest, evidence targets and distinct reviewer approvals", () => {
    const manifest = canonicalManifestFixture();
    expect(validateCanonicalReleaseManifest(manifest)).toEqual({
      valid: true,
      manifestDigest: manifest.manifestDigest,
    });
  });

  it("keeps the digest stable across lifecycle fields and declared sorting", () => {
    const manifest = canonicalManifestFixture();
    const reordered = {
      ...manifest,
      state: "available",
      releasedAt: "2026-08-29T10:00:00.000Z",
      catalogueRevision: 7n,
      artifacts: manifest.artifacts.map((artifact) => ({
        ...artifact,
        architectureBindings: artifact.architectureBindings.toReversed(),
        evidence: artifact.evidence.toReversed(),
      })),
    } as unknown as ReleaseManifestDto;
    expect(computeCanonicalReleaseManifestDigest(reordered)).toBe(
      manifest.manifestDigest,
    );
  });

  it("rejects claim substitution, approval substitution and missing hardening targets", () => {
    const manifest = canonicalManifestFixture();
    expect(
      validateCanonicalReleaseManifest({
        ...manifest,
        knownLimitations: ["substituted-limitation"],
      }),
    ).toEqual(
      expect.objectContaining({
        valid: false,
        failures: expect.arrayContaining(["digest_mismatch"]),
      }),
    );
    expect(
      validateCanonicalReleaseManifest({
        ...manifest,
        approvals: manifest.approvals.map((approval, index) =>
          index === 0
            ? { ...approval, approvedManifestDigest: HASH_C }
            : approval,
        ),
      } as unknown as ReleaseManifestDto),
    ).toEqual(
      expect.objectContaining({
        valid: false,
        failures: expect.arrayContaining(["approval_incomplete"]),
      }),
    );

    const artifact = manifest.artifacts[0]!;
    const missingTarget = {
      ...manifest,
      artifacts: [
        {
          ...artifact,
          evidence: artifact.evidence.filter(
            (evidence) =>
              evidence.kind !== "clean_machine_install_launch_passed" ||
              evidence.details.architecture !== "x86_64",
          ),
        },
      ],
    } as ReleaseManifestDto;
    const digest = computeCanonicalReleaseManifestDigest(missingTarget);
    expect(
      validateCanonicalReleaseManifest({
        ...missingTarget,
        manifestDigest: digest,
        approvals: missingTarget.approvals.map((approval) => ({
          ...approval,
          approvedManifestDigest: digest,
        })),
      } as unknown as ReleaseManifestDto),
    ).toEqual(
      expect.objectContaining({
        valid: false,
        failures: expect.arrayContaining(["evidence_incomplete"]),
      }),
    );
  });

  it("binds the current catalogue pointer to the exact digest and revision", () => {
    const manifest = {
      ...canonicalManifestFixture(),
      catalogueRevision: 3n,
    } as ReleaseManifestDto;
    const catalogue = {
      channel: "stable",
      revision: 3n,
      release: manifest,
      manifestDigest: manifest.manifestDigest,
      updatedAt: "2026-08-29T10:00:00.000Z",
    } as CurrentReleaseCatalogueDto;
    expect(validateCanonicalCurrentReleaseCatalogue(catalogue).valid).toBe(
      true,
    );
    expect(
      validateCanonicalCurrentReleaseCatalogue({
        ...catalogue,
        manifestDigest: HASH_C,
      } as unknown as CurrentReleaseCatalogueDto),
    ).toEqual(
      expect.objectContaining({
        valid: false,
        failures: expect.arrayContaining(["catalogue_binding_mismatch"]),
      }),
    );
  });

  it("binds the W18 projection to the exact canonical current release", () => {
    const { catalogue, internal } = matchingCatalogueFixture();
    expect(
      canonicalCatalogueMatchesReleaseSnapshot(
        { state: "current", catalogue },
        {
          currentReleaseId: internal.releaseId,
          manifests: [internal],
        },
      ),
    ).toBe(true);
    expect(
      canonicalCatalogueMatchesReleaseSnapshot(
        { state: "current", catalogue },
        {
          currentReleaseId: internal.releaseId,
          manifests: [{ ...internal, buildVersion: "101" }],
        },
      ),
    ).toBe(false);
  });
});
