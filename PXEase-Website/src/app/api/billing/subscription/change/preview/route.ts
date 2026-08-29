import {
  isBillingTerm,
  isPublicOfferKey,
} from "@/features/billing/domain/catalogue";
import { previewPlanChange } from "@/features/billing/public/preview-plan-change";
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
    const body = await readStrictJson(request, ["offerKey", "billingTerm"]);
    if (!isPublicOfferKey(body.offerKey) || !isBillingTerm(body.billingTerm)) {
      return billingJson(
        { title: "Invalid offer selection", status: 400 },
        400,
      );
    }
    return billingJson(
      await previewPlanChange({
        offerKey: body.offerKey,
        billingTerm: body.billingTerm,
      }),
    );
  } catch (error) {
    return billingProblem(error);
  }
}
