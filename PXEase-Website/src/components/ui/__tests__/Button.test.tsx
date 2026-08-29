// @vitest-environment jsdom

import { cleanup, fireEvent, render, screen } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";

import { PrimaryButton, SecondaryButton } from "../Button";
import { LinkButton } from "../LinkButton";
import { Tooltip } from "../Tooltip";

afterEach(cleanup);

describe("control states", () => {
  it("announces pending state without exposing an actionable button", () => {
    render(
      <PrimaryButton isPending pendingLabel="Verifying…">
        Verify release
      </PrimaryButton>,
    );

    const button = screen.getByRole("button", { name: "Verifying…" });

    expect((button as HTMLButtonElement).disabled).toBe(true);
    expect(button.getAttribute("aria-busy")).toBe("true");
    expect(screen.getByRole("status").textContent).toContain("Verifying…");
  });

  it("defaults buttons to type button", () => {
    render(<SecondaryButton>Inspect evidence</SecondaryButton>);

    expect(screen.getByRole("button").getAttribute("type")).toBe("button");
  });

  it("removes disabled links from navigation and tab order", () => {
    const onClick = vi.fn<() => void>();

    render(
      <LinkButton disabled href="/protected" onClick={onClick}>
        Protected route
      </LinkButton>,
    );

    const link = screen.getByText("Protected route");

    expect(link.hasAttribute("href")).toBe(false);
    expect(link.getAttribute("aria-disabled")).toBe("true");
    expect(link.getAttribute("tabindex")).toBe("-1");

    fireEvent.click(link);
    expect(onClick).not.toHaveBeenCalled();
  });

  it("merges tooltip descriptions onto a named trigger", () => {
    render(
      <>
        <span id="existing-description">Existing description</span>
        <Tooltip content="More context" id="more-context">
          <button aria-describedby="existing-description" type="button">
            Inspect signal
          </button>
        </Tooltip>
      </>,
    );

    expect(
      screen
        .getByRole("button", { name: "Inspect signal" })
        .getAttribute("aria-describedby"),
    ).toBe("existing-description more-context");
    expect(screen.getByRole("tooltip").textContent).toContain("More context");
  });
});
