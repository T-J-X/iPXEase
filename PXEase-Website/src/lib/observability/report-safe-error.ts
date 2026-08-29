import { captureException } from "@sentry/nextjs";

import {
  createRequestId,
  isRequestId,
  toPublicErrorReference,
  type RequestId,
} from "./request-id";
import type {
  ObservabilityComponent,
  SafeErrorCode,
  SafeRouteClass,
  SafeSeverity,
} from "./types";

export interface SafeErrorReportInput {
  readonly code: SafeErrorCode;
  readonly component: ObservabilityComponent;
  readonly requestId?: RequestId | string | null;
  readonly routeClass?: SafeRouteClass;
  readonly severity?: SafeSeverity;
}

export interface SafeErrorReport {
  readonly code: SafeErrorCode;
  readonly reference: string;
  readonly requestId?: RequestId;
}

function createTelemetryError(code: SafeErrorCode): Error {
  const error = new Error(`IPXEase safe failure: ${code}`);
  error.name = "IPXEaseSafeError";
  return error;
}

/**
 * Reports only caller-selected classifications. The raw error is deliberately
 * never forwarded to logs, Sentry contexts, or tags.
 */
export function reportSafeError(
  error: unknown,
  input: SafeErrorReportInput,
): SafeErrorReport {
  void error;

  const requestId = isRequestId(input.requestId) ? input.requestId : undefined;
  let reference = toPublicErrorReference(requestId);
  if (!reference) {
    try {
      reference = createRequestId();
    } catch {
      reference = "report_unavailable";
    }
  }

  try {
    captureException(createTelemetryError(input.code), {
      level: input.severity ?? "error",
      tags: {
        "ipxease.component": input.component,
        "ipxease.error_code": input.code,
        "ipxease.route_class": input.routeClass ?? "unknown",
      },
      contexts: {
        ipxease: {
          reference,
          ...(requestId ? { request_id: requestId } : {}),
        },
      },
    });
  } catch {
    // Reporting must never replace or compound the user-visible failure.
  }

  return {
    code: input.code,
    reference,
    ...(requestId ? { requestId } : {}),
  };
}
