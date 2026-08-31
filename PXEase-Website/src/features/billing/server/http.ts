/* oxlint-disable eslint/no-await-in-loop -- stream chunks must be consumed and bounded in order */
import { BillingError, isBillingError } from "../domain/errors";
import { toBillingInterruption } from "../public/billing-interruption";
import { requireBillingHttpSecurity } from "./runtime";

const MAX_BILLING_ACTION_BODY_BYTES = 4_096;

function isUnknownRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

export async function readBoundedRequestText(request: Request, maxBytes: number): Promise<string> {
  const declaredLength = Number(request.headers.get("content-length") ?? "0");
  if (Number.isFinite(declaredLength) && declaredLength > maxBytes) {
    throw new BillingError("payload_too_large", "Request body is too large", {
      httpStatus: 413,
    });
  }
  if (request.body === null) return "";
  const reader = request.body.getReader();
  const chunks: Uint8Array[] = [];
  let received = 0;
  while (true) {
    const result = await reader.read();
    if (result.done) break;
    received += result.value.byteLength;
    if (received > maxBytes) {
      await reader.cancel();
      throw new BillingError("payload_too_large", "Request body is too large", {
        httpStatus: 413,
      });
    }
    chunks.push(result.value);
  }
  const body = new Uint8Array(received);
  let offset = 0;
  for (const chunk of chunks) {
    body.set(chunk, offset);
    offset += chunk.byteLength;
  }
  try {
    return new TextDecoder("utf-8", { fatal: true }).decode(body);
  } catch {
    throw new BillingError("invalid_input", "Request body is not valid UTF-8", {
      httpStatus: 400,
    });
  }
}

export function billingJson(value: unknown, status = 200): Response {
  return Response.json(value, {
    status,
    headers: {
      "Cache-Control": "private, no-store, max-age=0",
      Pragma: "no-cache",
      "X-Content-Type-Options": "nosniff",
    },
  });
}

export function billingProblem(error: unknown): Response {
  const interruption = toBillingInterruption(error);
  if (interruption !== null) {
    const status =
      interruption.failure === "invalid_request"
        ? 400
        : interruption.failure === "forbidden"
          ? 403
          : interruption.failure === "object_not_found_or_forbidden"
            ? 404
            : 401;
    const problemCode =
      interruption.failure === "unauthenticated"
        ? "authentication_required"
        : interruption.failure === "forbidden"
          ? "access_denied"
          : interruption.failure === "object_not_found_or_forbidden"
            ? "resource_unavailable"
            : interruption.failure;
    return billingJson(
      {
        type: `https://ipxease.app/problems/${problemCode}`,
        title:
          status === 400
            ? "Billing request rejected"
            : status === 403
              ? "Access denied"
              : "Authentication required",
        status,
        retryable: false,
      },
      status,
    );
  }
  if (isBillingError(error)) {
    return billingJson(
      {
        type: `https://ipxease.app/problems/${error.code}`,
        title: error.httpStatus >= 500 ? "Billing service unavailable" : "Billing request rejected",
        status: error.httpStatus,
        retryable: error.retryable,
      },
      error.httpStatus,
    );
  }
  return billingJson(
    {
      type: "https://ipxease.app/problems/billing-unavailable",
      title: "Billing service unavailable",
      status: 503,
      retryable: true,
    },
    503,
  );
}

/** ASVS V13.2/V13.4: media type, length, shape, and unexpected-field validation. */
export async function readStrictJson(
  request: Request,
  allowedKeys: readonly string[],
): Promise<Record<string, unknown>> {
  const contentType = request.headers.get("content-type")?.split(";", 1)[0]?.trim().toLowerCase();
  if (contentType !== "application/json") {
    throw new BillingError("invalid_input", "Content-Type must be application/json", {
      httpStatus: 415,
    });
  }
  const body = await readBoundedRequestText(request, MAX_BILLING_ACTION_BODY_BYTES);
  let parsed: unknown;
  try {
    parsed = JSON.parse(body);
  } catch {
    throw new BillingError("invalid_input", "Malformed JSON body", {
      httpStatus: 400,
    });
  }
  if (!isUnknownRecord(parsed)) {
    throw new BillingError("invalid_input", "JSON body must be an object", {
      httpStatus: 400,
    });
  }
  const result = parsed;
  const allowedKeySet = new Set(allowedKeys);
  if (Object.keys(result).some((key) => !allowedKeySet.has(key))) {
    throw new BillingError("invalid_input", "Unexpected billing action field", {
      httpStatus: 400,
    });
  }
  return result;
}

export async function protectBillingRoute(
  request: Request,
  options: { scope: string; mutation: boolean },
): Promise<void> {
  await requireBillingHttpSecurity().protect(request, options);
}
