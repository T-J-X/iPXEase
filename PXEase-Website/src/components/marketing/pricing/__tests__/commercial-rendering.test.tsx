import { render, screen, within } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";

// cspell:words ausgewiesen einmalig enthält Jahr Monat Steuer Steuern wird

import { BusinessPageShell } from "../../business/BusinessPageShell";
import { BusinessPrice, BusinessPriceLoading } from "../../business/BusinessPrice";
import { CheckoutAction } from "../CheckoutAction";
import { CommercialTerms } from "../CommercialTerms";
import { PricingExperience } from "../PricingExperience";
import { PricingPageShell } from "../PricingPageShell";
import { businessContentFixture, pricingContentFixture } from "../__fixtures__/commercial-content";
import {
  buildPricingPageViewModel,
  type BusinessPageContent,
  type PublicPricingProjection,
  type ResolvedPlanAction,
} from "../pricing-view-model";

const authoritativeProjection = {
  state: "authoritative",
  locale: "de-DE",
  checkoutMode: "enabled",
  prices: {
    personal: {
      formattedTotal: "119,00 €",
      cadence: "einmalig",
      taxDisclosure: "Enthält Steuern.",
    },
    "pro-monthly": {
      formattedTotal: "18,00 €",
      cadence: "pro Monat",
      taxDisclosure: "Enthält Steuern.",
    },
    "pro-annual": {
      formattedTotal: "180,00 €",
      cadence: "pro Jahr",
      taxDisclosure: "Enthält Steuern.",
    },
    business: {
      formattedTotal: "899,00 €",
      cadence: "pro Jahr",
      qualifier: "ab",
      taxDisclosure: "Steuer wird beim Checkout ausgewiesen.",
    },
  },
} as const satisfies PublicPricingProjection;

describe("commercial route composition", () => {
  it("renders the complete fallback catalogue and keeps paid actions fail-closed", () => {
    const viewModel = buildPricingPageViewModel(
      pricingContentFixture,
      { checkoutMode: "disabled", state: "fallback" },
      "annual",
    );
    const view = render(
      <PricingPageShell billingTerm="annual" content={pricingContentFixture}>
        <PricingExperience viewModel={viewModel} />
      </PricingPageShell>,
    );

    expect(
      screen.getByRole("heading", {
        level: 1,
        name: pricingContentFixture.title,
      }),
    ).toBeVisible();
    expect(screen.getByRole("radio", { name: /^Annual/u })).toBeChecked();
    expect(view.container.querySelector('[data-preview-state="fallback"]')).not.toBeNull();
    expect(screen.getByText(pricingContentFixture.previewMessages.fallback.message)).toBeVisible();
    expect(screen.queryByText(/Pricing locale:/u)).toBeNull();

    expect(screen.getByRole("button", { name: "Buy Personal" })).toBeDisabled();
    expect(screen.getByRole("button", { name: "Choose Pro" })).toBeDisabled();
    expect(view.container.querySelector('input[name="offer"]')).toBeNull();
    expect(view.container.querySelector('input[name="billingTerm"]')).toBeNull();
    expect(screen.getByRole("link", { name: "Join the trial list" })).toHaveAttribute("href", "/");
    expect(screen.getByRole("link", { name: "Discuss Business" })).toHaveAttribute(
      "href",
      "/support/contact",
    );

    const comparison = screen.getByRole("table", {
      name: pricingContentFixture.comparison.caption,
    });
    expect(within(comparison).getByRole("rowheader", { name: "Commercial rights" })).toBeVisible();
    expect(screen.getAllByText("Planned base").length).toBeGreaterThan(1);
    expect(screen.getByRole("link", { name: "Read the draft EULA status" })).toHaveAttribute(
      "href",
      "/legal/eula",
    );
    expect(screen.getByRole("link", { name: "Open Licensing Help" })).toHaveAttribute(
      "href",
      "/support/licensing",
    );
  });

  it("renders authoritative locale, tax, qualifier, and monthly source values verbatim", () => {
    const viewModel = buildPricingPageViewModel(
      pricingContentFixture,
      authoritativeProjection,
      "monthly",
    );
    const view = render(<PricingExperience viewModel={viewModel} />);

    expect(view.container.querySelector('[data-preview-state="authoritative"]')).not.toBeNull();
    expect(screen.getByText("de-DE")).toHaveAttribute("translate", "no");
    expect(view.container.textContent).toContain("119,00 €");
    expect(view.container.textContent).toContain("18,00 €");
    expect(view.container.textContent).toContain("ab899,00 €");
    expect(view.container.textContent).toContain("Steuer wird beim Checkout ausgewiesen.");
    expect(view.container.textContent).not.toContain("180,00 €");
  });

  it("renders link, disabled, unavailable-integration, and approved checkout branches safely", () => {
    const approvedCheckoutAction = vi.fn<(formData: FormData) => void>();
    const integrationUnavailableReason = "Server checkout is not connected.";
    const linkAction = {
      kind: "link",
      href: "/support",
      label: "Ask support",
    } as const satisfies ResolvedPlanAction;
    const view = render(
      <CheckoutAction
        action={linkAction}
        integrationUnavailableReason={integrationUnavailableReason}
        planId="trial"
      />,
    );

    expect(screen.getByRole("link", { name: "Ask support" })).not.toHaveAttribute(
      "aria-describedby",
    );

    const unresolvedCheckout = {
      kind: "checkout",
      label: "Buy Personal",
      offerKey: "personal",
      billingTerm: "one_time",
    } as const satisfies ResolvedPlanAction;
    view.rerender(
      <CheckoutAction
        action={unresolvedCheckout}
        integrationUnavailableReason={integrationUnavailableReason}
        planId="personal"
      />,
    );
    expect(screen.getByRole("button", { name: "Buy Personal" })).toBeDisabled();
    expect(screen.getByText(integrationUnavailableReason)).toHaveAttribute(
      "id",
      "personal-action-description",
    );
    expect(view.container.querySelector("form")).toBeNull();

    const disabledAction = {
      kind: "disabled",
      label: "Choose Pro",
      reason: "Prelaunch remains closed.",
    } as const satisfies ResolvedPlanAction;
    view.rerender(
      <CheckoutAction
        action={disabledAction}
        approvedCheckoutAction={approvedCheckoutAction}
        integrationUnavailableReason={integrationUnavailableReason}
        planId="pro"
      />,
    );
    expect(screen.getByText("Prelaunch remains closed.")).toBeVisible();

    const readyAction = {
      kind: "checkout",
      label: "Continue securely",
      offerKey: "pro",
      billingTerm: "annual",
      supportingText: "The server will revalidate this selection.",
    } as const satisfies ResolvedPlanAction;
    view.rerender(
      <CheckoutAction
        action={readyAction}
        approvedCheckoutAction={approvedCheckoutAction}
        integrationUnavailableReason={integrationUnavailableReason}
        planId="pro"
      />,
    );

    expect(screen.getByRole("button", { name: "Continue securely" })).toHaveAttribute(
      "type",
      "submit",
    );
    expect(view.container.querySelector('input[name="offer"]')).toHaveValue("pro");
    expect(view.container.querySelector('input[name="billingTerm"]')).toHaveValue("annual");
    expect(view.container.querySelector('input[name="amount"]')).toBeNull();
    expect(screen.getByText("The server will revalidate this selection.")).toBeVisible();

    const readyWithoutSupportingText = {
      kind: "checkout",
      label: "Continue securely",
      offerKey: "pro",
      billingTerm: "annual",
    } as const satisfies ResolvedPlanAction;
    view.rerender(
      <CheckoutAction
        action={readyWithoutSupportingText}
        approvedCheckoutAction={approvedCheckoutAction}
        integrationUnavailableReason={integrationUnavailableReason}
        planId="pro"
      />,
    );
    expect(screen.getByRole("button", { name: "Continue securely" })).not.toHaveAttribute(
      "aria-describedby",
    );
  });

  it("renders Business narrative, loading, optional detail, and fallback tax states", () => {
    const firstValue = businessContentFixture.values.items[0];
    const contentWithoutOneDescription: BusinessPageContent = {
      ...businessContentFixture,
      values: {
        ...businessContentFixture.values,
        items: [
          {
            id: firstValue.id,
            label: firstValue.label,
            title: firstValue.title,
          },
          ...businessContentFixture.values.items.slice(1),
        ],
      },
    };
    const viewModel = buildPricingPageViewModel(
      pricingContentFixture,
      { checkoutMode: "disabled", state: "fallback" },
      "annual",
    );
    const view = render(
      <BusinessPageShell content={contentWithoutOneDescription}>
        <BusinessPrice
          businessContent={contentWithoutOneDescription}
          pricingContent={pricingContentFixture}
          viewModel={viewModel}
        />
      </BusinessPageShell>,
    );

    expect(
      screen.getByRole("heading", {
        level: 1,
        name: businessContentFixture.title,
      }),
    ).toBeVisible();
    expect(view.container.textContent).toContain("from£749");
    expect(screen.queryByText(firstValue.description)).toBeNull();
    expect(screen.getByText(businessContentFixture.values.items[1].description)).toBeVisible();
    expect(screen.getByText(businessContentFixture.offline.limitation)).toBeVisible();
    expect(screen.getByRole("link", { name: businessContentFixture.cta.label })).toHaveAttribute(
      "href",
      businessContentFixture.cta.href,
    );

    view.rerender(
      <BusinessPriceLoading
        businessContent={businessContentFixture}
        pricingContent={pricingContentFixture}
        viewModel={viewModel}
      />,
    );
    expect(screen.getByText(pricingContentFixture.previewMessages.loading.message)).toBeVisible();
    expect(view.container.querySelector('[data-preview-state="loading"]')).not.toBeNull();
  });

  it("renders an optional term status without requiring a destination link", () => {
    render(
      <CommercialTerms
        terms={{
          ...pricingContentFixture.terms,
          items: [
            {
              ...pricingContentFixture.terms.items[0],
              statusLabel: "Pending qualified review",
            },
          ],
        }}
      />,
    );

    expect(screen.getByText("Pending qualified review")).toBeVisible();
    expect(screen.queryByRole("link")).toBeNull();
  });
});
