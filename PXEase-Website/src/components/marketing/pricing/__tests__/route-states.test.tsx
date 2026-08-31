import type { ReactElement } from "react";

import { fireEvent, render, screen } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";

import { publicProductContext } from "@/content/copy";

const routeMocks = vi.hoisted(() => ({
  businessProjection: vi.fn<(props: Readonly<Record<string, unknown>>) => ReactElement>(() => (
    <div data-testid="business-projection" />
  )),
  pricingProjection: vi.fn<(props: { billingTerm: string; content: unknown }) => ReactElement>(
    ({ billingTerm }) => <div data-billing-term={billingTerm} data-testid="pricing-projection" />,
  ),
}));

vi.mock("@/components/marketing/business/BusinessPricingProjection", () => ({
  BusinessPricingProjection: routeMocks.businessProjection,
}));
vi.mock("@/components/marketing/pricing/PricingProjection", () => ({
  PricingProjection: routeMocks.pricingProjection,
}));

import BusinessError from "../../../../app/(marketing)/business/error";
import BusinessLoading from "../../../../app/(marketing)/business/loading";
import BusinessPage, {
  metadata as businessPageMetadata,
} from "../../../../app/(marketing)/business/page";
import PricingError from "../../../../app/(marketing)/pricing/error";
import PricingLoading from "../../../../app/(marketing)/pricing/loading";
import PricingPage, { metadata as pricingMetadata } from "../../../../app/(marketing)/pricing/page";
import { businessPageContent, pricingPageContent } from "../commercial-content";

describe("commercial route modules", () => {
  it("preserves URL billing state and safely defaults unknown values to annual", async () => {
    const monthlyView = render(
      await PricingPage({
        searchParams: Promise.resolve({ billing: "monthly" }),
      }),
    );

    expect(screen.getByTestId("pricing-projection")).toHaveAttribute(
      "data-billing-term",
      "monthly",
    );
    monthlyView.unmount();

    render(
      await PricingPage({
        searchParams: Promise.resolve({ billing: "weekly" }),
      }),
    );
    expect(screen.getByTestId("pricing-projection")).toHaveAttribute("data-billing-term", "annual");
    expect(screen.getByRole("heading", { name: publicProductContext.heading })).toBeVisible();
    expect(pricingMetadata).toHaveProperty("alternates.canonical");
  });

  it("renders both complete route loading states", () => {
    const pricingView = render(<PricingLoading />);
    expect(screen.getAllByText(pricingPageContent.previewMessages.loading.message)).toHaveLength(2);
    expect(pricingView.container.querySelector('[data-preview-state="loading"]')).not.toBeNull();
    pricingView.unmount();

    const businessView = render(<BusinessLoading />);
    expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent(businessPageContent.title);
    expect(businessView.container.textContent).toContain("£749");
    expect(businessView.container.querySelector('[data-preview-state="loading"]')).not.toBeNull();
  });

  it("renders the Business route shell around its projection", () => {
    render(<BusinessPage />);

    expect(screen.getByTestId("business-projection")).toBeVisible();
    expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent(businessPageContent.title);
    expect(screen.getByRole("heading", { name: publicProductContext.heading })).toBeVisible();
    expect(businessPageMetadata).toHaveProperty("alternates.canonical");
  });

  it("exposes bounded recovery actions for pricing and Business failures", () => {
    const pricingReset = vi.fn<() => void>();
    const pricingView = render(<PricingError reset={pricingReset} />);

    expect(
      screen.getByRole("heading", {
        name: "Pricing is temporarily unavailable",
      }),
    ).toBeVisible();
    fireEvent.click(screen.getByRole("button", { name: "Try again" }));
    expect(pricingReset).toHaveBeenCalledOnce();
    expect(screen.getByRole("link", { name: "Visit support" })).toHaveAttribute("href", "/support");
    pricingView.unmount();

    const businessReset = vi.fn<() => void>();
    render(<BusinessError reset={businessReset} />);
    expect(
      screen.getByRole("heading", {
        name: "Business information is temporarily unavailable",
      }),
    ).toBeVisible();
    fireEvent.click(screen.getByRole("button", { name: "Try again" }));
    expect(businessReset).toHaveBeenCalledOnce();
  });
});
