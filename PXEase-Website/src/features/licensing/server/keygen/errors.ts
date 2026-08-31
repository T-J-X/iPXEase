import { enforceLicensingServerOnly } from "../only";
enforceLicensingServerOnly();

import { createHash } from "node:crypto";

export type KeygenFailureKind =
  | "invalid_configuration"
  | "authentication"
  | "forbidden"
  | "not_found"
  | "conflict"
  | "activation_limit"
  | "fingerprint_conflict"
  | "rate_limited"
  | "invalid_response"
  | "signature_invalid"
  | "cancelled"
  | "timeout"
  | "unavailable"
  | "unknown";

export interface KeygenSafeFailure {
  readonly kind: KeygenFailureKind;
  readonly status: number | null;
  readonly vendorCodes: readonly string[];
  readonly requestId: string | null;
  readonly retryable: boolean;
  readonly retryAfterSeconds: number | null;
}

const SAFE_VENDOR_CODES: ReadonlySet<string> = new Set([
  "FINGERPRINT_TAKEN",
  "KEYGEN_OUTBOUND_POLICY_DENIED",
  "MACHINE_FINGERPRINT_TAKEN",
  "MACHINE_LIMIT_EXCEEDED",
  "OFFLINE_MATERIAL_INVALID",
  "PAGINATION_REQUIRED",
  "RESOURCE_ATTRIBUTE_MISMATCH",
  "RESOURCE_ID_MISMATCH",
  "RESOURCE_METADATA_MISMATCH",
  "RESOURCE_POLICY_MISMATCH",
  "RESOURCE_RELATIONSHIP_MISMATCH",
  "TOO_MANY_MACHINES",
]);

export class KeygenRequestError extends Error implements KeygenSafeFailure {
  readonly kind: KeygenFailureKind;
  readonly status: number | null;
  readonly vendorCodes: readonly string[];
  readonly requestId: string | null;
  readonly retryable: boolean;
  readonly retryAfterSeconds: number | null;

  constructor(failure: KeygenSafeFailure) {
    super(`Keygen request failed (${failure.kind})`);
    this.name = "KeygenRequestError";
    this.kind = failure.kind;
    this.status = failure.status;
    this.vendorCodes = Object.freeze(
      failure.vendorCodes.filter((code) => SAFE_VENDOR_CODES.has(code)),
    );
    this.requestId = digestProviderRequestId(failure.requestId);
    this.retryable = failure.retryable;
    this.retryAfterSeconds = failure.retryAfterSeconds;
  }

  toJSON(): KeygenSafeFailure {
    return {
      kind: this.kind,
      status: this.status,
      vendorCodes: this.vendorCodes,
      requestId: this.requestId,
      retryable: this.retryable,
      retryAfterSeconds: this.retryAfterSeconds,
    };
  }
}

function digestProviderRequestId(value: string | null): string | null {
  if (value === null || value.length < 1 || value.length > 1_024) return null;
  return `h1_${createHash("sha256").update(value, "utf8").digest("base64url")}`;
}

export class KeygenAmbiguousWriteError extends Error {
  readonly code = "KEYGEN_AMBIGUOUS_WRITE";
  readonly requestId: string | null;

  constructor(requestId: string | null) {
    super("Keygen write outcome is ambiguous and requires retrieval or reconciliation");
    this.name = "KeygenAmbiguousWriteError";
    this.requestId = requestId;
  }
}

/**
 * Failures that must leave durable work queued. A whole-request timeout is
 * deliberately non-retryable inside the HTTP request, but remains recoverable
 * by the bounded asynchronous reconciliation worker.
 */
export function isKeygenRecoverableFailure(error: unknown): error is KeygenRequestError {
  return (
    error instanceof KeygenRequestError &&
    error.kind !== "cancelled" &&
    (error.retryable || error.kind === "timeout" || error.kind === "unavailable")
  );
}

export function mapKeygenFailure(
  status: number | null,
  vendorCodes: readonly string[],
): Pick<KeygenSafeFailure, "kind" | "retryable"> {
  const codes = new Set(vendorCodes.map((code) => code.toUpperCase()));

  if (codes.has("MACHINE_LIMIT_EXCEEDED") || codes.has("TOO_MANY_MACHINES")) {
    return { kind: "activation_limit", retryable: false };
  }
  if (codes.has("FINGERPRINT_TAKEN") || codes.has("MACHINE_FINGERPRINT_TAKEN")) {
    return { kind: "fingerprint_conflict", retryable: false };
  }
  if (status === 401) return { kind: "authentication", retryable: false };
  if (status === 403) return { kind: "forbidden", retryable: false };
  if (status === 404) return { kind: "not_found", retryable: false };
  if (status === 409 || status === 422) return { kind: "conflict", retryable: false };
  if (status === 429) return { kind: "rate_limited", retryable: true };
  if (status !== null && status >= 500) return { kind: "unavailable", retryable: true };
  return { kind: "unknown", retryable: false };
}
