import type {
  DownloadGrantId,
  DownloadIssuedDto,
  ReleaseArtifactDto,
  ReleaseArtifactId,
} from "../../releases";
import type { IsoDateTime, OperationId, RequestId } from "../../shared";
import type { ArtifactStore } from "../artifact-store";

export class FakeArtifactStore implements ArtifactStore {
  private readonly artifacts = new Map<ReleaseArtifactId, ReleaseArtifactDto>();
  private readonly revoked = new Set<ReleaseArtifactId>();

  public constructor(
    artifacts: readonly ReleaseArtifactDto[],
    private readonly expiresAt: IsoDateTime,
    private readonly operationId: OperationId,
    private readonly grantId: DownloadGrantId,
  ) {
    for (const artifact of artifacts) this.artifacts.set(artifact.id, artifact);
  }

  public async inspect(artifactId: ReleaseArtifactId): Promise<ReleaseArtifactDto> {
    const artifact = this.artifacts.get(artifactId);
    if (!artifact) throw new Error("fake_artifact_not_found");
    return artifact;
  }

  public async issueDownload(
    artifact: ReleaseArtifactDto,
    _requestId: RequestId,
  ): Promise<DownloadIssuedDto> {
    if (this.revoked.has(artifact.id)) throw new Error("fake_artifact_revoked");
    return {
      operationId: this.operationId,
      grantId: this.grantId,
      downloadReference: `fake-download:${artifact.id}`,
      expiresAt: this.expiresAt,
      sha256: artifact.sha256,
      sizeBytes: artifact.sizeBytes,
      grantLimits: {
        maxRequests: 8,
        maxBytes: artifact.sizeBytes * 3n,
      },
    };
  }

  public async revokeNewDownloads(artifactId: ReleaseArtifactId): Promise<void> {
    this.revoked.add(artifactId);
  }
}
