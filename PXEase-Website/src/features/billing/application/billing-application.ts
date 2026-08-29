import type {
  CancelSubscriptionInput,
  CancelSubscriptionResult,
} from "../public/cancel-subscription";
import type { ChangePlanInput, ChangePlanResult } from "../public/change-plan";
import type { CreateCustomerPortalHandoffResult } from "../public/create-customer-portal-handoff";
import type { GetAccountEntitlementOverviewResult } from "../public/get-account-entitlement-overview";
import type {
  GetBillingHistoryInput,
  GetBillingHistoryResult,
} from "../public/get-billing-history";
import type { GetBillingSummaryResult } from "../public/get-billing-summary";
import type {
  GetInvoiceHandoffInput,
  GetInvoiceHandoffResult,
} from "../public/get-invoice-handoff";
import type { GetPublicPricingInput, GetPublicPricingResult } from "../public/get-public-pricing";
import type { GetOrganisationBillingProjectionResult } from "../public/get-organisation-billing-projection";
import type { InitiateCheckoutInput, InitiateCheckoutResult } from "../public/initiate-checkout";
import type { PreviewCancellationResult } from "../public/preview-cancellation";
import type {
  PreviewPlanChangeInput,
  PreviewPlanChangeResult,
} from "../public/preview-plan-change";

export interface BillingApplication {
  getPublicPricing(input: GetPublicPricingInput): Promise<GetPublicPricingResult>;
  initiateCheckout(input: InitiateCheckoutInput): Promise<InitiateCheckoutResult>;
  getAccountEntitlementOverview(): Promise<GetAccountEntitlementOverviewResult>;
  getBillingSummary(): Promise<GetBillingSummaryResult>;
  getBillingHistory(input: GetBillingHistoryInput): Promise<GetBillingHistoryResult>;
  getOrganisationBillingProjection(
    input: GetBillingHistoryInput,
  ): Promise<GetOrganisationBillingProjectionResult>;
  getInvoiceHandoff(input: GetInvoiceHandoffInput): Promise<GetInvoiceHandoffResult>;
  createCustomerPortalHandoff(): Promise<CreateCustomerPortalHandoffResult>;
  previewPlanChange(input: PreviewPlanChangeInput): Promise<PreviewPlanChangeResult>;
  changePlan(input: ChangePlanInput): Promise<ChangePlanResult>;
  previewCancellation(): Promise<PreviewCancellationResult>;
  cancelSubscription(input: CancelSubscriptionInput): Promise<CancelSubscriptionResult>;
}
