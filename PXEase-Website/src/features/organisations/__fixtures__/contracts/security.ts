/** Compile-only W07 public contract doubles. Never imported by production code. */
export interface AuthenticationAssurance {
  readonly primaryAuthenticatedAt: number;
  readonly mfaAuthenticatedAt?: number;
  readonly mfaEnrolled: boolean;
  readonly risk: "normal" | "elevated";
}

export type OrganisationMfaEnrolmentDecision =
  Readonly<{ allowed: true }> | Readonly<{ allowed: false; requirement: "mfa_enrolment" }>;

export type StepUpDecision =
  | Readonly<{ allowed: true }>
  | Readonly<{
      allowed: false;
      requirement: "fresh_auth" | "mfa";
      maxAgeSeconds: number;
    }>;

export declare function evaluateOrganisationMfaEnrolment(
  permission: string,
  mfaEnrolled: boolean,
): OrganisationMfaEnrolmentDecision;

export declare function evaluateStepUp(
  operation:
    "billing.change_subscription" | "organisation.delete" | "organisation.transfer_ownership",
  assurance: AuthenticationAssurance,
  now?: number,
): StepUpDecision;

export declare function requireStepUp(decision: StepUpDecision): void;

export interface SafeProblem {
  readonly type: string;
  readonly title: string;
  readonly status: number;
  readonly detail: string;
  readonly code: string;
  readonly requestId: string;
  readonly retryAfterSeconds?: number;
}

export type SecurityFailure =
  | "dependency_unavailable"
  | "forbidden"
  | "fresh_auth_required"
  | "internal"
  | "invalid_request"
  | "mfa_required"
  | "object_not_found_or_forbidden"
  | "rate_limited"
  | "conflict"
  | "session_expired"
  | "validation_failed"
  | "unauthenticated";

export type SecurityActionResult<Data> =
  | Readonly<{ state: "success"; requestId: string; data: Data }>
  | Readonly<{
      state:
        | "access_denied"
        | "authentication_required"
        | "conflict"
        | "error"
        | "fresh_auth_required"
        | "mfa_required"
        | "rate_limited"
        | "session_expired"
        | "validation_error";
      requestId: string;
      problem: SafeProblem;
    }>;

export declare function mapSecurityFailure(
  failure: SecurityFailure,
  requestId: string,
): SafeProblem;

export declare function problemActionResult<Data = never>(
  problem: SafeProblem,
): SecurityActionResult<Data>;

export declare function successActionResult<Data>(
  data: Data,
  requestId: string,
): SecurityActionResult<Data>;
