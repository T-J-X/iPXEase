import type { AuthProblemResult } from "./action-result";

export const RECOVERY_CODES_REVEAL_ENDPOINT = "/api/auth/recovery-codes/reveal";
export const RECOVERY_CODES_REVEAL_METHOD = "POST";
export const RECOVERY_CODES_PURPOSE_HEADER_NAME = "x-ipxease-recovery-purpose";

export type RecoveryCodesRevealPurpose = "totp_enrolment" | "rotation";

export interface RecoveryCodesRevealHandoffDto {
  readonly state: "ready";
  readonly endpoint: typeof RECOVERY_CODES_REVEAL_ENDPOINT;
  readonly method: typeof RECOVERY_CODES_REVEAL_METHOD;
  readonly purposeHeaderName: typeof RECOVERY_CODES_PURPOSE_HEADER_NAME;
  readonly purpose: RecoveryCodesRevealPurpose;
}

/**
 * Raw codes are permitted only in this one-time private HTTP response. They
 * must never be wrapped in SecurityActionResult, rendered into an RSC payload,
 * logged, cached, persisted by the browser, or copied into a URL.
 */
export type RecoveryCodesRevealHttpResult =
  | Readonly<{
      state: "revealed";
      requestId: string;
      purpose: RecoveryCodesRevealPurpose;
      recoveryCodes: readonly string[];
    }>
  | AuthProblemResult;

export function isRecoveryCodesRevealHttpResult(
  value: unknown,
): value is RecoveryCodesRevealHttpResult {
  if (typeof value !== "object" || value === null || !("state" in value)) return false;
  const candidate = value as Readonly<Record<string, unknown>>;
  if (candidate.state === "revealed") {
    return (
      typeof candidate.requestId === "string" &&
      (candidate.purpose === "totp_enrolment" || candidate.purpose === "rotation") &&
      Array.isArray(candidate.recoveryCodes) &&
      candidate.recoveryCodes.every((code) => typeof code === "string")
    );
  }
  return (
    typeof candidate.requestId === "string" &&
    typeof candidate.problem === "object" &&
    candidate.problem !== null
  );
}
