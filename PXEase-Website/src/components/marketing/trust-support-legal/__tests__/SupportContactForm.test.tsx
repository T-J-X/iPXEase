import { render, screen } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";

import {
  INITIAL_SUPPORT_ACTION_STATE,
  type SupportActionState,
  type SupportActionSuccess,
  type SupportFormField,
} from "@/features/support/public";
import {
  mapSecurityFailure,
  problemActionResult,
  successActionResult,
  validationActionResult,
} from "@/lib/security/safe-problem";

import { SupportContactForm } from "../SupportContactForm";

const actionHarness = vi.hoisted(() => ({
  action: vi.fn<(formData: FormData) => void>(),
  pending: false,
  state: { state: "idle" } as unknown,
}));

vi.mock("react", async (importOriginal) => {
  const actual = await importOriginal<typeof import("react")>();
  return {
    ...actual,
    useActionState: () => [actionHarness.state, actionHarness.action, actionHarness.pending],
  };
});

const REQUEST_ID = "request_test_0001";

function setActionState(state: SupportActionState, pending = false): void {
  actionHarness.state = state;
  actionHarness.pending = pending;
}

function successfulState(
  confirmation: SupportActionSuccess["confirmation"],
  supportReference?: string,
): SupportActionState {
  return successActionResult<SupportActionSuccess>(
    {
      outcome: "accepted",
      confirmation,
      ...(supportReference ? { supportReference } : {}),
    },
    REQUEST_ID,
  );
}

describe("SupportContactForm", () => {
  beforeEach(() => {
    actionHarness.action.mockReset();
    setActionState(INITIAL_SUPPORT_ACTION_STATE);
  });

  it("keeps collection blocked without rendering an enabled form", () => {
    render(<SupportContactForm enabled={false} />);

    expect(screen.getByText("Contact collection is not available yet")).toBeVisible();
    expect(screen.getByText(/No details are collected on this page/iu)).toBeVisible();
    expect(screen.queryByRole("form")).not.toBeInTheDocument();
    expect(
      screen.queryByRole("button", { name: "Submit support request" }),
    ).not.toBeInTheDocument();
  });

  it("renders a bounded enabled form with duplicate protection and a reviewed default topic", () => {
    const firstRender = render(<SupportContactForm defaultTopic="security-concern" enabled />);

    expect(screen.getByRole("combobox", { name: /What do you need help with/iu })).toHaveValue(
      "security-concern",
    );
    expect(screen.getByRole("textbox", { name: "Email address" })).toBeRequired();
    expect(screen.getByRole("textbox", { name: "Email address" })).toHaveAttribute(
      "spellcheck",
      "false",
    );
    expect(screen.getByRole("textbox", { name: "Message" })).toHaveAttribute("maxlength", "4000");
    expect(screen.getByRole("checkbox")).toHaveAttribute("value", "support-contact-v1");
    expect(screen.getByRole("link", { name: "privacy notice" })).toHaveAttribute(
      "href",
      "/legal/privacy",
    );
    expect(
      firstRender.container.querySelector<HTMLInputElement>('input[name="idempotencyKey"]')?.value,
    ).toMatch(/^[A-Za-z0-9_]+$/u);
    expect(screen.getByText(/Attachments are not accepted/iu)).toBeVisible();
    expect(
      screen.getByText(/interactive support form is omitted from print/iu),
    ).toBeInTheDocument();

    firstRender.unmount();
    const { rerender } = render(<SupportContactForm enabled />);
    expect(screen.getByRole("combobox", { name: /What do you need help with/iu })).toHaveValue("");

    setActionState(INITIAL_SUPPORT_ACTION_STATE, true);
    rerender(<SupportContactForm enabled />);
    expect(screen.getByRole("button", { name: "Submitting request…" })).toBeDisabled();
  });

  it("focuses reviewed field errors and links every summary item to its control", () => {
    const problem = mapSecurityFailure("validation_failed", REQUEST_ID);
    setActionState(
      validationActionResult<SupportFormField>(problem, {
        form: ["unsupported"],
        name: ["mismatch"],
        email: ["invalid"],
        topic: ["required"],
        message: ["too_short"],
        consent: ["invalid"],
      }),
    );

    const { rerender } = render(<SupportContactForm enabled />);

    const summary = screen
      .getByRole("heading", { name: "Check the highlighted fields" })
      .closest('[role="alert"]');
    if (!summary) throw new Error("Expected the validation error summary");
    expect(summary).toHaveFocus();
    expect(summary).toHaveTextContent("Remove unexpected fields or attachments before submitting.");
    expect(summary).toHaveTextContent("The values do not match.");
    expect(summary).toHaveTextContent("Describe the issue in at least 20 characters.");
    expect(summary.querySelector('a[href="#support-message"]')).not.toBeNull();
    expect(summary.querySelector('a[href="#support-form"]')).not.toBeNull();
    expect(screen.getByRole("textbox", { name: "Email address" })).toHaveAccessibleDescription(
      /Enter one valid email address/iu,
    );

    setActionState(
      validationActionResult<SupportFormField>(problem, {
        form: ["too_long"],
        name: ["already_used"],
        email: ["too_long"],
        topic: ["invalid"],
        message: ["unsupported"],
        consent: ["required"],
      }),
    );
    rerender(<SupportContactForm enabled />);
    expect(screen.getAllByText("This value has already been used.")).toHaveLength(2);
    expect(screen.getAllByText(/request is too large/iu)).toHaveLength(1);
    expect(screen.getAllByText(/Remove control characters/iu)).toHaveLength(2);
  });

  it("renders queued, duplicate, and delayed acknowledgement outcomes with bounded copy", () => {
    setActionState(successfulState("queued", "SUP-SYNTHETIC-0001"));
    const { rerender } = render(<SupportContactForm enabled />);

    expect(screen.getByText(/Keep reference SUP-SYNTHETIC-0001/iu)).toHaveTextContent(
      "An acknowledgement has been queued.",
    );
    expect(screen.getByRole("button", { name: "Submit support request" })).toBeDisabled();

    setActionState(successfulState("already-recorded", "SUP-SYNTHETIC-0001"));
    rerender(<SupportContactForm enabled />);
    expect(screen.getByText(/already recorded/iu)).toHaveTextContent(
      "no additional acknowledgement was queued",
    );

    setActionState(successfulState("delayed"));
    rerender(<SupportContactForm enabled />);
    expect(screen.getByText(/may be delayed/iu)).toHaveTextContent(
      "do not resubmit the same request",
    );
    expect(screen.queryByText(/Keep reference/iu)).not.toBeInTheDocument();
  });

  it("renders generic rate-limit and degraded states with only a safe reference", () => {
    setActionState(
      problemActionResult<SupportActionSuccess>(
        mapSecurityFailure("rate_limited", REQUEST_ID, { retryAfterSeconds: 120 }),
      ),
    );
    const { rerender } = render(<SupportContactForm enabled />);

    expect(screen.getByText("Try again later")).toBeVisible();
    expect(screen.getByText(`Reference ${REQUEST_ID}`)).toBeVisible();
    expect(screen.getByText(/No support-capacity or response-time promise/iu)).toBeVisible();

    setActionState(
      problemActionResult<SupportActionSuccess>(
        mapSecurityFailure("dependency_unavailable", REQUEST_ID),
      ),
    );
    rerender(<SupportContactForm enabled />);
    expect(screen.getByText("The request was not collected")).toBeVisible();
    expect(screen.getByText(`Reference ${REQUEST_ID}`)).toBeVisible();
    expect(screen.queryByText(/vendor|exception|stack/iu)).not.toBeInTheDocument();
  });
});
