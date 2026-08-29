import {
  ingestPaddleWebhook,
  MAX_PADDLE_WEBHOOK_BYTES,
} from "@/features/billing/application/webhook-ingress";
import {
  billingJson,
  billingProblem,
  protectBillingRoute,
  readBoundedRequestText,
} from "@/features/billing/server/http";
import { requireBillingDependencies } from "@/features/billing/server/server-dependencies";

export async function POST(request: Request): Promise<Response> {
  try {
    await protectBillingRoute(request, {
      scope: "webhook.paddle",
      mutation: false,
    });
    const signature = request.headers.get("paddle-signature") ?? "";
    const rawBody = await readBoundedRequestText(
      request,
      MAX_PADDLE_WEBHOOK_BYTES,
    );
    await ingestPaddleWebhook(requireBillingDependencies(), {
      rawBody,
      signature,
    });
    // Duplicate/replayed valid deliveries receive the same acknowledgement.
    return billingJson({ ok: true });
  } catch (error) {
    return billingProblem(error);
  }
}
