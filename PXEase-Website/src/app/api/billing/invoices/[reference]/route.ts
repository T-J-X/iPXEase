import { getInvoiceHandoff } from "@/features/billing/public/get-invoice-handoff";
import {
  billingJson,
  billingProblem,
  protectBillingRoute,
} from "@/features/billing/server/http";

export async function GET(
  request: Request,
  context: { params: Promise<{ reference: string }> },
): Promise<Response> {
  try {
    await protectBillingRoute(request, {
      scope: "billing-invoice",
      mutation: false,
    });
    const { reference } = await context.params;
    return billingJson(await getInvoiceHandoff({ reference }));
  } catch (error) {
    return billingProblem(error);
  }
}
