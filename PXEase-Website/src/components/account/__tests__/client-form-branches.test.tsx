import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

// cspell:words Faccount Fbilling

import { TextField } from "@/components/ui/Field";
import {
  createSafeProblem,
  problemActionResult,
  successActionResult,
  validationActionResult,
} from "@/lib/security/safe-problem";

const mocks = vi.hoisted(() => ({
  refresh: vi.fn<() => void>(),
}));

vi.mock("next/navigation", () => ({
  useRouter: () => ({ refresh: mocks.refresh }),
}));

import { fieldIssueMessage } from "../account-action-field-errors";
import { AccountActionForm } from "../account-action-form";
import { CancellationPreviewControl, PlanChangePreviewControl } from "../billing-preview-controls";
import type {
  AccountFormAction,
  CancellationPreviewViewModel,
  PlanChangePreviewViewModel,
} from "../types";

afterEach(() => cleanup());

beforeEach(() => vi.clearAllMocks());

function containingForm(element: HTMLElement): HTMLFormElement {
  const form = element.closest("form");
  if (form === null) {
    throw new Error("Expected control to be inside a form");
  }
  return form;
}

const ordinarySuccessAction: AccountFormAction = async () =>
  successActionResult({ completed: true, refresh: "none" }, "form-success-0002");

const confirmationValidationAction: AccountFormAction = async () =>
  validationActionResult(createSafeProblem("validation_failed", "form-validation-0002"), {
    confirmation: ["invalid"],
  });

const pendingBillingAction: AccountFormAction = async () =>
  problemActionResult(
    createSafeProblem("temporarily_unavailable", "form-pending-0001", {
      retryAfterSeconds: 20,
    }),
  );

const applySuccessAction: AccountFormAction = async () =>
  successActionResult({ completed: true, refresh: "required" }, "plan-apply-0001");

const nullablePlanPreviewAction: AccountFormAction<PlanChangePreviewViewModel> = async () =>
  successActionResult(
    {
      chargeNow: null,
      chargeNowTaxDisclosure: null,
      effectiveAt: "2030-01-15T10:30:00.000Z",
      expiresAt: "2030-01-15T10:35:00.000Z",
      nextCharge: null,
      nextChargeAt: null,
      nextChargeTaxDisclosure: null,
      targetLabel: "Synthetic Personal",
      targetOffer: "personal:one_time",
    },
    "plan-preview-0002",
  );

const planValidationAction: AccountFormAction<PlanChangePreviewViewModel> = async () =>
  validationActionResult(createSafeProblem("validation_failed", "plan-validation-0001"), {
    targetOffer: ["required"],
  });

const cancellationPreviewSuccessAction: AccountFormAction<
  CancellationPreviewViewModel
> = async () =>
  successActionResult(
    {
      accessEndsAt: "2030-02-15T10:30:00.000Z",
      effectiveAt: "2030-02-15T10:30:00.000Z",
      expiresAt: "2030-01-15T10:35:00.000Z",
    },
    "cancel-preview-0001",
  );

describe("interactive account action forms", () => {
  it.each([
    ["primary", "Save"],
    ["quiet", "Continue"],
    ["danger", "Delete"],
  ] as const)(
    "submits the %s variant and refreshes an authoritative success",
    async (variant, label) => {
      const action: AccountFormAction = vi.fn<AccountFormAction>(async () =>
        successActionResult({ completed: true, refresh: "required" }, "form-success-0001"),
      );
      render(
        <AccountActionForm
          action={action}
          pendingLabel="Working…"
          submitLabel={label}
          variant={variant}
        />,
      );

      fireEvent.submit(containingForm(screen.getByRole("button", { name: label })));
      expect(await screen.findByText("The action completed.")).toBeTruthy();
      await waitFor(() => expect(mocks.refresh).toHaveBeenCalledOnce());
    },
  );

  it("does not refresh when a successful action explicitly reports no refresh", async () => {
    render(
      <AccountActionForm
        action={ordinarySuccessAction}
        pendingLabel="Working…"
        submitLabel="Save without refresh"
      />,
    );
    fireEvent.submit(containingForm(screen.getByRole("button", { name: "Save without refresh" })));
    expect(await screen.findByText("The action completed.")).toBeTruthy();
    expect(mocks.refresh).not.toHaveBeenCalled();
  });

  it("retains stable context without refreshing conflict or ordinary error outcomes", async () => {
    const conflict = problemActionResult(createSafeProblem("conflict", "form-conflict-0001"));
    const unavailable = problemActionResult(
      createSafeProblem("temporarily_unavailable", "form-error-0001"),
    );
    const action: AccountFormAction = vi
      .fn<AccountFormAction>()
      .mockResolvedValueOnce(conflict)
      .mockResolvedValueOnce(unavailable);
    render(<AccountActionForm action={action} pendingLabel="Working…" submitLabel="Try action" />);

    const form = containingForm(screen.getByRole("button", { name: "Try action" }));
    fireEvent.submit(form);
    await screen.findByText("form-conflict-0001");
    fireEvent.submit(form);
    await screen.findByText("form-error-0001");
    expect(mocks.refresh).not.toHaveBeenCalled();
  });

  it("associates, deduplicates and focuses allowlisted field errors", async () => {
    const validation = validationActionResult(
      createSafeProblem("validation_failed", "form-validation-0001"),
      {
        displayName: ["required", "required", "too_short"],
        unknownProducerField: ["invalid"],
      },
    );
    const action: AccountFormAction = async () => validation;
    render(
      <AccountActionForm action={action} pendingLabel="Checking…" submitLabel="Validate">
        Plain text
        <span>Non-field element</span>
        <input name="nativeInput" />
        <TextField autoComplete="name" id="display-name" label="Display name" name="displayName" />
        <TextField autoComplete="off" id="unmapped-field" label="Unmapped" name="unmappedField" />
      </AccountActionForm>,
    );

    fireEvent.submit(containingForm(screen.getByRole("button", { name: "Validate" })));
    await screen.findByLabelText("Display name");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByLabelText("Display name")));
    const input = screen.getByLabelText("Display name");
    expect(input.getAttribute("aria-invalid")).toBe("true");
    expect(screen.getAllByText(/Complete this required field/u)).toHaveLength(2);
    expect(screen.queryByText(/unknownProducerField/u)).toBeNull();
  });

  it("renders non-link validation summaries for action-only fields", async () => {
    render(
      <AccountActionForm
        action={confirmationValidationAction}
        pendingLabel="Checking…"
        submitLabel="Confirm"
      />,
    );
    fireEvent.submit(containingForm(screen.getByRole("button", { name: "Confirm" })));
    expect(await screen.findByText(/Confirmation: Enter a valid value/u)).toBeTruthy();
    expect(screen.queryByRole("link", { name: /Confirmation/u })).toBeNull();
  });

  it("disables replay while an ambiguous billing operation is reconciling", async () => {
    render(
      <AccountActionForm
        action={pendingBillingAction}
        pendingLabel="Applying…"
        submitLabel="Apply change"
      />,
    );
    const button = screen.getByRole("button", { name: "Apply change" });
    fireEvent.submit(containingForm(button));
    expect(await screen.findByText(/Do not submit it again/u)).toBeTruthy();
    expect(button.hasAttribute("disabled")).toBe(true);
  });

  it("maps every reviewed field issue and handles absent issue arrays", () => {
    expect(fieldIssueMessage(undefined)).toBeUndefined();
    expect(fieldIssueMessage([])).toBeUndefined();
    expect(
      fieldIssueMessage([
        "required",
        "invalid",
        "too_short",
        "too_long",
        "mismatch",
        "already_used",
        "unsupported",
        "required",
      ]),
    ).toContain("That value is not supported.");
  });
});

describe("interactive billing preview controls", () => {
  it("renders a complete plan preview and server-memory confirmation envelope", async () => {
    const preview: PlanChangePreviewViewModel = {
      chargeNow: "£5.00",
      chargeNowTaxDisclosure: "Tax included",
      effectiveAt: "2030-01-15T10:30:00.000Z",
      expiresAt: "2030-01-15T10:35:00.000Z",
      nextCharge: "£10.00",
      nextChargeAt: "2030-02-15T10:30:00.000Z",
      nextChargeTaxDisclosure: "Tax included",
      targetLabel: "Synthetic Pro monthly",
      targetOffer: "pro:monthly",
    };
    const previewAction: AccountFormAction<PlanChangePreviewViewModel> = async () =>
      successActionResult(preview, "plan-preview-0001");
    render(
      <PlanChangePreviewControl
        applyAction={applySuccessAction}
        options={[
          {
            description: "Available",
            disabled: false,
            id: "pro-monthly",
            label: "Synthetic Pro monthly",
            value: "pro:monthly",
          },
        ]}
        previewAction={previewAction}
      />,
    );

    fireEvent.submit(containingForm(screen.getByRole("button", { name: "Preview plan change" })));
    expect(await screen.findByText("Plan change preview")).toBeTruthy();
    expect(
      screen.getByRole("button", {
        name: "Confirm change to Synthetic Pro monthly",
      }),
    ).toBeTruthy();
    expect(document.querySelector('input[name="expectedChargeNow"]')?.getAttribute("value")).toBe(
      "£5.00",
    );
    expect(document.body.textContent).not.toContain("previewToken");
  });

  it("renders nullable preview facts and no implicit selection when every option is disabled", async () => {
    render(
      <PlanChangePreviewControl
        applyAction={async () =>
          successActionResult({ completed: true, refresh: "required" }, "plan-apply-0002")
        }
        options={[
          {
            description: "Unavailable",
            disabled: true,
            id: "personal-one-time",
            label: "Synthetic Personal",
            value: "personal:one_time",
          },
        ]}
        previewAction={nullablePlanPreviewAction}
      />,
    );
    fireEvent.submit(containingForm(screen.getByRole("button", { name: "Preview plan change" })));
    expect(await screen.findByText("No immediate charge")).toBeTruthy();
    expect(screen.getAllByText("Not applicable")).toHaveLength(2);
    expect(screen.getAllByText("Not available")).toHaveLength(2);
  });

  it("associates plan-selection validation with the radio group", async () => {
    render(
      <PlanChangePreviewControl
        applyAction={async () =>
          successActionResult({ completed: true, refresh: "required" }, "plan-apply-0003")
        }
        options={[]}
        previewAction={planValidationAction}
      />,
    );
    fireEvent.submit(containingForm(screen.getByRole("button", { name: "Preview plan change" })));
    expect(await screen.findByText("Complete this required field.")).toBeTruthy();
  });

  it("renders cancellation review facts and confirmation control", async () => {
    render(
      <CancellationPreviewControl
        applyAction={async () =>
          successActionResult({ completed: true, refresh: "required" }, "cancel-apply-0001")
        }
        previewAction={cancellationPreviewSuccessAction}
      />,
    );
    fireEvent.submit(containingForm(screen.getByRole("button", { name: "Preview cancellation" })));
    expect(await screen.findByText("Cancellation preview")).toBeTruthy();
    expect(screen.getByRole("button", { name: "Confirm cancellation" })).toBeTruthy();
  });

  it("routes cancellation preview failures through reviewed action feedback", async () => {
    const problem = createSafeProblem("mfa_required", "cancel-preview-mfa-0001");
    const previewAction: AccountFormAction<CancellationPreviewViewModel> = async () =>
      problemActionResult(problem);
    render(
      <CancellationPreviewControl
        applyAction={async () =>
          successActionResult({ completed: true, refresh: "required" }, "cancel-apply-0002")
        }
        previewAction={previewAction}
      />,
    );
    fireEvent.submit(containingForm(screen.getByRole("button", { name: "Preview cancellation" })));
    expect(await screen.findByRole("link", { name: "Confirm identity" })).toHaveAttribute(
      "href",
      "/two-factor?returnTo=%2Faccount%2Fbilling",
    );
  });
});
