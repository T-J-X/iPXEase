/* oxlint-disable typescript/no-unsafe-type-assertion */

import { describe, expect, it } from "vitest";

import { createCandidateReleaseFixture } from "../__fixtures__/release-fixtures";
import {
  assertValidReleaseManifest,
  InvalidReleaseManifestError,
  validateReleaseManifest,
  type ManifestValidationCode,
} from "../domain/manifest-validation";

type PathSegment = string | number;
type MutableNode = Record<PathSegment, unknown>;

interface InvalidManifestCase {
  readonly name: string;
  readonly mutate: (manifest: MutableNode) => void;
  readonly path: string;
  readonly code: ManifestValidationCode;
}

function mutableManifest(): MutableNode {
  return structuredClone(createCandidateReleaseFixture()) as unknown as MutableNode;
}

function nodeAt(root: MutableNode, path: readonly PathSegment[]): MutableNode {
  let current: unknown = root;
  for (const segment of path) {
    if (typeof current !== "object" || current === null) {
      throw new TypeError(`Synthetic fixture path ${path.join(".")} is not an object`);
    }
    current = (current as MutableNode)[segment];
  }
  if (typeof current !== "object" || current === null) {
    throw new TypeError(`Synthetic fixture path ${path.join(".")} is not an object`);
  }
  return current as MutableNode;
}

function setAt(root: MutableNode, path: readonly PathSegment[], value: unknown): void {
  const parent = nodeAt(root, path.slice(0, -1));
  const key = path.at(-1);
  if (key === undefined) throw new TypeError("Synthetic fixture path is empty");
  parent[key] = value;
}

function removeAt(root: MutableNode, path: readonly PathSegment[]): void {
  const parent = nodeAt(root, path.slice(0, -1));
  const key = path.at(-1);
  if (key === undefined) throw new TypeError("Synthetic fixture path is empty");
  delete parent[key];
}

function invalid(
  name: string,
  path: readonly PathSegment[],
  value: unknown,
  expectedPath: string,
  code: ManifestValidationCode,
): InvalidManifestCase {
  return Object.freeze({
    name,
    mutate: (manifest: MutableNode) => setAt(manifest, path, value),
    path: expectedPath,
    code,
  });
}

function missing(
  name: string,
  path: readonly PathSegment[],
  expectedPath: string,
  code: ManifestValidationCode,
): InvalidManifestCase {
  return Object.freeze({
    name,
    mutate: (manifest: MutableNode) => removeAt(manifest, path),
    path: expectedPath,
    code,
  });
}

const notice = Object.freeze({
  noticeId: "notice-test-only",
  changedAt: "2026-08-29T10:00:00.000Z",
  reasonCode: "verification_review",
});

const invalidManifestCases: readonly InvalidManifestCase[] = [
  missing("schema version", ["schemaVersion"], "$.schemaVersion", "missing_field"),
  invalid("schema version", ["schemaVersion"], 2, "$.schemaVersion", "invalid_value"),
  invalid("release identifier type", ["releaseId"], 7, "$.releaseId", "invalid_type"),
  invalid("release identifier format", ["releaseId"], "bad/id", "$.releaseId", "invalid_format"),
  invalid("non-integer revision", ["revision"], 1.5, "$.revision", "invalid_type"),
  invalid("non-positive revision", ["revision"], 0, "$.revision", "invalid_value"),
  invalid("release channel", ["channel"], "nightly", "$.channel", "invalid_value"),
  invalid("semantic version", ["version"], "01.0.0", "$.version", "invalid_format"),
  invalid("stable prerelease", ["version"], "1.0.0-rc.1", "$.version", "invalid_value"),
  invalid("build version", ["buildVersion"], "build-1", "$.buildVersion", "invalid_format"),
  invalid("release state", ["state"], "published", "$.state", "invalid_state"),
  invalid("creation timestamp", ["createdAt"], "2026-08-29", "$.createdAt", "invalid_format"),
  invalid("update timestamp", ["updatedAt"], "not-a-date", "$.updatedAt", "invalid_format"),
  invalid("publication timestamp type", ["publishedAt"], 1, "$.publishedAt", "invalid_type"),
  invalid(
    "predecessor identifier type",
    ["predecessorReleaseId"],
    false,
    "$.predecessorReleaseId",
    "invalid_type",
  ),
  invalid(
    "self predecessor",
    ["predecessorReleaseId"],
    "release-test-1",
    "$.predecessorReleaseId",
    "invalid_identity_binding",
  ),
  invalid(
    "release note identity",
    ["releaseNotesSlug"],
    "different-version",
    "$.releaseNotesSlug",
    "invalid_identity_binding",
  ),
  invalid(
    "creation after update",
    ["createdAt"],
    "2026-08-29T11:00:00.000Z",
    "$.updatedAt",
    "invalid_value",
  ),
  invalid(
    "publication after update",
    ["publishedAt"],
    "2026-08-29T11:00:00.000Z",
    "$.publishedAt",
    "invalid_value",
  ),
  missing("known limitations", ["knownLimitationIds"], "$.knownLimitationIds", "missing_field"),
  invalid(
    "known limitation type",
    ["knownLimitationIds"],
    "limitation-test-only",
    "$.knownLimitationIds",
    "invalid_type",
  ),
  invalid(
    "known limitation identifier",
    ["knownLimitationIds"],
    ["bad/id"],
    "$.knownLimitationIds",
    "invalid_value",
  ),
  invalid(
    "duplicate known limitation",
    ["knownLimitationIds"],
    ["limitation-test-only", "limitation-test-only"],
    "$.knownLimitationIds",
    "invalid_value",
  ),
  invalid("eligibility type", ["eligibility"], [], "$.eligibility", "invalid_type"),
  missing(
    "product keys",
    ["eligibility", "productKeys"],
    "$.eligibility.productKeys",
    "missing_field",
  ),
  invalid(
    "product key type",
    ["eligibility", "productKeys"],
    "ipxease",
    "$.eligibility.productKeys",
    "invalid_type",
  ),
  invalid(
    "empty product keys",
    ["eligibility", "productKeys"],
    [],
    "$.eligibility.productKeys",
    "invalid_format",
  ),
  invalid(
    "uppercase product key",
    ["eligibility", "productKeys"],
    ["IPXEase"],
    "$.eligibility.productKeys",
    "invalid_format",
  ),
  invalid(
    "duplicate product key",
    ["eligibility", "productKeys"],
    ["ipxease", "ipxease"],
    "$.eligibility.productKeys",
    "invalid_value",
  ),
  missing(
    "entitlement states",
    ["eligibility", "entitlementStates"],
    "$.eligibility.entitlementStates",
    "missing_field",
  ),
  invalid(
    "entitlement state type",
    ["eligibility", "entitlementStates"],
    "active",
    "$.eligibility.entitlementStates",
    "invalid_type",
  ),
  invalid(
    "empty entitlement states",
    ["eligibility", "entitlementStates"],
    [],
    "$.eligibility.entitlementStates",
    "invalid_value",
  ),
  invalid(
    "ineligible entitlement state",
    ["eligibility", "entitlementStates"],
    ["expired"],
    "$.eligibility.entitlementStates",
    "invalid_value",
  ),
  invalid(
    "duplicate entitlement state",
    ["eligibility", "entitlementStates"],
    ["active", "active"],
    "$.eligibility.entitlementStates",
    "invalid_value",
  ),
  invalid("compatibility type", ["compatibility"], [], "$.compatibility", "invalid_type"),
  invalid(
    "macOS compatibility type",
    ["compatibility", "macOS"],
    "15.0.0",
    "$.compatibility.macOS",
    "invalid_type",
  ),
  invalid(
    "minimum macOS format",
    ["compatibility", "macOS", "minimum"],
    "15",
    "$.compatibility.macOS.minimum",
    "invalid_format",
  ),
  invalid(
    "maximum macOS type",
    ["compatibility", "macOS", "maximum"],
    27,
    "$.compatibility.macOS.maximum",
    "invalid_type",
  ),
  invalid(
    "maximum macOS format",
    ["compatibility", "macOS", "maximum"],
    "27.0",
    "$.compatibility.macOS.maximum",
    "invalid_format",
  ),
  invalid(
    "reversed macOS range",
    ["compatibility", "macOS", "maximum"],
    "14.9.9",
    "$.compatibility.macOS.maximum",
    "invalid_value",
  ),
  invalid("artifact type", ["artifact"], [], "$.artifact", "invalid_type"),
  missing(
    "artifact version",
    ["artifact", "objectVersionId"],
    "$.artifact.objectVersionId",
    "missing_field",
  ),
  invalid(
    "empty artifact version",
    ["artifact", "objectVersionId"],
    "",
    "$.artifact.objectVersionId",
    "invalid_format",
  ),
  invalid(
    "artifact filename",
    ["artifact", "fileName"],
    "../IPXEase.dmg",
    "$.artifact.fileName",
    "invalid_format",
  ),
  invalid(
    "artifact size floor",
    ["artifact", "sizeBytes"],
    0,
    "$.artifact.sizeBytes",
    "invalid_value",
  ),
  invalid(
    "artifact size type",
    ["artifact", "sizeBytes"],
    1.5,
    "$.artifact.sizeBytes",
    "invalid_type",
  ),
  invalid(
    "artifact filename and content type",
    ["artifact", "fileName"],
    "IPXEase-1.0.0.zip",
    "$.artifact.fileName",
    "invalid_identity_binding",
  ),
  invalid(
    "artifact object identity",
    ["artifact", "objectKey"],
    "releases/stable/1.0.0/substituted/IPXEase-1.0.0.dmg",
    "$.artifact.objectKey",
    "invalid_identity_binding",
  ),
  Object.freeze({
    name: "artifact architectures",
    mutate: (manifest: MutableNode) => {
      removeAt(manifest, ["artifact", "architectures"]);
      removeAt(manifest, ["evidence"]);
    },
    path: "$.artifact.architectures",
    code: "missing_field",
  }),
  invalid(
    "empty artifact architectures",
    ["artifact", "architectures"],
    [],
    "$.artifact.architectures",
    "invalid_value",
  ),
  invalid(
    "unsupported artifact architecture",
    ["artifact", "architectures"],
    ["ppc64"],
    "$.artifact.architectures",
    "invalid_value",
  ),
  invalid(
    "duplicate artifact architecture",
    ["artifact", "architectures"],
    ["arm64", "arm64"],
    "$.artifact.architectures",
    "invalid_value",
  ),
  invalid(
    "artifact metadata type",
    ["artifact", "metadata"],
    [],
    "$.artifact.metadata",
    "invalid_type",
  ),
  invalid(
    "artifact metadata release",
    ["artifact", "metadata", "releaseId"],
    "release-substituted",
    "$.artifact.metadata.releaseId",
    "invalid_identity_binding",
  ),
  invalid(
    "artifact metadata version",
    ["artifact", "metadata", "version"],
    "2.0.0",
    "$.artifact.metadata.version",
    "invalid_identity_binding",
  ),
  invalid(
    "artifact metadata digest",
    ["artifact", "metadata", "sha256"],
    "f".repeat(64),
    "$.artifact.metadata.sha256",
    "invalid_identity_binding",
  ),
  invalid(
    "artifact metadata content type",
    ["artifact", "metadata", "contentType"],
    "application/zip",
    "$.artifact.metadata.contentType",
    "invalid_identity_binding",
  ),
  invalid(
    "artifact metadata size",
    ["artifact", "metadata", "sizeBytes"],
    "8",
    "$.artifact.metadata.sizeBytes",
    "invalid_identity_binding",
  ),
  invalid("evidence type", ["evidence"], [], "$.evidence", "invalid_type"),
  invalid("build evidence type", ["evidence", "build"], [], "$.evidence.build", "invalid_type"),
  invalid(
    "build source commit",
    ["evidence", "build", "sourceCommit"],
    "short",
    "$.evidence.build.sourceCommit",
    "invalid_format",
  ),
  invalid(
    "dirty source tree",
    ["evidence", "build", "sourceTree"],
    "dirty",
    "$.evidence.build.sourceTree",
    "invalid_value",
  ),
  invalid(
    "debug build",
    ["evidence", "build", "configuration"],
    "debug",
    "$.evidence.build.configuration",
    "invalid_value",
  ),
  invalid(
    "empty toolchain provenance",
    ["evidence", "build", "xcodeVersion"],
    "",
    "$.evidence.build.xcodeVersion",
    "invalid_format",
  ),
  invalid(
    "universal architecture mismatch",
    ["evidence", "architecture", "universal2"],
    true,
    "$.evidence.architecture.universal2",
    "inconsistent_release_evidence",
  ),
  invalid(
    "architecture evidence type",
    ["evidence", "architecture", "architectures"],
    "arm64",
    "$.evidence.architecture.architectures",
    "invalid_type",
  ),
  invalid(
    "signing team",
    ["evidence", "signing", "teamId"],
    "TEAM",
    "$.evidence.signing.teamId",
    "invalid_format",
  ),
  invalid(
    "signing identity",
    ["evidence", "signing", "identity"],
    "Developer ID Application: Another Team (ZZZZZ99999)",
    "$.evidence.signing.identity",
    "invalid_identity_binding",
  ),
  invalid(
    "designated requirement",
    ["evidence", "signing", "designatedRequirement"],
    "short",
    "$.evidence.signing.designatedRequirement",
    "invalid_format",
  ),
  invalid(
    "hardened runtime",
    ["evidence", "signing", "hardenedRuntime"],
    false,
    "$.evidence.signing.hardenedRuntime",
    "invalid_value",
  ),
  invalid(
    "secure timestamp",
    ["evidence", "signing", "secureTimestamp"],
    false,
    "$.evidence.signing.secureTimestamp",
    "invalid_value",
  ),
  invalid(
    "nested code verification",
    ["evidence", "signing", "nestedCodeVerified"],
    false,
    "$.evidence.signing.nestedCodeVerified",
    "invalid_value",
  ),
  invalid(
    "notarization status",
    ["evidence", "notarization", "status"],
    "invalid",
    "$.evidence.notarization.status",
    "invalid_value",
  ),
  invalid(
    "notarization submission",
    ["evidence", "notarization", "submissionId"],
    "bad/id",
    "$.evidence.notarization.submissionId",
    "invalid_format",
  ),
  invalid(
    "notarization staple validation",
    ["evidence", "notarization", "stapleValidated"],
    false,
    "$.evidence.notarization.stapleValidated",
    "invalid_value",
  ),
  invalid(
    "Gatekeeper rejection",
    ["evidence", "gatekeeper", "assessment"],
    "rejected",
    "$.evidence.gatekeeper.assessment",
    "invalid_value",
  ),
  invalid(
    "old Sparkle",
    ["evidence", "sparkle", "frameworkVersion"],
    "2.9.5",
    "$.evidence.sparkle.frameworkVersion",
    "invalid_value",
  ),
  invalid(
    "prerelease Sparkle",
    ["evidence", "sparkle", "frameworkVersion"],
    "2.9.7-rc.1",
    "$.evidence.sparkle.frameworkVersion",
    "invalid_value",
  ),
  invalid(
    "HTTP appcast",
    ["evidence", "sparkle", "appcastUrl"],
    "http://updates.ipxease.test/appcast.xml",
    "$.evidence.sparkle.appcastUrl",
    "invalid_format",
  ),
  invalid(
    "query-bearing appcast",
    ["evidence", "sparkle", "appcastUrl"],
    "https://updates.ipxease.test/appcast.xml?token=synthetic",
    "$.evidence.sparkle.appcastUrl",
    "invalid_format",
  ),
  invalid(
    "fragment-bearing appcast",
    ["evidence", "sparkle", "appcastUrl"],
    "https://updates.ipxease.test/appcast.xml#synthetic",
    "$.evidence.sparkle.appcastUrl",
    "invalid_format",
  ),
  invalid(
    "Sparkle enclosure substitution",
    ["evidence", "sparkle", "enclosureLength"],
    8,
    "$.evidence.sparkle.enclosureLength",
    "invalid_identity_binding",
  ),
  invalid(
    "Sparkle signature",
    ["evidence", "sparkle", "edSignature"],
    "not-base64",
    "$.evidence.sparkle.edSignature",
    "invalid_format",
  ),
  missing(
    "installation targets",
    ["evidence", "installation", "testedTargets"],
    "$.evidence.installation.testedTargets",
    "missing_field",
  ),
  invalid(
    "installation target type",
    ["evidence", "installation", "testedTargets"],
    "arm64@15.0.0",
    "$.evidence.installation.testedTargets",
    "invalid_type",
  ),
  invalid(
    "empty installation targets",
    ["evidence", "installation", "testedTargets"],
    [],
    "$.evidence.installation.testedTargets",
    "invalid_value",
  ),
  invalid(
    "invalid installation target object",
    ["evidence", "installation", "testedTargets", 0],
    "arm64@15.0.0",
    "$.evidence.installation.testedTargets[0]",
    "invalid_type",
  ),
  invalid(
    "installation macOS format",
    ["evidence", "installation", "testedTargets", 0, "macOSVersion"],
    "15",
    "$.evidence.installation.testedTargets[0].macOSVersion",
    "invalid_format",
  ),
  invalid(
    "installation architecture",
    ["evidence", "installation", "testedTargets", 0, "architecture"],
    "ppc64",
    "$.evidence.installation.testedTargets[0].architecture",
    "invalid_value",
  ),
  invalid(
    "duplicate installation target",
    ["evidence", "installation", "testedTargets"],
    [
      { macOSVersion: "15.0.0", architecture: "arm64" },
      { macOSVersion: "15.0.0", architecture: "arm64" },
    ],
    "$.evidence.installation.testedTargets[1]",
    "invalid_value",
  ),
  invalid(
    "malware verdict",
    ["evidence", "malwareScan", "verdict"],
    "unknown",
    "$.evidence.malwareScan.verdict",
    "invalid_value",
  ),
  invalid(
    "scanner identity",
    ["evidence", "malwareScan", "engine"],
    "",
    "$.evidence.malwareScan.engine",
    "invalid_format",
  ),
  invalid(
    "scanner definitions timestamp",
    ["evidence", "malwareScan", "definitionsAt"],
    "2026-08-29",
    "$.evidence.malwareScan.definitionsAt",
    "invalid_format",
  ),
  invalid(
    "approval reviewer identifier",
    ["evidence", "approval", "releaseReviewerId"],
    "bad/id",
    "$.evidence.approval.releaseReviewerId",
    "invalid_format",
  ),
  invalid(
    "approval timestamp",
    ["evidence", "approval", "approvedAt"],
    "2026-08-29",
    "$.evidence.approval.approvedAt",
    "invalid_format",
  ),
  invalid(
    "evidence artifact digest",
    ["evidence", "gatekeeper", "artifactSha256"],
    "f".repeat(64),
    "$.evidence.gatekeeper.artifactSha256",
    "invalid_identity_binding",
  ),
  invalid(
    "evidence source identity",
    ["evidence", "gatekeeper", "reference", "sourceCommit"],
    "a".repeat(40),
    "$.evidence.gatekeeper.reference.sourceCommit",
    "invalid_identity_binding",
  ),
  invalid(
    "evidence observed after approval",
    ["evidence", "gatekeeper", "reference", "observedAt"],
    "2026-08-29T10:00:00.000Z",
    "$.evidence.gatekeeper.reference.observedAt",
    "inconsistent_release_evidence",
  ),
  invalid(
    "notarization log reference",
    ["evidence", "notarization", "reference", "sha256"],
    "e".repeat(64),
    "$.evidence.notarization.logSha256",
    "invalid_identity_binding",
  ),
  invalid(
    "draft publication",
    ["publishedAt"],
    "2026-08-29T09:45:00.000Z",
    "$.publishedAt",
    "invalid_state",
  ),
  Object.freeze({
    name: "draft notice",
    mutate: (manifest: MutableNode) => setAt(manifest, ["pause"], notice),
    path: "$",
    code: "invalid_state",
  }),
  Object.freeze({
    name: "available without publication",
    mutate: (manifest: MutableNode) => {
      setAt(manifest, ["state"], "available");
      removeAt(manifest, ["publishedAt"]);
    },
    path: "$.publishedAt",
    code: "missing_field",
  }),
  Object.freeze({
    name: "paused without notice",
    mutate: (manifest: MutableNode) => {
      setAt(manifest, ["state"], "paused");
      setAt(manifest, ["publishedAt"], "2026-08-29T09:45:00.000Z");
    },
    path: "$.pause",
    code: "missing_field",
  }),
  Object.freeze({
    name: "recalled without notice",
    mutate: (manifest: MutableNode) => {
      setAt(manifest, ["state"], "recalled");
      setAt(manifest, ["publishedAt"], "2026-08-29T09:45:00.000Z");
    },
    path: "$.recall",
    code: "missing_field",
  }),
  Object.freeze({
    name: "notice after manifest update",
    mutate: (manifest: MutableNode) => {
      setAt(manifest, ["state"], "paused");
      setAt(manifest, ["publishedAt"], "2026-08-29T09:45:00.000Z");
      setAt(manifest, ["pause"], {
        ...notice,
        changedAt: "2026-08-29T11:00:00.000Z",
      });
    },
    path: "$.pause.changedAt",
    code: "invalid_value",
  }),
  Object.freeze({
    name: "approval after publication",
    mutate: (manifest: MutableNode) => {
      setAt(manifest, ["state"], "available");
      setAt(manifest, ["publishedAt"], "2026-08-29T09:00:00.000Z");
    },
    path: "$.evidence.approval.approvedAt",
    code: "inconsistent_release_evidence",
  }),
];

describe("release manifest fail-closed edge validation", () => {
  it.each(invalidManifestCases)("rejects $name", ({ mutate, path, code }) => {
    const manifest = mutableManifest();
    mutate(manifest);
    const result = validateReleaseManifest(manifest);
    expect(result.valid).toBe(false);
    if (result.valid) throw new Error("Synthetic invalid release manifest was accepted");
    expect(result.issues).toContainEqual(expect.objectContaining({ path, code }));
  });

  it.each([null, [], "release", 1])("rejects non-object manifests", (manifest) => {
    const result = validateReleaseManifest(manifest);
    expect(result.valid).toBe(false);
    if (result.valid) throw new Error("Synthetic non-object manifest was accepted");
    expect(result.issues).toEqual([expect.objectContaining({ code: "invalid_type", path: "$" })]);
  });

  it("accepts an open-ended macOS range and returns the asserted manifest", () => {
    const manifest = createCandidateReleaseFixture({
      compatibility: { macOS: { minimum: "15.0.0" } },
    });
    expect(assertValidReleaseManifest(manifest)).toBe(manifest);
  });

  it("throws the typed validation error for a malformed manifest", () => {
    expect(() => assertValidReleaseManifest({})).toThrow(InvalidReleaseManifestError);
    let caught: unknown;
    try {
      assertValidReleaseManifest({});
    } catch (error) {
      caught = error;
    }
    expect(caught).toBeInstanceOf(InvalidReleaseManifestError);
    if (!(caught instanceof InvalidReleaseManifestError))
      throw new Error("Typed validation error was not thrown");
    expect(caught.issues.length).toBeGreaterThan(0);
  });
});
