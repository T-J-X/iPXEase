import type {
  ArtifactContentType,
  ReleaseArtifactIdentity,
  Sha256Hex,
} from "../domain/release-manifest";

export interface StoredArtifactAddress {
  readonly objectKey: string;
  readonly objectVersionId: string;
}

export interface StoredArtifactMetadata extends StoredArtifactAddress {
  readonly sizeBytes: number;
  readonly contentType: string;
  readonly contentDisposition?: string;
  readonly sha256?: Sha256Hex;
  readonly checksumSha256Base64?: string;
  readonly etag?: string;
  readonly releaseId?: string;
  readonly releaseVersion?: string;
  readonly lastModified?: Date;
}

export interface ArtifactByteRange {
  readonly start: number;
  readonly end: number;
}

export interface StoredArtifactRead extends StoredArtifactMetadata {
  readonly body: ReadableStream<Uint8Array>;
  readonly range?: ArtifactByteRange;
}

export interface ImmutableArtifactUpload {
  readonly identity: Omit<ReleaseArtifactIdentity, "objectVersionId">;
  readonly body: Uint8Array | ReadableStream<Uint8Array>;
  readonly retentionUntil?: Date;
}

export interface InternalSignedArtifactUrl {
  /** Bearer credential. It must remain server-only and must never be logged. */
  readonly url: string;
  readonly expiresAt: Date;
}

/**
 * W18's narrow release access view. The W05 `ArtifactStore` integration maps
 * this view to the canonical gateway once that producer baseline is available.
 */
export interface ReleaseArtifactAccess {
  head(address: StoredArtifactAddress): Promise<StoredArtifactMetadata>;
  read(
    address: StoredArtifactAddress,
    range?: ArtifactByteRange,
  ): Promise<StoredArtifactRead>;
  putImmutable(
    upload: ImmutableArtifactUpload,
  ): Promise<StoredArtifactMetadata>;
  createInternalSignedGetUrl(
    identity: ReleaseArtifactIdentity,
    options: Readonly<{ expiresInSeconds: number }>,
  ): Promise<InternalSignedArtifactUrl>;
}

export interface S3ReleaseArtifactStoreConfig {
  readonly bucket: string;
  readonly region: string;
  readonly endpoint?: string;
  readonly expectedBucketOwner?: string;
  readonly forcePathStyle?: boolean;
  /** Test/staging-only escape hatch for a loopback S3-compatible fake. */
  readonly allowInsecureLoopbackEndpoint?: boolean;
  readonly serverSideEncryption?: "AES256" | "aws:kms";
  readonly kmsKeyId?: string;
}

export interface ReleaseArtifactStoreFailure extends Error {
  readonly kind:
    "not_found" | "precondition_failed" | "unavailable" | "invalid_response";
}

export function expectedArtifactContentDisposition(fileName: string): string {
  return `attachment; filename="${fileName}"; filename*=UTF-8''${encodeURIComponent(fileName)}`;
}

export function isApprovedArtifactContentType(
  value: string,
): value is ArtifactContentType {
  return (
    value === "application/zip" ||
    value === "application/x-apple-diskimage" ||
    value === "application/vnd.apple.installer+xml"
  );
}
