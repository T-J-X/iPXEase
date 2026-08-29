import { describe, expect, it } from "vitest";

import { pricingContentFixture } from "../__fixtures__/commercial-content";
import {
  buildPricingPageViewModel,
  parseBillingTerm,
  type PricingPageContent,
  type PublicPricingProjection,
} from "../pricing-view-model";

const completePaddleProjection = {
  state: "authoritative",
  locale: "de-DE",
  checkoutMode: "enabled",
  prices: {
    personal: {
      formattedTotal: "119,00 €",
      cadence: "einmalig",
      taxDisclosure: "Enthält anwendbare Steuern.",
    },
    "pro-monthly": {
      formattedTotal: "18,00 €",
      cadence: "pro Monat",
      taxDisclosure: "Enthält anwendbare Steuern.",
    },
    "pro-annual": {
      formattedTotal: "180,00 €",
      cadence: "pro Jahr",
      taxDisclosure: "Enthält anwendbare Steuern.",
    },
    business: {
      formattedTotal: "899,00 €",
      cadence: "pro Jahr",
      qualifier: "ab",
      taxDisclosure: "Steuer wird beim Checkout ausgewiesen.",
    },
  },
} as const satisfies PublicPricingProjection;

describe("parseBillingTerm", () => {
  it("preserves the two URL-owned states and defaults safely to annual", () => {
    expect(parseBillingTerm("monthly")).toBe("monthly");
    expect(parseBillingTerm("annual")).toBe("annual");
    expect(parseBillingTerm("weekly")).toBe("annual");
    expect(parseBillingTerm(["monthly", "annual"])).toBe("monthly");
    expect(parseBillingTerm(undefined)).toBe("annual");
  });
});

describe("buildPricingPageViewModel", () => {
  it("renders Paddle-formatted totals and tax labels verbatim", () => {
    const model = buildPricingPageViewModel(
      pricingContentFixture,
      completePaddleProjection,
      "annual",
    );

    expect(model.preview.state).toBe("authoritative");
    expect(model.preview.locale).toBe("de-DE");
    expect(model.prices.personal.formattedTotal).toBe("119,00 €");
    expect(model.prices["pro-annual"].formattedTotal).toBe("180,00 €");
    expect(model.prices.business.taxDisclosure).toBe(
      "Steuer wird beim Checkout ausgewiesen.",
    );
    expect(model.plans.find((plan) => plan.id === "pro")?.price).toEqual(
      model.prices["pro-annual"],
    );
  });

  it("selects source-authored monthly and annual values without arithmetic", () => {
    const monthly = buildPricingPageViewModel(
      pricingContentFixture,
      { checkoutMode: "disabled", state: "fallback" },
      "monthly",
    );
    const annual = buildPricingPageViewModel(
      pricingContentFixture,
      { checkoutMode: "disabled", state: "fallback" },
      "annual",
    );

    expect(
      monthly.plans.find((plan) => plan.id === "pro")?.price.formattedTotal,
    ).toBe("£15");
    expect(
      annual.plans.find((plan) => plan.id === "pro")?.price.formattedTotal,
    ).toBe("£150");
    expect(annual.content.annualComparison.detail).toContain("£30");
    expect(annual.content.annualComparison.detail).toContain("16.7%");
  });

  it.each(["fallback", "unsupported-locale", "error"] as const)(
    "uses the complete static catalogue for %s",
    (state) => {
      const model = buildPricingPageViewModel(
        pricingContentFixture,
        { checkoutMode: "disabled", state },
        "annual",
      );

      expect(model.preview.state).toBe(state);
      expect(model.prices.personal.formattedTotal).toBe("£99");
      expect(model.prices.business.formattedTotal).toBe("£749");
      expect(
        Object.values(model.prices).every(
          (price) => price.source === "catalogue",
        ),
      ).toBe(true);
    },
  );

  it("rejects an incomplete authoritative projection as an error", () => {
    const {
      business,
      personal,
      "pro-monthly": proMonthly,
    } = completePaddleProjection.prices;
    const projection = {
      ...completePaddleProjection,
      prices: {
        business,
        personal,
        "pro-monthly": proMonthly,
      },
    } satisfies PublicPricingProjection;
    const model = buildPricingPageViewModel(
      pricingContentFixture,
      projection,
      "annual",
    );

    expect(model.preview.state).toBe("error");
    expect(model.prices["pro-annual"].formattedTotal).toBe("£150");
  });

  it("keeps all paid actions disabled while W03 is prelaunch", () => {
    const model = buildPricingPageViewModel(
      pricingContentFixture,
      completePaddleProjection,
      "monthly",
    );

    expect(
      model.plans.find((plan) => plan.id === "personal")?.action.kind,
    ).toBe("disabled");
    expect(model.plans.find((plan) => plan.id === "pro")?.action.kind).toBe(
      "disabled",
    );
  });

  it("exposes only stable offer and term keys after both producers enable commerce", () => {
    const enabledContent: PricingPageContent = {
      ...pricingContentFixture,
      commerceMode: "enabled",
    };
    const model = buildPricingPageViewModel(
      enabledContent,
      completePaddleProjection,
      "monthly",
    );
    const personal = model.plans.find((plan) => plan.id === "personal")?.action;
    const pro = model.plans.find((plan) => plan.id === "pro")?.action;

    expect(personal).toMatchObject({
      kind: "checkout",
      offerKey: "personal",
      billingTerm: "one_time",
    });
    expect(pro).toMatchObject({
      kind: "checkout",
      offerKey: "pro",
      billingTerm: "monthly",
    });
  });

  it("keeps all four plan records and every required comparison boundary", () => {
    const planIds = pricingContentFixture.plans.map((plan) => plan.id);
    const rowIds = pricingContentFixture.comparison.rows.map((row) => row.id);

    expect(planIds).toEqual(["trial", "personal", "pro", "business"]);
    expect(rowIds).toEqual(
      expect.arrayContaining([
        "people",
        "macs",
        "commercial",
        "updates",
        "organisation",
        "activation-transfers",
        "offline",
        "support",
        "procurement",
      ]),
    );
  });
});
