import { handleConfiguredArtifactDownload } from "@/features/releases/server/configured-download-handlers";

interface ArtifactRouteContext {
  readonly params: Promise<Readonly<{ releaseId: string }>>;
}

async function transfer(
  request: Request,
  context: ArtifactRouteContext,
): Promise<Response> {
  const { releaseId } = await context.params;
  return handleConfiguredArtifactDownload(request, releaseId);
}

export function GET(
  request: Request,
  context: ArtifactRouteContext,
): Promise<Response> {
  return transfer(request, context);
}

export function HEAD(
  request: Request,
  context: ArtifactRouteContext,
): Promise<Response> {
  return transfer(request, context);
}
