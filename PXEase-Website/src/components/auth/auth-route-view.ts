// cspell:words Enrollment

import { readAuthResultState, readAuthSuccessData } from "./auth-result-data";

export type EmailVerificationView =
  "expired" | "pending" | "unavailable" | "verified";

export type PasswordResetView = "ready" | "unavailable";

export type SecondFactorChallengeView =
  | Readonly<{
      state: "required";
      methods: readonly ("recovery_code" | "totp")[];
    }>
  | Readonly<{ state: "not-required" | "expired" | "unavailable" }>;

export type PasskeySetupView = "ready" | "step-up-required" | "unavailable";

export type TotpEnrollmentView =
  | Readonly<{ state: "ready"; requiresPassword: boolean }>
  | Readonly<{ state: "step-up-required" | "unavailable" }>;

export function readEmailVerificationView(
  value: unknown,
): EmailVerificationView {
  const data = readAuthSuccessData(value);

  switch (data?.state) {
    case "pending":
    case "verified":
    case "expired":
      return data.state;
    default:
      return "unavailable";
  }
}

export function readPasswordResetView(value: unknown): PasswordResetView {
  return readAuthSuccessData(value)?.state === "ready"
    ? "ready"
    : "unavailable";
}

export function readSecondFactorChallengeView(
  value: unknown,
): SecondFactorChallengeView {
  const data = readAuthSuccessData(value);

  if (data?.state === "not_required") {
    return { state: "not-required" };
  }

  if (data?.state === "expired") {
    return { state: "expired" };
  }

  if (data?.state !== "required" || !Array.isArray(data.methods)) {
    return { state: "unavailable" };
  }

  const methods = data.methods.filter(
    (method): method is "recovery_code" | "totp" =>
      method === "recovery_code" || method === "totp",
  );

  if (
    methods.length === 0 ||
    methods.length !== data.methods.length ||
    new Set(methods).size !== methods.length
  ) {
    return { state: "unavailable" };
  }

  return { state: "required", methods };
}

export function readPasskeySetupView(value: unknown): PasskeySetupView {
  const dataState = readAuthSuccessData(value)?.state;

  if (dataState === "ready") {
    return "ready";
  }

  const resultState = readAuthResultState(value);
  return dataState === "step_up_required" ||
    resultState === "fresh_auth_required"
    ? "step-up-required"
    : "unavailable";
}

export function readTotpEnrollmentView(value: unknown): TotpEnrollmentView {
  const data = readAuthSuccessData(value);
  if (data?.state === "ready" && typeof data.requiresPassword === "boolean") {
    return { state: "ready", requiresPassword: data.requiresPassword };
  }

  const resultState = readAuthResultState(value);
  return {
    state:
      data?.state === "step_up_required" ||
      resultState === "fresh_auth_required"
        ? "step-up-required"
        : "unavailable",
  };
}
