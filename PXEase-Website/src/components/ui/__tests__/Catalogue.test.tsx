// @vitest-environment jsdom

import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { afterAll, afterEach, beforeAll, describe, expect, it } from "vitest";

import { ComponentCatalogue } from "../catalogue/ComponentCatalogue";

const originalShowModal = Object.getOwnPropertyDescriptor(HTMLDialogElement.prototype, "showModal");
const originalClose = Object.getOwnPropertyDescriptor(HTMLDialogElement.prototype, "close");

beforeAll(() => {
  Object.defineProperty(HTMLDialogElement.prototype, "showModal", {
    configurable: true,
    value(this: HTMLDialogElement) {
      this.setAttribute("open", "");
    },
  });
  Object.defineProperty(HTMLDialogElement.prototype, "close", {
    configurable: true,
    value(this: HTMLDialogElement) {
      this.removeAttribute("open");
      this.dispatchEvent(new Event("close"));
    },
  });
});

afterEach(cleanup);

afterAll(() => {
  if (originalShowModal) {
    Object.defineProperty(HTMLDialogElement.prototype, "showModal", originalShowModal);
  } else {
    Reflect.deleteProperty(HTMLDialogElement.prototype, "showModal");
  }

  if (originalClose) {
    Object.defineProperty(HTMLDialogElement.prototype, "close", originalClose);
  } else {
    Reflect.deleteProperty(HTMLDialogElement.prototype, "close");
  }
});

describe("ComponentCatalogue", () => {
  it("renders the complete semantic, responsive, and accessibility specimen", () => {
    const { container } = render(<ComponentCatalogue />);

    expect(container.querySelector("[data-component-catalogue]")).toBeTruthy();
    expect(
      screen.getByRole("heading", {
        level: 1,
        name: "Network operations, composed as evidence.",
      }),
    ).toBeTruthy();
    const sections = [
      ...container.querySelectorAll<HTMLElement>(
        "[data-component-catalogue] > section[aria-labelledby]",
      ),
    ];
    expect(sections.map((section) => section.id)).toEqual([
      "tokens",
      "typography",
      "layout",
      "controls",
      "forms",
      "feedback",
      "sensitive",
      "marketing",
      "commerce",
    ]);
    expect(screen.getByRole("table", { name: "Synthetic qualification records" })).toBeTruthy();
    expect(screen.getByRole("table", { name: "Synthetic plan comparison" })).toBeTruthy();
    expect(screen.getByLabelText("Current password").getAttribute("autocomplete")).toBe(
      "current-password",
    );
    expect(screen.getByRole("radio", { name: /Manual review/ }).hasAttribute("checked")).toBe(true);
    expect(screen.getByText("End of catalogue", { exact: false })).toBeTruthy();
  });

  it("exercises protected-value and controlled-dialog interactions", async () => {
    render(<ComponentCatalogue />);

    fireEvent.click(screen.getByRole("button", { name: "Reveal secret" }));
    expect(screen.getByText("ipxease_test_7X4M-19AQ-2KPL-88BZ")).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "Mask again" }));
    expect(screen.queryByText("ipxease_test_7X4M-19AQ-2KPL-88BZ")).toBeNull();

    const secretAlert = screen.getByText("The secret remains masked").closest('[role="alert"]');
    if (!(secretAlert instanceof HTMLElement)) {
      throw new Error("Expected the protected-value error notice to be an alert");
    }
    fireEvent.click(within(secretAlert).getByRole("button", { name: "Try again" }));

    const accountTrigger = screen.getByRole("button", {
      name: "Open account notice",
    });
    accountTrigger.focus();
    fireEvent.click(accountTrigger);
    const accountDialog = screen.getByRole("dialog", {
      name: "Session boundary changed",
    });
    await waitFor(() => expect(accountDialog.hasAttribute("open")).toBe(true));
    fireEvent.click(screen.getByRole("button", { name: "Acknowledge" }));
    await waitFor(() => expect(accountDialog.hasAttribute("open")).toBe(false));
    await waitFor(() => expect(document.activeElement).toBe(accountTrigger));

    const destructiveTrigger = screen.getByRole("button", {
      name: "Review destructive action",
    });
    destructiveTrigger.focus();
    fireEvent.click(destructiveTrigger);
    const destructiveDialog = screen.getByRole("dialog", {
      name: "Remove the licence assignment?",
    });
    await waitFor(() => expect(destructiveDialog.hasAttribute("open")).toBe(true));
    fireEvent.click(screen.getByRole("button", { name: "Remove this licence" }));
    await waitFor(() => expect(destructiveDialog.hasAttribute("open")).toBe(false));
    await waitFor(() => expect(document.activeElement).toBe(destructiveTrigger));
  });
});
