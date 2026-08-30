import type { RequestId as ContractRequestId } from "@/contracts/shared";

const UUID_REQUEST_ID = /^[0-9a-f]{8}-[0-9a-f]{4}-[47][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const PUBLIC_ERROR_REFERENCE = /^[A-Za-z0-9_-]{6,64}$/;

/** W05 owns the canonical cross-workstream request ID brand. */
export type RequestId = ContractRequestId;

export const REQUEST_ID_HEADER = "x-request-id";

export interface RequestIdentity {
  readonly requestId: RequestId;
  readonly source: "generated" | "trusted-upstream";
}

export interface ResolveRequestIdInput {
  /** Only set this for a value supplied by a configured, authenticated proxy. */
  readonly trustedUpstreamValue?: string | null;
  readonly randomUUID?: () => string;
}

/** The sole checked adapter from untrusted text into W05's branded type. */
export function parseRequestId(value: unknown): RequestId | undefined {
  if (typeof value !== "string" || !UUID_REQUEST_ID.test(value)) {
    return undefined;
  }

  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- The UUID boundary check constructs W05's opaque brand.
  return value as RequestId;
}

export function isRequestId(value: unknown): value is RequestId {
  return parseRequestId(value) !== undefined;
}

export function createRequestId(randomUUID: () => string = () => crypto.randomUUID()): RequestId {
  const candidate = randomUUID();

  if (!isRequestId(candidate)) {
    throw new Error("The request ID generator returned an invalid UUID");
  }

  return candidate;
}

export function resolveRequestId(input: ResolveRequestIdInput = {}): RequestIdentity {
  if (isRequestId(input.trustedUpstreamValue)) {
    return {
      requestId: input.trustedUpstreamValue,
      source: "trusted-upstream",
    };
  }

  return {
    requestId: createRequestId(input.randomUUID),
    source: "generated",
  };
}

export function requestIdResponseHeaders(
  requestId: RequestId,
  initialHeaders?: HeadersInit,
): Headers {
  const headers = new Headers(initialHeaders);
  headers.set(REQUEST_ID_HEADER, requestId);
  return headers;
}

export function toPublicErrorReference(value: unknown): string | undefined {
  return typeof value === "string" && PUBLIC_ERROR_REFERENCE.test(value) ? value : undefined;
}
