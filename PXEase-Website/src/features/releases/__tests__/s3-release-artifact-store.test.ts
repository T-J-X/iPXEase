import { Buffer } from "node:buffer";

import {
  GetObjectCommand,
  HeadObjectCommand,
  PutObjectCommand,
  type S3Client,
} from "@aws-sdk/client-s3";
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
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion, typescript/no-unnecessary-type-assertion -- The SDK client is narrowed to its injected send boundary in tests.
  return { send } as unknown as S3Client;
}

function config() {
  return Object.freeze({
    bucket: "ipxease-release-test",
    region: "eu-west-2",
    expectedBucketOwner: "123456789012",
  });
}

describe("S3-compatible immutable artifact adapter", () => {
  it("rejects credentialled, query-bearing and insecure remote endpoints", () => {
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

  it("heads the exact object version with checksum mode and owner scope", async () => {
    const release = createAvailableReleaseFixture();
    const send = vi
      .fn<MockS3Send>()
      .mockResolvedValue(storedOutput(release.artifact.objectVersionId));
    const store = new S3ReleaseArtifactStore(
      config(),
      fakeClient(send),
      () => NOW,
    );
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
    await expect(
      store.read(release.artifact, { start: 0, end: 0 }),
    ).rejects.toEqual(expect.objectContaining({ kind: "invalid_response" }));
    expect(send.mock.calls[0]?.[0]).toBeInstanceOf(GetObjectCommand);
  });

  it("uses conditional immutable upload, SHA-256 checksum and version reinspection", async () => {
    const release = createAvailableReleaseFixture();
    const objectVersionId = "object-version-upload-test";
    const send = vi
      .fn<MockS3Send>()
      .mockResolvedValueOnce({ VersionId: objectVersionId })
      .mockResolvedValueOnce(storedOutput(objectVersionId));
    const store = new S3ReleaseArtifactStore(
      config(),
      fakeClient(send),
      () => NOW,
    );
    const { objectVersionId: _existingVersion, ...identity } = release.artifact;
    await expect(
      store.putImmutable({ identity, body: TEST_ARTIFACT_BYTES }),
    ).resolves.toEqual(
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
        ChecksumSHA256: Buffer.from(release.artifact.sha256, "hex").toString(
          "base64",
        ),
        ContentDisposition: expectedArtifactContentDisposition(
          release.artifact.fileName,
        ),
      }),
    );
    expect(JSON.stringify(put.input)).not.toMatch(
      /credential|secret|access.?key/iu,
    );
    const head = send.mock.calls[1]?.[0];
    expect(head).toBeInstanceOf(HeadObjectCommand);
    if (!(head instanceof HeadObjectCommand))
      throw new Error("Synthetic S3 reinspection command was not captured");
    expect(head.input.VersionId).toBe(objectVersionId);
  });
});
