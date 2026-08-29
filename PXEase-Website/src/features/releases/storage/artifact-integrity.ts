import { Buffer } from "node:buffer";

import { expectedArtifactContentDisposition } from "./release-artifact-access";
import type { ReleaseArtifactIdentity } from "../domain/release-manifest";
import type {
  StoredArtifactMetadata,
  StoredArtifactRead,
} from "./release-artifact-access";

export const ARTIFACT_INTEGRITY_FAILURES = [
  "address_mismatch",
  "size_mismatch",
  "content_type_mismatch",
  "content_disposition_mismatch",
  "sha256_metadata_missing",
  "sha256_mismatch",
  "checksum_missing",
  "checksum_mismatch",
  "release_binding_mismatch",
  "range_mismatch",
] as const;

export type ArtifactIntegrityFailure =
  (typeof ARTIFACT_INTEGRITY_FAILURES)[number];

export type ArtifactIntegrityDecision =
  | Readonly<{ valid: true }>
  | Readonly<{ valid: false; reason: ArtifactIntegrityFailure }>;

function sha256HexToBase64(value: string): string {
  return Buffer.from(value, "hex").toString("base64");
}

/**
 * Fails closed unless object-store metadata binds the exact immutable object
 * version, length, media type, checksum and release identity from the manifest.
 * The body is never trusted because its URL or key happened to be obscure.
 */
export function verifyStoredArtifactMetadata(
  release: Readonly<{
    releaseId: string;
    version: string;
    artifact: ReleaseArtifactIdentity;
  }>,
  stored: StoredArtifactMetadata,
): ArtifactIntegrityDecision {
  const artifact = release.artifact;
  if (
    stored.objectKey !== artifact.objectKey ||
    stored.objectVersionId !== artifact.objectVersionId
  ) {
    return Object.freeze({ valid: false, reason: "address_mismatch" });
  }
  if (stored.sizeBytes !== artifact.sizeBytes) {
    return Object.freeze({ valid: false, reason: "size_mismatch" });
  }
  if (stored.contentType !== artifact.contentType) {
    return Object.freeze({ valid: false, reason: "content_type_mismatch" });
  }
  if (
    stored.contentDisposition !==
    expectedArtifactContentDisposition(artifact.fileName)
  ) {
    return Object.freeze({
      valid: false,
      reason: "content_disposition_mismatch",
    });
  }
  if (stored.sha256 === undefined) {
    return Object.freeze({ valid: false, reason: "sha256_metadata_missing" });
  }
  if (stored.sha256 !== artifact.sha256) {
    return Object.freeze({ valid: false, reason: "sha256_mismatch" });
  }
  if (stored.checksumSha256Base64 === undefined) {
    return Object.freeze({ valid: false, reason: "checksum_missing" });
  }
  if (stored.checksumSha256Base64 !== sha256HexToBase64(artifact.sha256)) {
    return Object.freeze({ valid: false, reason: "checksum_mismatch" });
  }
  if (
    stored.releaseId !== release.releaseId ||
    stored.releaseVersion !== release.version
  ) {
    return Object.freeze({ valid: false, reason: "release_binding_mismatch" });
  }
  return Object.freeze({ valid: true });
}

/** Checks the identity returned by a ranged read without comparing its partial length to the full artifact. */
export function verifyStoredArtifactRead(
  release: Readonly<{
    releaseId: string;
    version: string;
    artifact: ReleaseArtifactIdentity;
  }>,
  stored: StoredArtifactRead,
  expectedRange: Readonly<{ start: number; end: number }> | undefined,
): ArtifactIntegrityDecision {
  const artifact = release.artifact;
  if (
    stored.objectKey !== artifact.objectKey ||
    stored.objectVersionId !== artifact.objectVersionId
  ) {
    return Object.freeze({ valid: false, reason: "address_mismatch" });
  }
  if (stored.contentType !== artifact.contentType) {
    return Object.freeze({ valid: false, reason: "content_type_mismatch" });
  }
  if (
    stored.contentDisposition !==
    expectedArtifactContentDisposition(artifact.fileName)
  ) {
    return Object.freeze({
      valid: false,
      reason: "content_disposition_mismatch",
    });
  }
  if (stored.sha256 !== artifact.sha256) {
    return Object.freeze({
      valid: false,
      reason:
        stored.sha256 === undefined
          ? "sha256_metadata_missing"
          : "sha256_mismatch",
    });
  }
  if (
    expectedRange === undefined &&
    stored.checksumSha256Base64 === undefined
  ) {
    return Object.freeze({ valid: false, reason: "checksum_missing" });
  }
  if (
    stored.checksumSha256Base64 !== undefined &&
    stored.checksumSha256Base64 !== sha256HexToBase64(artifact.sha256)
  ) {
    return Object.freeze({ valid: false, reason: "checksum_mismatch" });
  }
  if (
    stored.releaseId !== release.releaseId ||
    stored.releaseVersion !== release.version
  ) {
    return Object.freeze({ valid: false, reason: "release_binding_mismatch" });
  }
  if (
    (expectedRange === undefined && stored.range !== undefined) ||
    (expectedRange !== undefined &&
      (stored.range?.start !== expectedRange.start ||
        stored.range.end !== expectedRange.end))
  ) {
    return Object.freeze({ valid: false, reason: "range_mismatch" });
  }
  const expectedLength =
    expectedRange === undefined
      ? artifact.sizeBytes
      : expectedRange.end - expectedRange.start + 1;
  if (stored.sizeBytes !== expectedLength) {
    return Object.freeze({ valid: false, reason: "size_mismatch" });
  }
  return Object.freeze({ valid: true });
}
