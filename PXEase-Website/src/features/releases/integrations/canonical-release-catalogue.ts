import type {
  CurrentReleaseCatalogueDto,
  ReleaseArtifactDto,
  ReleaseEvidenceDto,
  ReleaseEvidenceKind,
  ReleaseManifestDto,
} from "@/contracts/releases";

import type { ReleaseManifest } from "../domain/release-manifest";
import type { ReleaseCatalogueSnapshot } from "../domain/release-selection";
import { validateReleaseManifest } from "../domain/manifest-validation";
import { validateCanonicalCurrentReleaseCatalogue } from "./canonical-release-validation";

function compareStrings(left: string, right: string): number {
  return left < right ? -1 : left > right ? 1 : 0;
}

function sameStrings(
  left: readonly string[],
  right: readonly string[],
): boolean {
  if (left.length !== right.length) return false;
  const sortedLeft = left.toSorted(compareStrings);
  const sortedRight = right.toSorted(compareStrings);
  return sortedLeft.every((value, index) => value === sortedRight[index]);
}

function evidenceOfKind<Kind extends ReleaseEvidenceKind>(
  artifact: ReleaseArtifactDto,
  kind: Kind,
): readonly Extract<ReleaseEvidenceDto, { kind: Kind }>[] {
  return artifact.evidence.filter(
    (evidence): evidence is Extract<ReleaseEvidenceDto, { kind: Kind }> =>
      evidence.kind === kind,
  );
}

function retainedReferenceMatches(
  canonical: ReleaseEvidenceDto,
  internal: Readonly<{ path: string; sha256: string }>,
): boolean {
  return (
    canonical.evidenceReference === internal.path &&
    canonical.evidenceDigest === internal.sha256
  );
}

export type CanonicalCurrentReleaseInput =
  | Readonly<{ state: "prelaunch" }>
  | Readonly<{
      state: "current";
      catalogue: CurrentReleaseCatalogueDto;
    }>;

function sharedEvidenceMatches(
  canonical: ReleaseArtifactDto,
  internal: ReleaseManifest,
): boolean {
  const evidence = internal.evidence;
  if (evidence === undefined) return false;
  const artifactDigest = evidenceOfKind(
    canonical,
    "artifact_digest_verified",
  )[0];
  const build = evidenceOfKind(canonical, "build_provenance_verified")[0];
  const architecture = evidenceOfKind(
    canonical,
    "architecture_binding_verified",
  )[0];
  const signing = evidenceOfKind(canonical, "code_signature_verified")[0];
  const notarization = evidenceOfKind(canonical, "notarization_verified")[0];
  const gatekeeper = evidenceOfKind(canonical, "gatekeeper_verified")[0];
  const sparkle = evidenceOfKind(canonical, "sparkle_update_verified")[0];
  const malware = evidenceOfKind(canonical, "malware_scan_passed")[0];
  const cleanTargets = evidenceOfKind(
    canonical,
    "clean_machine_install_launch_passed",
  );
  if (
    artifactDigest === undefined ||
    build === undefined ||
    architecture === undefined ||
    signing === undefined ||
    notarization === undefined ||
    gatekeeper === undefined ||
    sparkle === undefined ||
    malware === undefined
  ) {
    return false;
  }

  const canonicalTargets = cleanTargets.map(
    (target) =>
      `${target.details.osVersion}\u0000${target.details.architecture}`,
  );
  const internalTargets = evidence.installation.testedTargets.map(
    (target) => `${target.macOSVersion}\u0000${target.architecture}`,
  );
  return (
    artifactDigest.details.sha256 === internal.artifact.sha256 &&
    canonical.provenance.sourceCommit === evidence.build.sourceCommit &&
    canonical.provenance.xcodeVersion === evidence.build.xcodeVersion &&
    canonical.provenance.macosSdkVersion === evidence.build.sdkBuild &&
    sameStrings(
      canonical.architectureBindings.map((binding) => binding.architecture),
      evidence.architecture.architectures,
    ) &&
    signing.details.developerIdApplication === evidence.signing.identity &&
    signing.details.teamId === evidence.signing.teamId &&
    signing.details.designatedRequirement ===
      evidence.signing.designatedRequirement &&
    notarization.details.submissionId === evidence.notarization.submissionId &&
    notarization.details.logDigest === evidence.notarization.logSha256 &&
    notarization.details.stapled === evidence.notarization.ticketStapled &&
    gatekeeper.passed === true &&
    sparkle.details.sparkleVersion === evidence.sparkle.frameworkVersion &&
    sparkle.details.appcastDigest === evidence.sparkle.appcastSha256 &&
    sparkle.details.enclosureEd25519Signature ===
      evidence.sparkle.edSignature &&
    sameStrings(canonicalTargets, internalTargets) &&
    malware.details.engine === evidence.malwareScan.engine &&
    retainedReferenceMatches(build, evidence.build.reference) &&
    retainedReferenceMatches(architecture, evidence.architecture.reference) &&
    retainedReferenceMatches(signing, evidence.signing.reference) &&
    retainedReferenceMatches(notarization, evidence.notarization.reference) &&
    retainedReferenceMatches(gatekeeper, evidence.gatekeeper.reference) &&
    retainedReferenceMatches(sparkle, evidence.sparkle.reference) &&
    retainedReferenceMatches(malware, evidence.malwareScan.reference)
  );
}

export function canonicalReleaseMatchesInternal(
  canonical: ReleaseManifestDto,
  internal: ReleaseManifest,
): boolean {
  if (canonical.artifacts.length !== 1) return false;
  const artifact = canonical.artifacts[0];
  if (artifact === undefined || internal.evidence === undefined) return false;
  const releaseApproval = canonical.approvals.find(
    (approval) => approval.role === "release_reviewer",
  );
  const securityApproval = canonical.approvals.find(
    (approval) => approval.role === "security_reviewer",
  );
  return (
    canonical.id === internal.releaseId &&
    canonical.version === internal.version &&
    canonical.build === internal.buildVersion &&
    canonical.channel === internal.channel &&
    canonical.state === internal.state &&
    canonical.releasedAt === internal.publishedAt &&
    canonical.minimumMacOS === internal.compatibility.macOS.minimum &&
    canonical.maximumMacOS === internal.compatibility.macOS.maximum &&
    canonical.releaseNotesId === internal.releaseNotesSlug &&
    sameStrings(canonical.knownLimitations, internal.knownLimitationIds) &&
    sameStrings(
      canonical.eligibility.productKeys,
      internal.eligibility.productKeys,
    ) &&
    sameStrings(
      canonical.eligibility.entitlementStates,
      internal.eligibility.entitlementStates,
    ) &&
    canonical.predecessorReleaseId === internal.predecessorReleaseId &&
    artifact.immutableObjectKey === internal.artifact.objectKey &&
    artifact.versionId === internal.artifact.objectVersionId &&
    artifact.fileName === internal.artifact.fileName &&
    artifact.sizeBytes === BigInt(internal.artifact.sizeBytes) &&
    artifact.contentType === internal.artifact.contentType &&
    artifact.sha256 === internal.artifact.sha256 &&
    sameStrings(
      artifact.architectureBindings.map((binding) => binding.architecture),
      internal.artifact.architectures,
    ) &&
    releaseApproval?.reviewerReference ===
      internal.evidence.approval.releaseReviewerId &&
    securityApproval?.reviewerReference ===
      internal.evidence.approval.securityReviewerId &&
    sharedEvidenceMatches(artifact, internal)
  );
}

/**
 * Binds a W18 projection to the exact validated W05 current catalogue. The
 * present W18 transfer shape supports one immutable universal/single-arch
 * artifact; multiple canonical artifacts fail closed pending target selection.
 */
export function canonicalCatalogueMatchesReleaseSnapshot(
  input: CanonicalCurrentReleaseInput,
  snapshot: ReleaseCatalogueSnapshot,
): boolean {
  if (input.state === "prelaunch") return snapshot.currentReleaseId === null;
  const canonical = input.catalogue;
  if (!validateCanonicalCurrentReleaseCatalogue(canonical).valid) return false;
  if (snapshot.currentReleaseId !== canonical.release.id) return false;
  const current = snapshot.manifests.find(
    (candidate) =>
      typeof candidate === "object" &&
      candidate !== null &&
      "releaseId" in candidate &&
      candidate.releaseId === snapshot.currentReleaseId,
  );
  const validated = validateReleaseManifest(current);
  return (
    validated.valid &&
    canonicalReleaseMatchesInternal(canonical.release, validated.manifest)
  );
}
