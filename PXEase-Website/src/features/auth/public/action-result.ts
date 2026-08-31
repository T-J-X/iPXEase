import type {
  SafeProblem,
  SafeFieldErrorCode,
  SecurityActionResult,
} from "@/lib/security/safe-problem";

export { SAFE_FIELD_ERROR_CODES } from "@/lib/security/safe-problem";

/**
 * Stable machine codes only. Presentation copy belongs to the consuming UI.
 * Arbitrary Better Auth, database, or Error messages must never cross this seam.
 */
export type AuthFieldIssueCode = SafeFieldErrorCode;

export type AuthNavigation = Readonly<{
  kind: "internal";
  /** Already normalized by W07's same-origin return-path policy. */
  path: string;
}>;

export type AuthActionResult<Data, Field extends string = string> = SecurityActionResult<
  Data,
  Field
>;

export type AuthProblemResult = Exclude<SecurityActionResult<never>, { readonly state: "success" }>;

export interface EmptyAuthSuccess {
  readonly completed: true;
}

export interface NavigatingAuthSuccess {
  readonly completed: true;
  readonly navigation: AuthNavigation;
}

export type { SafeFieldErrorCode, SafeProblem, SecurityActionResult };
