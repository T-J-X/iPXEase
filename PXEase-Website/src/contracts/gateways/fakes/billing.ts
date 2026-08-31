import type {
  BillingSubscriptionDto,
  BillingSummaryDto,
  CancelSubscriptionCommand,
  ChangeSubscriptionCommand,
  CheckoutStartedDto,
  EntitlementSummaryDto,
  StartCheckoutCommand,
} from "../../billing";
import type { PricePreviewDto, PricePreviewRequest } from "../../catalogue";
import type { IsoDateTime, OwnerRef, RequestId } from "../../shared";
import type { BillingGateway } from "../billing";

export interface FakeBillingGatewayOptions {
  readonly preview: PricePreviewDto;
  readonly summary: BillingSummaryDto;
  readonly entitlements: readonly EntitlementSummaryDto[];
  readonly checkoutExpiresAt: IsoDateTime;
}

export class FakeBillingGateway implements BillingGateway {
  public readonly calls: string[] = [];

  public constructor(private readonly options: FakeBillingGatewayOptions) {}

  public async previewPrice(_request: PricePreviewRequest): Promise<PricePreviewDto> {
    this.calls.push("previewPrice");
    return this.options.preview;
  }

  public async startCheckout(command: StartCheckoutCommand): Promise<CheckoutStartedDto> {
    this.calls.push("startCheckout");
    return {
      transactionId:
        // A request UUID is a valid deterministic fake transaction identity.
        // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- intentional test-only UUID rebranding
        command.requestId as unknown as CheckoutStartedDto["transactionId"],
      checkoutReference: `fake-checkout:${command.requestId}`,
      expiresAt: this.options.checkoutExpiresAt,
    };
  }

  public async changeSubscription(
    _command: ChangeSubscriptionCommand,
  ): Promise<BillingSubscriptionDto> {
    this.calls.push("changeSubscription");
    if (!this.options.summary.subscription) throw new Error("fake_subscription_missing");
    return this.options.summary.subscription;
  }

  public async cancelSubscription(
    _command: CancelSubscriptionCommand,
  ): Promise<BillingSubscriptionDto> {
    this.calls.push("cancelSubscription");
    if (!this.options.summary.subscription) throw new Error("fake_subscription_missing");
    return this.options.summary.subscription;
  }

  public async getAuthoritativeSummary(_owner: OwnerRef): Promise<BillingSummaryDto> {
    this.calls.push("getAuthoritativeSummary");
    return this.options.summary;
  }

  public async getAuthoritativeEntitlements(
    _owner: OwnerRef,
    _requestId: RequestId,
  ): Promise<readonly EntitlementSummaryDto[]> {
    this.calls.push("getAuthoritativeEntitlements");
    return this.options.entitlements;
  }
}
