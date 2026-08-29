import { createCustomerPortalHandoff } from "@/features/billing/public/create-customer-portal-handoff";
import {
  billingJson,
  billingProblem,
  protectBillingRoute,
  readStrictJson,
} from "@/features/billing/server/http";

export async function POST(request: Request): Promise<Response> {
  try {
    await protectBillingRoute(request, {
      scope: "billing.portal.create",
      mutation: true,
    });
    await readStrictJson(request, []);
    return billingJson(await createCustomerPortalHandoff());
  } catch (error) {
    return billingProblem(error);
  }
}
