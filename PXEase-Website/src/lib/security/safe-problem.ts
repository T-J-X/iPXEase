/** RFC 9457-compatible, allowlisted public errors and action render states. */

export const SAFE_PROBLEM_CODES = Object.freeze([
  "invalid_request",
  "validation_failed",
  "authentication_required",
  "session_expired",
  "fresh_auth_required",
  "mfa_required",
  "access_denied",
  "resource_unavailable",
  "rate_limited",
  "conflict",
  "temporarily_unavailable",
  "internal_error",
] as const);

export type SafeProblemCode = (typeof SAFE_PROBLEM_CODES)[number];

interface ProblemDefinition {
  readonly status: number;
  readonly title: string;
  readonly detail: string;
}

function problemDefinition(status: number, title: string, detail: string): ProblemDefinition {
  return Object.freeze({ status, title, detail });
}

export const SAFE_PROBLEM_DEFINITIONS = Object.freeze({
  invalid_request: problemDefinition(400, "Invalid request", "The request could not be processed."),
  validation_failed: problemDefinition(
    400,
    "Check your details",
    "Some submitted details need attention.",
  ),
  authentication_required: problemDefinition(401, "Sign in required", "Sign in to continue."),
  session_expired: problemDefinition(401, "Session expired", "Sign in again to continue."),
  fresh_auth_required: problemDefinition(
    401,
    "Confirm it is you",
    "Authenticate again to continue.",
  ),
  mfa_required: problemDefinition(
    401,
    "Verification required",
    "Complete multi-factor verification to continue.",
  ),
  access_denied: problemDefinition(
    403,
    "Access denied",
    "You do not have access to perform this action.",
  ),
  resource_unavailable: problemDefinition(
    404,
    "Resource unavailable",
    "The requested resource is unavailable.",
  ),
  rate_limited: problemDefinition(
    429,
    "Try again later",
    "Too many requests were made. Wait before trying again.",
  ),
  conflict: problemDefinition(
    409,
    "Action could not be completed",
    "The resource changed. Refresh and try again.",
  ),
  temporarily_unavailable: problemDefinition(
    503,
    "Temporarily unavailable",
    "The service is temporarily unavailable. Try again later.",
  ),
  internal_error: problemDefinition(
    500,
    "Something went wrong",
    "The request could not be completed.",
  ),
} satisfies Readonly<Record<SafeProblemCode, ProblemDefinition>>);

export interface SafeProblem {
  readonly type: `https://pxease.com/problems/${SafeProblemCode}`;
  readonly title: string;
  readonly status: number;
  readonly detail: string;
  readonly code: SafeProblemCode;
  readonly requestId: string;
  readonly retryAfterSeconds?: number;
}

export const SAFE_FIELD_ERROR_CODES = Object.freeze([
  "required",
  "invalid",
  "too_short",
  "too_long",
  "mismatch",
  "already_used",
  "unsupported",
] as const);

export type SafeFieldErrorCode = (typeof SAFE_FIELD_ERROR_CODES)[number];

const SAFE_FIELD_ERROR_CODE_SET: ReadonlySet<string> = new Set(SAFE_FIELD_ERROR_CODES);

function isSafeFieldErrorCodeArray(value: unknown): value is readonly SafeFieldErrorCode[] {
  return (
    Array.isArray(value) &&
    value.every((entry) => typeof entry === "string" && SAFE_FIELD_ERROR_CODE_SET.has(entry))
  );
}

export type SecurityFailure =
  | "invalid_request"
  | "validation_failed"
  | "unauthenticated"
  | "session_expired"
  | "fresh_auth_required"
  | "mfa_required"
  | "forbidden"
  | "object_not_found_or_forbidden"
  | "rate_limited"
  | "conflict"
  | "dependency_unavailable"
  | "internal";

const FAILURE_TO_PROBLEM = Object.freeze({
  invalid_request: "invalid_request",
  validation_failed: "validation_failed",
  unauthenticated: "authentication_required",
  session_expired: "session_expired",
  fresh_auth_required: "fresh_auth_required",
  mfa_required: "mfa_required",
  forbidden: "access_denied",
  object_not_found_or_forbidden: "resource_unavailable",
  rate_limited: "rate_limited",
  conflict: "conflict",
  dependency_unavailable: "temporarily_unavailable",
  internal: "internal_error",
} satisfies Readonly<Record<SecurityFailure, SafeProblemCode>>);

const REQUEST_ID_PATTERN = /^[A-Za-z0-9][A-Za-z0-9._:-]{7,127}$/u;
export const SAFE_PROBLEM_TYPE_BASE = "https://pxease.com/problems" as const;

export function isSafeRequestId(value: unknown): value is string {
  return typeof value === "string" && REQUEST_ID_PATTERN.test(value);
}

export function resolveRequestId(
  untrustedRequestId: unknown,
  generate: () => string,
  candidateTrust: "untrusted" | "trusted" = "untrusted",
): string {
  if (candidateTrust === "trusted" && isSafeRequestId(untrustedRequestId))
    return untrustedRequestId;
  const generated = generate();
  if (!isSafeRequestId(generated))
    throw new Error("Request ID generator returned an unsafe identifier");
  return generated;
}

export function createSafeProblem(
  code: SafeProblemCode,
  requestId: string,
  options: Readonly<{ retryAfterSeconds?: number }> = {},
): SafeProblem {
  if (!isSafeRequestId(requestId)) throw new Error("A safe request ID is required");
  const definition = SAFE_PROBLEM_DEFINITIONS[code];
  if (
    options.retryAfterSeconds !== undefined &&
    (!Number.isFinite(options.retryAfterSeconds) || options.retryAfterSeconds <= 0)
  ) {
    throw new Error("retryAfterSeconds must be a finite positive number");
  }
  const retryAfterSeconds =
    options.retryAfterSeconds === undefined ? undefined : Math.ceil(options.retryAfterSeconds);

  return Object.freeze({
    type: `${SAFE_PROBLEM_TYPE_BASE}/${code}`,
    title: definition.title,
    status: definition.status,
    detail: definition.detail,
    code,
    requestId,
    ...(retryAfterSeconds === undefined ? {} : { retryAfterSeconds }),
  });
}

/** Never accepts an Error message, vendor payload or arbitrary public detail. */
export function mapSecurityFailure(
  failure: SecurityFailure,
  requestId: string,
  options: Readonly<{ retryAfterSeconds?: number }> = {},
): SafeProblem {
  return createSafeProblem(FAILURE_TO_PROBLEM[failure], requestId, options);
}

export const SECURITY_ACTION_STATES = Object.freeze([
  "success",
  "validation_error",
  "authentication_required",
  "session_expired",
  "fresh_auth_required",
  "mfa_required",
  "access_denied",
  "rate_limited",
  "conflict",
  "error",
] as const);

export type SecurityActionState = (typeof SECURITY_ACTION_STATES)[number];

export type SecurityActionResult<Data, Field extends string = string> =
  | Readonly<{ state: "success"; requestId: string; data: Data }>
  | Readonly<{
      state: "validation_error";
      requestId: string;
      problem: SafeProblem;
      fieldErrors: Readonly<Partial<Record<Field, readonly SafeFieldErrorCode[]>>>;
    }>
  | Readonly<{
      state: Exclude<SecurityActionState, "success" | "validation_error">;
      requestId: string;
      problem: SafeProblem;
    }>;

const PROBLEM_TO_ACTION_STATE = Object.freeze({
  invalid_request: "error",
  validation_failed: "validation_error",
  authentication_required: "authentication_required",
  session_expired: "session_expired",
  fresh_auth_required: "fresh_auth_required",
  mfa_required: "mfa_required",
  access_denied: "access_denied",
  resource_unavailable: "access_denied",
  rate_limited: "rate_limited",
  conflict: "conflict",
  temporarily_unavailable: "error",
  internal_error: "error",
} satisfies Readonly<Record<SafeProblemCode, SecurityActionState>>);

type ProblemActionState = Exclude<SecurityActionState, "success">;

export function problemToActionState(problem: SafeProblem): ProblemActionState {
  return PROBLEM_TO_ACTION_STATE[problem.code];
}

export function successActionResult<Data>(
  data: Data,
  requestId: string,
): SecurityActionResult<Data> {
  if (!isSafeRequestId(requestId)) throw new Error("A safe request ID is required");
  return Object.freeze({ state: "success", requestId, data });
}

export function problemActionResult<Data = never>(
  problem: SafeProblem,
): SecurityActionResult<Data> {
  const state = problemToActionState(problem);
  if (state === "validation_error") {
    return Object.freeze({
      state,
      requestId: problem.requestId,
      problem,
      fieldErrors: Object.freeze({}),
    });
  }
  return Object.freeze({ state, requestId: problem.requestId, problem });
}

export function validationActionResult<Field extends string>(
  problem: SafeProblem,
  fieldErrors: Readonly<Partial<Record<Field, readonly SafeFieldErrorCode[]>>>,
): SecurityActionResult<never, Field> {
  if (problem.code !== "validation_failed")
    throw new Error("Validation results require validation_failed");
  const safeErrors: Partial<Record<Field, readonly SafeFieldErrorCode[]>> = {};
  for (const field in fieldErrors) {
    if (!Object.hasOwn(fieldErrors, field)) continue;
    if (!/^[A-Za-z][A-Za-z0-9_.-]{0,63}$/u.test(field))
      throw new Error("Validation field name is unsafe");
    const messages: unknown = Reflect.get(fieldErrors, field);
    if (messages !== undefined) {
      if (!isSafeFieldErrorCodeArray(messages)) {
        throw new Error("Validation errors must use safe field error codes");
      }
      safeErrors[field] = Object.freeze([...messages]);
    }
  }
  return Object.freeze({
    state: "validation_error",
    requestId: problem.requestId,
    problem,
    fieldErrors: Object.freeze(safeErrors),
  });
}
