import { createHash } from "node:crypto";

import {
  RELEASE_MANIFEST_CANONICALIZATION,
  type CurrentReleaseCatalogueDto,
  type ReleaseArtifactDto,
  type ReleaseEvidenceDto,
  type ReleaseEvidenceKind,
  type ReleaseManifestDigestMaterialV1,
  type ReleaseManifestDto,
} from "@/contracts/releases";

export const CANONICAL_RELEASE_VALIDATION_FAILURES = [
  "canonicalization_mismatch",
  "digest_mismatch",
  "catalogue_binding_mismatch",
  "artifact_incomplete",
  "evidence_incomplete",
  "approval_incomplete",
] as const;

export type CanonicalReleaseValidationFailure =
  (typeof CANONICAL_RELEASE_VALIDATION_FAILURES)[number];

export type CanonicalReleaseValidationResult =
  | Readonly<{ valid: true; manifestDigest: string }>
  | Readonly<{
      valid: false;
      failures: readonly CanonicalReleaseValidationFailure[];
    }>;

const SHA256 = /^[a-f0-9]{64}$/u;
const REQUIRED_EVIDENCE_KINDS = [
  "artifact_digest_verified",
  "build_provenance_verified",
  "architecture_binding_verified",
  "code_signature_verified",
  "notarization_verified",
  "gatekeeper_verified",
  "sparkle_update_verified",
  "clean_machine_install_launch_passed",
  "malware_scan_passed",
] as const satisfies readonly ReleaseEvidenceKind[];

function compareStrings(left: string, right: string): number {
  return left < right ? -1 : left > right ? 1 : 0;
}

function assertValidUnicode(value: string): void {
  for (let index = 0; index < value.length; index += 1) {
    const codeUnit = value.charCodeAt(index);
    if (codeUnit >= 0xd800 && codeUnit <= 0xdbff) {
      const next = value.charCodeAt(index + 1);
      if (!(next >= 0xdc00 && next <= 0xdfff))
        throw new Error("JCS input contains an unpaired high surrogate");
      index += 1;
    } else if (codeUnit >= 0xdc00 && codeUnit <= 0xdfff) {
      throw new Error("JCS input contains an unpaired low surrogate");
    }
  }
}

function isPlainJsonRecord(
  value: unknown,
): value is Readonly<Record<string, unknown>> {
  if (typeof value !== "object" || value === null || Array.isArray(value))
    return false;
  const prototype = Object.getPrototypeOf(value);
  return prototype === Object.prototype || prototype === null;
}

/** RFC 8785 JCS for the JSON-compatible W05 digest material. */
export function canonicalizeReleaseManifestJcs(value: unknown): string {
  if (value === null || typeof value === "boolean")
    return JSON.stringify(value);
  if (typeof value === "string") {
    assertValidUnicode(value);
    return JSON.stringify(value);
  }
  if (typeof value === "number") {
    if (!Number.isFinite(value)) throw new Error("JCS numbers must be finite");
    return JSON.stringify(value);
  }
  if (Array.isArray(value)) {
    return `[${value.map((item) => canonicalizeReleaseManifestJcs(item)).join(",")}]`;
  }
  if (!isPlainJsonRecord(value))
    throw new Error("JCS objects must be plain records");
  const record = value;
  const keys = Object.keys(record)
    .filter((key) => record[key] !== undefined)
    .toSorted(compareStrings);
  for (const key of keys) assertValidUnicode(key);
  return `{${keys
    .map(
      (key) =>
        `${JSON.stringify(key)}:${canonicalizeReleaseManifestJcs(record[key])}`,
    )
    .join(",")}}`;
}

function compareEvidence(
  left: ReleaseEvidenceDto,
  right: ReleaseEvidenceDto,
): number {
  const kindDifference = compareStrings(left.kind, right.kind);
  if (kindDifference !== 0) return kindDifference;
  if (
    left.kind === "clean_machine_install_launch_passed" &&
    right.kind === "clean_machine_install_launch_passed"
  ) {
    const osDifference = compareStrings(
      left.details.osVersion,
      right.details.osVersion,
    );
    return osDifference !== 0
      ? osDifference
      : compareStrings(left.details.architecture, right.details.architecture);
  }
  return 0;
}

function digestArtifact(
  artifact: ReleaseArtifactDto,
): ReleaseManifestDigestMaterialV1["artifacts"][number] {
  const { sizeBytes, architectureBindings, evidence, ...identity } = artifact;
  return Object.freeze({
    ...identity,
    sizeBytesDecimal: sizeBytes.toString(10),
    architectureBindings: Object.freeze(
      architectureBindings.toSorted((left, right) =>
        compareStrings(left.architecture, right.architecture),
      ),
    ),
    evidence: Object.freeze(evidence.toSorted(compareEvidence)),
  });
}

/** Constructs exactly the immutable W05 material; lifecycle fields stay out. */
export function createReleaseManifestDigestMaterialV1(
  manifest: ReleaseManifestDto,
): ReleaseManifestDigestMaterialV1 {
  return Object.freeze({
    schemaVersion: 1,
    canonicalization: RELEASE_MANIFEST_CANONICALIZATION,
    id: manifest.id,
    version: manifest.version,
    build: manifest.build,
    channel: manifest.channel,
    minimumMacOS: manifest.minimumMacOS,
    ...(manifest.maximumMacOS === undefined
      ? {}
      : { maximumMacOS: manifest.maximumMacOS }),
    releaseNotesId: manifest.releaseNotesId,
    knownLimitations: Object.freeze([...manifest.knownLimitations]),
    eligibility: Object.freeze({
      productKeys: Object.freeze([...manifest.eligibility.productKeys]),
      entitlementStates: Object.freeze([
        ...manifest.eligibility.entitlementStates,
      ]),
    }),
    artifacts: Object.freeze(
      manifest.artifacts
        .toSorted((left, right) => {
          const keyDifference = compareStrings(
            left.immutableObjectKey,
            right.immutableObjectKey,
          );
          return keyDifference !== 0
            ? keyDifference
            : compareStrings(left.versionId, right.versionId);
        })
        .map(digestArtifact),
    ),
    ...(manifest.predecessorReleaseId === undefined
      ? {}
      : { predecessorReleaseId: manifest.predecessorReleaseId }),
    ...(manifest.predecessorVersion === undefined
      ? {}
      : { predecessorVersion: manifest.predecessorVersion }),
  });
}

export function computeCanonicalReleaseManifestDigest(
  manifest: ReleaseManifestDto,
): string {
  return createHash("sha256")
    .update(
      canonicalizeReleaseManifestJcs(
        createReleaseManifestDigestMaterialV1(manifest),
      ),
      "utf8",
    )
    .digest("hex");
}

function artifactIsComplete(
  artifact: ReleaseArtifactDto,
  minimumMacOS: string,
): boolean {
  const expectedContentType = {
    zip: "application/zip",
    dmg: "application/x-apple-diskimage",
    pkg: "application/vnd.apple.installer+xml",
  } as const;
  if (
    artifact.sizeBytes < 1n ||
    artifact.contentType !== expectedContentType[artifact.artifactKind] ||
    !SHA256.test(artifact.sha256) ||
    artifact.architectureBindings.length < 1 ||
    new Set(
      artifact.architectureBindings.map((binding) => binding.architecture),
    ).size !== artifact.architectureBindings.length ||
    artifact.architectureBindings.some(
      (binding) => !SHA256.test(binding.sha256),
    )
  ) {
    return false;
  }

  const evidenceByKind = new Map<ReleaseEvidenceKind, ReleaseEvidenceDto[]>();
  for (const evidence of artifact.evidence) {
    const existing = evidenceByKind.get(evidence.kind) ?? [];
    existing.push(evidence);
    evidenceByKind.set(evidence.kind, existing);
    if (
      evidence.passed !== true ||
      !SHA256.test(evidence.evidenceDigest) ||
      evidence.evidenceReference.length < 1
    ) {
      return false;
    }
  }
  if (
    REQUIRED_EVIDENCE_KINDS.some(
      (kind) => (evidenceByKind.get(kind)?.length ?? 0) < 1,
    ) ||
    REQUIRED_EVIDENCE_KINDS.some(
      (kind) =>
        kind !== "clean_machine_install_launch_passed" &&
        evidenceByKind.get(kind)?.length !== 1,
    )
  ) {
    return false;
  }

  const artifactDigest = evidenceByKind.get("artifact_digest_verified")?.[0];
  if (
    artifactDigest?.kind !== "artifact_digest_verified" ||
    artifactDigest.details.sha256 !== artifact.sha256
  ) {
    return false;
  }

  const cleanTargets =
    evidenceByKind.get("clean_machine_install_launch_passed") ?? [];
  const uniqueTargets = new Set(
    cleanTargets.flatMap((evidence) =>
      evidence.kind === "clean_machine_install_launch_passed"
        ? [
            `${evidence.details.osVersion}\u0000${evidence.details.architecture}`,
          ]
        : [],
    ),
  );
  if (uniqueTargets.size !== cleanTargets.length) return false;
  return artifact.architectureBindings.every((binding) =>
    cleanTargets.some(
      (evidence) =>
        evidence.kind === "clean_machine_install_launch_passed" &&
        evidence.details.osVersion === minimumMacOS &&
        evidence.details.architecture === binding.architecture,
    ),
  );
}

function approvalsAreComplete(manifest: ReleaseManifestDto): boolean {
  if (manifest.approvals.length !== 2) return false;
  const releaseApproval = manifest.approvals.find(
    (approval) => approval.role === "release_reviewer",
  );
  const securityApproval = manifest.approvals.find(
    (approval) => approval.role === "security_reviewer",
  );
  return (
    releaseApproval?.passed === true &&
    securityApproval?.passed === true &&
    releaseApproval.reviewerReference !== securityApproval.reviewerReference &&
    releaseApproval.approvedManifestDigest === manifest.manifestDigest &&
    securityApproval.approvedManifestDigest === manifest.manifestDigest
  );
}

/** Validates W05's canonical digest and all evidence/approval publication gates. */
export function validateCanonicalReleaseManifest(
  manifest: ReleaseManifestDto,
): CanonicalReleaseValidationResult {
  const failures = new Set<CanonicalReleaseValidationFailure>();
  if (manifest.manifestCanonicalization !== RELEASE_MANIFEST_CANONICALIZATION) {
    failures.add("canonicalization_mismatch");
  }
  try {
    if (
      !SHA256.test(manifest.manifestDigest) ||
      computeCanonicalReleaseManifestDigest(manifest) !==
        manifest.manifestDigest
    ) {
      failures.add("digest_mismatch");
    }
  } catch {
    failures.add("digest_mismatch");
  }
  if (
    manifest.artifacts.length < 1 ||
    manifest.artifacts.some(
      (artifact) => !artifactIsComplete(artifact, manifest.minimumMacOS),
    )
  ) {
    failures.add("artifact_incomplete");
    failures.add("evidence_incomplete");
  }
  if (!approvalsAreComplete(manifest)) failures.add("approval_incomplete");
  return failures.size === 0
    ? Object.freeze({ valid: true, manifestDigest: manifest.manifestDigest })
    : Object.freeze({ valid: false, failures: Object.freeze([...failures]) });
}

/** Verifies that the W05 current pointer binds the same exact manifest revision. */
export function validateCanonicalCurrentReleaseCatalogue(
  catalogue: CurrentReleaseCatalogueDto,
): CanonicalReleaseValidationResult {
  const result = validateCanonicalReleaseManifest(catalogue.release);
  if (
    catalogue.channel === catalogue.release.channel &&
    catalogue.manifestDigest === catalogue.release.manifestDigest &&
    (catalogue.release.catalogueRevision === undefined ||
      catalogue.release.catalogueRevision === catalogue.revision)
  ) {
    return result;
  }
  const bindingFailure = Object.freeze<CanonicalReleaseValidationFailure[]>([
    "catalogue_binding_mismatch",
  ]);
  return result.valid
    ? Object.freeze({
        valid: false,
        failures: bindingFailure,
      })
    : Object.freeze({
        valid: false,
        failures: Object.freeze<CanonicalReleaseValidationFailure[]>([
          ...result.failures,
          "catalogue_binding_mismatch",
        ]),
      });
}
