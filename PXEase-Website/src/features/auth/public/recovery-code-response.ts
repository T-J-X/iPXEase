import { PRIVATE_NO_STORE_HEADERS } from "@/lib/security/cache-policy";

import type { RecoveryCodesRevealPurpose } from "./recovery-code-reveal-contract";

export type RecoveryCodesClientOutcome =
  | Readonly<{
      state: "revealed";
      requestId: string;
      purpose: RecoveryCodesRevealPurpose;
      recoveryCodes: readonly string[];
    }>
  | Readonly<{
      state:
        | "authentication_required"
        | "session_expired"
        | "fresh_auth_required"
        | "mfa_required"
        | "rate_limited";
      requestId: string;
    }>
  | Readonly<{
      state: "unavailable" | "error";
      /** Present only when a correlated server problem passed exact validation. */
      requestId?: string;
    }>;

const RECOVERY_CODE_PATTERN = /^[A-Za-z0-9-]{8,64}$/u;
const REQUEST_ID_PATTERN =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[47][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/iu;

function isUnknownRecord(value: unknown): value is Readonly<Record<string, unknown>> {
  return typeof value === "object" && value !== null;
}

export const RECOVERY_SECRET_RESPONSE_HEADERS = Object.freeze({
  ...PRIVATE_NO_STORE_HEADERS,
  "Referrer-Policy": "no-referrer",
  "X-Content-Type-Options": "nosniff",
});

export function hasRecoverySecretResponsePolicy(headers: Headers): boolean {
  return Object.entries(RECOVERY_SECRET_RESPONSE_HEADERS).every(
    ([name, expected]) => headers.get(name) === expected,
  );
}

export function readRecoveryCodesProblem(value: unknown): RecoveryCodesClientOutcome {
  if (!isUnknownRecord(value)) {
    return Object.freeze({ state: "error" });
  }
  const candidate = value;
  const requestId = candidate.requestId;
  const problem = candidate.problem;
  if (
    typeof requestId !== "string" ||
    !REQUEST_ID_PATTERN.test(requestId) ||
    !isUnknownRecord(problem) ||
    problem.requestId !== requestId
  ) {
    return Object.freeze({ state: "error" });
  }
  switch (candidate.state) {
    case "authentication_required":
    case "session_expired":
    case "fresh_auth_required":
    case "mfa_required":
    case "rate_limited":
      return Object.freeze({ state: candidate.state, requestId });
    default:
      return Object.freeze({ state: "unavailable", requestId });
  }
}

export function parseRecoveryCodesRevealResponse(
  value: unknown,
  expectedPurpose: RecoveryCodesRevealPurpose,
): RecoveryCodesClientOutcome {
  if (!isUnknownRecord(value) || !("state" in value)) {
    return Object.freeze({ state: "error" });
  }
  const candidate = value;
  if (candidate.state !== "revealed") return readRecoveryCodesProblem(candidate);
  if (
    typeof candidate.requestId !== "string" ||
    !REQUEST_ID_PATTERN.test(candidate.requestId) ||
    candidate.purpose !== expectedPurpose ||
    !Array.isArray(candidate.recoveryCodes)
  ) {
    return Object.freeze({ state: "error" });
  }
  const recoveryCodes = candidate.recoveryCodes;
  if (
    recoveryCodes.length < 6 ||
    recoveryCodes.length > 20 ||
    !recoveryCodes.every((code) => typeof code === "string" && RECOVERY_CODE_PATTERN.test(code)) ||
    new Set(recoveryCodes).size !== recoveryCodes.length
  ) {
    return Object.freeze({ state: "error" });
  }
  return Object.freeze({
    state: "revealed" as const,
    requestId: candidate.requestId,
    purpose: expectedPurpose,
    recoveryCodes: Object.freeze([...recoveryCodes]),
  });
}
