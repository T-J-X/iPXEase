import { handleKeygenWebhookRequest } from "@/features/licensing/server/keygen-webhook-runtime";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

export function POST(request: Request): Promise<Response> {
  return handleKeygenWebhookRequest(request);
}
