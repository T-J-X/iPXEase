import { getBillingSummary } from "@/features/billing/public/get-billing-summary";
import {
  billingJson,
  billingProblem,
  protectBillingRoute,
} from "@/features/billing/server/http";

export async function GET(request: Request): Promise<Response> {
  try {
    await protectBillingRoute(request, {
      scope: "billing-summary",
      mutation: false,
    });
    return billingJson(await getBillingSummary());
  } catch (error) {
    return billingProblem(error);
  }
}
