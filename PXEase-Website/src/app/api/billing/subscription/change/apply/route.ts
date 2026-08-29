import { changePlan } from "@/features/billing/public/change-plan";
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
    const body = await readStrictJson(request, ["previewToken"]);
    if (typeof body.previewToken !== "string") {
      return billingJson({ title: "Invalid preview token", status: 400 }, 400);
    }
    return billingJson(await changePlan({ previewToken: body.previewToken }));
  } catch (error) {
    return billingProblem(error);
  }
}
