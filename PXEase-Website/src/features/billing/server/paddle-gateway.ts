import { Environment, Paddle } from "@paddle/paddle-node-sdk";

import { BillingError } from "../domain/errors";
import { formatMinorUnits } from "../domain/money";
import type { BillingEnvironment, MoneyAmount } from "../domain/types";
import type {
  PaddleCataloguePrice,
  PaddleCommerceGateway,
  PaddleSubscriptionSnapshot,
  PaddleTransactionHistoryItem,
  PaddleTransactionSnapshot,
} from "../application/ports";
import { normalizePaddleEvent } from "./normalize-paddle-event";
import {
  assertPaddleSignatureFresh,
  parsePaddleSignature,
} from "./paddle-signature";

export interface PaddleGatewayConfig {
  apiKey: string;
  webhookSecret: string;
  environment: BillingEnvironment;
  now?: () => Date;
}

function readFailure(error: unknown, operation: string): BillingError {
  return new BillingError("vendor_unavailable", `Paddle ${operation} failed`, {
    retryable: true,
    httpStatus: 503,
    cause: error,
  });
}

function mutationFailure(error: unknown, operation: string): BillingError {
  if (error instanceof BillingError) return error;
  const candidate = error as {
    name?: unknown;
    code?: unknown;
    cause?: { code?: unknown };
  };
  const code = candidate.code ?? candidate.cause?.code;
  const ambiguous =
    candidate.name === "AbortError" ||
    code === "ETIMEDOUT" ||
    code === "ECONNRESET" ||
    code === "EPIPE" ||
    code === "UND_ERR_CONNECT_TIMEOUT";
  return new BillingError(
    ambiguous ? "ambiguous_vendor_result" : "vendor_unavailable",
    `Paddle ${operation} failed`,
    { retryable: true, httpStatus: 503, cause: error },
  );
}

function mapTransactionSnapshot(transaction: {
  id: string;
  customerId: string | null;
  subscriptionId: string | null;
  status: string;
  updatedAt: string;
  items: ReadonlyArray<{ price: { id: string } | null }>;
}): PaddleTransactionSnapshot {
  return {
    vendorTransactionId: transaction.id,
    vendorCustomerId: transaction.customerId,
    vendorSubscriptionId: transaction.subscriptionId,
    status: transaction.status,
    version: transaction.updatedAt,
    vendorPriceIds: transaction.items.flatMap((item) =>
      item.price === null ? [] : [item.price.id],
    ),
  };
}

function transactionCheckoutCorrelation(transaction: {
  customData: unknown;
}): string | null {
  if (
    typeof transaction.customData !== "object" ||
    transaction.customData === null ||
    Array.isArray(transaction.customData)
  ) {
    return null;
  }
  const value = (transaction.customData as Record<string, unknown>)
    .ipxease_checkout_correlation_id;
  return typeof value === "string" ? value : null;
}

function mapSubscription(
  subscription: {
    id: string;
    customerId: string;
    status: string;
    updatedAt: string;
    items: ReadonlyArray<{ price: { id: string } | null }>;
    nextBilledAt: string | null;
    currentBillingPeriod: { endsAt: string } | null;
    scheduledChange: { action: string; effectiveAt: string } | null;
    recurringTransactionDetails: {
      totals: { total: string; tax: string; currencyCode: string };
    } | null;
  },
  locale = "en-GB",
): PaddleSubscriptionSnapshot {
  const recurringMoney: MoneyAmount | null =
    subscription.recurringTransactionDetails === null
      ? null
      : {
          amount: subscription.recurringTransactionDetails.totals.total,
          currencyCode:
            subscription.recurringTransactionDetails.totals.currencyCode,
        };
  return {
    vendorCustomerId: subscription.customerId,
    vendorSubscriptionId: subscription.id,
    status: subscription.status,
    version: subscription.updatedAt,
    vendorPriceIds: subscription.items.flatMap((item) =>
      item.price === null ? [] : [item.price.id],
    ),
    nextBilledAt: subscription.nextBilledAt,
    currentPeriodEndsAt: subscription.currentBillingPeriod?.endsAt ?? null,
    cancellationEffectiveAt:
      subscription.scheduledChange?.action === "cancel"
        ? subscription.scheduledChange.effectiveAt
        : null,
    recurringTotal:
      recurringMoney === null
        ? null
        : {
            formattedTotal: formatMinorUnits(recurringMoney, locale),
            taxDisclosure:
              BigInt(subscription.recurringTransactionDetails!.totals.tax) > 0n
                ? "Includes tax"
                : "Tax calculated by Paddle",
          },
  };
}

function transactionState(transaction: {
  adjustments: ReadonlyArray<{ action: string; status: string }> | null;
  adjustmentsTotals: {
    breakdown: { refund: string; chargeback: string } | null;
  } | null;
  details: { totals: { total: string } | null } | null;
}): PaddleTransactionHistoryItem["status"] {
  const approved =
    transaction.adjustments?.filter(
      (adjustment) => adjustment.status === "approved",
    ) ?? [];
  if (
    approved.some(
      (adjustment) =>
        adjustment.action === "chargeback" ||
        adjustment.action === "chargeback_warning",
    )
  ) {
    return "disputed";
  }
  if (approved.some((adjustment) => adjustment.action === "refund")) {
    const refunded = transaction.adjustmentsTotals?.breakdown?.refund;
    const original = transaction.details?.totals?.total;
    if (
      refunded !== undefined &&
      original !== undefined &&
      BigInt(refunded) >= BigInt(original)
    ) {
      return "refunded";
    }
    return "partially_refunded";
  }
  return "paid";
}

function invoiceExpiry(now: Date): string {
  return new Date(now.getTime() + 60 * 60 * 1_000).toISOString();
}

/** Concrete Paddle Node SDK 3.10.0 adapter. */
export class PaddleNodeGateway implements PaddleCommerceGateway {
  readonly environment: BillingEnvironment;
  readonly #paddle: Paddle;
  readonly #webhookSecret: string;
  readonly #now: () => Date;

  constructor(config: PaddleGatewayConfig) {
    this.environment = config.environment;
    this.#webhookSecret = config.webhookSecret;
    this.#now = config.now ?? (() => new Date());
    this.#paddle = new Paddle(config.apiKey, {
      environment:
        config.environment === "sandbox"
          ? Environment.sandbox
          : Environment.production,
    });
  }

  async readCataloguePrices(
    vendorPriceIds: readonly string[],
  ): Promise<readonly PaddleCataloguePrice[]> {
    try {
      const collection = this.#paddle.prices.list({
        id: [...vendorPriceIds],
        perPage: Math.min(vendorPriceIds.length, 200),
      });
      const prices = await collection.next();
      return prices.map((price) => ({
        vendorPriceId: price.id,
        status: price.status,
        unitPrice: {
          amount: price.unitPrice.amount,
          currencyCode: price.unitPrice.currencyCode,
        },
        billingCycle:
          price.billingCycle === null
            ? null
            : {
                interval: price.billingCycle.interval,
                frequency: price.billingCycle.frequency,
              },
        taxMode: price.taxMode,
      }));
    } catch (error) {
      throw readFailure(error, "catalogue read");
    }
  }

  async previewPrices(input: {
    vendorPriceIds: readonly string[];
    customerIpAddress?: string;
    countryCode?: string;
  }) {
    try {
      const preview = await this.#paddle.pricingPreview.preview({
        items: input.vendorPriceIds.map((priceId) => ({
          priceId,
          quantity: 1,
        })),
        ...(input.customerIpAddress === undefined
          ? {}
          : { customerIpAddress: input.customerIpAddress }),
        ...(input.customerIpAddress === undefined &&
        input.countryCode !== undefined
          ? { address: { countryCode: input.countryCode as never } }
          : {}),
      });
      return {
        currencyCode: preview.currencyCode,
        generatedAt: this.#now().toISOString(),
        lines: preview.details.lineItems.map((line) => ({
          vendorPriceId: line.price.id,
          total: {
            amount: line.totals.total,
            currencyCode: preview.currencyCode,
          },
          formattedTotal: line.formattedTotals.total,
          tax: { amount: line.totals.tax, currencyCode: preview.currencyCode },
          formattedTax: line.formattedTotals.tax,
          taxRate: line.taxRate,
        })),
      };
    } catch (error) {
      throw readFailure(error, "pricing preview");
    }
  }

  async createCheckout(input: {
    vendorCustomerId: string | null;
    vendorPriceId: string;
    correlationId: string;
  }) {
    try {
      const transaction = await this.#paddle.transactions.create({
        items: [{ priceId: input.vendorPriceId, quantity: 1 }],
        customerId: input.vendorCustomerId,
        collectionMode: "automatic",
        customData: {
          ipxease_checkout_correlation_id: input.correlationId,
        },
      });
      const checkoutUrl = transaction.checkout?.url;
      if (checkoutUrl === null || checkoutUrl === undefined) {
        throw new BillingError(
          "ambiguous_vendor_result",
          "Paddle created a transaction without a checkout URL",
          { retryable: true, httpStatus: 503 },
        );
      }
      return { vendorTransactionId: transaction.id, checkoutUrl };
    } catch (error) {
      throw mutationFailure(error, "checkout creation");
    }
  }

  async createCustomerPortalSession(input: {
    vendorCustomerId: string;
    vendorSubscriptionId: string | null;
  }) {
    try {
      const session = await this.#paddle.customerPortalSessions.create(
        input.vendorCustomerId,
        input.vendorSubscriptionId === null ? [] : [input.vendorSubscriptionId],
      );
      return { url: session.urls.general.overview, expiresAt: null };
    } catch (error) {
      throw readFailure(error, "customer portal session");
    }
  }

  async listTransactions(input: {
    vendorCustomerId: string;
    cursor: string | null;
    perPage: number;
    locale: string;
  }) {
    try {
      const collection = this.#paddle.transactions.list({
        ...(input.cursor === null ? {} : { after: input.cursor }),
        customerId: [input.vendorCustomerId],
        status: ["completed"],
        include: ["adjustment", "adjustments_totals"],
        perPage: input.perPage,
        orderBy: "billed_at[DESC]",
      });
      const transactions = await collection.next();
      const items = transactions.flatMap(
        (transaction): PaddleTransactionHistoryItem[] => {
          const totals = transaction.details?.totals;
          if (totals === null || totals === undefined) return [];
          const total: MoneyAmount = {
            amount: totals.total,
            currencyCode: totals.currencyCode,
          };
          return [
            {
              vendorTransactionId: transaction.id,
              occurredAt: transaction.billedAt ?? transaction.createdAt,
              status: transactionState(transaction),
              total,
              formattedTotal: formatMinorUnits(total, input.locale),
              invoiceAvailable: transaction.invoiceId !== null,
              description: "IPXEase purchase",
            },
          ];
        },
      );
      return {
        items,
        nextCursor:
          collection.hasMore && transactions.length > 0
            ? transactions[transactions.length - 1]!.id
            : null,
      };
    } catch (error) {
      throw readFailure(error, "transaction history");
    }
  }

  async getInvoice(input: { vendorTransactionId: string }) {
    try {
      const invoice = await this.#paddle.transactions.getInvoicePDF(
        input.vendorTransactionId,
      );
      return { url: invoice.url, expiresAt: invoiceExpiry(this.#now()) };
    } catch (error) {
      throw readFailure(error, "invoice retrieval");
    }
  }

  async findTransaction(input: {
    vendorCustomerId: string | null;
    vendorTransactionId: string | null;
    checkoutCorrelationId: string | null;
  }): Promise<PaddleTransactionSnapshot | null> {
    try {
      if (input.vendorTransactionId !== null) {
        const transaction = await this.#paddle.transactions.get(
          input.vendorTransactionId,
        );
        const ownerMatches =
          input.vendorCustomerId === null
            ? input.checkoutCorrelationId !== null &&
              transactionCheckoutCorrelation(transaction) ===
                input.checkoutCorrelationId
            : transaction.customerId === input.vendorCustomerId;
        return ownerMatches ? mapTransactionSnapshot(transaction) : null;
      }
      if (input.checkoutCorrelationId === null) return null;
      const collection = this.#paddle.transactions.list({
        ...(input.vendorCustomerId === null
          ? {}
          : { customerId: [input.vendorCustomerId] }),
        perPage: 30,
        orderBy: "created_at[DESC]",
      });
      const transactions = await collection.next();
      const transaction = transactions.find(
        (candidate) =>
          transactionCheckoutCorrelation(candidate) ===
          input.checkoutCorrelationId,
      );
      return transaction === undefined
        ? null
        : mapTransactionSnapshot(transaction);
    } catch (error) {
      throw readFailure(error, "transaction reconciliation");
    }
  }

  async previewSubscriptionChange(input: {
    vendorSubscriptionId: string;
    vendorPriceId: string;
  }) {
    try {
      const preview = await this.#paddle.subscriptions.previewUpdate(
        input.vendorSubscriptionId,
        {
          items: [{ priceId: input.vendorPriceId, quantity: 1 }],
          prorationBillingMode: "prorated_immediately",
          onPaymentFailure: "prevent_change",
        },
      );
      const immediate = preview.immediateTransaction?.details.totals ?? null;
      const next = preview.nextTransaction?.details.totals ?? null;
      const immediateMoney: MoneyAmount | null =
        immediate === null
          ? null
          : { amount: immediate.total, currencyCode: immediate.currencyCode };
      const nextMoney: MoneyAmount | null =
        next === null
          ? null
          : { amount: next.total, currencyCode: next.currencyCode };
      return {
        status: preview.status,
        subscriptionVersion: preview.updatedAt,
        effectiveAt: this.#now().toISOString(),
        immediateCharge:
          immediateMoney === null
            ? null
            : {
                total: immediateMoney,
                formattedTotal: formatMinorUnits(immediateMoney, "en-GB"),
                taxDisclosure: "Tax calculated by Paddle",
              },
        nextCharge:
          nextMoney === null || preview.nextBilledAt === null
            ? null
            : {
                total: nextMoney,
                formattedTotal: formatMinorUnits(nextMoney, "en-GB"),
                taxDisclosure: "Tax calculated by Paddle",
                at: preview.nextBilledAt,
              },
      };
    } catch (error) {
      throw readFailure(error, "subscription change preview");
    }
  }

  async applySubscriptionChange(input: {
    vendorSubscriptionId: string;
    vendorPriceId: string;
  }) {
    try {
      const subscription = await this.#paddle.subscriptions.update(
        input.vendorSubscriptionId,
        {
          items: [{ priceId: input.vendorPriceId, quantity: 1 }],
          prorationBillingMode: "prorated_immediately",
          onPaymentFailure: "prevent_change",
        },
      );
      return mapSubscription(subscription);
    } catch (error) {
      throw mutationFailure(error, "subscription change");
    }
  }

  async cancelAtPeriodEnd(input: { vendorSubscriptionId: string }) {
    try {
      const subscription = await this.#paddle.subscriptions.cancel(
        input.vendorSubscriptionId,
        {
          effectiveFrom: "next_billing_period",
        },
      );
      return mapSubscription(subscription);
    } catch (error) {
      throw mutationFailure(error, "subscription cancellation");
    }
  }

  async getSubscription(input: {
    vendorSubscriptionId: string;
    locale?: string;
  }) {
    try {
      return mapSubscription(
        await this.#paddle.subscriptions.get(input.vendorSubscriptionId),
        input.locale,
      );
    } catch (error) {
      throw readFailure(error, "subscription retrieval");
    }
  }

  async verifyWebhook(input: {
    rawBody: string;
    signature: string;
    receivedAt: Date;
  }) {
    try {
      const envelope = parsePaddleSignature(input.signature);
      assertPaddleSignatureFresh(envelope, input.receivedAt);
      const event = await this.#paddle.webhooks.unmarshal(
        input.rawBody,
        this.#webhookSecret,
        input.signature,
      );
      return {
        event: normalizePaddleEvent({
          event,
          rawBody: input.rawBody,
          environment: this.environment,
        }),
      };
    } catch (error) {
      if (error instanceof BillingError) throw error;
      throw new BillingError(
        "webhook_invalid",
        "Paddle webhook verification failed",
        {
          httpStatus: 400,
          cause: error,
        },
      );
    }
  }
}
