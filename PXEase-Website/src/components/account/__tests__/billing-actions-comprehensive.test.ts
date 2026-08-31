import { beforeEach, describe, expect, it, vi } from "vitest";

const mocks = vi.hoisted(() => ({
  cancelSubscription: vi.fn<(...args: unknown[]) => Promise<unknown>>(),
  captureBillingInterruption: vi.fn<(operation: () => Promise<unknown>) => Promise<unknown>>(),
  changePlan: vi.fn<(...args: unknown[]) => Promise<unknown>>(),
  createCustomerPortalHandoff: vi.fn<(...args: unknown[]) => Promise<unknown>>(),
  previewCancellation: vi.fn<(...args: unknown[]) => Promise<unknown>>(),
  previewPlanChange: vi.fn<(...args: unknown[]) => Promise<unknown>>(),
  redirect: vi.fn<(path: string) => never>(),
  revalidatePath: vi.fn<(path: string) => void>(),
}));

vi.mock("server-only", () => ({}));
vi.mock("next/cache", () => ({ revalidatePath: mocks.revalidatePath }));
vi.mock("next/navigation", () => ({ redirect: mocks.redirect }));
vi.mock("@/features/billing/public/billing-interruption", () => ({
  captureBillingInterruption: mocks.captureBillingInterruption,
}));
vi.mock("@/features/billing/public/cancel-subscription", () => ({
  cancelSubscription: mocks.cancelSubscription,
}));
vi.mock("@/features/billing/public/change-plan", () => ({
  changePlan: mocks.changePlan,
}));
vi.mock("@/features/billing/public/create-customer-portal-handoff", () => ({
  createCustomerPortalHandoff: mocks.createCustomerPortalHandoff,
}));
vi.mock("@/features/billing/public/preview-cancellation", () => ({
  previewCancellation: mocks.previewCancellation,
}));
vi.mock("@/features/billing/public/preview-plan-change", () => ({
  previewPlanChange: mocks.previewPlanChange,
}));

import {
  applyAccountCancellationAction,
  applyAccountPlanChangeAction,
  openAccountCustomerPortalAction,
  previewAccountCancellationAction,
  previewAccountPlanChangeAction,
} from "../server/billing-actions";

function future(minutes: number): string {
  return new Date(Date.now() + minutes * 60_000).toISOString();
}

function form(values: Readonly<Record<string, string | Blob>>): FormData {
  const data = new FormData();
  for (const [name, value] of Object.entries(values)) {
    data.set(name, value);
  }
  return data;
}

function readyPlanPreview(overrides: Readonly<Record<string, unknown>> = {}) {
  return {
    chargeNow: {
      formattedTotal: "£5.00",
      taxDisclosure: "Tax included",
    },
    effectiveAt: future(30),
    expiresAt: future(5),
    nextCharge: {
      at: future(60),
      formattedTotal: "£10.00",
      taxDisclosure: "Tax included",
    },
    previewToken: "opaque-preview-token",
    state: "ready",
    target: {
      billingTerm: "monthly",
      displayName: "Synthetic Pro monthly",
      offerKey: "pro",
    },
    ...overrides,
  };
}

function planReviewForm(): FormData {
  const preview = readyPlanPreview();
  return form({
    expectedChargeNow: "£5.00",
    expectedChargeNowTaxDisclosure: "Tax included",
    expectedEffectiveAt: preview.effectiveAt,
    expectedExpiresAt: preview.expiresAt,
    expectedNextCharge: "£10.00",
    expectedNextChargeAt: future(60),
    expectedNextChargeTaxDisclosure: "Tax included",
    expectedTargetLabel: "Synthetic Pro monthly",
    targetOffer: "pro:monthly",
  });
}

function readyCancellationPreview(overrides: Readonly<Record<string, unknown>> = {}) {
  return {
    accessEndsAt: future(60),
    effect: "cancel_at_period_end",
    effectiveAt: future(60),
    expiresAt: future(5),
    previewToken: "opaque-cancellation-token",
    state: "ready",
    ...overrides,
  };
}

function cancellationReviewForm(): FormData {
  const preview = readyCancellationPreview();
  return form({
    expectedAccessEndsAt: preview.accessEndsAt,
    expectedEffectiveAt: preview.effectiveAt,
    expectedExpiresAt: preview.expiresAt,
  });
}

beforeEach(() => {
  vi.resetAllMocks();
  mocks.captureBillingInterruption.mockImplementation(async (operation) => operation());
  mocks.redirect.mockImplementation((path) => {
    throw new Error("redirect:" + path);
  });
});

describe("customer portal handoff", () => {
  it("redirects only with W16's purpose-branded ready output", async () => {
    mocks.createCustomerPortalHandoff.mockResolvedValue({
      expiresAt: future(5),
      state: "ready",
      url: "https://customer-portal.paddle.com/session/opaque",
    });
    await expect(openAccountCustomerPortalAction(null, new FormData())).rejects.toThrow(
      "redirect:https://customer-portal.paddle.com/session/opaque",
    );
  });

  it.each([
    [{ failure: "fresh_auth_required", state: "interrupted" }, "fresh_auth_required"],
    [{ state: "not_available" }, "conflict"],
    [
      {
        retryable: true,
        state: "degraded",
        supportReference: "portal-degraded-0001",
      },
      "error",
    ],
    [
      {
        state: "manual_review",
        supportReference: "portal-review-0001",
      },
      "conflict",
    ],
  ] as const)("maps portal outcome %# without client ownership", async (outcome, state) => {
    mocks.createCustomerPortalHandoff.mockResolvedValue(outcome);
    await expect(openAccountCustomerPortalAction(null, new FormData())).resolves.toMatchObject({
      state,
    });
  });

  it("contains unexpected portal exceptions", async () => {
    mocks.createCustomerPortalHandoff.mockRejectedValue(new Error("private billing detail"));
    await expect(openAccountCustomerPortalAction(null, new FormData())).resolves.toMatchObject({
      problem: { code: "internal_error" },
      state: "error",
    });
  });
});

describe("plan-change preview", () => {
  it.each([
    new FormData(),
    form({ targetOffer: "" }),
    form({ targetOffer: "pro:one_time" }),
    form({ targetOffer: new Blob(["pro:monthly"]) }),
  ])("rejects an invalid or unavailable launch combination", async (data) => {
    await expect(previewAccountPlanChangeAction(null, data)).resolves.toMatchObject({
      fieldErrors: { targetOffer: ["invalid"] },
      state: "validation_error",
    });
    expect(mocks.previewPlanChange).not.toHaveBeenCalled();
  });

  it("returns only reviewed presentation facts, never the preview token", async () => {
    mocks.previewPlanChange.mockResolvedValue(readyPlanPreview());
    const result = await previewAccountPlanChangeAction(null, form({ targetOffer: "pro:monthly" }));
    expect(result).toMatchObject({
      data: {
        chargeNow: "£5.00",
        nextCharge: "£10.00",
        targetOffer: "pro:monthly",
      },
      state: "success",
    });
    expect(JSON.stringify(result)).not.toContain("opaque-preview-token");
    expect(mocks.previewPlanChange).toHaveBeenCalledWith({
      billingTerm: "monthly",
      offerKey: "pro",
    });
  });

  it("supports a valid preview with no immediate or next charge", async () => {
    mocks.previewPlanChange.mockResolvedValue(
      readyPlanPreview({ chargeNow: null, nextCharge: null }),
    );
    await expect(
      previewAccountPlanChangeAction(null, form({ targetOffer: "pro:monthly" })),
    ).resolves.toMatchObject({
      data: {
        chargeNow: null,
        chargeNowTaxDisclosure: null,
        nextCharge: null,
        nextChargeAt: null,
        nextChargeTaxDisclosure: null,
      },
      state: "success",
    });
  });

  it.each([
    { previewToken: "" },
    { previewToken: "x".repeat(513) },
    { previewToken: "bad\nvalue" },
    { target: { billingTerm: "monthly", displayName: "", offerKey: "pro" } },
    {
      target: {
        billingTerm: "monthly",
        displayName: "x".repeat(201),
        offerKey: "pro",
      },
    },
    { chargeNow: { formattedTotal: "", taxDisclosure: "Tax included" } },
    { chargeNow: { formattedTotal: "£5.00", taxDisclosure: "" } },
    {
      nextCharge: {
        at: future(60),
        formattedTotal: "",
        taxDisclosure: "Tax included",
      },
    },
    {
      nextCharge: {
        at: future(60),
        formattedTotal: "£10.00",
        taxDisclosure: "",
      },
    },
    { effectiveAt: "not-a-date" },
    { expiresAt: "not-a-date" },
    { expiresAt: future(-1) },
    { expiresAt: future(21) },
    {
      nextCharge: {
        at: "not-a-date",
        formattedTotal: "£10.00",
        taxDisclosure: "Tax included",
      },
    },
  ])("fails closed on malformed producer preview facts %#", async (overrides) => {
    mocks.previewPlanChange.mockResolvedValue(readyPlanPreview(overrides));
    await expect(
      previewAccountPlanChangeAction(null, form({ targetOffer: "pro:monthly" })),
    ).resolves.toMatchObject({
      problem: { code: "internal_error" },
      state: "error",
    });
  });

  it.each([
    [{ failure: "mfa_required", state: "interrupted" }, "mfa_required"],
    [{ reason: "same_plan", state: "not_available" }, "conflict"],
    [
      {
        retryable: true,
        state: "degraded",
        supportReference: "plan-preview-degraded-0001",
      },
      "error",
    ],
    [
      {
        state: "manual_review",
        supportReference: "plan-preview-review-0001",
      },
      "conflict",
    ],
  ] as const)("maps plan preview outcome %#", async (outcome, state) => {
    mocks.previewPlanChange.mockResolvedValue(outcome);
    await expect(
      previewAccountPlanChangeAction(null, form({ targetOffer: "pro:monthly" })),
    ).resolves.toMatchObject({ state });
  });

  it("contains unexpected preview exceptions", async () => {
    mocks.previewPlanChange.mockRejectedValue(new Error("private billing detail"));
    await expect(
      previewAccountPlanChangeAction(null, form({ targetOffer: "pro:monthly" })),
    ).resolves.toMatchObject({
      problem: { code: "internal_error" },
      state: "error",
    });
  });
});

describe("plan-change confirmation", () => {
  it("validates selection and the complete reviewed-fact envelope", async () => {
    await expect(applyAccountPlanChangeAction(null, new FormData())).resolves.toMatchObject({
      fieldErrors: { targetOffer: ["invalid"] },
      state: "validation_error",
    });

    const missing = form({ targetOffer: "pro:monthly" });
    await expect(applyAccountPlanChangeAction(null, missing)).resolves.toMatchObject({
      fieldErrors: { confirmation: ["invalid"] },
      state: "validation_error",
    });
  });

  it.each([
    ["expectedTargetLabel", ""],
    ["expectedTargetLabel", "x".repeat(201)],
    ["expectedChargeNow", "bad\nvalue"],
    ["expectedChargeNowTaxDisclosure", "x".repeat(513)],
    ["expectedNextCharge", "bad\u0000value"],
    ["expectedNextChargeAt", "not-a-date"],
    ["expectedNextChargeTaxDisclosure", "x".repeat(513)],
    ["expectedEffectiveAt", "not-a-date"],
    ["expectedExpiresAt", future(-1)],
    ["expectedExpiresAt", future(21)],
  ])("rejects malformed reviewed field %s", async (field, value) => {
    const data = planReviewForm();
    data.set(field, value);
    await expect(applyAccountPlanChangeAction(null, data)).resolves.toMatchObject({
      fieldErrors: { confirmation: ["invalid"] },
      state: "validation_error",
    });
  });

  it("rejects non-text optional reviewed facts", async () => {
    const data = planReviewForm();
    data.set("expectedNextCharge", new Blob(["not text"]));
    await expect(applyAccountPlanChangeAction(null, data)).resolves.toMatchObject({
      fieldErrors: { confirmation: ["invalid"] },
      state: "validation_error",
    });
  });

  it.each([
    ["expectedTargetLabel", "Different plan"],
    ["expectedChargeNow", "£6.00"],
    ["expectedChargeNowTaxDisclosure", "Tax extra"],
    ["expectedNextCharge", "£11.00"],
    ["expectedNextChargeAt", future(61)],
    ["expectedNextChargeTaxDisclosure", "Tax extra"],
    ["expectedEffectiveAt", future(31)],
  ])("requires a new displayed preview when %s changed", async (field, value) => {
    mocks.previewPlanChange.mockResolvedValue(readyPlanPreview());
    const data = planReviewForm();
    data.set(field, value);
    await expect(applyAccountPlanChangeAction(null, data)).resolves.toMatchObject({
      problem: { code: "conflict" },
      state: "conflict",
    });
    expect(mocks.changePlan).not.toHaveBeenCalled();
  });

  it.each([
    [{ failure: "session_expired", state: "interrupted" }, "session_expired"],
    [{ reason: "unsupported_change", state: "not_available" }, "conflict"],
    [
      {
        retryable: true,
        state: "degraded",
        supportReference: "plan-confirm-degraded-0001",
      },
      "error",
    ],
    [
      {
        state: "manual_review",
        supportReference: "plan-confirm-review-0001",
      },
      "conflict",
    ],
  ] as const)("maps authoritative re-preview outcome %#", async (outcome, state) => {
    mocks.previewPlanChange.mockResolvedValue(outcome);
    await expect(applyAccountPlanChangeAction(null, planReviewForm())).resolves.toMatchObject({
      state,
    });
  });

  it("contains exceptions from the authoritative re-preview", async () => {
    mocks.previewPlanChange.mockRejectedValue(new Error("private billing detail"));
    await expect(applyAccountPlanChangeAction(null, planReviewForm())).resolves.toMatchObject({
      problem: { code: "internal_error" },
      state: "error",
    });
  });

  it("fails closed when the fresh preview is malformed", async () => {
    mocks.previewPlanChange.mockResolvedValue(readyPlanPreview({ previewToken: "" }));
    await expect(applyAccountPlanChangeAction(null, planReviewForm())).resolves.toMatchObject({
      problem: { code: "internal_error" },
      state: "error",
    });
  });

  it.each([
    [{ effectiveAt: future(30), state: "applied" }, "success", undefined],
    [{ state: "preview_expired" }, "conflict", undefined],
    [
      {
        retryAfterSeconds: 30,
        state: "pending",
        supportReference: "plan-pending-0001",
      },
      "error",
      30,
    ],
    [
      {
        retryable: true,
        state: "degraded",
        supportReference: "plan-apply-degraded-0001",
      },
      "error",
      undefined,
    ],
    [
      {
        state: "manual_review",
        supportReference: "plan-apply-review-0001",
      },
      "conflict",
      undefined,
    ],
    [{ failure: "fresh_auth_required", state: "interrupted" }, "fresh_auth_required", undefined],
  ] as const)("maps apply outcome %#", async (outcome, state, retryAfterSeconds) => {
    mocks.previewPlanChange.mockResolvedValue(readyPlanPreview());
    mocks.changePlan.mockResolvedValue(outcome);
    const result = await applyAccountPlanChangeAction(null, planReviewForm());
    expect(result.state).toBe(state);
    const actualRetryAfter =
      result.state === "success" ? undefined : result.problem.retryAfterSeconds;
    expect(actualRetryAfter).toBe(retryAfterSeconds);
    expect(mocks.changePlan).toHaveBeenCalledWith({
      previewToken: "opaque-preview-token",
    });
  });

  it("contains unexpected apply exceptions after a matching re-preview", async () => {
    mocks.previewPlanChange.mockResolvedValue(readyPlanPreview());
    mocks.changePlan.mockRejectedValue(new Error("private billing detail"));
    await expect(applyAccountPlanChangeAction(null, planReviewForm())).resolves.toMatchObject({
      problem: { code: "internal_error" },
      state: "error",
    });
  });
});

describe("cancellation preview and confirmation", () => {
  it("returns reviewed cancellation facts without the token", async () => {
    mocks.previewCancellation.mockResolvedValue(readyCancellationPreview());
    const result = await previewAccountCancellationAction(null, new FormData());
    expect(result).toMatchObject({
      data: {
        accessEndsAt: expect.any(String),
        effectiveAt: expect.any(String),
      },
      state: "success",
    });
    expect(JSON.stringify(result)).not.toContain("opaque-cancellation-token");
  });

  it.each([
    { previewToken: "" },
    { accessEndsAt: "not-a-date" },
    { effectiveAt: "not-a-date" },
    { expiresAt: "not-a-date" },
    { expiresAt: future(-1) },
    { expiresAt: future(21) },
  ])("fails closed on malformed cancellation facts %#", async (overrides) => {
    mocks.previewCancellation.mockResolvedValue(readyCancellationPreview(overrides));
    await expect(previewAccountCancellationAction(null, new FormData())).resolves.toMatchObject({
      problem: { code: "internal_error" },
      state: "error",
    });
  });

  it.each([
    [{ failure: "mfa_required", state: "interrupted" }, "mfa_required"],
    [{ reason: "already_scheduled", state: "not_available" }, "conflict"],
    [
      {
        retryable: true,
        state: "degraded",
        supportReference: "cancel-preview-degraded-0001",
      },
      "error",
    ],
    [
      {
        state: "manual_review",
        supportReference: "cancel-preview-review-0001",
      },
      "conflict",
    ],
  ] as const)("maps cancellation preview outcome %#", async (outcome, state) => {
    mocks.previewCancellation.mockResolvedValue(outcome);
    await expect(previewAccountCancellationAction(null, new FormData())).resolves.toMatchObject({
      state,
    });
  });

  it("contains unexpected cancellation preview exceptions", async () => {
    mocks.previewCancellation.mockRejectedValue(new Error("private billing detail"));
    await expect(previewAccountCancellationAction(null, new FormData())).resolves.toMatchObject({
      problem: { code: "internal_error" },
      state: "error",
    });
  });

  it.each([
    ["expectedAccessEndsAt", ""],
    ["expectedAccessEndsAt", "not-a-date"],
    ["expectedEffectiveAt", "not-a-date"],
    ["expectedExpiresAt", future(-1)],
    ["expectedExpiresAt", future(21)],
  ])("rejects malformed cancellation review field %s", async (field, value) => {
    const data = cancellationReviewForm();
    data.set(field, value);
    await expect(applyAccountCancellationAction(null, data)).resolves.toMatchObject({
      fieldErrors: { confirmation: ["invalid"] },
      state: "validation_error",
    });
  });

  it.each([
    ["expectedAccessEndsAt", future(61)],
    ["expectedEffectiveAt", future(61)],
  ])("requires a new cancellation preview when %s changed", async (field, value) => {
    mocks.previewCancellation.mockResolvedValue(readyCancellationPreview());
    const data = cancellationReviewForm();
    data.set(field, value);
    await expect(applyAccountCancellationAction(null, data)).resolves.toMatchObject({
      problem: { code: "conflict" },
      state: "conflict",
    });
    expect(mocks.cancelSubscription).not.toHaveBeenCalled();
  });

  it.each([
    [{ failure: "session_expired", state: "interrupted" }, "session_expired"],
    [{ reason: "no_subscription", state: "not_available" }, "conflict"],
    [
      {
        retryable: true,
        state: "degraded",
        supportReference: "cancel-confirm-degraded-0001",
      },
      "error",
    ],
    [
      {
        state: "manual_review",
        supportReference: "cancel-confirm-review-0001",
      },
      "conflict",
    ],
  ] as const)("maps cancellation re-preview outcome %#", async (outcome, state) => {
    mocks.previewCancellation.mockResolvedValue(outcome);
    await expect(
      applyAccountCancellationAction(null, cancellationReviewForm()),
    ).resolves.toMatchObject({ state });
  });

  it("contains cancellation re-preview and apply exceptions", async () => {
    mocks.previewCancellation.mockRejectedValueOnce(new Error("private preview detail"));
    await expect(
      applyAccountCancellationAction(null, cancellationReviewForm()),
    ).resolves.toMatchObject({
      problem: { code: "internal_error" },
      state: "error",
    });

    mocks.previewCancellation.mockResolvedValue(readyCancellationPreview());
    mocks.cancelSubscription.mockRejectedValue(new Error("private apply detail"));
    await expect(
      applyAccountCancellationAction(null, cancellationReviewForm()),
    ).resolves.toMatchObject({
      problem: { code: "internal_error" },
      state: "error",
    });
  });

  it("fails closed when fresh cancellation facts are malformed", async () => {
    mocks.previewCancellation.mockResolvedValue(readyCancellationPreview({ previewToken: "" }));
    await expect(
      applyAccountCancellationAction(null, cancellationReviewForm()),
    ).resolves.toMatchObject({
      problem: { code: "internal_error" },
      state: "error",
    });
  });

  it.each([
    [{ effectiveAt: future(60), state: "applied" }, "success", undefined],
    [{ state: "preview_expired" }, "conflict", undefined],
    [
      {
        retryAfterSeconds: 45,
        state: "pending",
        supportReference: "cancel-pending-0001",
      },
      "error",
      45,
    ],
    [
      {
        retryable: true,
        state: "degraded",
        supportReference: "cancel-apply-degraded-0001",
      },
      "error",
      undefined,
    ],
    [
      {
        state: "manual_review",
        supportReference: "cancel-apply-review-0001",
      },
      "conflict",
      undefined,
    ],
    [{ failure: "mfa_required", state: "interrupted" }, "mfa_required", undefined],
  ] as const)("maps cancellation apply outcome %#", async (outcome, state, retryAfterSeconds) => {
    mocks.previewCancellation.mockResolvedValue(readyCancellationPreview());
    mocks.cancelSubscription.mockResolvedValue(outcome);
    const result = await applyAccountCancellationAction(null, cancellationReviewForm());
    expect(result.state).toBe(state);
    const actualRetryAfter =
      result.state === "success" ? undefined : result.problem.retryAfterSeconds;
    expect(actualRetryAfter).toBe(retryAfterSeconds);
    expect(mocks.cancelSubscription).toHaveBeenCalledWith({
      previewToken: "opaque-cancellation-token",
    });
  });
});
