import { isBillingError } from "../domain/errors";
import type { SecurityFailure } from "@/lib/security/safe-problem";

export type BillingInterruptionFailure = Extract<
  SecurityFailure,
  | "unauthenticated"
  | "session_expired"
  | "fresh_auth_required"
  | "mfa_required"
  | "forbidden"
  | "object_not_found_or_forbidden"
  | "invalid_request"
>;

export interface BillingInterruption {
  state: "interrupted";
  /** Pass directly to W07 mapSecurityFailure; never expose an Error message or cause. */
  failure: BillingInterruptionFailure;
}

export type BillingResultWithInterruption<T> = T | BillingInterruption;

function errorCode(error: unknown): string | null {
  if (isBillingError(error)) return error.code;
  if (typeof error !== "object" || error === null || !("code" in error))
    return null;
  return typeof error.code === "string" ? error.code : null;
}

function policyReason(error: unknown): string | null {
  if (typeof error !== "object" || error === null) return null;
  if ("reason" in error && typeof error.reason === "string")
    return error.reason;
  if (
    !("decision" in error) ||
    typeof error.decision !== "object" ||
    error.decision === null
  ) {
    return null;
  }
  return "requirement" in error.decision &&
    typeof error.decision.requirement === "string"
    ? error.decision.requirement
    : null;
}

/**
 * Allowlisted W07/W16 control mapping for server-action consumers. Error text,
 * causes, and unrecognised codes never cross this public boundary.
 */
export function toBillingInterruption(
  error: unknown,
): BillingInterruption | null {
  switch (errorCode(error)) {
    case "authentication_required":
      return { state: "interrupted", failure: "unauthenticated" };
    case "session_expired":
      return { state: "interrupted", failure: "session_expired" };
    case "fresh_auth_required":
      return { state: "interrupted", failure: "fresh_auth_required" };
    case "mfa_required":
    case "mfa_challenge_required":
      return { state: "interrupted", failure: "mfa_required" };
    case "access_denied":
      return { state: "interrupted", failure: "forbidden" };
    case "invalid_request":
    case "invalid_input":
      return { state: "interrupted", failure: "invalid_request" };
  }

  switch (policyReason(error)) {
    case "authentication_required":
      return { state: "interrupted", failure: "unauthenticated" };
    case "fresh_auth":
      return { state: "interrupted", failure: "fresh_auth_required" };
    case "mfa":
    case "mfa_enrolment":
      return { state: "interrupted", failure: "mfa_required" };
    case "object_relationship_denied":
      return { state: "interrupted", failure: "object_not_found_or_forbidden" };
    case "invalid_principal":
    case "permission_denied":
    case "scope_denied":
    case "organisation_mismatch":
    case "member_management_denied":
    case "role_assignment_denied":
      return { state: "interrupted", failure: "forbidden" };
    default:
      return null;
  }
}

export async function captureBillingInterruption<T>(
  operation: () => Promise<T>,
): Promise<BillingResultWithInterruption<T>> {
  try {
    return await operation();
  } catch (error) {
    const interruption = toBillingInterruption(error);
    if (interruption !== null) return interruption;
    throw error;
  }
}
