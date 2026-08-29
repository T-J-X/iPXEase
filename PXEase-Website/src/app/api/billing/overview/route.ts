import { getAccountEntitlementOverview } from "@/features/billing/public/get-account-entitlement-overview";
import {
  billingJson,
  billingProblem,
  protectBillingRoute,
} from "@/features/billing/server/http";

export async function GET(request: Request): Promise<Response> {
  try {
    await protectBillingRoute(request, {
      scope: "billing-overview",
      mutation: false,
    });
    return billingJson(await getAccountEntitlementOverview());
  } catch (error) {
    return billingProblem(error);
  }
}
