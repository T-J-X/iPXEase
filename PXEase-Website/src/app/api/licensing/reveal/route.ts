import { handleLicenceRevealRequest } from "@/features/licensing/server/licence-reveal-route";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

export function POST(request: Request): Promise<Response> {
  return handleLicenceRevealRequest(request);
}
