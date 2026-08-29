import { getPublicPricing } from "@/features/billing/public/get-public-pricing";
import {
  billingJson,
  billingProblem,
  protectBillingRoute,
} from "@/features/billing/server/http";

export async function GET(request: Request): Promise<Response> {
  try {
    await protectBillingRoute(request, {
      scope: "public-pricing",
      mutation: false,
    });
    const locale = new URL(request.url).searchParams.get("locale") ?? "en-GB";
    return billingJson(await getPublicPricing({ locale }));
  } catch (error) {
    return billingProblem(error);
  }
}
