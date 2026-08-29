// @vitest-environment jsdom

import { cleanup, render, screen, within } from "@testing-library/react";
import { afterEach, describe, expect, it } from "vitest";

import { CheckoutAction } from "../CheckoutAction";
import { PlanComparison } from "../PlanComparison";
import { PlanSummary } from "../PlanSummary";
import { PricePreview } from "../PricePreview";

afterEach(cleanup);

describe("commerce presentation shells", () => {
  it("renders explicit price and checkout readiness states without vendor logic", () => {
    render(
      <>
        <PricePreview label="Pending price" state="loading" />
        <PricePreview
          amount="£99"
          label="Ready price"
          note="Synthetic amount for layout testing."
          state="ready"
        />
        <PricePreview
          label="Unavailable price"
          message="No approved amount is available."
          recovery={<button type="button">Choose region</button>}
          state="unavailable"
        />
        <PricePreview
          label="Failed price"
          message="The synthetic lookup failed."
          recovery={<button type="button">Retry price</button>}
          state="error"
        />
        <CheckoutAction state="pending" />
        <CheckoutAction action={<button type="button">Continue</button>} state="ready" />
        <CheckoutAction
          message="Checkout is unavailable."
          recovery={<button type="button">Review plans</button>}
          state="unavailable"
        />
        <CheckoutAction
          message="Checkout preparation failed."
          recovery={<button type="button">Retry checkout</button>}
          state="error"
        />
      </>,
    );

    expect(screen.getByText("Pending price").closest("output")).toHaveAttribute(
      "aria-busy",
      "true",
    );
    expect(screen.getByText("Ready price").parentElement).toHaveTextContent("£99");
    expect(screen.queryByText("one-time")).toBeNull();
    expect(screen.getByText("Price unavailable").closest('[role="status"]')).toBeTruthy();
    expect(screen.getByText("Price could not be loaded").closest('[role="alert"]')).toBeTruthy();
    expect(screen.getByRole("button", { name: "Choose region" })).toBeTruthy();
    expect(screen.getByRole("button", { name: "Retry price" })).toBeTruthy();
    expect(screen.getByText("Preparing checkout…").closest("output")).toHaveAttribute(
      "aria-busy",
      "true",
    );
    expect(screen.getByRole("button", { name: "Continue" })).toBeTruthy();
    expect(screen.getByRole("button", { name: "Review plans" })).toBeTruthy();
    expect(screen.getByRole("button", { name: "Retry checkout" })).toBeTruthy();
  });

  it("preserves native comparison semantics and exposes missing values", () => {
    render(
      <>
        <PlanSummary
          description="A synthetic plan without a status badge."
          name="Operator"
          price={{
            amount: "£99",
            label: "Operator price",
            note: "Not a commercial claim.",
            state: "ready",
          }}
        />
        <PlanComparison
          caption="Plan capability comparison"
          plans={[
            { id: "operator", label: "Operator" },
            { id: "team", label: "Team" },
          ]}
          rows={[
            {
              id: "records",
              label: "Device records",
              values: { operator: "1" },
            },
          ]}
        />
      </>,
    );

    expect(screen.getByText("A synthetic plan without a status badge.")).toBeTruthy();
    const comparison = screen.getByRole("table", {
      name: "Plan capability comparison",
    });
    expect(within(comparison).getAllByRole("columnheader")).toHaveLength(3);
    expect(within(comparison).getByRole("cell", { name: "Not specified" })).toHaveAttribute(
      "data-label",
      "Team",
    );
  });
});
