/* oxlint-disable typescript/no-unsafe-type-assertion */

import {
  ARTIFACT_CONTENT_TYPES,
  buildImmutableArtifactKey,
  computeReleaseApprovalPayloadSha256,
  MAC_ARCHITECTURES,
  MAX_RELEASE_ARTIFACT_SIZE_BYTES,
  RELEASE_CHANNELS,
  RELEASE_STATES,
  type MacOSCompatibility,
  type NativeEvidenceReference,
  type ReleaseArtifactIdentity,
  type ReleaseEvidence,
  type ReleaseManifest,
  type ReleaseStateNotice,
} from "./release-manifest";

export const MANIFEST_VALIDATION_CODES = [
  "invalid_type",
  "missing_field",
  "unknown_field",
  "invalid_value",
  "invalid_format",
  "invalid_state",
  "invalid_identity_binding",
  "missing_release_evidence",
  "inconsistent_release_evidence",
] as const;

export type ManifestValidationCode = (typeof MANIFEST_VALIDATION_CODES)[number];

export interface ManifestValidationIssue {
  readonly code: ManifestValidationCode;
  readonly path: string;
  readonly message: string;
}

export type ManifestValidationResult =
  | Readonly<{ valid: true; manifest: ReleaseManifest }>
  | Readonly<{ valid: false; issues: readonly ManifestValidationIssue[] }>;

const SHA256_PATTERN = /^[a-f0-9]{64}$/u;
const COMMIT_PATTERN = /^[a-f0-9]{40}$/u;
const OPAQUE_ID_PATTERN = /^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$/u;
const REASON_CODE_PATTERN = /^[a-z][a-z0-9_.-]{0,95}$/u;
const SEMVER_PATTERN =
  /^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?$/u;
const BUILD_VERSION_PATTERN = /^[0-9]+(?:\.[0-9]+){0,3}$/u;
const MACOS_VERSION_PATTERN = /^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$/u;
const FILE_NAME_PATTERN = /^[A-Za-z0-9][A-Za-z0-9._-]{0,159}$/u;
const ISO_UTC_PATTERN = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{3})?Z$/u;

function hasControlCharacters(value: string): boolean {
  for (let index = 0; index < value.length; index += 1) {
    const codeUnit = value.charCodeAt(index);
    if (codeUnit <= 0x1f || codeUnit === 0x7f) return true;
  }
  return false;
}

function compareStrings(left: string, right: string): number {
  if (left < right) return -1;
  if (left > right) return 1;
  return 0;
}

const TOP_LEVEL_KEYS = new Set([
  "schemaVersion",
  "releaseId",
  "revision",
  "channel",
  "version",
  "buildVersion",
  "state",
  "createdAt",
  "updatedAt",
  "publishedAt",
  "predecessorReleaseId",
  "releaseNotesSlug",
  "knownLimitationIds",
  "eligibility",
  "compatibility",
  "artifact",
  "evidence",
  "pause",
  "recall",
]);

const ARTIFACT_KEYS = new Set([
  "objectKey",
  "objectVersionId",
  "fileName",
  "contentType",
  "sizeBytes",
  "sha256",
  "architectures",
  "metadata",
]);

const CONTENT_TYPE_EXTENSION = Object.freeze({
  "application/zip": ".zip",
  "application/x-apple-diskimage": ".dmg",
  "application/vnd.apple.installer+xml": ".pkg",
} as const);

type UnknownRecord = Record<string, unknown>;

function isRecord(value: unknown): value is UnknownRecord {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function issue(
  issues: ManifestValidationIssue[],
  code: ManifestValidationCode,
  path: string,
  message: string,
): void {
  issues.push(Object.freeze({ code, path, message }));
}

function expectRecord(
  value: unknown,
  path: string,
  issues: ManifestValidationIssue[],
): UnknownRecord | undefined {
  if (!isRecord(value)) {
    issue(issues, "invalid_type", path, "Expected an object.");
    return undefined;
  }
  return value;
}

function expectString(
  record: UnknownRecord,
  key: string,
  path: string,
  issues: ManifestValidationIssue[],
): string | undefined {
  const value = record[key];
  if (typeof value !== "string") {
    issue(
      issues,
      value === undefined ? "missing_field" : "invalid_type",
      `${path}.${key}`,
      "Expected a string.",
    );
    return undefined;
  }
  return value;
}

function expectBooleanLiteral(
  record: UnknownRecord,
  key: string,
  expected: boolean,
  path: string,
  issues: ManifestValidationIssue[],
): void {
  if (record[key] !== expected) {
    issue(
      issues,
      record[key] === undefined ? "missing_field" : "invalid_value",
      `${path}.${key}`,
      `Expected ${String(expected)}.`,
    );
  }
}

function expectFiniteInteger(
  record: UnknownRecord,
  key: string,
  path: string,
  issues: ManifestValidationIssue[],
): number | undefined {
  const value = record[key];
  if (typeof value !== "number" || !Number.isSafeInteger(value)) {
    issue(
      issues,
      value === undefined ? "missing_field" : "invalid_type",
      `${path}.${key}`,
      "Expected a safe integer.",
    );
    return undefined;
  }
  return value;
}

function rejectUnknownFields(
  record: UnknownRecord,
  allowed: ReadonlySet<string>,
  path: string,
  issues: ManifestValidationIssue[],
): void {
  for (const key of Object.keys(record)) {
    if (!allowed.has(key))
      issue(
        issues,
        "unknown_field",
        `${path}.${key}`,
        "Field is not part of the release contract.",
      );
  }
}

function isIsoUtc(value: string): boolean {
  return ISO_UTC_PATTERN.test(value) && Number.isFinite(Date.parse(value));
}

function validateIsoUtc(
  value: string | undefined,
  path: string,
  issues: ManifestValidationIssue[],
): void {
  if (value !== undefined && !isIsoUtc(value))
    issue(
      issues,
      "invalid_format",
      path,
      "Expected a valid UTC ISO-8601 timestamp.",
    );
}

function validateOpaqueId(
  value: string | undefined,
  path: string,
  issues: ManifestValidationIssue[],
): void {
  if (value !== undefined && !OPAQUE_ID_PATTERN.test(value))
    issue(
      issues,
      "invalid_format",
      path,
      "Expected a bounded opaque identifier.",
    );
}

function validateSha256(
  value: string | undefined,
  path: string,
  issues: ManifestValidationIssue[],
): void {
  if (value !== undefined && !SHA256_PATTERN.test(value))
    issue(
      issues,
      "invalid_format",
      path,
      "Expected a lowercase SHA-256 digest.",
    );
}

function compareVersions(left: string, right: string): number {
  const leftParts = left.split(".").map(Number);
  const rightParts = right.split(".").map(Number);
  for (
    let index = 0;
    index < Math.max(leftParts.length, rightParts.length);
    index += 1
  ) {
    const difference = (leftParts[index] ?? 0) - (rightParts[index] ?? 0);
    if (difference !== 0) return difference;
  }
  return 0;
}

function decodedBase64Length(value: string): number | undefined {
  if (!/^[A-Za-z0-9+/]+={0,2}$/u.test(value) || value.length % 4 !== 0)
    return undefined;
  const padding = value.endsWith("==") ? 2 : value.endsWith("=") ? 1 : 0;
  return (value.length / 4) * 3 - padding;
}

function validateEvidenceReference(
  value: unknown,
  path: string,
  issues: ManifestValidationIssue[],
): NativeEvidenceReference | undefined {
  const record = expectRecord(value, path, issues);
  if (record === undefined) return undefined;
  rejectUnknownFields(
    record,
    new Set(["path", "sha256", "observedAt", "sourceCommit", "reviewerId"]),
    path,
    issues,
  );

  const evidencePath = expectString(record, "path", path, issues);
  const sha256 = expectString(record, "sha256", path, issues);
  const observedAt = expectString(record, "observedAt", path, issues);
  const sourceCommit = expectString(record, "sourceCommit", path, issues);
  const reviewerId = expectString(record, "reviewerId", path, issues);

  if (
    evidencePath !== undefined &&
    (evidencePath.length > 512 ||
      evidencePath.startsWith("/") ||
      evidencePath.includes("\\") ||
      evidencePath.split("/").includes("..") ||
      hasControlCharacters(evidencePath))
  ) {
    issue(
      issues,
      "invalid_format",
      `${path}.path`,
      "Evidence paths must be bounded, repository-relative and traversal-free.",
    );
  }
  validateSha256(sha256, `${path}.sha256`, issues);
  validateIsoUtc(observedAt, `${path}.observedAt`, issues);
  if (sourceCommit !== undefined && !COMMIT_PATTERN.test(sourceCommit)) {
    issue(
      issues,
      "invalid_format",
      `${path}.sourceCommit`,
      "Expected a full lowercase source commit.",
    );
  }
  validateOpaqueId(reviewerId, `${path}.reviewerId`, issues);

  return record as unknown as NativeEvidenceReference;
}

function validateArchitectures(
  value: unknown,
  path: string,
  issues: ManifestValidationIssue[],
): readonly string[] | undefined {
  if (!Array.isArray(value)) {
    issue(
      issues,
      value === undefined ? "missing_field" : "invalid_type",
      path,
      "Expected an architecture array.",
    );
    return undefined;
  }
  if (value.length < 1 || value.length > MAC_ARCHITECTURES.length) {
    issue(
      issues,
      "invalid_value",
      path,
      "Expected one or two supported architectures.",
    );
  }
  if (
    !value.every(
      (item) =>
        typeof item === "string" && MAC_ARCHITECTURES.includes(item as never),
    )
  ) {
    issue(
      issues,
      "invalid_value",
      path,
      "Only arm64 and x86_64 are valid architecture claims.",
    );
  }
  if (new Set(value).size !== value.length)
    issue(issues, "invalid_value", path, "Architecture claims must be unique.");
  return value as readonly string[];
}

function validateArtifact(
  value: unknown,
  manifestIdentity: Readonly<{
    releaseId?: string;
    channel?: string;
    version?: string;
  }>,
  path: string,
  issues: ManifestValidationIssue[],
): ReleaseArtifactIdentity | undefined {
  const record = expectRecord(value, path, issues);
  if (record === undefined) return undefined;
  rejectUnknownFields(record, ARTIFACT_KEYS, path, issues);

  const objectKey = expectString(record, "objectKey", path, issues);
  const objectVersionId = expectString(record, "objectVersionId", path, issues);
  const fileName = expectString(record, "fileName", path, issues);
  const contentType = expectString(record, "contentType", path, issues);
  const sizeBytes = expectFiniteInteger(record, "sizeBytes", path, issues);
  const sha256 = expectString(record, "sha256", path, issues);
  const architectures = validateArchitectures(
    record.architectures,
    `${path}.architectures`,
    issues,
  );
  validateSha256(sha256, `${path}.sha256`, issues);

  if (
    objectVersionId !== undefined &&
    (objectVersionId.length < 1 ||
      objectVersionId.length > 1024 ||
      hasControlCharacters(objectVersionId))
  ) {
    issue(
      issues,
      "invalid_format",
      `${path}.objectVersionId`,
      "Expected a bounded object-store version identifier.",
    );
  }
  if (fileName !== undefined && !FILE_NAME_PATTERN.test(fileName)) {
    issue(
      issues,
      "invalid_format",
      `${path}.fileName`,
      "Artifact filenames must be trusted single path components.",
    );
  }
  if (
    contentType !== undefined &&
    !ARTIFACT_CONTENT_TYPES.includes(contentType as never)
  ) {
    issue(
      issues,
      "invalid_value",
      `${path}.contentType`,
      "Artifact content type is not allowlisted.",
    );
  }
  if (
    sizeBytes !== undefined &&
    (sizeBytes < 1 || sizeBytes > MAX_RELEASE_ARTIFACT_SIZE_BYTES)
  ) {
    issue(
      issues,
      "invalid_value",
      `${path}.sizeBytes`,
      "Artifact size is outside the documented release limit.",
    );
  }
  if (
    fileName !== undefined &&
    contentType !== undefined &&
    ARTIFACT_CONTENT_TYPES.includes(contentType as never) &&
    !fileName.endsWith(
      CONTENT_TYPE_EXTENSION[
        contentType as keyof typeof CONTENT_TYPE_EXTENSION
      ],
    )
  ) {
    issue(
      issues,
      "invalid_identity_binding",
      `${path}.fileName`,
      "Filename extension does not match the approved content type.",
    );
  }

  if (
    objectKey !== undefined &&
    manifestIdentity.channel !== undefined &&
    RELEASE_CHANNELS.includes(manifestIdentity.channel as never) &&
    manifestIdentity.version !== undefined &&
    sha256 !== undefined &&
    fileName !== undefined
  ) {
    const expected = buildImmutableArtifactKey(
      manifestIdentity.channel as never,
      manifestIdentity.version,
      sha256,
      fileName,
    );
    if (objectKey !== expected) {
      issue(
        issues,
        "invalid_identity_binding",
        `${path}.objectKey`,
        "Object key must be channel, version and content addressed.",
      );
    }
  }

  const metadata = expectRecord(record.metadata, `${path}.metadata`, issues);
  if (metadata !== undefined) {
    rejectUnknownFields(
      metadata,
      new Set(["releaseId", "version", "sha256", "contentType", "sizeBytes"]),
      `${path}.metadata`,
      issues,
    );
    const metadataReleaseId = expectString(
      metadata,
      "releaseId",
      `${path}.metadata`,
      issues,
    );
    const metadataVersion = expectString(
      metadata,
      "version",
      `${path}.metadata`,
      issues,
    );
    const metadataSha = expectString(
      metadata,
      "sha256",
      `${path}.metadata`,
      issues,
    );
    const metadataContentType = expectString(
      metadata,
      "contentType",
      `${path}.metadata`,
      issues,
    );
    const metadataSize = expectString(
      metadata,
      "sizeBytes",
      `${path}.metadata`,
      issues,
    );
    if (metadataReleaseId !== manifestIdentity.releaseId)
      issue(
        issues,
        "invalid_identity_binding",
        `${path}.metadata.releaseId`,
        "Metadata release ID mismatch.",
      );
    if (metadataVersion !== manifestIdentity.version)
      issue(
        issues,
        "invalid_identity_binding",
        `${path}.metadata.version`,
        "Metadata version mismatch.",
      );
    if (metadataSha !== sha256)
      issue(
        issues,
        "invalid_identity_binding",
        `${path}.metadata.sha256`,
        "Metadata checksum mismatch.",
      );
    if (metadataContentType !== contentType)
      issue(
        issues,
        "invalid_identity_binding",
        `${path}.metadata.contentType`,
        "Metadata content type mismatch.",
      );
    if (
      metadataSize !== (sizeBytes === undefined ? undefined : String(sizeBytes))
    )
      issue(
        issues,
        "invalid_identity_binding",
        `${path}.metadata.sizeBytes`,
        "Metadata size mismatch.",
      );
  }

  void architectures;
  return record as unknown as ReleaseArtifactIdentity;
}

function validateNotice(
  value: unknown,
  path: string,
  issues: ManifestValidationIssue[],
): ReleaseStateNotice | undefined {
  const record = expectRecord(value, path, issues);
  if (record === undefined) return undefined;
  rejectUnknownFields(
    record,
    new Set(["noticeId", "changedAt", "reasonCode"]),
    path,
    issues,
  );
  const noticeId = expectString(record, "noticeId", path, issues);
  const changedAt = expectString(record, "changedAt", path, issues);
  const reasonCode = expectString(record, "reasonCode", path, issues);
  validateOpaqueId(noticeId, `${path}.noticeId`, issues);
  validateIsoUtc(changedAt, `${path}.changedAt`, issues);
  if (reasonCode !== undefined && !REASON_CODE_PATTERN.test(reasonCode)) {
    issue(
      issues,
      "invalid_format",
      `${path}.reasonCode`,
      "Expected an allowlist-compatible reason code.",
    );
  }
  return record as unknown as ReleaseStateNotice;
}

function validateEvidence(
  value: unknown,
  artifact: ReleaseArtifactIdentity | undefined,
  compatibility: MacOSCompatibility | undefined,
  publishedAt: string | undefined,
  path: string,
  issues: ManifestValidationIssue[],
): ReleaseEvidence | undefined {
  const record = expectRecord(value, path, issues);
  if (record === undefined) return undefined;
  const sections = [
    "build",
    "architecture",
    "signing",
    "notarization",
    "gatekeeper",
    "sparkle",
    "installation",
    "malwareScan",
    "approval",
  ] as const;
  rejectUnknownFields(record, new Set(sections), path, issues);
  const sectionRecords = Object.fromEntries(
    sections.map((section) => [
      section,
      expectRecord(record[section], `${path}.${section}`, issues),
    ]),
  ) as Record<(typeof sections)[number], UnknownRecord | undefined>;

  const build = sectionRecords.build;
  let sourceCommit: string | undefined;
  if (build !== undefined) {
    rejectUnknownFields(
      build,
      new Set([
        "sourceCommit",
        "sourceTree",
        "configuration",
        "hostMacOSBuild",
        "xcodeVersion",
        "sdkBuild",
        "reference",
      ]),
      `${path}.build`,
      issues,
    );
    sourceCommit = expectString(build, "sourceCommit", `${path}.build`, issues);
    if (sourceCommit !== undefined && !COMMIT_PATTERN.test(sourceCommit))
      issue(
        issues,
        "invalid_format",
        `${path}.build.sourceCommit`,
        "Expected a full lowercase source commit.",
      );
    if (build.sourceTree !== "clean")
      issue(
        issues,
        "invalid_value",
        `${path}.build.sourceTree`,
        "Published evidence requires a clean source tree.",
      );
    if (build.configuration !== "release")
      issue(
        issues,
        "invalid_value",
        `${path}.build.configuration`,
        "Published evidence requires a release build.",
      );
    for (const key of ["hostMacOSBuild", "xcodeVersion", "sdkBuild"] as const) {
      const valueForKey = expectString(build, key, `${path}.build`, issues);
      if (
        valueForKey !== undefined &&
        (valueForKey.length < 1 ||
          valueForKey.length > 160 ||
          hasControlCharacters(valueForKey))
      ) {
        issue(
          issues,
          "invalid_format",
          `${path}.build.${key}`,
          "Expected bounded toolchain provenance.",
        );
      }
    }
  }

  const architecture = sectionRecords.architecture;
  let evidenceArchitectures: readonly string[] | undefined;
  if (architecture !== undefined) {
    rejectUnknownFields(
      architecture,
      new Set(["architectures", "universal2", "artifactSha256", "reference"]),
      `${path}.architecture`,
      issues,
    );
    evidenceArchitectures = validateArchitectures(
      architecture.architectures,
      `${path}.architecture.architectures`,
      issues,
    );
    if (typeof architecture.universal2 !== "boolean")
      issue(
        issues,
        "invalid_type",
        `${path}.architecture.universal2`,
        "Expected a boolean.",
      );
    if (
      evidenceArchitectures !== undefined &&
      architecture.universal2 !== (evidenceArchitectures.length === 2)
    ) {
      issue(
        issues,
        "inconsistent_release_evidence",
        `${path}.architecture.universal2`,
        "Universal evidence must contain both architectures.",
      );
    }
  }

  const signing = sectionRecords.signing;
  if (signing !== undefined) {
    rejectUnknownFields(
      signing,
      new Set([
        "certificateType",
        "identity",
        "teamId",
        "designatedRequirement",
        "hardenedRuntime",
        "secureTimestamp",
        "nestedCodeVerified",
        "artifactSha256",
        "reference",
      ]),
      `${path}.signing`,
      issues,
    );
    if (signing.certificateType !== "Developer ID Application")
      issue(
        issues,
        "invalid_value",
        `${path}.signing.certificateType`,
        "Ad hoc and development signatures are not release evidence.",
      );
    const teamId = expectString(signing, "teamId", `${path}.signing`, issues);
    const identity = expectString(
      signing,
      "identity",
      `${path}.signing`,
      issues,
    );
    const requirement = expectString(
      signing,
      "designatedRequirement",
      `${path}.signing`,
      issues,
    );
    if (teamId !== undefined && !/^[A-Z0-9]{10}$/u.test(teamId))
      issue(
        issues,
        "invalid_format",
        `${path}.signing.teamId`,
        "Expected a ten-character Apple team ID.",
      );
    if (
      identity !== undefined &&
      (teamId === undefined ||
        !identity.startsWith("Developer ID Application: ") ||
        !identity.endsWith(`(${teamId})`))
    ) {
      issue(
        issues,
        "invalid_identity_binding",
        `${path}.signing.identity`,
        "Signing identity must bind the Developer ID Application certificate and team.",
      );
    }
    if (
      requirement !== undefined &&
      (requirement.length < 20 ||
        requirement.length > 2048 ||
        hasControlCharacters(requirement))
    ) {
      issue(
        issues,
        "invalid_format",
        `${path}.signing.designatedRequirement`,
        "Expected a bounded designated requirement.",
      );
    }
    expectBooleanLiteral(
      signing,
      "hardenedRuntime",
      true,
      `${path}.signing`,
      issues,
    );
    expectBooleanLiteral(
      signing,
      "secureTimestamp",
      true,
      `${path}.signing`,
      issues,
    );
    expectBooleanLiteral(
      signing,
      "nestedCodeVerified",
      true,
      `${path}.signing`,
      issues,
    );
  }

  const notarization = sectionRecords.notarization;
  if (notarization !== undefined) {
    rejectUnknownFields(
      notarization,
      new Set([
        "status",
        "submissionId",
        "logSha256",
        "ticketStapled",
        "stapleValidated",
        "artifactSha256",
        "reference",
      ]),
      `${path}.notarization`,
      issues,
    );
    if (notarization.status !== "accepted")
      issue(
        issues,
        "invalid_value",
        `${path}.notarization.status`,
        "Only an accepted notarization result is publishable.",
      );
    const submissionId = expectString(
      notarization,
      "submissionId",
      `${path}.notarization`,
      issues,
    );
    validateOpaqueId(submissionId, `${path}.notarization.submissionId`, issues);
    validateSha256(
      expectString(notarization, "logSha256", `${path}.notarization`, issues),
      `${path}.notarization.logSha256`,
      issues,
    );
    expectBooleanLiteral(
      notarization,
      "ticketStapled",
      true,
      `${path}.notarization`,
      issues,
    );
    expectBooleanLiteral(
      notarization,
      "stapleValidated",
      true,
      `${path}.notarization`,
      issues,
    );
  }

  const gatekeeper = sectionRecords.gatekeeper;
  if (gatekeeper !== undefined) {
    rejectUnknownFields(
      gatekeeper,
      new Set(["assessment", "artifactSha256", "reference"]),
      `${path}.gatekeeper`,
      issues,
    );
    if (gatekeeper.assessment !== "accepted")
      issue(
        issues,
        "invalid_value",
        `${path}.gatekeeper.assessment`,
        "Gatekeeper must accept the retained candidate.",
      );
  }

  const sparkle = sectionRecords.sparkle;
  if (sparkle !== undefined) {
    rejectUnknownFields(
      sparkle,
      new Set([
        "frameworkVersion",
        "appcastUrl",
        "appcastSha256",
        "enclosureLength",
        "edSignature",
        "artifactSha256",
        "reference",
      ]),
      `${path}.sparkle`,
      issues,
    );
    const frameworkVersion = expectString(
      sparkle,
      "frameworkVersion",
      `${path}.sparkle`,
      issues,
    );
    if (
      frameworkVersion !== undefined &&
      (!SEMVER_PATTERN.test(frameworkVersion) ||
        frameworkVersion.includes("-") ||
        compareVersions(
          frameworkVersion.split("-")[0] ?? frameworkVersion,
          "2.9.6",
        ) < 0)
    ) {
      issue(
        issues,
        "invalid_value",
        `${path}.sparkle.frameworkVersion`,
        "Sparkle must meet the current stable security baseline (2.9.6 or later).",
      );
    }
    const appcastUrl = expectString(
      sparkle,
      "appcastUrl",
      `${path}.sparkle`,
      issues,
    );
    if (appcastUrl !== undefined) {
      try {
        const parsed = new URL(appcastUrl);
        if (
          parsed.protocol !== "https:" ||
          parsed.username !== "" ||
          parsed.password !== "" ||
          parsed.search !== "" ||
          parsed.hash !== "" ||
          /\s/u.test(appcastUrl)
        ) {
          throw new Error("unsafe appcast URL");
        }
      } catch {
        issue(
          issues,
          "invalid_format",
          `${path}.sparkle.appcastUrl`,
          "Appcast URL must be credential-free HTTPS without query or fragment data.",
        );
      }
    }
    validateSha256(
      expectString(sparkle, "appcastSha256", `${path}.sparkle`, issues),
      `${path}.sparkle.appcastSha256`,
      issues,
    );
    const enclosureLength = expectFiniteInteger(
      sparkle,
      "enclosureLength",
      `${path}.sparkle`,
      issues,
    );
    if (
      enclosureLength !== undefined &&
      artifact !== undefined &&
      enclosureLength !== artifact.sizeBytes
    ) {
      issue(
        issues,
        "invalid_identity_binding",
        `${path}.sparkle.enclosureLength`,
        "Sparkle enclosure length must match the retained artifact.",
      );
    }
    const signature = expectString(
      sparkle,
      "edSignature",
      `${path}.sparkle`,
      issues,
    );
    if (signature !== undefined && decodedBase64Length(signature) !== 64) {
      issue(
        issues,
        "invalid_format",
        `${path}.sparkle.edSignature`,
        "Expected a 64-byte Sparkle Ed25519 signature.",
      );
    }
  }

  const installation = sectionRecords.installation;
  if (installation !== undefined) {
    rejectUnknownFields(
      installation,
      new Set([
        "cleanMachine",
        "installed",
        "launched",
        "testedTargets",
        "artifactSha256",
        "reference",
      ]),
      `${path}.installation`,
      issues,
    );
    expectBooleanLiteral(
      installation,
      "cleanMachine",
      true,
      `${path}.installation`,
      issues,
    );
    expectBooleanLiteral(
      installation,
      "installed",
      true,
      `${path}.installation`,
      issues,
    );
    expectBooleanLiteral(
      installation,
      "launched",
      true,
      `${path}.installation`,
      issues,
    );
    if (!Array.isArray(installation.testedTargets)) {
      issue(
        issues,
        installation.testedTargets === undefined
          ? "missing_field"
          : "invalid_type",
        `${path}.installation.testedTargets`,
        "Expected tested macOS and architecture targets.",
      );
    } else {
      const targetKeys = new Set<string>();
      if (
        installation.testedTargets.length < 1 ||
        installation.testedTargets.length > 16
      ) {
        issue(
          issues,
          "invalid_value",
          `${path}.installation.testedTargets`,
          "Expected between one and sixteen tested targets.",
        );
      }
      for (const [index, targetValue] of installation.testedTargets.entries()) {
        const targetPath = `${path}.installation.testedTargets[${index}]`;
        const target = expectRecord(targetValue, targetPath, issues);
        if (target === undefined) continue;
        rejectUnknownFields(
          target,
          new Set(["macOSVersion", "architecture"]),
          targetPath,
          issues,
        );
        const macOSVersion = expectString(
          target,
          "macOSVersion",
          targetPath,
          issues,
        );
        const targetArchitecture = expectString(
          target,
          "architecture",
          targetPath,
          issues,
        );
        if (
          macOSVersion !== undefined &&
          !MACOS_VERSION_PATTERN.test(macOSVersion)
        ) {
          issue(
            issues,
            "invalid_format",
            `${targetPath}.macOSVersion`,
            "Expected a three-part tested macOS version.",
          );
        }
        if (
          targetArchitecture !== undefined &&
          !MAC_ARCHITECTURES.includes(targetArchitecture as never)
        ) {
          issue(
            issues,
            "invalid_value",
            `${targetPath}.architecture`,
            "Expected a claimed artifact architecture.",
          );
        }
        if (
          targetArchitecture !== undefined &&
          artifact !== undefined &&
          !artifact.architectures.includes(targetArchitecture as never)
        ) {
          issue(
            issues,
            "invalid_identity_binding",
            `${targetPath}.architecture`,
            "Installation evidence cannot claim an architecture absent from the artifact.",
          );
        }
        if (
          macOSVersion !== undefined &&
          MACOS_VERSION_PATTERN.test(macOSVersion) &&
          compatibility !== undefined &&
          (compareVersions(macOSVersion, compatibility.minimum) < 0 ||
            (compatibility.maximum !== undefined &&
              compareVersions(macOSVersion, compatibility.maximum) > 0))
        ) {
          issue(
            issues,
            "invalid_identity_binding",
            `${targetPath}.macOSVersion`,
            "Installation evidence must fall within the claimed compatibility range.",
          );
        }
        if (macOSVersion !== undefined && targetArchitecture !== undefined) {
          const targetKey = `${targetArchitecture}\u0000${macOSVersion}`;
          if (targetKeys.has(targetKey)) {
            issue(
              issues,
              "invalid_value",
              targetPath,
              "Installation evidence targets must be unique.",
            );
          }
          targetKeys.add(targetKey);
        }
      }
      if (artifact !== undefined && compatibility !== undefined) {
        for (const targetArchitecture of artifact.architectures) {
          for (const macOSVersion of [
            compatibility.minimum,
            ...(compatibility.maximum === undefined ||
            compatibility.maximum === compatibility.minimum
              ? []
              : [compatibility.maximum]),
          ]) {
            if (!targetKeys.has(`${targetArchitecture}\u0000${macOSVersion}`)) {
              issue(
                issues,
                "missing_release_evidence",
                `${path}.installation.testedTargets`,
                `Clean install and launch evidence is missing for ${targetArchitecture} on macOS ${macOSVersion}.`,
              );
            }
          }
        }
      }
    }
  }

  const malwareScan = sectionRecords.malwareScan;
  if (malwareScan !== undefined) {
    rejectUnknownFields(
      malwareScan,
      new Set([
        "verdict",
        "engine",
        "definitionsAt",
        "artifactSha256",
        "reference",
      ]),
      `${path}.malwareScan`,
      issues,
    );
    if (malwareScan.verdict !== "clean")
      issue(
        issues,
        "invalid_value",
        `${path}.malwareScan.verdict`,
        "Only a clean malware result is publishable.",
      );
    const engine = expectString(
      malwareScan,
      "engine",
      `${path}.malwareScan`,
      issues,
    );
    if (
      engine !== undefined &&
      (engine.length < 1 || engine.length > 160 || hasControlCharacters(engine))
    )
      issue(
        issues,
        "invalid_format",
        `${path}.malwareScan.engine`,
        "Expected a bounded scanner identity.",
      );
    validateIsoUtc(
      expectString(malwareScan, "definitionsAt", `${path}.malwareScan`, issues),
      `${path}.malwareScan.definitionsAt`,
      issues,
    );
  }

  const approval = sectionRecords.approval;
  let approvedAt: string | undefined;
  if (approval !== undefined) {
    rejectUnknownFields(
      approval,
      new Set([
        "releaseReviewerId",
        "securityReviewerId",
        "approvedAt",
        "approvedPayloadSha256",
      ]),
      `${path}.approval`,
      issues,
    );
    const releaseReviewerId = expectString(
      approval,
      "releaseReviewerId",
      `${path}.approval`,
      issues,
    );
    const securityReviewerId = expectString(
      approval,
      "securityReviewerId",
      `${path}.approval`,
      issues,
    );
    approvedAt = expectString(
      approval,
      "approvedAt",
      `${path}.approval`,
      issues,
    );
    validateSha256(
      expectString(
        approval,
        "approvedPayloadSha256",
        `${path}.approval`,
        issues,
      ),
      `${path}.approval.approvedPayloadSha256`,
      issues,
    );
    validateOpaqueId(
      releaseReviewerId,
      `${path}.approval.releaseReviewerId`,
      issues,
    );
    validateOpaqueId(
      securityReviewerId,
      `${path}.approval.securityReviewerId`,
      issues,
    );
    validateIsoUtc(approvedAt, `${path}.approval.approvedAt`, issues);
    if (
      releaseReviewerId !== undefined &&
      releaseReviewerId === securityReviewerId
    ) {
      issue(
        issues,
        "inconsistent_release_evidence",
        `${path}.approval`,
        "Release and security approval require distinct reviewers.",
      );
    }
  }

  const references: Array<
    Readonly<{ path: string; value: NativeEvidenceReference | undefined }>
  > = [];
  for (const section of sections) {
    if (section === "approval") continue;
    const sectionRecord = sectionRecords[section];
    if (sectionRecord === undefined) continue;
    const reference = validateEvidenceReference(
      sectionRecord.reference,
      `${path}.${section}.reference`,
      issues,
    );
    references.push({ path: `${path}.${section}.reference`, value: reference });
    if (section === "build") continue;
    const boundSha = expectString(
      sectionRecord,
      "artifactSha256",
      `${path}.${section}`,
      issues,
    );
    if (boundSha !== undefined)
      validateSha256(boundSha, `${path}.${section}.artifactSha256`, issues);
    if (boundSha !== artifact?.sha256) {
      issue(
        issues,
        "invalid_identity_binding",
        `${path}.${section}.artifactSha256`,
        "Evidence must bind the retained artifact SHA-256.",
      );
    }
  }

  if (artifact !== undefined && evidenceArchitectures !== undefined) {
    const actual = artifact.architectures.toSorted(compareStrings).join(",");
    const evidenced = evidenceArchitectures.toSorted(compareStrings).join(",");
    if (actual !== evidenced)
      issue(
        issues,
        "invalid_identity_binding",
        `${path}.architecture.architectures`,
        "Architecture evidence must match the manifest claim.",
      );
  }
  for (const reference of references) {
    if (reference.value?.sourceCommit !== sourceCommit)
      issue(
        issues,
        "invalid_identity_binding",
        `${reference.path}.sourceCommit`,
        "All evidence must bind the same source commit.",
      );
    if (
      approvedAt !== undefined &&
      reference.value !== undefined &&
      Date.parse(reference.value.observedAt) > Date.parse(approvedAt)
    ) {
      issue(
        issues,
        "inconsistent_release_evidence",
        `${reference.path}.observedAt`,
        "Evidence cannot post-date final approval.",
      );
    }
  }
  if (
    publishedAt !== undefined &&
    approvedAt !== undefined &&
    Date.parse(approvedAt) > Date.parse(publishedAt)
  ) {
    issue(
      issues,
      "inconsistent_release_evidence",
      `${path}.approval.approvedAt`,
      "Approval cannot post-date publication.",
    );
  }
  if (
    notarization !== undefined &&
    notarization.logSha256 !==
      (notarization.reference as UnknownRecord | undefined)?.sha256
  ) {
    issue(
      issues,
      "invalid_identity_binding",
      `${path}.notarization.logSha256`,
      "Notarization log digest must match its evidence reference.",
    );
  }

  return record as unknown as ReleaseEvidence;
}

export function validateReleaseManifest(
  input: unknown,
): ManifestValidationResult {
  const issues: ManifestValidationIssue[] = [];
  const record = expectRecord(input, "$", issues);
  if (record === undefined)
    return Object.freeze({ valid: false, issues: Object.freeze(issues) });
  rejectUnknownFields(record, TOP_LEVEL_KEYS, "$", issues);

  if (record.schemaVersion !== 1)
    issue(
      issues,
      record.schemaVersion === undefined ? "missing_field" : "invalid_value",
      "$.schemaVersion",
      "Expected release schema version 1.",
    );
  const releaseId = expectString(record, "releaseId", "$", issues);
  const revision = expectFiniteInteger(record, "revision", "$", issues);
  const channel = expectString(record, "channel", "$", issues);
  const version = expectString(record, "version", "$", issues);
  const buildVersion = expectString(record, "buildVersion", "$", issues);
  const state = expectString(record, "state", "$", issues);
  const createdAt = expectString(record, "createdAt", "$", issues);
  const updatedAt = expectString(record, "updatedAt", "$", issues);
  const releaseNotesSlug = expectString(
    record,
    "releaseNotesSlug",
    "$",
    issues,
  );
  const publishedAt =
    typeof record.publishedAt === "string" ? record.publishedAt : undefined;
  const predecessorReleaseId =
    typeof record.predecessorReleaseId === "string"
      ? record.predecessorReleaseId
      : undefined;

  validateOpaqueId(releaseId, "$.releaseId", issues);
  if (revision !== undefined && revision < 1)
    issue(issues, "invalid_value", "$.revision", "Revision must be positive.");
  if (channel !== undefined && !RELEASE_CHANNELS.includes(channel as never))
    issue(issues, "invalid_value", "$.channel", "Unknown release channel.");
  if (version !== undefined && !SEMVER_PATTERN.test(version))
    issue(
      issues,
      "invalid_format",
      "$.version",
      "Expected a semantic version.",
    );
  if (channel === "stable" && version?.includes("-"))
    issue(
      issues,
      "invalid_value",
      "$.version",
      "Stable releases cannot use prerelease versions.",
    );
  if (buildVersion !== undefined && !BUILD_VERSION_PATTERN.test(buildVersion))
    issue(
      issues,
      "invalid_format",
      "$.buildVersion",
      "Expected a machine-readable bundle version.",
    );
  if (state !== undefined && !RELEASE_STATES.includes(state as never))
    issue(issues, "invalid_state", "$.state", "Unknown release state.");
  validateIsoUtc(createdAt, "$.createdAt", issues);
  validateIsoUtc(updatedAt, "$.updatedAt", issues);
  if (
    record.publishedAt !== undefined &&
    typeof record.publishedAt !== "string"
  )
    issue(issues, "invalid_type", "$.publishedAt", "Expected a timestamp.");
  validateIsoUtc(publishedAt, "$.publishedAt", issues);
  if (
    record.predecessorReleaseId !== undefined &&
    typeof record.predecessorReleaseId !== "string"
  )
    issue(
      issues,
      "invalid_type",
      "$.predecessorReleaseId",
      "Expected an identifier.",
    );
  validateOpaqueId(predecessorReleaseId, "$.predecessorReleaseId", issues);
  if (predecessorReleaseId !== undefined && predecessorReleaseId === releaseId)
    issue(
      issues,
      "invalid_identity_binding",
      "$.predecessorReleaseId",
      "A release cannot be its own predecessor.",
    );
  if (
    releaseNotesSlug !== undefined &&
    (!OPAQUE_ID_PATTERN.test(releaseNotesSlug) || releaseNotesSlug !== version)
  ) {
    issue(
      issues,
      "invalid_identity_binding",
      "$.releaseNotesSlug",
      "Release notes slug must be the exact reviewed release version.",
    );
  }

  if (
    createdAt !== undefined &&
    updatedAt !== undefined &&
    Date.parse(createdAt) > Date.parse(updatedAt)
  )
    issue(
      issues,
      "invalid_value",
      "$.updatedAt",
      "Update time cannot pre-date creation.",
    );
  if (
    publishedAt !== undefined &&
    updatedAt !== undefined &&
    Date.parse(publishedAt) > Date.parse(updatedAt)
  )
    issue(
      issues,
      "invalid_value",
      "$.publishedAt",
      "Publication cannot post-date the manifest update.",
    );

  if (!Array.isArray(record.knownLimitationIds)) {
    issue(
      issues,
      record.knownLimitationIds === undefined
        ? "missing_field"
        : "invalid_type",
      "$.knownLimitationIds",
      "Expected reviewed limitation identifiers.",
    );
  } else {
    if (
      record.knownLimitationIds.length > 64 ||
      !record.knownLimitationIds.every(
        (item) => typeof item === "string" && OPAQUE_ID_PATTERN.test(item),
      )
    ) {
      issue(
        issues,
        "invalid_value",
        "$.knownLimitationIds",
        "Limitation identifiers must be bounded reviewed IDs.",
      );
    }
    if (
      new Set(record.knownLimitationIds).size !==
      record.knownLimitationIds.length
    )
      issue(
        issues,
        "invalid_value",
        "$.knownLimitationIds",
        "Limitation identifiers must be unique.",
      );
  }

  const eligibility = expectRecord(record.eligibility, "$.eligibility", issues);
  if (eligibility !== undefined) {
    rejectUnknownFields(
      eligibility,
      new Set(["productKeys", "entitlementStates"]),
      "$.eligibility",
      issues,
    );
    const productKeys = eligibility.productKeys;
    if (!Array.isArray(productKeys)) {
      issue(
        issues,
        productKeys === undefined ? "missing_field" : "invalid_type",
        "$.eligibility.productKeys",
        "Expected canonical W05 product keys.",
      );
    } else {
      if (
        productKeys.length < 1 ||
        productKeys.length > 16 ||
        !productKeys.every(
          (productKey) =>
            typeof productKey === "string" &&
            /^[a-z][a-z0-9._-]{0,63}$/u.test(productKey),
        )
      ) {
        issue(
          issues,
          "invalid_format",
          "$.eligibility.productKeys",
          "Expected one to sixteen stable lower-case product keys.",
        );
      }
      if (new Set(productKeys).size !== productKeys.length) {
        issue(
          issues,
          "invalid_value",
          "$.eligibility.productKeys",
          "Product keys must be unique.",
        );
      }
    }
    const entitlementStates = eligibility.entitlementStates;
    if (!Array.isArray(entitlementStates)) {
      issue(
        issues,
        entitlementStates === undefined ? "missing_field" : "invalid_type",
        "$.eligibility.entitlementStates",
        "Expected canonical W05 entitlement states.",
      );
    } else {
      if (
        entitlementStates.length < 1 ||
        entitlementStates.length > 3 ||
        !entitlementStates.every(
          (entitlementState) =>
            typeof entitlementState === "string" &&
            ["active", "past_due_grace", "cancel_scheduled"].some(
              (eligibleState) => eligibleState === entitlementState,
            ),
        )
      ) {
        issue(
          issues,
          "invalid_value",
          "$.eligibility.entitlementStates",
          "Expected only W05 download-eligible licence states.",
        );
      }
      if (new Set(entitlementStates).size !== entitlementStates.length) {
        issue(
          issues,
          "invalid_value",
          "$.eligibility.entitlementStates",
          "Entitlement states must be unique.",
        );
      }
    }
  }

  let validatedMacOSCompatibility: MacOSCompatibility | undefined;
  const compatibility = expectRecord(
    record.compatibility,
    "$.compatibility",
    issues,
  );
  if (compatibility !== undefined) {
    rejectUnknownFields(
      compatibility,
      new Set(["macOS"]),
      "$.compatibility",
      issues,
    );
    const macOS = expectRecord(
      compatibility.macOS,
      "$.compatibility.macOS",
      issues,
    );
    if (macOS !== undefined) {
      rejectUnknownFields(
        macOS,
        new Set(["minimum", "maximum"]),
        "$.compatibility.macOS",
        issues,
      );
      const minimum = expectString(
        macOS,
        "minimum",
        "$.compatibility.macOS",
        issues,
      );
      const maximum =
        typeof macOS.maximum === "string" ? macOS.maximum : undefined;
      if (macOS.maximum !== undefined && typeof macOS.maximum !== "string")
        issue(
          issues,
          "invalid_type",
          "$.compatibility.macOS.maximum",
          "Expected a version.",
        );
      if (minimum !== undefined && !MACOS_VERSION_PATTERN.test(minimum))
        issue(
          issues,
          "invalid_format",
          "$.compatibility.macOS.minimum",
          "Expected a three-part macOS version.",
        );
      if (maximum !== undefined && !MACOS_VERSION_PATTERN.test(maximum))
        issue(
          issues,
          "invalid_format",
          "$.compatibility.macOS.maximum",
          "Expected a three-part macOS version.",
        );
      if (
        minimum !== undefined &&
        maximum !== undefined &&
        MACOS_VERSION_PATTERN.test(minimum) &&
        MACOS_VERSION_PATTERN.test(maximum) &&
        compareVersions(minimum, maximum) > 0
      ) {
        issue(
          issues,
          "invalid_value",
          "$.compatibility.macOS.maximum",
          "Maximum macOS version cannot be lower than minimum.",
        );
      }
      if (
        minimum !== undefined &&
        MACOS_VERSION_PATTERN.test(minimum) &&
        (maximum === undefined ||
          (MACOS_VERSION_PATTERN.test(maximum) &&
            compareVersions(minimum, maximum) <= 0))
      ) {
        validatedMacOSCompatibility = Object.freeze({
          minimum,
          ...(maximum === undefined ? {} : { maximum }),
        });
      }
    }
  }

  const artifact = validateArtifact(
    record.artifact,
    {
      ...(releaseId === undefined ? {} : { releaseId }),
      ...(channel === undefined ? {} : { channel }),
      ...(version === undefined ? {} : { version }),
    },
    "$.artifact",
    issues,
  );
  const evidence =
    record.evidence === undefined
      ? undefined
      : validateEvidence(
          record.evidence,
          artifact,
          validatedMacOSCompatibility,
          publishedAt,
          "$.evidence",
          issues,
        );
  const pause =
    record.pause === undefined
      ? undefined
      : validateNotice(record.pause, "$.pause", issues);
  const recall =
    record.recall === undefined
      ? undefined
      : validateNotice(record.recall, "$.recall", issues);

  if (state === "draft" || state === "candidate") {
    if (publishedAt !== undefined)
      issue(
        issues,
        "invalid_state",
        "$.publishedAt",
        "Unpublished states cannot have a publication time.",
      );
    if (pause !== undefined || recall !== undefined)
      issue(
        issues,
        "invalid_state",
        "$",
        "Unpublished states cannot carry public pause or recall notices.",
      );
  } else if (state === "available") {
    if (publishedAt === undefined)
      issue(
        issues,
        "missing_field",
        "$.publishedAt",
        "Available releases require a publication time.",
      );
    if (pause !== undefined || recall !== undefined)
      issue(
        issues,
        "invalid_state",
        "$",
        "Available releases cannot carry an active pause or recall notice.",
      );
  } else if (state === "paused") {
    if (publishedAt === undefined)
      issue(
        issues,
        "missing_field",
        "$.publishedAt",
        "Paused releases must have been published.",
      );
    if (pause === undefined)
      issue(
        issues,
        "missing_field",
        "$.pause",
        "Paused releases require reviewed pause metadata.",
      );
    if (recall !== undefined)
      issue(
        issues,
        "invalid_state",
        "$.recall",
        "Paused releases cannot also be recalled.",
      );
  } else if (state === "recalled") {
    if (publishedAt === undefined)
      issue(
        issues,
        "missing_field",
        "$.publishedAt",
        "Recalled releases must have been published.",
      );
    if (recall === undefined)
      issue(
        issues,
        "missing_field",
        "$.recall",
        "Recalled releases require reviewed recall metadata.",
      );
    if (pause !== undefined)
      issue(
        issues,
        "invalid_state",
        "$.pause",
        "Recalled releases cannot also be paused.",
      );
  }

  if (
    (state === "available" || state === "paused" || state === "recalled") &&
    evidence === undefined
  ) {
    issue(
      issues,
      "missing_release_evidence",
      "$.evidence",
      "Published states require the complete retained native evidence contract.",
    );
  }
  const activeNotice = pause ?? recall;
  if (
    activeNotice !== undefined &&
    updatedAt !== undefined &&
    Date.parse(activeNotice.changedAt) > Date.parse(updatedAt)
  ) {
    issue(
      issues,
      "invalid_value",
      state === "paused" ? "$.pause.changedAt" : "$.recall.changedAt",
      "State notice cannot post-date the manifest revision.",
    );
  }

  const approvedPayloadSha256 = evidence?.approval?.approvedPayloadSha256;
  if (
    approvedPayloadSha256 !== undefined &&
    SHA256_PATTERN.test(approvedPayloadSha256)
  ) {
    try {
      if (
        approvedPayloadSha256 !==
        computeReleaseApprovalPayloadSha256(input as ReleaseManifest)
      ) {
        issue(
          issues,
          "invalid_identity_binding",
          "$.evidence.approval.approvedPayloadSha256",
          "Approval digest does not bind the material release claims and retained evidence.",
        );
      }
    } catch {
      issue(
        issues,
        "invalid_format",
        "$.evidence.approval.approvedPayloadSha256",
        "Release approval payload could not be canonicalised.",
      );
    }
  }

  if (issues.length > 0)
    return Object.freeze({ valid: false, issues: Object.freeze(issues) });
  return Object.freeze({ valid: true, manifest: input as ReleaseManifest });
}

export class InvalidReleaseManifestError extends Error {
  override readonly name = "InvalidReleaseManifestError";

  constructor(readonly issues: readonly ManifestValidationIssue[]) {
    super("Release manifest failed validation");
  }
}

export function assertValidReleaseManifest(input: unknown): ReleaseManifest {
  const result = validateReleaseManifest(input);
  if (!result.valid) throw new InvalidReleaseManifestError(result.issues);
  return result.manifest;
}
