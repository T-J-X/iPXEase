"use client";

import { prepareRecoveryCodesRevealRequest } from "./recovery-code-reveal.action";
import {
  RECOVERY_CODES_PURPOSE_HEADER_NAME,
  RECOVERY_CODES_REVEAL_ENDPOINT,
  RECOVERY_CODES_REVEAL_METHOD,
  type RecoveryCodesRevealHandoffDto,
} from "./recovery-code-reveal-contract";
import {
  hasRecoverySecretResponsePolicy,
  parseRecoveryCodesRevealResponse,
  readRecoveryCodesProblem,
  type RecoveryCodesClientOutcome,
} from "./recovery-code-response";

const MAX_RESPONSE_BYTES = 16_384;

function isUnknownRecord(value: unknown): value is Readonly<Record<string, unknown>> {
  return typeof value === "object" && value !== null;
}

export function isExactHandoff(value: unknown): value is RecoveryCodesRevealHandoffDto {
  if (!isUnknownRecord(value)) return false;
  const candidate = value;
  return (
    candidate.state === "ready" &&
    candidate.endpoint === RECOVERY_CODES_REVEAL_ENDPOINT &&
    candidate.method === RECOVERY_CODES_REVEAL_METHOD &&
    candidate.purposeHeaderName === RECOVERY_CODES_PURPOSE_HEADER_NAME &&
    (candidate.purpose === "totp_enrolment" || candidate.purpose === "rotation")
  );
}

/**
 * Performs exactly one reveal attempt. It never retries: once the request may
 * have reached the server, the one-time ceremony must be treated as consumed.
 */
export async function revealRecoveryCodes(handoff: unknown): Promise<RecoveryCodesClientOutcome> {
  if (!isExactHandoff(handoff)) return Object.freeze({ state: "error" });

  let csrf;
  try {
    csrf = await prepareRecoveryCodesRevealRequest(handoff.purpose);
  } catch {
    return Object.freeze({ state: "unavailable" });
  }
  if (csrf.state !== "success") return readRecoveryCodesProblem(csrf);

  try {
    const response = await fetch(RECOVERY_CODES_REVEAL_ENDPOINT, {
      method: RECOVERY_CODES_REVEAL_METHOD,
      cache: "no-store",
      credentials: "same-origin",
      redirect: "error",
      referrerPolicy: "no-referrer",
      headers: {
        Accept: "application/json",
        [csrf.data.headerName]: csrf.data.token,
        [RECOVERY_CODES_PURPOSE_HEADER_NAME]: handoff.purpose,
      },
    });
    const contentType = response.headers.get("content-type")?.toLowerCase() ?? "";
    if (
      !contentType.startsWith("application/json") ||
      !hasRecoverySecretResponsePolicy(response.headers)
    ) {
      return Object.freeze({ state: "error" });
    }
    const body = await response.text();
    if (body.length === 0 || body.length > MAX_RESPONSE_BYTES) {
      return Object.freeze({ state: "error" });
    }
    const result = parseRecoveryCodesRevealResponse(JSON.parse(body) as unknown, handoff.purpose);
    if (response.ok !== (result.state === "revealed")) {
      return Object.freeze({ state: "error" });
    }
    return result;
  } catch {
    return Object.freeze({ state: "unavailable" });
  }
}

export type { RecoveryCodesClientOutcome, RecoveryCodesRevealHandoffDto };
