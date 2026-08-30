"use client";

import {
  prepareRecoveryCodesRevealRequest,
  prepareRecoveryCodesRevealStatusRequest,
} from "./recovery-code-reveal.action";
import {
  RECOVERY_CODES_OPERATION_HEADER_NAME,
  RECOVERY_CODES_PURPOSE_HEADER_NAME,
  RECOVERY_CODES_REVEAL_ENDPOINT,
  RECOVERY_CODES_REVEAL_METHOD,
  RECOVERY_CODES_REVEAL_STATUS_ENDPOINT,
  RECOVERY_CODES_REVEAL_STATUS_METHOD,
  type RecoveryCodesRevealHandoffDto,
} from "./recovery-code-reveal-contract";
import {
  hasRecoverySecretResponsePolicy,
  parseRecoveryCodesRevealResponse,
  parseRecoveryCodesRevealStatusResponse,
  readRecoveryCodesProblem,
  type RecoveryCodesClientOutcome,
  type RecoveryCodesRevealStatusOutcome,
} from "./recovery-code-response";

const MAX_RESPONSE_BYTES = 16_384;
const OPERATION_REFERENCE_PATTERN = /^[A-Za-z0-9_-]{32,256}$/u;
const HANDOFF_KEYS = Object.freeze([
  "endpoint",
  "expiresAt",
  "method",
  "operationHeaderName",
  "operationReference",
  "purpose",
  "purposeHeaderName",
  "state",
  "statusEndpoint",
  "statusMethod",
] as const);

export const RECOVERY_CODES_REQUEST_DEADLINE_DEFAULT_MILLISECONDS = 15_000;
export const RECOVERY_CODES_REQUEST_DEADLINE_MIN_MILLISECONDS = 1_000;
export const RECOVERY_CODES_REQUEST_DEADLINE_MAX_MILLISECONDS = 30_000;

export interface RecoveryCodesRevealAttemptOptions {
  readonly signal?: AbortSignal;
  readonly deadlineMilliseconds?: number;
}

export interface RecoveryCodesRevealStatusOptions {
  readonly signal?: AbortSignal;
  readonly deadlineMilliseconds?: number;
}

function isUnknownRecord(value: unknown): value is Readonly<Record<string, unknown>> {
  return typeof value === "object" && value !== null;
}

function hasExactKeys(value: Readonly<Record<string, unknown>>): boolean {
  const keys = Object.keys(value).toSorted();
  return (
    keys.length === HANDOFF_KEYS.length && keys.every((key, index) => key === HANDOFF_KEYS[index])
  );
}

export function isExactHandoff(value: unknown): value is RecoveryCodesRevealHandoffDto {
  if (!isUnknownRecord(value) || !hasExactKeys(value)) return false;
  return (
    value.state === "ready" &&
    value.endpoint === RECOVERY_CODES_REVEAL_ENDPOINT &&
    value.method === RECOVERY_CODES_REVEAL_METHOD &&
    value.statusEndpoint === RECOVERY_CODES_REVEAL_STATUS_ENDPOINT &&
    value.statusMethod === RECOVERY_CODES_REVEAL_STATUS_METHOD &&
    value.purposeHeaderName === RECOVERY_CODES_PURPOSE_HEADER_NAME &&
    value.operationHeaderName === RECOVERY_CODES_OPERATION_HEADER_NAME &&
    (value.purpose === "totp_enrolment" || value.purpose === "rotation") &&
    typeof value.operationReference === "string" &&
    OPERATION_REFERENCE_PATTERN.test(value.operationReference) &&
    typeof value.expiresAt === "string" &&
    Number.isFinite(Date.parse(value.expiresAt))
  );
}

function deadline(options: RecoveryCodesRevealAttemptOptions | RecoveryCodesRevealStatusOptions) {
  const value =
    options.deadlineMilliseconds ?? RECOVERY_CODES_REQUEST_DEADLINE_DEFAULT_MILLISECONDS;
  return Number.isSafeInteger(value) &&
    value >= RECOVERY_CODES_REQUEST_DEADLINE_MIN_MILLISECONDS &&
    value <= RECOVERY_CODES_REQUEST_DEADLINE_MAX_MILLISECONDS
    ? value
    : null;
}

function createBoundedSignal(
  options: RecoveryCodesRevealAttemptOptions | RecoveryCodesRevealStatusOptions,
  deadlineMilliseconds: number,
) {
  const controller = new AbortController();
  const abort = () => controller.abort();
  if (options.signal?.aborted) controller.abort();
  else options.signal?.addEventListener("abort", abort, { once: true });
  const timeoutId = globalThis.setTimeout(abort, deadlineMilliseconds);
  return Object.freeze({
    signal: controller.signal,
    dispose() {
      globalThis.clearTimeout(timeoutId);
      options.signal?.removeEventListener("abort", abort);
    },
  });
}

async function bounded<Value>(work: Promise<Value>, signal: AbortSignal): Promise<Value> {
  return new Promise((resolve, reject) => {
    if (signal.aborted) {
      reject(new DOMException("Request cancelled", "AbortError"));
      return;
    }
    const abort = () => reject(new DOMException("Request cancelled", "AbortError"));
    const settle = <Result>(complete: (value: Result) => void, value: Result) => {
      signal.removeEventListener("abort", abort);
      complete(value);
    };
    signal.addEventListener("abort", abort, { once: true });
    void Promise.resolve(work).then(
      (value) => settle(resolve, value),
      (error: unknown) => settle(reject, error),
    );
  });
}

async function readBoundedJson(response: Response, signal: AbortSignal): Promise<unknown> {
  const body = await bounded(response.text(), signal);
  if (body.length === 0 || body.length > MAX_RESPONSE_BYTES) throw new Error("Invalid response");
  return JSON.parse(body) as unknown;
}

/**
 * Performs exactly one reveal attempt. It never retries. Cancellation before
 * fetch dispatch is safe to retry; any ambiguity after dispatch is fenced as
 * outcome_unknown and must be resolved only through the status facade.
 */
export async function revealRecoveryCodes(
  handoff: unknown,
  options: RecoveryCodesRevealAttemptOptions = {},
): Promise<RecoveryCodesClientOutcome> {
  if (!isExactHandoff(handoff)) return Object.freeze({ state: "error" });
  const deadlineMilliseconds = deadline(options);
  if (deadlineMilliseconds === null) return Object.freeze({ state: "error" });
  const boundedSignal = createBoundedSignal(options, deadlineMilliseconds);
  let dispatched = false;
  try {
    if (boundedSignal.signal.aborted) {
      return Object.freeze({
        state: "cancelled_before_dispatch",
        operationReference: handoff.operationReference,
      });
    }
    const csrf = await bounded(
      prepareRecoveryCodesRevealRequest(handoff.purpose),
      boundedSignal.signal,
    );
    if (csrf.state !== "success") return readRecoveryCodesProblem(csrf);
    if (boundedSignal.signal.aborted) {
      return Object.freeze({
        state: "cancelled_before_dispatch",
        operationReference: handoff.operationReference,
      });
    }

    dispatched = true;
    const response = await bounded(
      fetch(handoff.endpoint, {
        method: handoff.method,
        cache: "no-store",
        credentials: "same-origin",
        redirect: "error",
        referrerPolicy: "no-referrer",
        signal: boundedSignal.signal,
        headers: {
          Accept: "application/json",
          [csrf.data.headerName]: csrf.data.token,
          [handoff.purposeHeaderName]: handoff.purpose,
          [handoff.operationHeaderName]: handoff.operationReference,
        },
      }),
      boundedSignal.signal,
    );
    const contentType = response.headers.get("content-type")?.toLowerCase() ?? "";
    if (
      !contentType.startsWith("application/json") ||
      !hasRecoverySecretResponsePolicy(response.headers)
    ) {
      return Object.freeze({
        state: "outcome_unknown",
        operationReference: handoff.operationReference,
      });
    }
    const body = await readBoundedJson(response, boundedSignal.signal);
    const result = parseRecoveryCodesRevealResponse(body, handoff.purpose);
    if (result.state === "revealed") {
      return response.ok
        ? result
        : Object.freeze({
            state: "outcome_unknown" as const,
            operationReference: handoff.operationReference,
          });
    }
    if (isUnknownRecord(body) && body.state === "status") {
      const statusResult = parseRecoveryCodesRevealStatusResponse(body);
      return Object.freeze({
        state: "outcome_unknown",
        operationReference: handoff.operationReference,
        ...(statusResult.state === "status" ? { requestId: statusResult.requestId } : {}),
      });
    }
    if (result.state === "unavailable" || result.state === "error" || response.ok) {
      return Object.freeze({
        state: "outcome_unknown",
        operationReference: handoff.operationReference,
        ...(result.requestId === undefined ? {} : { requestId: result.requestId }),
      });
    }
    return result;
  } catch {
    if (!dispatched && !boundedSignal.signal.aborted) {
      return Object.freeze({ state: "unavailable" });
    }
    return Object.freeze({
      state: dispatched ? "outcome_unknown" : "cancelled_before_dispatch",
      operationReference: handoff.operationReference,
    });
  } finally {
    boundedSignal.dispose();
  }
}

/** Performs one read-only status request. It never polls or retries automatically. */
export async function readRecoveryCodesRevealStatus(
  handoff: unknown,
  options: RecoveryCodesRevealStatusOptions = {},
): Promise<RecoveryCodesRevealStatusOutcome> {
  if (!isExactHandoff(handoff)) return Object.freeze({ state: "error" });
  const deadlineMilliseconds = deadline(options);
  if (deadlineMilliseconds === null) return Object.freeze({ state: "error" });
  const boundedSignal = createBoundedSignal(options, deadlineMilliseconds);
  try {
    if (boundedSignal.signal.aborted) return Object.freeze({ state: "cancelled" });
    const csrf = await bounded(prepareRecoveryCodesRevealStatusRequest(), boundedSignal.signal);
    if (csrf.state !== "success") return readRecoveryCodesProblem(csrf);
    const response = await bounded(
      fetch(handoff.statusEndpoint, {
        method: handoff.statusMethod,
        cache: "no-store",
        credentials: "same-origin",
        redirect: "error",
        referrerPolicy: "no-referrer",
        signal: boundedSignal.signal,
        headers: {
          Accept: "application/json",
          [csrf.data.headerName]: csrf.data.token,
          [handoff.operationHeaderName]: handoff.operationReference,
        },
      }),
      boundedSignal.signal,
    );
    const contentType = response.headers.get("content-type")?.toLowerCase() ?? "";
    if (
      !contentType.startsWith("application/json") ||
      !hasRecoverySecretResponsePolicy(response.headers)
    ) {
      return Object.freeze({ state: "error" });
    }
    const result = parseRecoveryCodesRevealStatusResponse(
      await readBoundedJson(response, boundedSignal.signal),
    );
    return response.ok === (result.state === "status") ? result : Object.freeze({ state: "error" });
  } catch {
    return Object.freeze({
      state: boundedSignal.signal.aborted ? "cancelled" : "unavailable",
    });
  } finally {
    boundedSignal.dispose();
  }
}

export type {
  RecoveryCodesClientOutcome,
  RecoveryCodesRevealHandoffDto,
  RecoveryCodesRevealStatusOutcome,
};
