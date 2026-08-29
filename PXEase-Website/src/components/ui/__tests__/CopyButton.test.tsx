// @vitest-environment jsdom

import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";

import { CopyButton } from "../CopyButton";

const originalClipboard = Object.getOwnPropertyDescriptor(navigator, "clipboard");

afterEach(() => {
  cleanup();
  if (originalClipboard) {
    Object.defineProperty(navigator, "clipboard", originalClipboard);
  } else {
    Reflect.deleteProperty(navigator, "clipboard");
  }
  vi.restoreAllMocks();
});

describe("CopyButton", () => {
  it("copies the supplied value and announces completion", async () => {
    const writeText = vi.fn<(value: string) => Promise<void>>(() => Promise.resolve());
    Object.defineProperty(navigator, "clipboard", {
      configurable: true,
      value: { writeText },
    });

    render(<CopyButton value="ipxease_test_copy_value" />);
    fireEvent.click(screen.getByRole("button", { name: "Copy" }));

    await waitFor(() => expect(writeText).toHaveBeenCalledWith("ipxease_test_copy_value"));
    expect(screen.getByRole("status").textContent).toContain("Copied");
  });

  it("announces an unavailable clipboard without exposing the copied value", async () => {
    const onCopyError = vi.fn<() => void>();
    Reflect.deleteProperty(navigator, "clipboard");

    render(
      <CopyButton
        errorLabel="Copy unavailable. Select the value manually."
        onCopyError={onCopyError}
        value="ipxease_test_unavailable_value"
      />,
    );
    fireEvent.click(screen.getByRole("button", { name: "Copy" }));

    await waitFor(() => expect(onCopyError).toHaveBeenCalledOnce());
    expect(screen.getByRole("status")).toHaveTextContent(
      "Copy unavailable. Select the value manually.",
    );
    expect(document.body.textContent).not.toContain("ipxease_test_unavailable_value");
  });

  it("runs completion callbacks and clears its pending reset on unmount", async () => {
    const writeText = vi.fn<(value: string) => Promise<void>>(() => Promise.resolve());
    const onCopied = vi.fn<() => void>();
    const clearTimeout = vi.spyOn(window, "clearTimeout");
    Object.defineProperty(navigator, "clipboard", {
      configurable: true,
      value: { writeText },
    });

    const { unmount } = render(
      <CopyButton copiedLabel="Reference copied" onCopied={onCopied} value="synthetic-reference" />,
    );
    fireEvent.click(screen.getByRole("button", { name: "Copy" }));

    await waitFor(() => expect(onCopied).toHaveBeenCalledOnce());
    expect(screen.getByRole("button", { name: "Reference copied" })).toBeTruthy();
    const clearCallsBeforeUnmount = clearTimeout.mock.calls.length;
    unmount();
    expect(clearTimeout).toHaveBeenCalledTimes(clearCallsBeforeUnmount + 1);
  });
});
