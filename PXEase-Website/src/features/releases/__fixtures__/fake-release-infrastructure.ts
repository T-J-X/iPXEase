import { createHash } from "node:crypto";

import type {
  DownloadGrantRecord,
  ReserveDownloadGrantAccessInput,
  ReserveDownloadGrantAccessResult,
  RevocableDownloadGrantRepository,
} from "../authorization/download-grants";
import type { ReleaseArtifactIdentity } from "../domain/release-manifest";
import {
  expectedArtifactContentDisposition,
  type ArtifactByteRange,
  type ImmutableArtifactUpload,
  type InternalSignedArtifactUrl,
  type ReleaseArtifactAccess,
  type StoredArtifactAddress,
  type StoredArtifactMetadata,
  type StoredArtifactRead,
} from "../storage/release-artifact-access";

// integration-seam: W05 canonical ArtifactStore/DB adapters replace these test-only fakes at C1.

interface FakeStoredObject {
  readonly identity: ReleaseArtifactIdentity;
  readonly bytes: Uint8Array;
  readonly lastModified: Date;
}

function addressKey(address: StoredArtifactAddress): string {
  return `${address.objectKey}\u0000${address.objectVersionId}`;
}

function checksumBase64(bytes: Uint8Array): string {
  return createHash("sha256").update(bytes).digest("base64");
}

function metadataFor(
  stored: FakeStoredObject,
  sizeBytes = stored.bytes.byteLength,
): StoredArtifactMetadata {
  return Object.freeze({
    objectKey: stored.identity.objectKey,
    objectVersionId: stored.identity.objectVersionId,
    sizeBytes,
    contentType: stored.identity.contentType,
    contentDisposition: expectedArtifactContentDisposition(
      stored.identity.fileName,
    ),
    sha256: stored.identity.sha256,
    checksumSha256Base64: checksumBase64(stored.bytes),
    etag: `"test-${stored.identity.sha256}"`,
    releaseId: stored.identity.metadata.releaseId,
    releaseVersion: stored.identity.metadata.version,
    lastModified: stored.lastModified,
  });
}

async function bytesFromBody(
  body: ImmutableArtifactUpload["body"],
): Promise<Uint8Array> {
  if (body instanceof Uint8Array) return body;
  const reader = body.getReader();
  const chunks: Uint8Array[] = [];
  let length = 0;
  for (;;) {
    // oxlint-disable-next-line no-await-in-loop -- Stream chunks are sequential.
    const result = await reader.read();
    if (result.done) break;
    chunks.push(result.value);
    length += result.value.byteLength;
  }
  const bytes = new Uint8Array(length);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return bytes;
}

export class FakeReleaseArtifactAccess implements ReleaseArtifactAccess {
  readonly #objects = new Map<string, FakeStoredObject>();
  #version = 0;

  constructor(
    readonly now: () => Date = () => new Date("2026-08-29T10:00:00.000Z"),
  ) {}

  seed(identity: ReleaseArtifactIdentity, bytes: Uint8Array): void {
    this.#objects.set(
      addressKey(identity),
      Object.freeze({
        identity,
        bytes: bytes.slice(),
        lastModified: this.now(),
      }),
    );
  }

  substitute(
    address: StoredArtifactAddress,
    replacement: FakeStoredObject,
  ): void {
    this.#objects.set(addressKey(address), replacement);
  }

  async head(address: StoredArtifactAddress): Promise<StoredArtifactMetadata> {
    const stored = this.#objects.get(addressKey(address));
    if (stored === undefined) throw new Error("test object unavailable");
    return metadataFor(stored);
  }

  async read(
    address: StoredArtifactAddress,
    range?: ArtifactByteRange,
  ): Promise<StoredArtifactRead> {
    const stored = this.#objects.get(addressKey(address));
    if (stored === undefined) throw new Error("test object unavailable");
    const start = range?.start ?? 0;
    const end = range?.end ?? stored.bytes.byteLength - 1;
    if (start < 0 || end < start || end >= stored.bytes.byteLength)
      throw new Error("test range unavailable");
    const bytes = stored.bytes.slice(start, end + 1);
    return Object.freeze({
      ...metadataFor(stored, bytes.byteLength),
      body: new ReadableStream<Uint8Array>({
        start(controller) {
          controller.enqueue(bytes);
          controller.close();
        },
      }),
      ...(range === undefined ? {} : { range: Object.freeze({ ...range }) }),
    });
  }

  async putImmutable(
    upload: ImmutableArtifactUpload,
  ): Promise<StoredArtifactMetadata> {
    const bytes = await bytesFromBody(upload.body);
    if (bytes.byteLength !== upload.identity.sizeBytes)
      throw new Error("test upload size mismatch");
    if (
      createHash("sha256").update(bytes).digest("hex") !==
      upload.identity.sha256
    ) {
      throw new Error("test upload checksum mismatch");
    }
    const existingKey = [...this.#objects.values()].some(
      (stored) => stored.identity.objectKey === upload.identity.objectKey,
    );
    if (existingKey) throw new Error("test immutable key conflict");
    this.#version += 1;
    const identity: ReleaseArtifactIdentity = Object.freeze({
      ...upload.identity,
      objectVersionId: `test-version-${this.#version}`,
    });
    this.seed(identity, bytes);
    return this.head(identity);
  }

  async createInternalSignedGetUrl(
    identity: ReleaseArtifactIdentity,
    options: Readonly<{ expiresInSeconds: number }>,
  ): Promise<InternalSignedArtifactUrl> {
    if (
      !Number.isSafeInteger(options.expiresInSeconds) ||
      options.expiresInSeconds < 1 ||
      options.expiresInSeconds > 600
    ) {
      throw new Error("test signed URL lifetime is outside policy");
    }
    await this.head(identity);
    const scope = createHash("sha256")
      .update(`${identity.objectKey}\u0000${identity.objectVersionId}`, "utf8")
      .digest("base64url");
    return Object.freeze({
      url: `https://objects.ipxease.test/internal/${encodeURIComponent(identity.fileName)}?scope=${scope}`,
      expiresAt: new Date(
        this.now().getTime() + options.expiresInSeconds * 1_000,
      ),
    });
  }
}

export class FakeDownloadGrantRepository implements RevocableDownloadGrantRepository {
  readonly #records = new Map<string, DownloadGrantRecord>();

  async create(record: DownloadGrantRecord): Promise<"created" | "conflict"> {
    if (this.#records.has(record.tokenDigest)) return "conflict";
    this.#records.set(record.tokenDigest, Object.freeze({ ...record }));
    return "created";
  }

  async findByTokenDigest(
    tokenDigest: string,
  ): Promise<DownloadGrantRecord | null> {
    return this.#records.get(tokenDigest) ?? null;
  }

  async reserveAccess(
    input: ReserveDownloadGrantAccessInput,
  ): Promise<ReserveDownloadGrantAccessResult> {
    const record = this.#records.get(input.tokenDigest);
    if (record === undefined)
      return Object.freeze({ outcome: "unavailable", reason: "not_found" });
    if (record.revokedAt !== undefined)
      return Object.freeze({ outcome: "unavailable", reason: "revoked" });
    if (
      !Number.isFinite(Date.parse(input.accessedAt)) ||
      Date.parse(record.expiresAt) <= Date.parse(input.accessedAt)
    ) {
      return Object.freeze({ outcome: "unavailable", reason: "expired" });
    }
    if (
      input.requestedBytes < 0n ||
      (input.method === "HEAD" && input.requestedBytes !== 0n)
    ) {
      throw new Error("test grant reservation is invalid");
    }
    if (record.requestCount >= record.maxRequests) {
      return Object.freeze({
        outcome: "unavailable",
        reason: "request_budget_exhausted",
      });
    }
    if (record.bytesServed + input.requestedBytes > record.maxBytes) {
      return Object.freeze({
        outcome: "unavailable",
        reason: "byte_budget_exhausted",
      });
    }
    const reserved = Object.freeze({
      ...record,
      requestCount: record.requestCount + 1,
      bytesServed: record.bytesServed + input.requestedBytes,
    });
    this.#records.set(input.tokenDigest, reserved);
    return Object.freeze({ outcome: "reserved", grant: reserved });
  }

  async revokeActiveForRelease(
    releaseId: string,
    revokedAt: string,
  ): Promise<number> {
    let count = 0;
    for (const [digest, record] of this.#records) {
      if (record.releaseId === releaseId && record.revokedAt === undefined) {
        this.#records.set(digest, Object.freeze({ ...record, revokedAt }));
        count += 1;
      }
    }
    return count;
  }
}

export function fakeStoredObject(
  identity: ReleaseArtifactIdentity,
  bytes: Uint8Array,
  overrides: Partial<FakeStoredObject> = {},
): FakeStoredObject {
  return Object.freeze({
    identity,
    bytes: bytes.slice(),
    lastModified: new Date("2026-08-29T10:00:00.000Z"),
    ...overrides,
  });
}

export function checksumOf(bytes: Uint8Array): string {
  return checksumBase64(bytes);
}
