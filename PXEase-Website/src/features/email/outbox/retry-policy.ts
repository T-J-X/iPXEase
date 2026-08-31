export const EMAIL_MAX_DELIVERY_ATTEMPTS = 6;
export const EMAIL_RETRY_BASE_DELAY_MS = 30_000;
export const EMAIL_RETRY_MAX_DELAY_MS = 6 * 60 * 60 * 1_000;

export function emailRetryDelayMs(attempt: number, jitterUnit: number): number {
  if (!Number.isInteger(attempt) || attempt < 1) {
    throw new RangeError("Email delivery attempt must be a positive integer.");
  }
  if (!Number.isFinite(jitterUnit) || jitterUnit < 0 || jitterUnit > 1) {
    throw new RangeError("Email retry jitter must be between zero and one.");
  }

  const exponential = Math.min(
    EMAIL_RETRY_BASE_DELAY_MS * 2 ** (attempt - 1),
    EMAIL_RETRY_MAX_DELAY_MS,
  );
  const jitterMultiplier = 0.8 + jitterUnit * 0.4;
  return Math.round(exponential * jitterMultiplier);
}

export function canRetryEmail(attempt: number): boolean {
  return Number.isInteger(attempt) && attempt < EMAIL_MAX_DELIVERY_ATTEMPTS;
}

export function isRetryableProviderFailure(code: string, statusCode: number | null): boolean {
  if (statusCode === 408 || statusCode === 429 || (statusCode !== null && statusCode >= 500)) {
    return true;
  }

  return new Set([
    "application_error",
    "concurrent_idempotent_requests",
    "internal_server_error",
    "rate_limit_exceeded",
  ]).has(code);
}
