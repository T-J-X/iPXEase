import type { DownloadIssuedDto, ReleaseArtifactDto, ReleaseArtifactId } from "../releases";
import type { RequestId } from "../shared";

export interface ArtifactStore {
  inspect(artifactId: ReleaseArtifactId): Promise<ReleaseArtifactDto>;
  issueDownload(artifact: ReleaseArtifactDto, requestId: RequestId): Promise<DownloadIssuedDto>;
  revokeNewDownloads(artifactId: ReleaseArtifactId): Promise<void>;
}
