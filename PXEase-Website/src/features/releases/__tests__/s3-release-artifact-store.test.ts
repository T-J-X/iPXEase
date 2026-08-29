/* oxlint-disable typescript/no-unsafe-type-assertion -- AWS SDK test doubles intentionally narrow command bodies and malformed identities. */
// cspell:words presigner SSEKMS

import { Buffer } from "node:buffer";
import { Readable } from "node:stream";

import {
  GetObjectCommand,
  HeadObjectCommand,
  PutObjectCommand,
  S3ServiceException,
  type S3Client,
} from "@aws-sdk/client-s3";
import { getSignedUrl } from "@aws-sdk/s3-request-presigner";
import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));
vi.mock("@aws-sdk/s3-request-presigner", () => ({
  getSignedUrl: vi.fn<(client: unknown, command: unknown) => Promise<string>>(),
}));

import {
  createAvailableReleaseFixture,
  TEST_ARTIFACT_BYTES,
} from "../__fixtures__/release-fixtures";
import { expectedArtifactContentDisposition } from "../storage/release-artifact-access";
import { S3ReleaseArtifactStore } from "../storage/s3-release-artifact-store";

const NOW = new Date("2026-08-29T11:00:00.000Z");
type MockS3Send = (command: unknown) => Promise<unknown>;

function storedOutput(
  versionId: string,
  options: Readonly<{ contentLength?: number; totalSize?: number }> = {},
) {
  const artifact = createAvailableReleaseFixture().artifact;
  const totalSize = options.totalSize ?? artifact.sizeBytes;
  return {
    VersionId: versionId,
    ContentLength: options.contentLength ?? totalSize,
    ContentType: artifact.contentType,
    ContentDisposition: expectedArtifactContentDisposition(artifact.fileName),
    ChecksumSHA256: Buffer.from(artifact.sha256, "hex").toString("base64"),
    ETag: '"synthetic-etag"',
    LastModified: NOW,
    Metadata: {
      "release-id": artifact.metadata.releaseId,
      "release-version": artifact.metadata.version,
      "artifact-sha256": artifact.sha256,
      "artifact-content-type": artifact.contentType,
      "artifact-size-bytes": String(totalSize),
    },
  };
}

function fakeClient(send: MockS3Send): S3Client {
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- The SDK client is narrowed to its injected send boundary in tests.
  return { send } as unknown as S3Client;
}

function config() {
  return Object.freeze({
    bucket: "ipxease-release-test",
    region: "eu-west-2",
    expectedBucketOwner: "123456789012",
  });
}

function objectBody(bytes: Uint8Array) {
  return {
    transformToWebStream: () =>
      new ReadableStream<Uint8Array>({
        start(controller) {
          controller.enqueue(bytes);
          controller.close();
        },
      }),
  };
}

describe("S3-compatible immutable artifact adapter", () => {
  it("rejects credential-bearing, query-bearing and insecure remote endpoints", () => {
    expect(
      () =>
        new S3ReleaseArtifactStore({
          ...config(),
          endpoint: "https://user:secret@objects.invalid",
        }),
    ).toThrow(/credential-free HTTPS/u);
    expect(
      () =>
        new S3ReleaseArtifactStore({
          ...config(),
          endpoint: "https://objects.invalid?token=synthetic",
        }),
    ).toThrow(/credential-free HTTPS/u);
    expect(
      () =>
        new S3ReleaseArtifactStore({
          ...config(),
          endpoint: "http://objects.invalid",
        }),
    ).toThrow(/credential-free HTTPS/u);
  });

  it.each([
    [{ ...config(), bucket: "x" }, /bucket/u],
    [{ ...config(), region: "" }, /region/u],
    [{ ...config(), region: "eu\u0000west" }, /region/u],
    [{ ...config(), expectedBucketOwner: "123" }, /owner/u],
    [{ ...config(), serverSideEncryption: "aws:kms" as const }, /key ID/u],
    [{ ...config(), kmsKeyId: "kms-without-mode" }, /KMS key/u],
    [
      { ...config(), serverSideEncryption: "AES256" as const, kmsKeyId: "kms-wrong-mode" },
      /KMS key/u,
    ],
    [
      { ...config(), serverSideEncryption: "aws:kms" as const, kmsKeyId: "x".repeat(2_049) },
      /KMS key/u,
    ],
  ] as const)("rejects invalid S3 configuration %#", (candidate, message) => {
    expect(() => new S3ReleaseArtifactStore(candidate)).toThrow(message);
  });

  it("allows exact HTTPS and explicitly enabled loopback fake endpoints", () => {
    expect(
      () =>
        new S3ReleaseArtifactStore({
          ...config(),
          endpoint: "https://objects.ipxease.test/storage",
          forcePathStyle: true,
        }),
    ).not.toThrow();
    expect(
      () =>
        new S3ReleaseArtifactStore({
          ...config(),
          endpoint: "http://127.0.0.1:9000",
          allowInsecureLoopbackEndpoint: true,
        }),
    ).not.toThrow();
  });

  it("heads the exact object version with checksum mode and owner scope", async () => {
    const release = createAvailableReleaseFixture();
    const send = vi
      .fn<MockS3Send>()
      .mockResolvedValue(storedOutput(release.artifact.objectVersionId));
    const store = new S3ReleaseArtifactStore(config(), fakeClient(send), () => NOW);
    await expect(store.head(release.artifact)).resolves.toEqual(
      expect.objectContaining({
        objectKey: release.artifact.objectKey,
        objectVersionId: release.artifact.objectVersionId,
        sha256: release.artifact.sha256,
        sizeBytes: release.artifact.sizeBytes,
      }),
    );
    expect(send).toHaveBeenCalledOnce();
    const command = send.mock.calls[0]?.[0];
    expect(command).toBeInstanceOf(HeadObjectCommand);
    if (!(command instanceof HeadObjectCommand))
      throw new Error("Synthetic S3 HEAD command was not captured");
    expect(command.input).toEqual(
      expect.objectContaining({
        Key: release.artifact.objectKey,
        VersionId: release.artifact.objectVersionId,
        ChecksumMode: "ENABLED",
        ExpectedBucketOwner: "123456789012",
      }),
    );
  });

  it.each([
    { objectKey: "", objectVersionId: "version" },
    { objectKey: "private/release.dmg", objectVersionId: "version" },
    { objectKey: "releases/stable/../release.dmg", objectVersionId: "version" },
    { objectKey: "releases/stable/release\\name.dmg", objectVersionId: "version" },
    { objectKey: "releases/stable/release.dmg", objectVersionId: "" },
    { objectKey: "releases/stable/release.dmg", objectVersionId: "bad\u0000version" },
  ])("rejects an unsafe version-addressed object %#", async (address) => {
    const store = new S3ReleaseArtifactStore(config(), fakeClient(vi.fn<MockS3Send>()));
    await expect(store.head(address)).rejects.toThrow(/address/u);
  });

  it("normalizes only declared optional object metadata", async () => {
    const release = createAvailableReleaseFixture();
    const output = storedOutput(release.artifact.objectVersionId);
    const send = vi.fn<MockS3Send>().mockResolvedValue({
      VersionId: output.VersionId,
      ContentLength: output.ContentLength,
      ContentType: output.ContentType,
      Metadata: output.Metadata,
    });
    const store = new S3ReleaseArtifactStore(
      { bucket: config().bucket, region: config().region },
      fakeClient(send),
    );
    const address = {
      objectKey: release.artifact.objectKey,
      objectVersionId: release.artifact.objectVersionId,
    };
    await expect(store.head(address)).resolves.toEqual({
      objectKey: release.artifact.objectKey,
      objectVersionId: release.artifact.objectVersionId,
      sizeBytes: release.artifact.sizeBytes,
      contentType: release.artifact.contentType,
      sha256: release.artifact.sha256,
      releaseId: release.artifact.metadata.releaseId,
      releaseVersion: release.artifact.metadata.version,
    });
    const command = send.mock.calls[0]?.[0];
    if (!(command instanceof HeadObjectCommand)) throw new Error("Synthetic HEAD is missing");
    expect(command.input.ExpectedBucketOwner).toBeUndefined();
  });

  it.each([
    ["version", { VersionId: "other-version" }],
    ["length", { ContentLength: Number.NaN }],
    ["content type", { ContentType: undefined }],
    ["declared size", { Metadata: { ...storedOutput("v").Metadata, "artifact-size-bytes": "0" } }],
    ["declared hash", { Metadata: { ...storedOutput("v").Metadata, "artifact-sha256": "bad" } }],
    ["release ID", { Metadata: { ...storedOutput("v").Metadata, "release-id": "" } }],
  ] as const)("rejects inconsistent HEAD %s", async (_label, override) => {
    const release = createAvailableReleaseFixture();
    const send = vi
      .fn<MockS3Send>()
      .mockResolvedValue({ ...storedOutput(release.artifact.objectVersionId), ...override });
    const store = new S3ReleaseArtifactStore(config(), fakeClient(send));
    await expect(store.head(release.artifact)).rejects.toEqual(
      expect.objectContaining({ kind: "invalid_response" }),
    );
  });

  it("reads exact full and ranged object responses as web streams", async () => {
    const release = createAvailableReleaseFixture();
    const send = vi
      .fn<MockS3Send>()
      .mockResolvedValueOnce({
        ...storedOutput(release.artifact.objectVersionId),
        Body: objectBody(TEST_ARTIFACT_BYTES),
      })
      .mockResolvedValueOnce({
        ...storedOutput(release.artifact.objectVersionId, { contentLength: 3 }),
        ContentRange: "bytes 2-4/7",
        Body: objectBody(TEST_ARTIFACT_BYTES.slice(2, 5)),
      });
    const store = new S3ReleaseArtifactStore(config(), fakeClient(send));
    const full = await store.read(release.artifact);
    expect(new Uint8Array(await new Response(full.body).arrayBuffer())).toEqual(
      TEST_ARTIFACT_BYTES,
    );
    const partial = await store.read(release.artifact, { start: 2, end: 4 });
    expect(partial.range).toEqual({ start: 2, end: 4 });
    expect(new Uint8Array(await new Response(partial.body).arrayBuffer())).toEqual(
      TEST_ARTIFACT_BYTES.slice(2, 5),
    );
    const rangeCommand = send.mock.calls[1]?.[0];
    if (!(rangeCommand instanceof GetObjectCommand)) throw new Error("Synthetic GET is missing");
    expect(rangeCommand.input.Range).toBe("bytes=2-4");
  });

  it("rejects a ranged response whose total size conflicts with immutable metadata", async () => {
    const release = createAvailableReleaseFixture();
    const send = vi.fn<MockS3Send>().mockResolvedValue({
      ...storedOutput(release.artifact.objectVersionId, {
        contentLength: 1,
      }),
      ContentRange: "bytes 0-0/8",
      Body: {
        transformToWebStream: () =>
          new ReadableStream<Uint8Array>({
            start(controller) {
              controller.enqueue(TEST_ARTIFACT_BYTES.slice(0, 1));
              controller.close();
            },
          }),
      },
    });
    const store = new S3ReleaseArtifactStore(config(), fakeClient(send));
    await expect(store.read(release.artifact, { start: 0, end: 0 })).rejects.toEqual(
      expect.objectContaining({ kind: "invalid_response" }),
    );
    expect(send.mock.calls[0]?.[0]).toBeInstanceOf(GetObjectCommand);
  });

  it.each([
    ["missing body", {}],
    ["unexpected full content range", { ContentRange: "bytes 0-6/7" }],
    ["wrong range start", { ContentRange: "bytes 1-1/7" }],
    ["wrong range length", { ContentRange: "bytes 0-0/7", ContentLength: 2 }],
  ] as const)("rejects a GET response with %s", async (_label, override) => {
    const release = createAvailableReleaseFixture();
    const base = {
      ...storedOutput(release.artifact.objectVersionId, { contentLength: 1 }),
      Body: {
        transformToWebStream: () => new ReadableStream<Uint8Array>(),
      },
    };
    if (_label === "missing body") delete (base as { Body?: unknown }).Body;
    const send = vi.fn<MockS3Send>().mockResolvedValue({ ...base, ...override });
    const store = new S3ReleaseArtifactStore(config(), fakeClient(send));
    await expect(
      _label === "unexpected full content range"
        ? store.read(release.artifact)
        : store.read(release.artifact, { start: 0, end: 0 }),
    ).rejects.toEqual(expect.objectContaining({ kind: "invalid_response" }));
  });

  it.each([
    { start: -1, end: 0 },
    { start: 2, end: 1 },
    { start: 0.5, end: 1 },
  ])("rejects an invalid requested range %#", async (range) => {
    const release = createAvailableReleaseFixture();
    const store = new S3ReleaseArtifactStore(config(), fakeClient(vi.fn<MockS3Send>()));
    await expect(store.read(release.artifact, range)).rejects.toEqual(
      expect.objectContaining({ kind: "unavailable" }),
    );
  });

  it("uses conditional immutable upload, SHA-256 checksum and version reinspection", async () => {
    const release = createAvailableReleaseFixture();
    const objectVersionId = "object-version-upload-test";
    const send = vi
      .fn<MockS3Send>()
      .mockResolvedValueOnce({ VersionId: objectVersionId })
      .mockResolvedValueOnce(storedOutput(objectVersionId));
    const store = new S3ReleaseArtifactStore(config(), fakeClient(send), () => NOW);
    const { objectVersionId: _existingVersion, ...identity } = release.artifact;
    await expect(store.putImmutable({ identity, body: TEST_ARTIFACT_BYTES })).resolves.toEqual(
      expect.objectContaining({
        objectVersionId,
        sha256: release.artifact.sha256,
      }),
    );
    const put = send.mock.calls[0]?.[0];
    expect(put).toBeInstanceOf(PutObjectCommand);
    if (!(put instanceof PutObjectCommand))
      throw new Error("Synthetic S3 PUT command was not captured");
    expect(put.input).toEqual(
      expect.objectContaining({
        Key: release.artifact.objectKey,
        IfNoneMatch: "*",
        ChecksumSHA256: Buffer.from(release.artifact.sha256, "hex").toString("base64"),
        ContentDisposition: expectedArtifactContentDisposition(release.artifact.fileName),
      }),
    );
    expect(JSON.stringify(put.input)).not.toMatch(/credential|secret|access.?key/iu);
    const head = send.mock.calls[1]?.[0];
    expect(head).toBeInstanceOf(HeadObjectCommand);
    if (!(head instanceof HeadObjectCommand))
      throw new Error("Synthetic S3 reinspection command was not captured");
    expect(head.input.VersionId).toBe(objectVersionId);
  });

  it("streams immutable upload chunks with KMS and retention controls", async () => {
    const release = createAvailableReleaseFixture();
    const { objectVersionId: _version, ...identity } = release.artifact;
    const versionId = "object-version-stream-test";
    let uploadedBytes: Buffer | undefined;
    const send = vi.fn<MockS3Send>().mockImplementation(async (command) => {
      if (command instanceof PutObjectCommand) {
        if (!(command.input.Body instanceof Readable))
          throw new Error("Synthetic upload body is not streaming");
        const chunks: Uint8Array[] = [];
        for await (const chunk of command.input.Body) {
          chunks.push(chunk as Uint8Array);
        }
        uploadedBytes = Buffer.concat(chunks);
        return { VersionId: versionId };
      }
      return storedOutput(versionId);
    });
    const store = new S3ReleaseArtifactStore(
      {
        ...config(),
        serverSideEncryption: "aws:kms",
        kmsKeyId: "alias/ipxease-release-test",
      },
      fakeClient(send),
      () => NOW,
    );
    const body = new ReadableStream<Uint8Array>({
      start(controller) {
        controller.enqueue(TEST_ARTIFACT_BYTES.slice(0, 3));
        controller.enqueue(TEST_ARTIFACT_BYTES.slice(3));
        controller.close();
      },
    });
    await expect(
      store.putImmutable({
        identity,
        body,
        retentionUntil: new Date(NOW.getTime() + 60_000),
      }),
    ).resolves.toEqual(expect.objectContaining({ objectVersionId: versionId }));
    expect(uploadedBytes).toEqual(Buffer.from(TEST_ARTIFACT_BYTES));
    const put = send.mock.calls[0]?.[0];
    if (!(put instanceof PutObjectCommand)) throw new Error("Synthetic PUT is missing");
    expect(put.input).toEqual(
      expect.objectContaining({
        ServerSideEncryption: "aws:kms",
        SSEKMSKeyId: "alias/ipxease-release-test",
        ObjectLockMode: "GOVERNANCE",
      }),
    );
  });

  it.each([new Date("invalid"), NOW, new Date(NOW.getTime() - 1)])(
    "rejects invalid retention %s",
    async (retentionUntil) => {
      const release = createAvailableReleaseFixture();
      const { objectVersionId: _version, ...identity } = release.artifact;
      const store = new S3ReleaseArtifactStore(
        config(),
        fakeClient(vi.fn<MockS3Send>()),
        () => NOW,
      );
      await expect(
        store.putImmutable({ identity, body: TEST_ARTIFACT_BYTES, retentionUntil }),
      ).rejects.toThrow(/retention/u);
    },
  );

  it.each([
    ["key", (identity: Record<string, unknown>) => ({ ...identity, objectKey: "wrong" })],
    ["hash", (identity: Record<string, unknown>) => ({ ...identity, sha256: "bad" })],
    ["file", (identity: Record<string, unknown>) => ({ ...identity, fileName: "bad file.dmg" })],
    [
      "extension",
      (identity: Record<string, unknown>) => ({ ...identity, fileName: "IPXEase-1.0.0.zip" }),
    ],
    ["architectures", (identity: Record<string, unknown>) => ({ ...identity, architectures: [] })],
    [
      "duplicate architectures",
      (identity: Record<string, unknown>) => ({ ...identity, architectures: ["arm64", "arm64"] }),
    ],
    ["size", (identity: Record<string, unknown>) => ({ ...identity, sizeBytes: 0 })],
    [
      "release metadata",
      (identity: Record<string, unknown>) => ({
        ...identity,
        metadata: { ...(identity.metadata as object), releaseId: "" },
      }),
    ],
    [
      "size metadata",
      (identity: Record<string, unknown>) => ({
        ...identity,
        metadata: { ...(identity.metadata as object), sizeBytes: "999" },
      }),
    ],
  ] as const)("rejects immutable upload identity %s", async (_label, mutate) => {
    const release = createAvailableReleaseFixture();
    const { objectVersionId: _version, ...identity } = release.artifact;
    const store = new S3ReleaseArtifactStore(config(), fakeClient(vi.fn<MockS3Send>()));
    await expect(
      store.putImmutable({
        identity: mutate({ ...identity }) as typeof identity,
        body: TEST_ARTIFACT_BYTES,
      }),
    ).rejects.toThrow(/identity/u);
  });

  it("rejects missing upload version identity and post-upload substitution", async () => {
    const release = createAvailableReleaseFixture();
    const { objectVersionId: _version, ...identity } = release.artifact;
    const missingVersion = new S3ReleaseArtifactStore(
      config(),
      fakeClient(vi.fn<MockS3Send>().mockResolvedValue({})),
    );
    await expect(
      missingVersion.putImmutable({ identity, body: TEST_ARTIFACT_BYTES }),
    ).rejects.toEqual(expect.objectContaining({ kind: "invalid_response" }));

    const substituted = new S3ReleaseArtifactStore(
      config(),
      fakeClient(
        vi
          .fn<MockS3Send>()
          .mockResolvedValueOnce({ VersionId: "version-substituted" })
          .mockResolvedValueOnce({
            ...storedOutput("version-substituted"),
            ChecksumSHA256: Buffer.alloc(32).toString("base64"),
          }),
      ),
    );
    await expect(substituted.putImmutable({ identity, body: TEST_ARTIFACT_BYTES })).rejects.toEqual(
      expect.objectContaining({ kind: "invalid_response" }),
    );
  });

  it("maps not-found, precondition and provider outages without leaking vendor details", async () => {
    const release = createAvailableReleaseFixture();
    const failures = [
      [
        new S3ServiceException({
          name: "NoSuchKey",
          $fault: "client",
          $metadata: { httpStatusCode: 404 },
        }),
        "not_found",
      ],
      [
        new S3ServiceException({
          name: "PreconditionFailed",
          $fault: "client",
          $metadata: { httpStatusCode: 412 },
        }),
        "precondition_failed",
      ],
      [new Error("synthetic vendor body containing secret"), "unavailable"],
    ] as const;
    for (const [failure, kind] of failures) {
      const store = new S3ReleaseArtifactStore(
        config(),
        fakeClient(vi.fn<MockS3Send>().mockRejectedValue(failure)),
      );
      // oxlint-disable-next-line no-await-in-loop -- Failure mappings are independently asserted in order.
      await expect(store.head(release.artifact)).rejects.toEqual(
        expect.objectContaining({ kind, message: "Release artifact operation failed" }),
      );
    }
  });

  it("creates only bounded internal signed URLs", async () => {
    const release = createAvailableReleaseFixture();
    vi.mocked(getSignedUrl).mockResolvedValueOnce(
      "https://objects.ipxease.test/release.dmg?X-Amz-Signature=synthetic",
    );
    const store = new S3ReleaseArtifactStore(config(), fakeClient(vi.fn<MockS3Send>()), () => NOW);
    await expect(
      store.createInternalSignedGetUrl(release.artifact, { expiresInSeconds: 300 }),
    ).resolves.toEqual({
      url: "https://objects.ipxease.test/release.dmg?X-Amz-Signature=synthetic",
      expiresAt: new Date(NOW.getTime() + 300_000),
    });

    vi.mocked(getSignedUrl).mockResolvedValueOnce(
      "http://127.0.0.1:9000/release.dmg?signature=test",
    );
    const local = new S3ReleaseArtifactStore(
      {
        ...config(),
        endpoint: "http://127.0.0.1:9000",
        allowInsecureLoopbackEndpoint: true,
      },
      fakeClient(vi.fn<MockS3Send>()),
      () => NOW,
    );
    await expect(
      local.createInternalSignedGetUrl(release.artifact, { expiresInSeconds: 1 }),
    ).resolves.toEqual(expect.objectContaining({ expiresAt: new Date(NOW.getTime() + 1_000) }));
  });

  it.each([0, 601, 1.5])("rejects signed URL lifetime %s", async (expiresInSeconds) => {
    const release = createAvailableReleaseFixture();
    const store = new S3ReleaseArtifactStore(config(), fakeClient(vi.fn<MockS3Send>()));
    await expect(
      store.createInternalSignedGetUrl(release.artifact, { expiresInSeconds }),
    ).rejects.toThrow(/lifetime/u);
  });

  it("rejects an insecure remote presigned URL and maps presigner outages", async () => {
    const release = createAvailableReleaseFixture();
    const store = new S3ReleaseArtifactStore(config(), fakeClient(vi.fn<MockS3Send>()));
    vi.mocked(getSignedUrl).mockResolvedValueOnce(
      "http://objects.invalid/release.dmg?signature=test",
    );
    await expect(
      store.createInternalSignedGetUrl(release.artifact, { expiresInSeconds: 60 }),
    ).rejects.toEqual(expect.objectContaining({ kind: "invalid_response" }));

    vi.mocked(getSignedUrl).mockRejectedValueOnce(new Error("synthetic presigner outage"));
    await expect(
      store.createInternalSignedGetUrl(release.artifact, { expiresInSeconds: 60 }),
    ).rejects.toEqual(expect.objectContaining({ kind: "unavailable" }));
  });
});
