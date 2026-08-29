export type BillingErrorCode =
  | "authentication_required"
  | "access_denied"
  | "fresh_auth_required"
  | "invalid_input"
  | "offer_unavailable"
  | "catalogue_invalid"
  | "billing_not_configured"
  | "vendor_unavailable"
  | "ambiguous_vendor_result"
  | "preview_expired"
  | "preview_conflict"
  | "webhook_invalid"
  | "webhook_stale"
  | "payload_too_large"
  | "manual_review_required";

export class BillingError extends Error {
  readonly code: BillingErrorCode;
  readonly retryable: boolean;
  readonly httpStatus: number;

  constructor(
    code: BillingErrorCode,
    message: string,
    options: { retryable?: boolean; httpStatus?: number; cause?: unknown } = {},
  ) {
    super(message, { cause: options.cause });
    this.name = "BillingError";
    this.code = code;
    this.retryable = options.retryable ?? false;
    this.httpStatus = options.httpStatus ?? 400;
  }
}

export function isBillingError(value: unknown): value is BillingError {
  return value instanceof BillingError;
}
