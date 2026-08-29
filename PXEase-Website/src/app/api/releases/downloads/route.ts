import { handleConfiguredDownloadIssuance } from "@/features/releases/server/configured-download-handlers";

export function POST(request: Request): Promise<Response> {
  return handleConfiguredDownloadIssuance(request);
}
