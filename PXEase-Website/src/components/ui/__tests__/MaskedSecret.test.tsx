// @vitest-environment jsdom

import { cleanup, fireEvent, render, screen } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";

import { FreshAuthGate } from "../FreshAuthGate";
import { MaskedSecret } from "../MaskedSecret";

afterEach(cleanup);

describe("MaskedSecret", () => {
  it("does not accept or render a protected value in the masked state", () => {
    const onReveal = vi.fn<() => void>();
    const { container } = render(
      <MaskedSecret
        label="Licence key"
        maskedValue="•••• •••• 88BZ"
        onReveal={onReveal}
        state="masked"
      />,
    );

    expect(container.textContent).toContain("•••• •••• 88BZ");
    expect(
      container.textContent?.includes("ipxe_test_7X4M-19AQ-2KPL-88BZ"),
    ).toBe(false);
    expect(
      (
        screen.getByRole("button", {
          name: "Reveal secret",
        }) as HTMLButtonElement
      ).disabled,
    ).toBe(false);

    fireEvent.click(screen.getByRole("button", { name: "Reveal secret" }));
    expect(onReveal).toHaveBeenCalledOnce();
  });

  it("offers copy only in the revealed state", () => {
    render(
      <MaskedSecret
        label="Licence key"
        maskedValue="•••• •••• 88BZ"
        onMask={() => undefined}
        state="revealed"
        value="ipxe_test_7X4M-19AQ-2KPL-88BZ"
      />,
    );

    expect(screen.getByText("ipxe_test_7X4M-19AQ-2KPL-88BZ")).toBeTruthy();
    expect(
      (screen.getByRole("button", { name: "Copy" }) as HTMLButtonElement)
        .disabled,
    ).toBe(false);
  });
});

describe("FreshAuthGate", () => {
  it("mounts protected children only in the fresh state", () => {
    const { rerender } = render(
      <FreshAuthGate state="fresh">
        <span>Protected synthetic value</span>
      </FreshAuthGate>,
    );

    expect(screen.getByText("Protected synthetic value")).toBeTruthy();

    rerender(
      <FreshAuthGate
        action={<button type="button">Confirm identity</button>}
        state="required"
      />,
    );

    expect(screen.queryByText("Protected synthetic value")).toBeNull();
  });
});
