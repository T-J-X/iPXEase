import { getBillingHistory } from "@/features/billing/public/get-billing-history";
import {
  billingJson,
  billingProblem,
  protectBillingRoute,
} from "@/features/billing/server/http";

export async function GET(request: Request): Promise<Response> {
  try {
    await protectBillingRoute(request, {
      scope: "billing-history",
      mutation: false,
    });
    const cursor = new URL(request.url).searchParams.get("cursor");
    return billingJson(
      await getBillingHistory(cursor === null ? {} : { cursor }),
    );
  } catch (error) {
    return billingProblem(error);
  }
}
