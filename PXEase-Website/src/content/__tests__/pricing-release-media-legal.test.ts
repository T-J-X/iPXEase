import { describe, expect, it } from "vitest";

import { getApprovedLegalDocument, legalDocumentSchema, legalDocuments } from "../legal";
import {
  getApprovedMediaForRoute,
  getMediaPresentationForRoute,
  listReviewedScreenshots,
} from "../media";
import {
  getPricingOffers,
  paddleCataloguePlaceholders,
  pricingComparisonRows,
  pricingPlans,
  proAnnualComparison,
} from "../pricing";
import {
  currentApprovedRelease,
  currentReleaseState,
  getCurrentReleasePresentation,
  listReleaseNotes,
  resolveReleaseCta,
} from "../releases";

const FREEZE_TIME = new Date("2026-08-29T12:00:00+01:00");

describe("owner-approved pricing", () => {
  it("locks the four plan keys and source amounts", () => {
    expect(Object.keys(pricingPlans)).toEqual(["trial", "personal", "pro", "business"]);
    expect(pricingPlans.trial.fallbackPrices[0]?.amountMinor).toBe(0);
    expect(pricingPlans.personal.fallbackPrices[0]?.amountMinor).toBe(9_900);
    expect(pricingPlans.pro.fallbackPrices.map((price) => price.amountMinor)).toEqual([
      1_500,
      15_000,
    ]);
    expect(pricingPlans.business.fallbackPrices[0]?.amountMinor).toBe(74_900);
    expect(Object.values(pricingPlans).every((plan) => plan.checkoutEnabled === false)).toBe(true);
  });

  it("keeps the Pro annual comparison exact and source-authored", () => {
    expect(proAnnualComparison.method).toBe("source-authored-owner-decision");
    expect(proAnnualComparison.savingDisplay).toBe("£30");
    expect(proAnnualComparison.savingPercentDisplay).toBe("16.7%");
    expect(
      proAnnualComparison.monthlyEquivalentAnnualAmountMinor -
        proAnnualComparison.annualAmountMinor,
    ).toBe(proAnnualComparison.savingAmountMinor);
  });

  it("contains no live-looking Paddle identifiers", () => {
    for (const item of paddleCataloguePlaceholders) {
      for (const reference of Object.values(item.references)) {
        expect(reference.productId).toBeNull();
        expect(reference.priceId).toBeNull();
        expect(reference.productIdPlaceholder).toMatch(/^PADDLE_(SANDBOX|LIVE)_/);
        expect(reference.priceIdPlaceholder).toMatch(/^PADDLE_(SANDBOX|LIVE)_/);
      }
    }
  });

  it("does not expose planned Business rights as included", () => {
    expect(pricingPlans.business.rights.every((right) => right.delivery === "planned")).toBe(
      true,
    );
  });

  it("owns the full transfer, support and procurement comparison", () => {
    const rows = new Map(pricingComparisonRows.map((row) => [row.key, row.values]));

    expect(rows.get("activation-transfers")).toEqual({
      trial: "Not specified",
      personal: "Not specified",
      pro: "Not specified",
      business: "Audited and rate-limited (planned)",
    });
    expect(rows.get("support")).toEqual({
      trial: "Not specified",
      personal: "Not specified",
      pro: "Standard email; no promised response time",
      business: "Priority handling planned; no promised response time",
    });
    expect(rows.get("procurement")).toEqual({
      trial: "Not included",
      personal: "Not included",
      pro: "Not included",
      business: "Invoice and purchase-order path (planned)",
    });
  });

  it("returns Home-safe summaries instead of full pricing-only disclosures", () => {
    const offers = getPricingOffers("home-summary");
    expect(offers).toHaveLength(4);
    expect(offers.every((offer) => offer.claimIds.length === 1)).toBe(true);
    expect(offers.every((offer) => offer.checkoutEnabled === false)).toBe(true);
  });
});

describe("release and media fail-closed state", () => {
  it("keeps the current release in prelaunch with no download", () => {
    expect(currentReleaseState.state).toBe("prelaunch");
    expect(currentApprovedRelease).toBeNull();
    expect(getCurrentReleasePresentation()).toMatchObject({
      state: "prelaunch",
      ctaEnabled: false,
      ctaOperationalStatus: "pending-double-opt-in-integration",
      downloadAvailable: false,
      approvedRelease: null,
    });
    expect(() => resolveReleaseCta("available", null)).toThrow(
      "requires an approved release manifest",
    );
  });

  it("hides draft release notes from public listing", () => {
    expect(listReleaseNotes()).toEqual([]);
    expect(listReleaseNotes({ includeDrafts: true })).toHaveLength(1);
  });

  it("returns the reviewed conceptual Home preview and labels its scope", () => {
    const media = getApprovedMediaForRoute("/", "home-primary", FREEZE_TIME);
    expect(media).toMatchObject({
      kind: "product-preview",
      approvalScope: "concept-only",
      sourcePath: null,
      reviewStatus: "reviewed",
    });
    expect(listReviewedScreenshots(FREEZE_TIME)).toEqual([]);
  });

  it("returns source-owned unavailable content after media approval expires", () => {
    expect(
      getMediaPresentationForRoute(
        "/",
        "home-primary",
        new Date("2026-10-01T00:00:00+01:00"),
      ),
    ).toMatchObject({ status: "unavailable", media: null });
  });
});

describe("legal publication gate", () => {
  it("keeps every placeholder draft and unpublishable", () => {
    expect(legalDocuments.every((document) => document.status === "draft")).toBe(true);
    expect(legalDocuments.every((document) => document.qualifiedApprover === null)).toBe(true);
    expect(getApprovedLegalDocument("privacy", FREEZE_TIME)).toBeNull();
  });

  it("rejects approved legal records without a named qualified approver and dates", () => {
    const draft = legalDocuments.at(0);
    if (!draft) throw new Error("Missing legal draft fixture");
    expect(() =>
      legalDocumentSchema.parse({
        ...draft,
        status: "approved",
      }),
    ).toThrow();
  });
});
