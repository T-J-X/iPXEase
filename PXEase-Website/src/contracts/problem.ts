import type { StepUpChallengeDto } from "./auth";
import type { IsoDateTime, OperationId, RequestId } from "./shared";

export const PROBLEM_CODES = [
  "invalid_request",
  "unauthenticated",
  "email_verification_required",
  "forbidden",
  "not_found",
  "conflict",
  "rate_limited",
  "state_transition_rejected",
  "provider_unavailable",
  "temporarily_unavailable",
  "manual_review_required",
  "internal_error",
] as const;
export type ProblemCode = (typeof PROBLEM_CODES)[number];

export interface ProblemFieldError {
  readonly field: string;
  readonly code: string;
  readonly message: string;
}

/** RFC 9457-compatible, presentation-safe error contract. */
export interface ProblemDetails {
  readonly type: string;
  readonly title: string;
  readonly status: number;
  readonly code: ProblemCode;
  readonly detail?: string;
  readonly instance?: string;
  readonly requestId: RequestId;
  readonly retryAfterSeconds?: number;
  readonly errors?: readonly ProblemFieldError[];
}

export interface SucceededActionResult<Value> {
  readonly status: "succeeded";
  readonly data: Value;
}

export interface AcceptedActionResult {
  readonly status: "accepted";
  readonly operationId: OperationId;
  readonly acceptedAt: IsoDateTime;
  readonly pollAfterSeconds?: number;
}

export interface StepUpRequiredActionResult {
  readonly status: "step_up_required";
  readonly stepUp: StepUpChallengeDto;
}

export interface ProblemActionResult {
  readonly status: "failed";
  readonly problem: ProblemDetails;
}

export type ActionResult<Value> =
  | SucceededActionResult<Value>
  | AcceptedActionResult
  | StepUpRequiredActionResult
  | ProblemActionResult;
