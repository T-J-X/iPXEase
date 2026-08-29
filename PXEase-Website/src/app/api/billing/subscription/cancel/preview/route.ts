import { previewCancellation } from "@/features/billing/public/preview-cancellation";
import {
  billingJson,
  billingProblem,
  protectBillingRoute,
  readStrictJson,
} from "@/features/billing/server/http";

export async function POST(request: Request): Promise<Response> {
  try {
    await protectBillingRoute(request, {
      scope: "billing.subscription.change",
      mutation: true,
    });
    await readStrictJson(request, []);
    return billingJson(await previewCancellation());
  } catch (error) {
    return billingProblem(error);
  }
}
