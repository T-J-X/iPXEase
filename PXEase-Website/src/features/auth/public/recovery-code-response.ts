import { PRIVATE_NO_STORE_HEADERS } from "@/lib/security/cache-policy";

import {
  isRecoveryRevealPublicStatus,
  type RecoveryCodesRevealPurpose,
  type RecoveryCodesRevealStatusDto,
} from "./recovery-code-reveal-contract";

interface RecoveryCodesCorrelatedFailure {
  readonly state:
    | "authentication_required"
    | "session_expired"
    | "fresh_auth_required"
    | "mfa_required"
    | "rate_limited";
  readonly requestId: string;
}

type RecoveryCodesProblemOutcome =
  | Readonly<RecoveryCodesCorrelatedFailure>
  | Readonly<{
      state: "unavailable" | "error";
      requestId?: string;
    }>;

export type RecoveryCodesClientOutcome =
  | Readonly<{
      state: "revealed";
      requestId: string;
      purpose: RecoveryCodesRevealPurpose;
      recoveryCodes: readonly string[];
    }>
  | RecoveryCodesProblemOutcome
  | Readonly<{
      state: "cancelled_before_dispatch" | "outcome_unknown";
      operationReference: string;
      requestId?: string;
    }>;

export type RecoveryCodesRevealStatusOutcome =
  | Readonly<{
      state: "status";
      requestId: string;
      operation: RecoveryCodesRevealStatusDto;
    }>
  | RecoveryCodesProblemOutcome
  | Readonly<{
      state: "cancelled";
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

const HTTP_FIELD_NAME_PATTERN = /^[!#$%&'*+\-.^_`|~0-9A-Za-z]+$/u;
const REQUIRED_VARY_FIELD_NAMES = Object.freeze(["cookie", "authorization"] as const);

function hasRecoverySecretVaryPolicy(value: string | null): boolean {
  if (value === null) return false;
  const members = value.split(",");
  if (members.length === 0) return false;
  const fieldNames = new Set<string>();
  // Extra valid field names only increase cache-key separation and allow framework-owned tokens.
  for (const member of members) {
    const fieldName = member.trim();
    if (fieldName.length === 0 || fieldName === "*" || !HTTP_FIELD_NAME_PATTERN.test(fieldName)) {
      return false;
    }
    fieldNames.add(fieldName.toLowerCase());
  }
  return REQUIRED_VARY_FIELD_NAMES.every((fieldName) => fieldNames.has(fieldName));
}

export function hasRecoverySecretResponsePolicy(headers: Headers): boolean {
  return (
    Object.entries(RECOVERY_SECRET_RESPONSE_HEADERS).every(
      ([name, expected]) => name === "Vary" || headers.get(name) === expected,
    ) && hasRecoverySecretVaryPolicy(headers.get("Vary"))
  );
}

export function readRecoveryCodesProblem(value: unknown): RecoveryCodesProblemOutcome {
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

export function parseRecoveryCodesRevealStatusResponse(
  value: unknown,
): RecoveryCodesRevealStatusOutcome {
  if (!isUnknownRecord(value) || !("state" in value)) {
    return Object.freeze({ state: "error" });
  }
  if (value.state !== "status") return readRecoveryCodesProblem(value);
  if (
    typeof value.requestId !== "string" ||
    !REQUEST_ID_PATTERN.test(value.requestId) ||
    !isUnknownRecord(value.operation) ||
    !isRecoveryRevealPublicStatus(value.operation.status)
  ) {
    return Object.freeze({ state: "error" });
  }
  const purpose = value.operation.purpose;
  const expiresAt = value.operation.expiresAt;
  if (
    (purpose !== undefined && purpose !== "totp_enrolment" && purpose !== "rotation") ||
    (expiresAt !== undefined &&
      (typeof expiresAt !== "string" || !Number.isFinite(Date.parse(expiresAt))))
  ) {
    return Object.freeze({ state: "error" });
  }
  // Runtime validation above establishes W05's canonical ISO date-time boundary.
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- checked ISO date-time to W05 brand
  const canonicalExpiresAt = expiresAt as RecoveryCodesRevealStatusDto["expiresAt"];
  const operation: RecoveryCodesRevealStatusDto = Object.freeze({
    status: value.operation.status,
    ...(purpose === undefined ? {} : { purpose }),
    ...(canonicalExpiresAt === undefined ? {} : { expiresAt: canonicalExpiresAt }),
  });
  return Object.freeze({
    state: "status",
    requestId: value.requestId,
    operation,
  });
}
