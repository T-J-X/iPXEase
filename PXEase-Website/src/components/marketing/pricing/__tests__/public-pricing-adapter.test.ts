import { describe, expect, it } from "vitest";

import { pricingContentFixture } from "../__fixtures__/commercial-content";
import { toPublicPricingProjection } from "../public-pricing-adapter";

const offers = [
  {
    offerKey: "personal",
    billingTerm: "one_time",
    displayName: "Personal Perpetual",
    formattedTotal: "¥16,800",
    priceQualifier: "exact",
    currencyCode: "JPY",
    cadence: "once",
    taxDisclosure: { label: "Tax included where applicable.", inclusive: true },
    annualComparison: null,
    availability: "available",
  },
  {
    offerKey: "pro",
    billingTerm: "monthly",
    displayName: "Pro monthly",
    formattedTotal: "¥2,600",
    priceQualifier: "exact",
    currencyCode: "JPY",
    cadence: "month",
    taxDisclosure: { label: "Tax included where applicable.", inclusive: true },
    annualComparison: null,
    availability: "available",
  },
  {
    offerKey: "pro",
    billingTerm: "annual",
    displayName: "Pro annual",
    formattedTotal: "¥25,900",
    priceQualifier: "exact",
    currencyCode: "JPY",
    cadence: "year",
    taxDisclosure: { label: "Tax included where applicable.", inclusive: true },
    annualComparison: {
      formattedAnnualisedMonthly: "¥31,200",
      formattedSavings: "¥5,300",
    },
    availability: "available",
  },
  {
    offerKey: "business",
    billingTerm: "annual",
    displayName: "Business",
    formattedTotal: "¥129,000",
    priceQualifier: "from",
    currencyCode: "JPY",
    cadence: "year",
    taxDisclosure: { label: "Tax shown at checkout.", inclusive: null },
    annualComparison: null,
    availability: "contact_sales",
  },
] as const;

describe("toPublicPricingProjection", () => {
  it("copies W16's safe formatted values and enables only approved paid offers", () => {
    const projection = toPublicPricingProjection(
      {
        state: "success",
        source: "paddle",
        locale: "ja-JP",
        generatedAt: "2026-08-29T12:00:00.000Z",
        offers,
      },
      pricingContentFixture,
    );

    expect(projection).toMatchObject({
      state: "authoritative",
      locale: "ja-JP",
      checkoutMode: "enabled",
    });
    expect(projection.prices?.personal?.formattedTotal).toBe("¥16,800");
    expect(projection.prices?.personal?.qualifier).toBeUndefined();
    expect(projection.prices?.["pro-annual"]?.formattedTotal).toBe("¥25,900");
    expect(projection.prices?.business?.taxDisclosure).toBe("Tax shown at checkout.");
    expect(projection.prices?.business?.qualifier).toBe("from");
  });

  it("fails closed on duplicate, unknown, or incomplete offer sets", () => {
    const duplicate = toPublicPricingProjection(
      {
        state: "success",
        source: "paddle",
        locale: "en-GB",
        generatedAt: "2026-08-29T12:00:00.000Z",
        offers: [...offers, offers[0]],
      },
      pricingContentFixture,
    );

    expect(duplicate).toEqual({ checkoutMode: "disabled", state: "error" });

    const incomplete = toPublicPricingProjection(
      {
        state: "success",
        source: "paddle",
        locale: "en-GB",
        generatedAt: "2026-08-29T12:00:00.000Z",
        offers: offers.slice(0, 2),
      },
      pricingContentFixture,
    );

    expect(incomplete.state).toBe("authoritative");
    expect(incomplete.checkoutMode).toBe("disabled");

    const unsupportedCombination = toPublicPricingProjection(
      {
        state: "success",
        source: "paddle",
        locale: "en-GB",
        generatedAt: "2026-08-29T12:00:00.000Z",
        offers: [{ ...offers[3], billingTerm: "monthly" }],
      },
      pricingContentFixture,
    );

    expect(unsupportedCombination).toEqual({ checkoutMode: "disabled", state: "error" });
  });

  it.each([
    [
      {
        state: "fallback",
        source: "catalogue",
        locale: "en-GB",
        offers,
        retryAfterSeconds: 30,
      },
      "fallback",
    ],
    [
      {
        state: "unsupported_locale",
        requestedLocale: "xx-ZZ",
        supportedLocales: ["en-GB"],
      },
      "unsupported-locale",
    ],
    [{ state: "loading", locale: "en-GB" }, "fallback"],
    [{ state: "error", retryable: true, supportReference: "safe-ref" }, "error"],
  ] as const)("maps non-authoritative W16 result %# safely", (result, state) => {
    expect(toPublicPricingProjection(result, pricingContentFixture)).toEqual({
      checkoutMode: "disabled",
      state,
    });
  });
});
