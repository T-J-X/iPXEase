import { createHmac } from "node:crypto";

import { beforeEach, describe, expect, it, vi } from "vitest";

const paddleSdk = vi.hoisted(() => ({
  construct: vi.fn<(apiKey: string, options: unknown) => void>(),
  pricesList: vi.fn<(input: unknown) => unknown>(),
  pricingPreview: vi.fn<(input: unknown) => Promise<unknown>>(),
  transactionCreate: vi.fn<(input: unknown) => Promise<unknown>>(),
  portalCreate:
    vi.fn<(customerId: string, subscriptionIds: readonly string[]) => Promise<unknown>>(),
  transactionsList: vi.fn<(input: unknown) => unknown>(),
  transactionInvoice: vi.fn<(transactionId: string) => Promise<unknown>>(),
  transactionGet: vi.fn<(transactionId: string) => Promise<unknown>>(),
  subscriptionPreview: vi.fn<(subscriptionId: string, input: unknown) => Promise<unknown>>(),
  subscriptionUpdate: vi.fn<(subscriptionId: string, input: unknown) => Promise<unknown>>(),
  subscriptionCancel: vi.fn<(subscriptionId: string, input: unknown) => Promise<unknown>>(),
  subscriptionGet: vi.fn<(subscriptionId: string) => Promise<unknown>>(),
  webhookUnmarshal:
    vi.fn<(rawBody: string, webhookSecret: string, signature: string) => Promise<unknown>>(),
}));

vi.mock("@paddle/paddle-node-sdk", () => {
  class Paddle {
    readonly prices = { list: paddleSdk.pricesList };
    readonly pricingPreview = { preview: paddleSdk.pricingPreview };
    readonly transactions = {
      create: paddleSdk.transactionCreate,
      list: paddleSdk.transactionsList,
      getInvoicePDF: paddleSdk.transactionInvoice,
      get: paddleSdk.transactionGet,
    };
    readonly customerPortalSessions = { create: paddleSdk.portalCreate };
    readonly subscriptions = {
      previewUpdate: paddleSdk.subscriptionPreview,
      update: paddleSdk.subscriptionUpdate,
      cancel: paddleSdk.subscriptionCancel,
      get: paddleSdk.subscriptionGet,
    };
    readonly webhooks = { unmarshal: paddleSdk.webhookUnmarshal };

    constructor(apiKey: string, options: unknown) {
      paddleSdk.construct(apiKey, options);
    }
  }

  return {
    Environment: {
      sandbox: "sandbox-environment",
      production: "production-environment",
    },
    Paddle,
  };
});

import { BillingError } from "../domain/errors";
import { PaddleNodeGateway } from "../server/paddle-gateway";

const NOW = new Date("2026-08-29T12:00:00.000Z");
const WEBHOOK_SECRET = "fixture-webhook-secret-material";

function gateway(environment: "sandbox" | "live" = "sandbox"): PaddleNodeGateway {
  return new PaddleNodeGateway({
    apiKey: "fixture-api-key-material",
    webhookSecret: WEBHOOK_SECRET,
    environment,
    now: () => NOW,
  });
}

function collection<T>(items: readonly T[], hasMore = false) {
  return {
    hasMore,
    next: vi.fn<() => Promise<readonly T[]>>().mockResolvedValue(items),
  };
}

function subscriptionFixture(
  options: {
    tax?: string;
    recurring?: boolean;
    currentPeriod?: boolean;
    scheduledAction?: string | null;
  } = {},
) {
  const recurring = options.recurring ?? true;
  const currentPeriod = options.currentPeriod ?? true;
  return {
    id: "sub_sandbox_fixture",
    customerId: "ctm_sandbox_fixture",
    status: "active",
    updatedAt: "2026-08-29T11:00:00.000Z",
    items: [{ price: null }, { price: { id: "pri_sandbox_fixture" } }],
    nextBilledAt: "2026-09-29T12:00:00.000Z",
    currentBillingPeriod: currentPeriod ? { endsAt: "2026-09-29T12:00:00.000Z" } : null,
    scheduledChange:
      options.scheduledAction === null
        ? null
        : {
            action: options.scheduledAction ?? "cancel",
            effectiveAt: "2026-09-29T12:00:00.000Z",
          },
    recurringTransactionDetails: recurring
      ? {
          totals: {
            total: "1500",
            tax: options.tax ?? "300",
            currencyCode: "GBP",
          },
        }
      : null,
  };
}

async function expectBillingError(operation: Promise<unknown>, code: string): Promise<void> {
  try {
    await operation;
    throw new Error("Expected billing error");
  } catch (error) {
    // oxlint-disable-next-line vitest/no-conditional-expect -- Shared rejection helper validates the captured error branch.
    expect(error).toBeInstanceOf(BillingError);
    if (!(error instanceof BillingError)) throw error;
    // oxlint-disable-next-line vitest/no-conditional-expect -- The instance guard makes the billing code safe to inspect.
    expect(error.code).toBe(code);
  }
}

beforeEach(() => {
  vi.resetAllMocks();
});

describe("Paddle Node SDK catalogue and pricing adapter", () => {
  it("selects the isolated SDK environment", () => {
    expect(gateway().environment).toBe("sandbox");
    expect(gateway("live").environment).toBe("live");
    expect(paddleSdk.construct).toHaveBeenNthCalledWith(1, "fixture-api-key-material", {
      environment: "sandbox-environment",
    });
    expect(paddleSdk.construct).toHaveBeenNthCalledWith(2, "fixture-api-key-material", {
      environment: "production-environment",
    });
  });

  it("maps one-time and recurring catalogue prices with a bounded page", async () => {
    paddleSdk.pricesList.mockReturnValue(
      collection([
        {
          id: "pri_once",
          status: "active",
          unitPrice: { amount: "9900", currencyCode: "GBP" },
          billingCycle: null,
          taxMode: "account_setting",
        },
        {
          id: "pri_annual",
          status: "active",
          unitPrice: { amount: "15000", currencyCode: "GBP" },
          billingCycle: { interval: "year", frequency: 1 },
          taxMode: "external",
        },
      ]),
    );
    await expect(gateway().readCataloguePrices(["pri_once", "pri_annual"])).resolves.toEqual([
      expect.objectContaining({ vendorPriceId: "pri_once", billingCycle: null }),
      expect.objectContaining({
        vendorPriceId: "pri_annual",
        billingCycle: { interval: "year", frequency: 1 },
      }),
    ]);
    expect(paddleSdk.pricesList).toHaveBeenCalledWith({
      id: ["pri_once", "pri_annual"],
      perPage: 2,
    });

    paddleSdk.pricesList.mockImplementation(() => {
      throw new Error("synthetic catalogue outage");
    });
    await expectBillingError(gateway().readCataloguePrices(["pri_once"]), "vendor_unavailable");
  });

  it("previews localized totals using IP or a valid country without mixing location authority", async () => {
    paddleSdk.pricingPreview.mockResolvedValue({
      currencyCode: "GBP",
      details: {
        lineItems: [
          {
            price: { id: "pri_fixture" },
            totals: { total: "1800", tax: "300" },
            formattedTotals: { total: "£18.00", tax: "£3.00" },
            taxRate: "0.2",
          },
        ],
      },
    });
    const adapter = gateway();
    await expect(
      adapter.previewPrices({
        vendorPriceIds: ["pri_fixture"],
        customerIpAddress: "203.0.113.10",
        countryCode: "GB",
      }),
    ).resolves.toEqual({
      currencyCode: "GBP",
      generatedAt: NOW.toISOString(),
      lines: [
        {
          vendorPriceId: "pri_fixture",
          total: { amount: "1800", currencyCode: "GBP" },
          formattedTotal: "£18.00",
          tax: { amount: "300", currencyCode: "GBP" },
          formattedTax: "£3.00",
          taxRate: "0.2",
        },
      ],
    });
    expect(paddleSdk.pricingPreview).toHaveBeenLastCalledWith(
      expect.objectContaining({ customerIpAddress: "203.0.113.10" }),
    );

    await adapter.previewPrices({ vendorPriceIds: ["pri_fixture"], countryCode: "GB" });
    expect(paddleSdk.pricingPreview).toHaveBeenLastCalledWith(
      expect.objectContaining({ address: { countryCode: "GB" } }),
    );
    await adapter.previewPrices({ vendorPriceIds: ["pri_fixture"], countryCode: "GBR" });
    expect(paddleSdk.pricingPreview).toHaveBeenLastCalledWith({
      items: [{ priceId: "pri_fixture", quantity: 1 }],
    });

    paddleSdk.pricingPreview.mockRejectedValue(new Error("synthetic preview outage"));
    await expectBillingError(
      adapter.previewPrices({ vendorPriceIds: ["pri_fixture"] }),
      "vendor_unavailable",
    );
  });
});

describe("Paddle Node SDK checkout and account handoffs", () => {
  it("creates a correlated checkout and refuses a transaction without a URL", async () => {
    paddleSdk.transactionCreate.mockResolvedValue({
      id: "txn_sandbox_fixture",
      checkout: { url: "https://sandbox-checkout.paddle.com/checkout/fixture" },
    });
    await expect(
      gateway().createCheckout({
        vendorCustomerId: "ctm_sandbox_fixture",
        vendorPriceId: "pri_sandbox_fixture",
        correlationId: "checkout_fixture",
      }),
    ).resolves.toEqual({
      vendorTransactionId: "txn_sandbox_fixture",
      checkoutUrl: "https://sandbox-checkout.paddle.com/checkout/fixture",
    });
    expect(paddleSdk.transactionCreate).toHaveBeenCalledWith({
      items: [{ priceId: "pri_sandbox_fixture", quantity: 1 }],
      customerId: "ctm_sandbox_fixture",
      collectionMode: "automatic",
      customData: { ipxease_checkout_correlation_id: "checkout_fixture" },
    });

    paddleSdk.transactionCreate.mockResolvedValue({
      id: "txn_without_url",
      checkout: null,
    });
    await expectBillingError(
      gateway().createCheckout({
        vendorCustomerId: null,
        vendorPriceId: "pri_sandbox_fixture",
        correlationId: "checkout_without_url",
      }),
      "ambiguous_vendor_result",
    );
  });

  it("classifies ambiguous mutation failures without enlarging entitlement", async () => {
    const ambiguousErrors: readonly unknown[] = [
      { name: "AbortError" },
      { code: "ETIMEDOUT" },
      { cause: { code: "ECONNRESET" } },
      { code: "EPIPE" },
      { code: "UND_ERR_CONNECT_TIMEOUT" },
    ];
    await Promise.all(
      ambiguousErrors.map(async (error, index) => {
        paddleSdk.transactionCreate.mockRejectedValueOnce(error);
        await expectBillingError(
          gateway().createCheckout({
            vendorCustomerId: null,
            vendorPriceId: "pri_sandbox_fixture",
            correlationId: `checkout_ambiguous_${index}`,
          }),
          "ambiguous_vendor_result",
        );
      }),
    );

    paddleSdk.transactionCreate.mockRejectedValueOnce(new Error("synthetic definitive failure"));
    await expectBillingError(
      gateway().createCheckout({
        vendorCustomerId: null,
        vendorPriceId: "pri_sandbox_fixture",
        correlationId: "checkout_definitive",
      }),
      "vendor_unavailable",
    );
    expect(paddleSdk.transactionCreate).toHaveBeenCalledTimes(6);
  });

  it("creates customer portal sessions with or without a subscription", async () => {
    paddleSdk.portalCreate.mockResolvedValue({
      urls: { general: { overview: "https://sandbox-login.paddle.com/customer/fixture" } },
    });
    const adapter = gateway();
    await expect(
      adapter.createCustomerPortalSession({
        vendorCustomerId: "ctm_fixture",
        vendorSubscriptionId: "sub_fixture",
      }),
    ).resolves.toEqual({
      url: "https://sandbox-login.paddle.com/customer/fixture",
      expiresAt: null,
    });
    expect(paddleSdk.portalCreate).toHaveBeenNthCalledWith(1, "ctm_fixture", ["sub_fixture"]);
    await adapter.createCustomerPortalSession({
      vendorCustomerId: "ctm_fixture",
      vendorSubscriptionId: null,
    });
    expect(paddleSdk.portalCreate).toHaveBeenNthCalledWith(2, "ctm_fixture", []);

    paddleSdk.portalCreate.mockRejectedValue(new Error("synthetic portal outage"));
    await expectBillingError(
      adapter.createCustomerPortalSession({
        vendorCustomerId: "ctm_fixture",
        vendorSubscriptionId: null,
      }),
      "vendor_unavailable",
    );
  });
});

describe("Paddle Node SDK billing history, invoice and reconciliation reads", () => {
  it("maps paid, disputed, full-refund and partial-refund history safely", async () => {
    const base = {
      customerId: "ctm_fixture",
      createdAt: "2026-08-20T12:00:00.000Z",
      billedAt: "2026-08-21T12:00:00.000Z",
      invoiceId: "inv_fixture",
      details: { totals: { total: "1500", currencyCode: "GBP" } },
      adjustmentsTotals: { breakdown: { refund: "0", chargeback: "0" } },
    };
    const rows = [
      { ...base, id: "txn_no_totals", details: null, adjustments: null },
      { ...base, id: "txn_paid", adjustments: null },
      {
        ...base,
        id: "txn_disputed",
        adjustments: [{ action: "chargeback_warning", status: "approved" }],
      },
      {
        ...base,
        id: "txn_refunded",
        adjustments: [{ action: "refund", status: "approved" }],
        adjustmentsTotals: { breakdown: { refund: "1500", chargeback: "0" } },
      },
      {
        ...base,
        id: "txn_partial",
        billedAt: null,
        invoiceId: null,
        adjustments: [{ action: "refund", status: "approved" }],
        adjustmentsTotals: { breakdown: { refund: "500", chargeback: "0" } },
      },
      {
        ...base,
        id: "txn_unapproved",
        adjustments: [{ action: "refund", status: "pending" }],
      },
    ];
    paddleSdk.transactionsList.mockReturnValue(collection(rows, true));
    const adapter = gateway();
    await expect(
      adapter.listTransactions({
        vendorCustomerId: "ctm_fixture",
        cursor: "txn_cursor",
        perPage: 20,
        locale: "en-GB",
      }),
    ).resolves.toEqual({
      items: [
        expect.objectContaining({ status: "paid" }),
        expect.objectContaining({ status: "disputed" }),
        expect.objectContaining({ status: "refunded" }),
        expect.objectContaining({
          status: "partially_refunded",
          occurredAt: "2026-08-20T12:00:00.000Z",
          invoiceAvailable: false,
        }),
        expect.objectContaining({ status: "paid" }),
      ],
      nextCursor: "txn_unapproved",
    });
    expect(paddleSdk.transactionsList).toHaveBeenCalledWith(
      expect.objectContaining({ after: "txn_cursor", customerId: ["ctm_fixture"] }),
    );

    paddleSdk.transactionsList.mockReturnValue(collection([], false));
    await expect(
      adapter.listTransactions({
        vendorCustomerId: "ctm_fixture",
        cursor: null,
        perPage: 10,
        locale: "en-US",
      }),
    ).resolves.toEqual({ items: [], nextCursor: null });

    paddleSdk.transactionsList.mockImplementation(() => {
      throw new Error("synthetic history outage");
    });
    await expectBillingError(
      adapter.listTransactions({
        vendorCustomerId: "ctm_fixture",
        cursor: null,
        perPage: 10,
        locale: "en-GB",
      }),
      "vendor_unavailable",
    );
  });

  it("returns a short-lived invoice handoff and closes read errors", async () => {
    paddleSdk.transactionInvoice.mockResolvedValue({
      url: "https://paddle-sandbox-invoice-service-pdfs.s3.amazonaws.com/invoice.pdf",
    });
    await expect(gateway().getInvoice({ vendorTransactionId: "txn_fixture" })).resolves.toEqual({
      url: "https://paddle-sandbox-invoice-service-pdfs.s3.amazonaws.com/invoice.pdf",
      expiresAt: "2026-08-29T13:00:00.000Z",
    });
    paddleSdk.transactionInvoice.mockRejectedValue(new Error("synthetic invoice outage"));
    await expectBillingError(
      gateway().getInvoice({ vendorTransactionId: "txn_fixture" }),
      "vendor_unavailable",
    );
  });

  it("finds only owner-correlated transactions by ID or bounded search", async () => {
    const transaction = {
      id: "txn_fixture",
      customerId: "ctm_fixture",
      subscriptionId: "sub_fixture",
      status: "completed",
      updatedAt: "2026-08-29T11:00:00.000Z",
      items: [{ price: null }, { price: { id: "pri_fixture" } }],
      customData: { ipxease_checkout_correlation_id: "checkout_fixture" },
    };
    paddleSdk.transactionGet.mockResolvedValue(transaction);
    const adapter = gateway();
    await expect(
      adapter.findTransaction({
        vendorCustomerId: "ctm_fixture",
        vendorTransactionId: "txn_fixture",
        checkoutCorrelationId: null,
      }),
    ).resolves.toMatchObject({
      vendorTransactionId: "txn_fixture",
      vendorPriceIds: ["pri_fixture"],
    });
    await expect(
      adapter.findTransaction({
        vendorCustomerId: "ctm_other",
        vendorTransactionId: "txn_fixture",
        checkoutCorrelationId: null,
      }),
    ).resolves.toBeNull();
    await expect(
      adapter.findTransaction({
        vendorCustomerId: null,
        vendorTransactionId: "txn_fixture",
        checkoutCorrelationId: "checkout_fixture",
      }),
    ).resolves.toMatchObject({ vendorTransactionId: "txn_fixture" });
    await expect(
      adapter.findTransaction({
        vendorCustomerId: null,
        vendorTransactionId: "txn_fixture",
        checkoutCorrelationId: "checkout_other",
      }),
    ).resolves.toBeNull();

    await expect(
      adapter.findTransaction({
        vendorCustomerId: null,
        vendorTransactionId: null,
        checkoutCorrelationId: null,
      }),
    ).resolves.toBeNull();
    paddleSdk.transactionsList.mockReturnValue(collection([transaction]));
    await expect(
      adapter.findTransaction({
        vendorCustomerId: "ctm_fixture",
        vendorTransactionId: null,
        checkoutCorrelationId: "checkout_fixture",
      }),
    ).resolves.toMatchObject({ vendorTransactionId: "txn_fixture" });
    expect(paddleSdk.transactionsList).toHaveBeenLastCalledWith({
      customerId: ["ctm_fixture"],
      perPage: 30,
      orderBy: "created_at[DESC]",
    });
    paddleSdk.transactionsList.mockReturnValue(collection([{ ...transaction, customData: null }]));
    await expect(
      adapter.findTransaction({
        vendorCustomerId: null,
        vendorTransactionId: null,
        checkoutCorrelationId: "checkout_missing",
      }),
    ).resolves.toBeNull();

    paddleSdk.transactionGet.mockRejectedValue(new Error("synthetic reconciliation outage"));
    await expectBillingError(
      adapter.findTransaction({
        vendorCustomerId: "ctm_fixture",
        vendorTransactionId: "txn_fixture",
        checkoutCorrelationId: null,
      }),
      "vendor_unavailable",
    );
  });
});

describe("Paddle Node SDK subscription mutations and webhook verification", () => {
  it("previews immediate and next subscription totals including nullable transactions", async () => {
    paddleSdk.subscriptionPreview.mockResolvedValue({
      status: "active",
      updatedAt: "2026-08-29T11:00:00.000Z",
      immediateTransaction: { details: { totals: { total: "500", currencyCode: "GBP" } } },
      nextTransaction: { details: { totals: { total: "15000", currencyCode: "GBP" } } },
      nextBilledAt: "2026-09-29T12:00:00.000Z",
    });
    const adapter = gateway();
    await expect(
      adapter.previewSubscriptionChange({
        vendorSubscriptionId: "sub_fixture",
        vendorPriceId: "pri_annual",
      }),
    ).resolves.toMatchObject({
      status: "active",
      immediateCharge: { formattedTotal: "£5.00" },
      nextCharge: { formattedTotal: "£150.00", at: "2026-09-29T12:00:00.000Z" },
    });
    expect(paddleSdk.subscriptionPreview).toHaveBeenCalledWith("sub_fixture", {
      items: [{ priceId: "pri_annual", quantity: 1 }],
      prorationBillingMode: "prorated_immediately",
      onPaymentFailure: "prevent_change",
    });

    paddleSdk.subscriptionPreview.mockResolvedValue({
      status: "active",
      updatedAt: "2026-08-29T11:00:00.000Z",
      immediateTransaction: null,
      nextTransaction: null,
      nextBilledAt: null,
    });
    await expect(
      adapter.previewSubscriptionChange({
        vendorSubscriptionId: "sub_fixture",
        vendorPriceId: "pri_annual",
      }),
    ).resolves.toMatchObject({ immediateCharge: null, nextCharge: null });

    paddleSdk.subscriptionPreview.mockResolvedValue({
      status: "active",
      updatedAt: "2026-08-29T11:00:00.000Z",
      immediateTransaction: null,
      nextTransaction: { details: { totals: { total: "15000", currencyCode: "GBP" } } },
      nextBilledAt: null,
    });
    await expect(
      adapter.previewSubscriptionChange({
        vendorSubscriptionId: "sub_fixture",
        vendorPriceId: "pri_annual",
      }),
    ).resolves.toMatchObject({ nextCharge: null });

    paddleSdk.subscriptionPreview.mockRejectedValue(new Error("synthetic preview outage"));
    await expectBillingError(
      adapter.previewSubscriptionChange({
        vendorSubscriptionId: "sub_fixture",
        vendorPriceId: "pri_annual",
      }),
      "vendor_unavailable",
    );
  });

  it("maps change, cancellation and subscription reads without trusting mutation redirects", async () => {
    paddleSdk.subscriptionUpdate.mockResolvedValue(subscriptionFixture({ tax: "300" }));
    paddleSdk.subscriptionCancel.mockResolvedValue(
      subscriptionFixture({ tax: "0", scheduledAction: null }),
    );
    paddleSdk.subscriptionGet.mockResolvedValue(
      subscriptionFixture({ recurring: false, currentPeriod: false, scheduledAction: "pause" }),
    );
    const adapter = gateway();
    await expect(
      adapter.applySubscriptionChange({
        vendorSubscriptionId: "sub_fixture",
        vendorPriceId: "pri_annual",
      }),
    ).resolves.toMatchObject({
      vendorPriceIds: ["pri_sandbox_fixture"],
      cancellationEffectiveAt: "2026-09-29T12:00:00.000Z",
      recurringTotal: { taxDisclosure: "Includes tax" },
    });
    await expect(
      adapter.cancelAtPeriodEnd({ vendorSubscriptionId: "sub_fixture" }),
    ).resolves.toMatchObject({
      cancellationEffectiveAt: null,
      recurringTotal: { taxDisclosure: "Tax calculated by Paddle" },
    });
    await expect(
      adapter.getSubscription({ vendorSubscriptionId: "sub_fixture", locale: "en-US" }),
    ).resolves.toMatchObject({
      currentPeriodEndsAt: null,
      cancellationEffectiveAt: null,
      recurringTotal: null,
    });

    paddleSdk.subscriptionUpdate.mockRejectedValue({ code: "ETIMEDOUT" });
    await expectBillingError(
      adapter.applySubscriptionChange({
        vendorSubscriptionId: "sub_fixture",
        vendorPriceId: "pri_annual",
      }),
      "ambiguous_vendor_result",
    );
    paddleSdk.subscriptionCancel.mockRejectedValue(new Error("synthetic cancel failure"));
    await expectBillingError(
      adapter.cancelAtPeriodEnd({ vendorSubscriptionId: "sub_fixture" }),
      "vendor_unavailable",
    );
    paddleSdk.subscriptionGet.mockRejectedValue(new Error("synthetic subscription outage"));
    await expectBillingError(
      adapter.getSubscription({ vendorSubscriptionId: "sub_fixture" }),
      "vendor_unavailable",
    );
  });

  it("verifies timestamped webhook bytes and closes SDK or schema failures", async () => {
    const timestamp = Math.floor(NOW.getTime() / 1_000);
    const rawBody = JSON.stringify({ event_id: "fixture-byte-authority" });
    const digest = createHmac("sha256", WEBHOOK_SECRET)
      .update(`${timestamp}:${rawBody}`, "utf8")
      .digest("hex");
    const signature = `ts=${timestamp};h1=${digest}`;
    paddleSdk.webhookUnmarshal.mockResolvedValue({
      eventId: "evt_fixture",
      eventType: "subscription.updated",
      occurredAt: NOW.toISOString(),
      notificationId: "ntf_fixture",
      data: {
        id: "sub_fixture",
        status: "active",
        customerId: "ctm_fixture",
        updatedAt: NOW.toISOString(),
        items: [{ price: { id: "pri_fixture" } }],
      },
    });
    const adapter = gateway();
    await expect(
      adapter.verifyWebhook({ rawBody, signature, receivedAt: NOW }),
    ).resolves.toMatchObject({
      event: {
        eventId: "evt_fixture",
        environment: "sandbox",
        resource: { kind: "subscription", id: "sub_fixture" },
      },
    });
    expect(paddleSdk.webhookUnmarshal).toHaveBeenCalledWith(rawBody, WEBHOOK_SECRET, signature);

    paddleSdk.webhookUnmarshal.mockRejectedValue(new Error("synthetic signature failure"));
    await expectBillingError(
      adapter.verifyWebhook({ rawBody, signature, receivedAt: NOW }),
      "webhook_invalid",
    );
    await expectBillingError(
      adapter.verifyWebhook({ rawBody, signature: "invalid", receivedAt: NOW }),
      "webhook_invalid",
    );

    paddleSdk.webhookUnmarshal.mockResolvedValue({
      eventId: "evt_fixture",
      eventType: "subscription.updated",
      occurredAt: "not-a-date",
      data: { id: "sub_fixture" },
    });
    await expectBillingError(
      adapter.verifyWebhook({ rawBody, signature, receivedAt: NOW }),
      "webhook_invalid",
    );
  });
});
