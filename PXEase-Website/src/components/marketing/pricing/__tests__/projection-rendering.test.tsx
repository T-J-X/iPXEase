import { render, screen } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";

import type { PricingPageContent, PublicPricingProjection } from "../pricing-view-model";

const projectionMocks = vi.hoisted(() => ({
  load: vi.fn<(content: PricingPageContent) => Promise<PublicPricingProjection>>(),
}));

vi.mock("../load-public-pricing", () => ({
  loadPublicPricingProjection: projectionMocks.load,
}));

import { BusinessPricingProjection } from "../../business/BusinessPricingProjection";
import { PricingProjection } from "../PricingProjection";
import { businessContentFixture, pricingContentFixture } from "../__fixtures__/commercial-content";

describe("commercial pricing projections", () => {
  it("builds and renders the pricing experience from the safe projection", async () => {
    projectionMocks.load.mockImplementation(async () => ({
      checkoutMode: "disabled",
      state: "unsupported-locale",
    }));

    render(
      await PricingProjection({
        billingTerm: "monthly",
        content: pricingContentFixture,
      }),
    );

    expect(
      screen.getByText(pricingContentFixture.previewMessages["unsupported-locale"].message),
    ).toBeVisible();
    expect(screen.getByText("£15")).toBeVisible();
    expect(screen.getByRole("button", { name: "Choose Pro" })).toBeDisabled();
    expect(projectionMocks.load).toHaveBeenCalledWith(pricingContentFixture);
  });

  it("builds and renders the Business price from a fail-closed projection", async () => {
    projectionMocks.load.mockImplementation(async () => ({
      checkoutMode: "disabled",
      state: "error",
    }));

    render(
      await BusinessPricingProjection({
        businessContent: businessContentFixture,
        pricingContent: pricingContentFixture,
      }),
    );

    expect(screen.getByText(pricingContentFixture.previewMessages.error.message)).toBeVisible();
    expect(screen.getByText("£749")).toBeVisible();
    expect(screen.getByText(businessContentFixture.priceContext)).toBeVisible();
    expect(projectionMocks.load).toHaveBeenCalledWith(pricingContentFixture);
  });
});
