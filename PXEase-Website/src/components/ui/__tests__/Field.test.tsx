// @vitest-environment jsdom

import { cleanup, fireEvent, render, screen } from "@testing-library/react";
import { afterEach, describe, expect, it } from "vitest";

import { PasswordField } from "../PasswordField";
import { TextField } from "../Field";

afterEach(cleanup);

describe("Field composition", () => {
  it("associates label, hint, and error with a text control", () => {
    render(
      <TextField
        autoComplete="email"
        error="Enter a valid email address."
        hint="Use the account email."
        id="account-email"
        label="Email address"
        name="email"
        type="email"
      />,
    );

    const input = screen.getByLabelText("Email address");
    const describedBy = input.getAttribute("aria-describedby")?.split(" ");

    expect(input.getAttribute("id")).toBe("account-email");
    expect(input.getAttribute("aria-invalid")).toBe("true");
    expect(describedBy).toEqual(
      expect.arrayContaining(["account-email-hint", "account-email-error"]),
    );
  });

  it("keeps the password input as the only element with the field id", () => {
    const { container } = render(
      <PasswordField
        hint="Use the password for this account."
        id="account-password"
        name="password"
        purpose="current"
      />,
    );

    const input = screen.getByLabelText("Password");
    const reveal = screen.getByRole("button", { name: "Show password" });

    expect(container.querySelectorAll("#account-password")).toHaveLength(1);
    expect(input.getAttribute("id")).toBe("account-password");
    expect(input.getAttribute("type")).toBe("password");
    expect(reveal.getAttribute("aria-controls")).toBe("account-password");
    expect(reveal.parentElement?.hasAttribute("id")).toBe(false);

    fireEvent.click(reveal);

    expect(input.getAttribute("type")).toBe("text");
    expect(
      screen
        .getByRole("button", { name: "Hide password" })
        .getAttribute("aria-pressed"),
    ).toBe("true");
    expect(container.querySelectorAll("#account-password")).toHaveLength(1);
  });
});
