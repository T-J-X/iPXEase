import type {
  RecoveryRevealOperationStatusDto,
  RecoveryRevealPublicStatus,
  RecoveryRevealPurpose,
} from "@/contracts/gateways/auth-state";

import type { AuthProblemResult } from "./action-result";

export const RECOVERY_CODES_REVEAL_ENDPOINT = "/api/auth/recovery-codes/reveal";
export const RECOVERY_CODES_REVEAL_METHOD = "POST";
export const RECOVERY_CODES_REVEAL_STATUS_ENDPOINT = "/api/auth/recovery-codes/reveal/status";
export const RECOVERY_CODES_REVEAL_STATUS_METHOD = "POST";
export const RECOVERY_CODES_PURPOSE_HEADER_NAME = "x-ipxease-recovery-purpose";
export const RECOVERY_CODES_OPERATION_HEADER_NAME = "x-ipxease-recovery-operation";

export type RecoveryCodesRevealPurpose = RecoveryRevealPurpose;

/** JSON-safe subset of W05's canonical status DTO; bigint CAS state stays server-only. */
export type RecoveryCodesRevealStatusDto = Readonly<
  Pick<RecoveryRevealOperationStatusDto, "status" | "purpose" | "expiresAt">
>;

export interface RecoveryCodesRevealHandoffDto {
  readonly state: "ready";
  readonly endpoint: typeof RECOVERY_CODES_REVEAL_ENDPOINT;
  readonly method: typeof RECOVERY_CODES_REVEAL_METHOD;
  readonly statusEndpoint: typeof RECOVERY_CODES_REVEAL_STATUS_ENDPOINT;
  readonly statusMethod: typeof RECOVERY_CODES_REVEAL_STATUS_METHOD;
  readonly purposeHeaderName: typeof RECOVERY_CODES_PURPOSE_HEADER_NAME;
  readonly operationHeaderName: typeof RECOVERY_CODES_OPERATION_HEADER_NAME;
  readonly purpose: RecoveryCodesRevealPurpose;
  /** Server-minted, principal/session/ceremony-bound; keep only in transient memory. */
  readonly operationReference: string;
  readonly expiresAt: string;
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
  | Readonly<{
      state: "status";
      requestId: string;
      operation: RecoveryCodesRevealStatusDto;
    }>
  | AuthProblemResult;

export type RecoveryCodesRevealStatusHttpResult =
  | Readonly<{
      state: "status";
      requestId: string;
      operation: RecoveryCodesRevealStatusDto;
    }>
  | AuthProblemResult;

export function isRecoveryRevealPublicStatus(value: unknown): value is RecoveryRevealPublicStatus {
  switch (value) {
    case "not_started":
    case "pending":
    case "completed_secret_lost":
    case "failed":
    case "expired":
    case "not_found":
      return true;
    default:
      return false;
  }
}

function isUnknownRecord(value: unknown): value is Readonly<Record<string, unknown>> {
  return typeof value === "object" && value !== null;
}

function isStatusDto(value: unknown): value is RecoveryCodesRevealStatusDto {
  if (!isUnknownRecord(value) || !isRecoveryRevealPublicStatus(value.status)) return false;
  if (
    value.purpose !== undefined &&
    value.purpose !== "totp_enrolment" &&
    value.purpose !== "rotation"
  ) {
    return false;
  }
  return value.expiresAt === undefined || typeof value.expiresAt === "string";
}

export function isRecoveryCodesRevealHttpResult(
  value: unknown,
): value is RecoveryCodesRevealHttpResult {
  if (!isUnknownRecord(value) || !("state" in value)) return false;
  if (value.state === "revealed") {
    return (
      typeof value.requestId === "string" &&
      (value.purpose === "totp_enrolment" || value.purpose === "rotation") &&
      Array.isArray(value.recoveryCodes) &&
      value.recoveryCodes.every((code) => typeof code === "string")
    );
  }
  if (value.state === "status") {
    return typeof value.requestId === "string" && isStatusDto(value.operation);
  }
  return (
    typeof value.requestId === "string" &&
    typeof value.problem === "object" &&
    value.problem !== null
  );
}

export type { RecoveryRevealPublicStatus } from "@/contracts/gateways/auth-state";
