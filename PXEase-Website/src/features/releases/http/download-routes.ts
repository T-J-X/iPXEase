export const DOWNLOAD_ISSUANCE_ROUTE = "/api/releases/downloads" as const;
export const DOWNLOAD_ARTIFACT_ROUTE_PREFIX =
  "/api/releases/artifacts" as const;

export function artifactDownloadPath(releaseId: string): string {
  return `${DOWNLOAD_ARTIFACT_ROUTE_PREFIX}/${encodeURIComponent(releaseId)}`;
}
