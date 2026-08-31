import { fireEvent, render, screen, within } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";

// cspell:words ausgewiesen einmalig enthält Jahr Monat Steuer Steuern wird

import { publicProductContext } from "@/content/copy";

import { BusinessPageShell } from "../../business/BusinessPageShell";
import { BusinessPrice, BusinessPriceLoading } from "../../business/BusinessPrice";
import { CheckoutAction } from "../CheckoutAction";
import { CommercialTerms } from "../CommercialTerms";
import { PricingExperience } from "../PricingExperience";
import { PricingPageShell } from "../PricingPageShell";
import { businessContentFixture, pricingContentFixture } from "../__fixtures__/commercial-content";
import {
  buildPricingPageViewModel,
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
      <PricingPageShell content={pricingContentFixture}>
        <PricingExperience viewModel={viewModel} />
      </PricingPageShell>,
    );

    expect(
      screen.getByRole("heading", {
        level: 1,
        name: pricingContentFixture.title,
      }),
    ).toBeVisible();
    expect(
      screen.getByRole("heading", { level: 2, name: publicProductContext.heading }),
    ).toBeVisible();
    for (const boundary of publicProductContext.boundaries) {
      expect(screen.getByText(boundary.body)).toBeVisible();
    }
    expect(view.container.textContent).not.toContain("claim-");

    expect(screen.getByRole("radio", { name: /^Annual/u })).toBeChecked();
    expect(screen.getByRole("radio", { name: /^Monthly/u })).not.toBeChecked();
    expect(screen.getByRole("radio", { name: /^Annual/u }).closest("form")).toHaveAttribute(
      "action",
      "/pricing#pro-plan",
    );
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

    expect(screen.queryByRole("table")).toBeNull();
    expect(
      view.container.querySelectorAll('dl[aria-label$="primary licence boundaries"]'),
    ).toHaveLength(4);
    expect(
      view.container.querySelectorAll('dl[aria-label$="additional licence boundaries"]'),
    ).toHaveLength(4);
    expect(
      view.container.querySelectorAll('ol[aria-label="Plans and licence boundaries"]'),
    ).toHaveLength(1);

    const proPlan = view.container.querySelector("#pro-plan");
    if (!(proPlan instanceof HTMLElement)) {
      throw new TypeError("Expected the Pro register record to render.");
    }
    expect(within(proPlan).getByText("Commercial rights")).toBeVisible();
    expect(within(proPlan).getByText("Included")).toBeVisible();
    expect(within(proPlan).getByText("Annual comparison")).toBeVisible();
    for (const supportLabel of within(proPlan).getAllByText("Support")) {
      expect(supportLabel).not.toBeVisible();
    }
    fireEvent.click(within(proPlan).getByText("Full Pro rights and terms"));
    for (const supportLabel of within(proPlan).getAllByText("Support")) {
      expect(supportLabel).toBeVisible();
    }
    expect(within(proPlan).getByText("Standard email; no promised response time")).toBeVisible();
    expect(screen.getAllByText("Planned base")).toHaveLength(2);

    expect(screen.getAllByText(pricingContentFixture.commerceUnavailableReason)).toHaveLength(1);
    expect(screen.getByRole("button", { name: "Buy Personal" })).toHaveAttribute(
      "aria-describedby",
      "commercial-register-availability",
    );

    expect(view.container.querySelectorAll("details")).toHaveLength(12);
    expect(screen.getByText("Commercial use by one person.")).toBeInTheDocument();
    fireEvent.click(screen.getByLabelText("Read Personal version right"));
    expect(screen.getByRole("link", { name: "Read the draft EULA status" })).toHaveAttribute(
      "href",
      "/legal/eula",
    );
    fireEvent.click(screen.getByText("When does the 14-day trial start?"));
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
    const viewModel = buildPricingPageViewModel(
      pricingContentFixture,
      { checkoutMode: "disabled", state: "fallback" },
      "annual",
    );
    const view = render(
      <BusinessPageShell content={businessContentFixture}>
        <BusinessPrice
          businessContent={businessContentFixture}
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
    expect(
      screen.getByRole("heading", { level: 2, name: publicProductContext.heading }),
    ).toBeVisible();
    expect(view.container.textContent).toContain("from£749");
    expect(view.container.textContent).not.toContain("claim-");
    expect(screen.getByText(businessContentFixture.controlLedger.rows[0].value)).toBeVisible();
    expect(screen.queryByText(businessContentFixture.values.items[0].description)).toBeNull();
    expect(screen.getByText(businessContentFixture.offline.limitation)).toBeVisible();
    expect(
      screen.getByRole("heading", { level: 2, name: businessContentFixture.procurement.title }),
    ).toBeVisible();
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
