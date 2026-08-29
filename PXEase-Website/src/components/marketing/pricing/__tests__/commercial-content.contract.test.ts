import { describe, expect, it } from "vitest";

import { pricingComparisonRows } from "@/content/pricing";

import { businessPageContent, pricingPageContent } from "../commercial-content";

describe("W03 commercial-content contract", () => {
  it("projects the owner-approved plan order, prices, and annual comparison", () => {
    expect(pricingPageContent.plans.map((plan) => plan.id)).toEqual([
      "trial",
      "personal",
      "pro",
      "business",
    ]);
    expect(pricingPageContent.fallbackPrices).toMatchObject({
      trial: { formattedTotal: "£0" },
      personal: { formattedTotal: "£99", cadence: "one time" },
      "pro-monthly": { formattedTotal: "£15", cadence: "per month" },
      "pro-annual": { formattedTotal: "£150", cadence: "per year" },
      business: {
        formattedTotal: "£749",
        cadence: "per year",
        qualifier: "from",
      },
    });
    expect(pricingPageContent.annualComparison).toEqual({
      label: "Save £30 (16.7%)",
      detail:
        "Pay annually and save £30, an explicit 16.7% against 12 monthly payments.",
    });
  });

  it("preserves entitlement boundaries and keeps all commerce unavailable", () => {
    const plans = Object.fromEntries(
      pricingPageContent.plans.map((plan) => [plan.id, plan]),
    );

    expect(plans.personal?.entitlements).toEqual(
      expect.arrayContaining([
        {
          label: "Commercial use",
          value: "Not included.",
        },
      ]),
    );
    expect(
      plans.business?.entitlements.every((right) =>
        right.value.startsWith("Planned — "),
      ),
    ).toBe(true);
    expect(pricingPageContent.commerceMode).toBe("disabled");
    expect(
      pricingPageContent.plans
        .filter((plan) => plan.id === "personal" || plan.id === "pro")
        .every((plan) => plan.action.kind === "checkout"),
    ).toBe(true);
  });

  it("projects only W03's canonical comparison rows", () => {
    const canonicalRows = pricingComparisonRows.map((row) => ({
      id: row.key,
      label: row.label,
      values: {
        business: { value: row.values.business },
        personal: { value: row.values.personal },
        pro: { value: row.values.pro },
        trial: { value: row.values.trial },
      },
    }));

    expect(pricingPageContent.comparison.rows).toEqual(canonicalRows);
  });

  it("publishes visible pricing and Business FAQs with canonical metadata", () => {
    expect(pricingPageContent.faq.items.length).toBeGreaterThan(0);
    expect(businessPageContent.faq.items.length).toBeGreaterThan(0);
    expect(pricingPageContent.metadata.title).toEqual({
      absolute: "IPXEase pricing | Trial, Personal, Pro and Business",
    });
    expect(businessPageContent.metadata.title).toEqual({
      absolute: "IPXEase Business | Planned organisation licensing",
    });
  });
});
