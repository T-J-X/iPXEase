import { describe, expect, it } from "vitest";

import {
  createAvailableReleaseFixture,
  createCandidateReleaseFixture,
} from "../__fixtures__/release-fixtures";
import { toAccountReleaseMetadata } from "../public/account-downloads";
import { getCurrentPublicRelease } from "../public/current-release";
import { getNativeUpdaterContract } from "../public/native-updater";
import { isApprovedArtifactContentType } from "../storage/release-artifact-access";

describe("public release projection fail-closed edges", () => {
  it("rejects unpublished account metadata or metadata without evidence", () => {
    expect(() => toAccountReleaseMetadata(createCandidateReleaseFixture())).toThrow(
      "Only approved published releases",
    );
    expect(() =>
      toAccountReleaseMetadata(createAvailableReleaseFixture({ evidence: undefined })),
    ).toThrow("Only approved published releases");
  });

  it("omits an unbounded maximum macOS claim", () => {
    const metadata = toAccountReleaseMetadata(
      createAvailableReleaseFixture({ compatibility: { macOS: { minimum: "15.0.0" } } }),
    );
    expect(metadata.minimumMacOS).toBe("15.0.0");
    expect(metadata).not.toHaveProperty("maximumMacOS");
  });

  it("rejects an updater appcast that is not public HTTPS", () => {
    const release = createAvailableReleaseFixture();
    const projection = getCurrentPublicRelease({
      currentReleaseId: release.releaseId,
      manifests: [release],
    });
    if (projection.state !== "available") throw new Error("Synthetic release was not available");
    const unsafeProjection = Object.freeze({
      ...projection,
      release: Object.freeze({
        ...projection.release,
        evidence: Object.freeze({
          ...projection.release.evidence,
          sparkle: Object.freeze({
            ...projection.release.evidence.sparkle,
            appcastUrl: "http://updates.ipxease.test/appcast.xml",
          }),
        }),
      }),
    });
    expect(() => getNativeUpdaterContract(unsafeProjection)).toThrow(
      "Native updater appcast must be public, credential-free HTTPS",
    );
  });

  it("recognises the complete approved artifact content-type allowlist", () => {
    expect(isApprovedArtifactContentType("application/vnd.apple.installer+xml")).toBe(true);
    expect(isApprovedArtifactContentType("text/plain")).toBe(false);
  });
});
