import "server-only";

import { Buffer } from "node:buffer";
import { Readable } from "node:stream";

import {
  GetObjectCommand,
  HeadObjectCommand,
  PutObjectCommand,
  S3Client,
  S3ServiceException,
  type GetObjectCommandOutput,
  type PutObjectCommandInput,
} from "@aws-sdk/client-s3";
import { getSignedUrl } from "@aws-sdk/s3-request-presigner";

import {
  buildImmutableArtifactKey,
  MAX_RELEASE_ARTIFACT_SIZE_BYTES,
  type ReleaseArtifactIdentity,
} from "../domain/release-manifest";
import {
  expectedArtifactContentDisposition,
  isApprovedArtifactContentType,
  type ArtifactByteRange,
  type ImmutableArtifactUpload,
  type InternalSignedArtifactUrl,
  type ReleaseArtifactAccess,
  type ReleaseArtifactStoreFailure,
  type S3ReleaseArtifactStoreConfig,
  type StoredArtifactAddress,
  type StoredArtifactMetadata,
  type StoredArtifactRead,
} from "./release-artifact-access";

const MAX_INTERNAL_SIGNED_URL_TTL_SECONDS = 10 * 60;
const SHA256_METADATA = /^[a-f0-9]{64}$/u;
const S3_METADATA_KEYS = Object.freeze({
  releaseId: "release-id",
  releaseVersion: "release-version",
  sha256: "artifact-sha256",
  contentType: "artifact-content-type",
  sizeBytes: "artifact-size-bytes",
} as const);
const CONTENT_TYPE_EXTENSION = Object.freeze({
  "application/zip": ".zip",
  "application/x-apple-diskimage": ".dmg",
  "application/vnd.apple.installer+xml": ".pkg",
} as const);

class S3ReleaseArtifactStoreError
  extends Error
  implements ReleaseArtifactStoreFailure
{
  override readonly name = "S3ReleaseArtifactStoreError";

  constructor(
    readonly kind: ReleaseArtifactStoreFailure["kind"],
    options: Readonly<{ cause?: unknown }> = {},
  ) {
    super("Release artifact operation failed", options);
  }
}

function sha256HexToBase64(value: string): string {
  return Buffer.from(value, "hex").toString("base64");
}

async function* streamUploadChunks(
  body: ReadableStream<Uint8Array>,
): AsyncGenerator<Uint8Array, void> {
  const reader = body.getReader();
  try {
    for (;;) {
      // oxlint-disable-next-line no-await-in-loop -- Web stream chunks are sequential.
      const result = await reader.read();
      if (result.done) return;
      yield result.value;
    }
  } finally {
    reader.releaseLock();
  }
}

function toS3UploadBody(
  body: ImmutableArtifactUpload["body"],
): NonNullable<PutObjectCommandInput["Body"]> {
  return body instanceof Uint8Array
    ? body
    : Readable.from(streamUploadChunks(body));
}

function hasControlCharacters(value: string): boolean {
  for (let index = 0; index < value.length; index += 1) {
    const codeUnit = value.charCodeAt(index);
    if (codeUnit <= 0x1f || codeUnit === 0x7f) return true;
  }
  return false;
}

function validateConfig(config: S3ReleaseArtifactStoreConfig): void {
  if (!/^[A-Za-z0-9][A-Za-z0-9.-]{1,61}[A-Za-z0-9]$/u.test(config.bucket))
    throw new Error("Invalid artifact bucket name");
  if (
    config.region.length < 1 ||
    config.region.length > 64 ||
    hasControlCharacters(config.region)
  )
    throw new Error("Invalid artifact region");
  if (
    config.expectedBucketOwner !== undefined &&
    !/^\d{12}$/u.test(config.expectedBucketOwner)
  )
    throw new Error("Invalid expected bucket owner");
  if (config.serverSideEncryption === "aws:kms" && !config.kmsKeyId)
    throw new Error("KMS encryption requires a key ID");
  if (
    config.kmsKeyId !== undefined &&
    (config.serverSideEncryption !== "aws:kms" ||
      config.kmsKeyId.length > 2048 ||
      hasControlCharacters(config.kmsKeyId))
  ) {
    throw new Error("Invalid KMS key configuration");
  }
  if (config.endpoint === undefined) return;

  const endpoint = new URL(config.endpoint);
  const isLoopback =
    endpoint.hostname === "127.0.0.1" ||
    endpoint.hostname === "[::1]" ||
    endpoint.hostname === "localhost";
  const protocolAllowed =
    endpoint.protocol === "https:" ||
    (config.allowInsecureLoopbackEndpoint === true &&
      isLoopback &&
      endpoint.protocol === "http:");
  if (
    !protocolAllowed ||
    endpoint.username !== "" ||
    endpoint.password !== "" ||
    endpoint.search !== "" ||
    endpoint.hash !== ""
  ) {
    throw new Error(
      "Artifact endpoint must be credential-free HTTPS (or an explicitly enabled loopback fake)",
    );
  }
}

function validateAddress(address: StoredArtifactAddress): void {
  if (
    address.objectKey.length < 1 ||
    address.objectKey.length > 1024 ||
    !address.objectKey.startsWith("releases/stable/") ||
    address.objectKey.includes("\\") ||
    address.objectKey.split("/").includes("..") ||
    hasControlCharacters(address.objectKey) ||
    address.objectVersionId.length < 1 ||
    address.objectVersionId.length > 1024 ||
    hasControlCharacters(address.objectVersionId)
  ) {
    throw new Error("Invalid release artifact address");
  }
}

function validateUploadIdentity(
  identity: ImmutableArtifactUpload["identity"],
): void {
  const expectedKey = buildImmutableArtifactKey(
    "stable",
    identity.metadata.version,
    identity.sha256,
    identity.fileName,
  );
  if (
    identity.objectKey !== expectedKey ||
    !/^[a-f0-9]{64}$/u.test(identity.sha256) ||
    !/^[A-Za-z0-9][A-Za-z0-9._-]{0,159}$/u.test(identity.fileName) ||
    !isApprovedArtifactContentType(identity.contentType) ||
    !identity.fileName.endsWith(CONTENT_TYPE_EXTENSION[identity.contentType]) ||
    identity.architectures.length < 1 ||
    identity.architectures.length > 2 ||
    !identity.architectures.every(
      (architecture) => architecture === "arm64" || architecture === "x86_64",
    ) ||
    new Set(identity.architectures).size !== identity.architectures.length ||
    !Number.isSafeInteger(identity.sizeBytes) ||
    identity.sizeBytes < 1 ||
    identity.sizeBytes > MAX_RELEASE_ARTIFACT_SIZE_BYTES ||
    identity.metadata.releaseId.length < 1 ||
    identity.metadata.releaseId.length > 200 ||
    hasControlCharacters(identity.metadata.releaseId) ||
    identity.metadata.version.length < 1 ||
    identity.metadata.version.length > 200 ||
    hasControlCharacters(identity.metadata.version) ||
    identity.metadata.sha256 !== identity.sha256 ||
    identity.metadata.contentType !== identity.contentType ||
    identity.metadata.sizeBytes !== String(identity.sizeBytes)
  ) {
    throw new Error("Invalid immutable artifact identity");
  }
}

function rangeHeader(range: ArtifactByteRange | undefined): string | undefined {
  if (range === undefined) return undefined;
  if (
    !Number.isSafeInteger(range.start) ||
    !Number.isSafeInteger(range.end) ||
    range.start < 0 ||
    range.end < range.start
  ) {
    throw new Error("Invalid artifact byte range");
  }
  return `bytes=${range.start}-${range.end}`;
}

function validateReturnedRange(
  output: GetObjectCommandOutput,
  requested: ArtifactByteRange | undefined,
): number {
  const declaredSize = Number(
    output.Metadata?.[S3_METADATA_KEYS.sizeBytes] ?? Number.NaN,
  );
  if (!Number.isSafeInteger(declaredSize) || declaredSize < 1) {
    throw new S3ReleaseArtifactStoreError("invalid_response");
  }
  if (requested === undefined) {
    if (
      output.ContentRange !== undefined ||
      output.ContentLength !== declaredSize
    )
      throw new S3ReleaseArtifactStoreError("invalid_response");
    return declaredSize;
  }
  const match = /^bytes (\d+)-(\d+)\/(\d+)$/u.exec(output.ContentRange ?? "");
  const start = Number(match?.[1]);
  const end = Number(match?.[2]);
  const total = Number(match?.[3]);
  if (
    match === null ||
    !Number.isSafeInteger(start) ||
    !Number.isSafeInteger(end) ||
    !Number.isSafeInteger(total) ||
    start !== requested.start ||
    end !== requested.end ||
    total !== declaredSize ||
    output.ContentLength !== end - start + 1
  ) {
    throw new S3ReleaseArtifactStoreError("invalid_response");
  }
  return total;
}

function validateDeclaredMetadata(
  output: Readonly<{
    ContentType?: string | undefined;
    Metadata?: Record<string, string> | undefined;
  }>,
  totalSizeBytes: number,
): void {
  const metadata = output.Metadata ?? {};
  if (
    !Number.isSafeInteger(totalSizeBytes) ||
    totalSizeBytes < 1 ||
    metadata[S3_METADATA_KEYS.sizeBytes] !== String(totalSizeBytes) ||
    metadata[S3_METADATA_KEYS.contentType] !== output.ContentType ||
    !SHA256_METADATA.test(metadata[S3_METADATA_KEYS.sha256] ?? "") ||
    (metadata[S3_METADATA_KEYS.releaseId]?.length ?? 0) < 1 ||
    (metadata[S3_METADATA_KEYS.releaseVersion]?.length ?? 0) < 1
  ) {
    throw new S3ReleaseArtifactStoreError("invalid_response");
  }
}

function normalizeMetadata(
  address: StoredArtifactAddress,
  output: Readonly<{
    VersionId?: string | undefined;
    ContentLength?: number | undefined;
    ContentType?: string | undefined;
    ContentDisposition?: string | undefined;
    Metadata?: Record<string, string> | undefined;
    ChecksumSHA256?: string | undefined;
    ETag?: string | undefined;
    LastModified?: Date | undefined;
  }>,
): StoredArtifactMetadata {
  if (
    output.VersionId !== address.objectVersionId ||
    output.ContentLength === undefined ||
    !Number.isSafeInteger(output.ContentLength) ||
    output.ContentLength < 0 ||
    output.ContentType === undefined
  ) {
    throw new S3ReleaseArtifactStoreError("invalid_response");
  }
  const metadata = output.Metadata ?? {};
  return Object.freeze({
    ...address,
    sizeBytes: output.ContentLength,
    contentType: output.ContentType,
    ...(output.ContentDisposition === undefined
      ? {}
      : { contentDisposition: output.ContentDisposition }),
    ...(metadata[S3_METADATA_KEYS.sha256] === undefined
      ? {}
      : { sha256: metadata[S3_METADATA_KEYS.sha256] }),
    ...(output.ChecksumSHA256 === undefined
      ? {}
      : { checksumSha256Base64: output.ChecksumSHA256 }),
    ...(output.ETag === undefined ? {} : { etag: output.ETag }),
    ...(metadata[S3_METADATA_KEYS.releaseId] === undefined
      ? {}
      : { releaseId: metadata[S3_METADATA_KEYS.releaseId] }),
    ...(metadata[S3_METADATA_KEYS.releaseVersion] === undefined
      ? {}
      : { releaseVersion: metadata[S3_METADATA_KEYS.releaseVersion] }),
    ...(output.LastModified === undefined
      ? {}
      : { lastModified: output.LastModified }),
  });
}

function mapS3Failure(error: unknown): S3ReleaseArtifactStoreError {
  if (error instanceof S3ReleaseArtifactStoreError) return error;
  if (error instanceof S3ServiceException) {
    if (error.$metadata.httpStatusCode === 404 || error.name === "NoSuchKey")
      return new S3ReleaseArtifactStoreError("not_found", { cause: error });
    if (
      error.$metadata.httpStatusCode === 409 ||
      error.$metadata.httpStatusCode === 412
    )
      return new S3ReleaseArtifactStoreError("precondition_failed", {
        cause: error,
      });
  }
  return new S3ReleaseArtifactStoreError("unavailable", { cause: error });
}

/**
 * Production S3-compatible adapter. Credentials are intentionally absent from
 * configuration and are resolved by the SDK's server-side provider chain
 * (ASVS 13.3.1). Signed URLs are bearer credentials and remain internal to the
 * server distribution boundary (ASVS 14.2.1).
 */
export class S3ReleaseArtifactStore implements ReleaseArtifactAccess {
  readonly #client: S3Client;

  constructor(
    readonly config: S3ReleaseArtifactStoreConfig,
    client?: S3Client,
    readonly now: () => Date = () => new Date(),
  ) {
    validateConfig(config);
    this.#client =
      client ??
      new S3Client({
        region: config.region,
        ...(config.endpoint === undefined ? {} : { endpoint: config.endpoint }),
        ...(config.forcePathStyle === undefined
          ? {}
          : { forcePathStyle: config.forcePathStyle }),
      });
  }

  async head(address: StoredArtifactAddress): Promise<StoredArtifactMetadata> {
    validateAddress(address);
    try {
      const output = await this.#client.send(
        new HeadObjectCommand({
          Bucket: this.config.bucket,
          Key: address.objectKey,
          VersionId: address.objectVersionId,
          ChecksumMode: "ENABLED",
          ...(this.config.expectedBucketOwner === undefined
            ? {}
            : { ExpectedBucketOwner: this.config.expectedBucketOwner }),
        }),
      );
      validateDeclaredMetadata(output, output.ContentLength ?? Number.NaN);
      return normalizeMetadata(address, output);
    } catch (error) {
      throw mapS3Failure(error);
    }
  }

  async read(
    address: StoredArtifactAddress,
    range?: ArtifactByteRange,
  ): Promise<StoredArtifactRead> {
    validateAddress(address);
    try {
      const output = await this.#client.send(
        new GetObjectCommand({
          Bucket: this.config.bucket,
          Key: address.objectKey,
          VersionId: address.objectVersionId,
          ChecksumMode: "ENABLED",
          Range: rangeHeader(range),
          ...(this.config.expectedBucketOwner === undefined
            ? {}
            : { ExpectedBucketOwner: this.config.expectedBucketOwner }),
        }),
      );
      if (output.Body === undefined)
        throw new S3ReleaseArtifactStoreError("invalid_response");
      const totalSizeBytes = validateReturnedRange(output, range);
      validateDeclaredMetadata(output, totalSizeBytes);
      const metadata = normalizeMetadata(address, output);
      return Object.freeze({
        ...metadata,
        body: output.Body.transformToWebStream(),
        ...(range === undefined ? {} : { range }),
      });
    } catch (error) {
      throw mapS3Failure(error);
    }
  }

  async putImmutable(
    upload: ImmutableArtifactUpload,
  ): Promise<StoredArtifactMetadata> {
    const identity = upload.identity;
    validateUploadIdentity(identity);
    if (
      upload.retentionUntil !== undefined &&
      (!Number.isFinite(upload.retentionUntil.getTime()) ||
        upload.retentionUntil.getTime() <= this.now().getTime())
    ) {
      throw new Error("Invalid artifact retention time");
    }
    try {
      const input: PutObjectCommandInput = {
        Bucket: this.config.bucket,
        Key: identity.objectKey,
        Body: toS3UploadBody(upload.body),
        ContentLength: identity.sizeBytes,
        ContentType: identity.contentType,
        ContentDisposition: expectedArtifactContentDisposition(
          identity.fileName,
        ),
        CacheControl: "private, no-store, max-age=0, must-revalidate",
        ChecksumSHA256: sha256HexToBase64(identity.sha256),
        IfNoneMatch: "*",
        Metadata: {
          [S3_METADATA_KEYS.releaseId]: identity.metadata.releaseId,
          [S3_METADATA_KEYS.releaseVersion]: identity.metadata.version,
          [S3_METADATA_KEYS.sha256]: identity.sha256,
          [S3_METADATA_KEYS.contentType]: identity.contentType,
          [S3_METADATA_KEYS.sizeBytes]: String(identity.sizeBytes),
        },
        ...(this.config.serverSideEncryption === undefined
          ? {}
          : { ServerSideEncryption: this.config.serverSideEncryption }),
        ...(this.config.kmsKeyId === undefined
          ? {}
          : { SSEKMSKeyId: this.config.kmsKeyId }),
        ...(this.config.expectedBucketOwner === undefined
          ? {}
          : { ExpectedBucketOwner: this.config.expectedBucketOwner }),
        ...(upload.retentionUntil === undefined
          ? {}
          : {
              ObjectLockMode: "GOVERNANCE",
              ObjectLockRetainUntilDate: upload.retentionUntil,
            }),
      };
      const output = await this.#client.send(new PutObjectCommand(input));
      if (output.VersionId === undefined || output.VersionId.length === 0) {
        throw new S3ReleaseArtifactStoreError("invalid_response");
      }
      const stored = await this.head({
        objectKey: identity.objectKey,
        objectVersionId: output.VersionId,
      });
      if (
        stored.sizeBytes !== identity.sizeBytes ||
        stored.contentType !== identity.contentType ||
        stored.sha256 !== identity.sha256 ||
        stored.checksumSha256Base64 !== sha256HexToBase64(identity.sha256) ||
        stored.releaseId !== identity.metadata.releaseId ||
        stored.releaseVersion !== identity.metadata.version
      ) {
        throw new S3ReleaseArtifactStoreError("invalid_response");
      }
      return stored;
    } catch (error) {
      throw mapS3Failure(error);
    }
  }

  async createInternalSignedGetUrl(
    identity: ReleaseArtifactIdentity,
    options: Readonly<{ expiresInSeconds: number }>,
  ): Promise<InternalSignedArtifactUrl> {
    validateAddress(identity);
    if (
      !Number.isSafeInteger(options.expiresInSeconds) ||
      options.expiresInSeconds < 1 ||
      options.expiresInSeconds > MAX_INTERNAL_SIGNED_URL_TTL_SECONDS
    ) {
      throw new Error("Signed artifact URL lifetime is outside policy");
    }
    try {
      const command = new GetObjectCommand({
        Bucket: this.config.bucket,
        Key: identity.objectKey,
        VersionId: identity.objectVersionId,
        ResponseContentType: identity.contentType,
        ResponseContentDisposition: expectedArtifactContentDisposition(
          identity.fileName,
        ),
        ResponseCacheControl: "private, no-store, max-age=0, must-revalidate",
        ...(this.config.expectedBucketOwner === undefined
          ? {}
          : { ExpectedBucketOwner: this.config.expectedBucketOwner }),
      });
      const url = await getSignedUrl(this.#client, command, {
        expiresIn: options.expiresInSeconds,
      });
      const parsed = new URL(url);
      if (
        parsed.protocol !== "https:" &&
        !(
          this.config.allowInsecureLoopbackEndpoint === true &&
          ["127.0.0.1", "[::1]", "localhost"].includes(parsed.hostname)
        )
      ) {
        throw new S3ReleaseArtifactStoreError("invalid_response");
      }
      return Object.freeze({
        url,
        expiresAt: new Date(
          this.now().getTime() + options.expiresInSeconds * 1_000,
        ),
      });
    } catch (error) {
      throw mapS3Failure(error);
    }
  }
}
