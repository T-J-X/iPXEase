// @vitest-environment jsdom

import {
  cleanup,
  fireEvent,
  render,
  screen,
  waitFor,
} from "@testing-library/react";
import { useRef, useState } from "react";
import { afterAll, afterEach, beforeAll, describe, expect, it } from "vitest";

import { PrimaryButton } from "../Button";
import { Dialog } from "../Dialog";
import { SensitiveActionDialog } from "../SensitiveActionDialog";

afterEach(cleanup);

const originalShowModal = Object.getOwnPropertyDescriptor(
  HTMLDialogElement.prototype,
  "showModal",
);
const originalClose = Object.getOwnPropertyDescriptor(
  HTMLDialogElement.prototype,
  "close",
);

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

afterAll(() => {
  if (originalShowModal) {
    Object.defineProperty(
      HTMLDialogElement.prototype,
      "showModal",
      originalShowModal,
    );
  } else {
    Reflect.deleteProperty(HTMLDialogElement.prototype, "showModal");
  }

  if (originalClose) {
    Object.defineProperty(HTMLDialogElement.prototype, "close", originalClose);
  } else {
    Reflect.deleteProperty(HTMLDialogElement.prototype, "close");
  }
});

function DialogHarness() {
  const [open, setOpen] = useState(false);
  const triggerRef = useRef<HTMLButtonElement>(null);

  return (
    <>
      <button onClick={() => setOpen(true)} ref={triggerRef} type="button">
        Open dialog
      </button>
      <Dialog
        actions={
          <PrimaryButton onClick={() => setOpen(false)}>Continue</PrimaryButton>
        }
        description="Review the session boundary."
        onOpenChange={setOpen}
        open={open}
        returnFocusRef={triggerRef}
        title="Session changed"
      >
        <p>Protected action context.</p>
      </Dialog>
    </>
  );
}

function SensitiveDialogHarness() {
  const [open, setOpen] = useState(false);
  const triggerRef = useRef<HTMLButtonElement>(null);

  return (
    <>
      <button onClick={() => setOpen(true)} ref={triggerRef} type="button">
        Review removal
      </button>
      <SensitiveActionDialog
        confirmLabel="Remove licence"
        consequences={[
          {
            content: "The selected device will lose access.",
            id: "device-access",
          },
        ]}
        description="Review the synthetic consequence."
        onConfirm={() => setOpen(false)}
        onOpenChange={setOpen}
        open={open}
        returnFocusRef={triggerRef}
        title="Remove assignment?"
      />
    </>
  );
}

describe("Dialog", () => {
  it("labels the native modal and restores focus after Escape cancellation", async () => {
    render(<DialogHarness />);

    const trigger = screen.getByRole("button", { name: "Open dialog" });
    trigger.focus();
    fireEvent.click(trigger);

    const dialog = await screen.findByRole("dialog", {
      name: "Session changed",
    });

    await waitFor(() => expect(dialog.hasAttribute("open")).toBe(true));
    await waitFor(() =>
      expect(document.activeElement).toBe(
        screen.getByRole("button", { name: "Close" }),
      ),
    );

    fireEvent(dialog, new Event("cancel", { cancelable: true }));

    await waitFor(() => expect(dialog.hasAttribute("open")).toBe(false));
    await waitFor(() => expect(document.activeElement).toBe(trigger));
  });

  it("puts initial focus on the safe action in a sensitive confirmation", async () => {
    render(<SensitiveDialogHarness />);

    const trigger = screen.getByRole("button", { name: "Review removal" });
    fireEvent.click(trigger);

    const dialog = await screen.findByRole("dialog", {
      name: "Remove assignment?",
    });

    await waitFor(() => expect(dialog.hasAttribute("open")).toBe(true));
    await waitFor(() =>
      expect(document.activeElement).toBe(
        screen.getByRole("button", { name: "Cancel" }),
      ),
    );
    expect(screen.getByRole("button", { name: "Remove licence" })).toBeTruthy();

    fireEvent(dialog, new Event("cancel", { cancelable: true }));
    await waitFor(() => expect(document.activeElement).toBe(trigger));
  });
});
