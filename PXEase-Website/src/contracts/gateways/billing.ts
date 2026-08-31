import type {
  BillingSubscriptionDto,
  BillingSummaryDto,
  CancelSubscriptionCommand,
  ChangeSubscriptionCommand,
  CheckoutStartedDto,
  EntitlementSummaryDto,
  StartCheckoutCommand,
} from "../billing";
import type { PricePreviewDto, PricePreviewRequest } from "../catalogue";
import type { OwnerRef, RequestId } from "../shared";

/**
 * Server-only billing application boundary implemented by W16. Paddle API and
 * persistence details stay behind its composition; redirects are never
 * entitlement evidence. The lower-level atomic store is `billing-repository`.
 */
export interface BillingGateway {
  previewPrice(request: PricePreviewRequest): Promise<PricePreviewDto>;
  startCheckout(command: StartCheckoutCommand): Promise<CheckoutStartedDto>;
  changeSubscription(command: ChangeSubscriptionCommand): Promise<BillingSubscriptionDto>;
  cancelSubscription(command: CancelSubscriptionCommand): Promise<BillingSubscriptionDto>;
  getAuthoritativeSummary(owner: OwnerRef): Promise<BillingSummaryDto>;
  getAuthoritativeEntitlements(
    owner: OwnerRef,
    requestId: RequestId,
  ): Promise<readonly EntitlementSummaryDto[]>;
}
