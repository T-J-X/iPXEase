import { isRequestId, type RequestId } from "./request-id";
import type { ObservabilityComponent, SafeErrorCode, SafeOutcome, StructuredEvent } from "./types";

export interface StructuredLogInput {
  readonly component: ObservabilityComponent;
  readonly event: StructuredEvent;
  readonly outcome: SafeOutcome;
  readonly requestId?: RequestId | string;
  readonly errorCode?: SafeErrorCode;
  readonly durationMs?: number;
  readonly attempt?: number;
  readonly count?: number;
}

export interface StructuredLogRecord {
  readonly timestamp: string;
  readonly level: "error" | "info" | "warn";
  readonly component: ObservabilityComponent;
  readonly event: StructuredEvent;
  readonly outcome: SafeOutcome;
  readonly requestId?: RequestId;
  readonly errorCode?: SafeErrorCode;
  readonly durationMs?: number;
  readonly attempt?: number;
  readonly count?: number;
}

export type StructuredLogWriter = (line: string) => void;

function boundedInteger(value: number | undefined): number | undefined {
  return Number.isSafeInteger(value) && value !== undefined && value >= 0
    ? Math.min(value, Number.MAX_SAFE_INTEGER)
    : undefined;
}

function levelFor(outcome: SafeOutcome): StructuredLogRecord["level"] {
  if (outcome === "failed") return "error";
  if (outcome === "degraded" || outcome === "rejected") return "warn";
  return "info";
}

export function createStructuredLog(
  input: StructuredLogInput,
  now: () => Date = () => new Date(),
): StructuredLogRecord {
  const requestId = isRequestId(input.requestId) ? input.requestId : undefined;
  const durationMs = boundedInteger(input.durationMs);
  const attempt = boundedInteger(input.attempt);
  const count = boundedInteger(input.count);

  return {
    timestamp: now().toISOString(),
    level: levelFor(input.outcome),
    component: input.component,
    event: input.event,
    outcome: input.outcome,
    ...(requestId ? { requestId } : {}),
    ...(input.errorCode ? { errorCode: input.errorCode } : {}),
    ...(durationMs !== undefined ? { durationMs } : {}),
    ...(attempt !== undefined ? { attempt } : {}),
    ...(count !== undefined ? { count } : {}),
  };
}

export function emitStructuredLog(
  input: StructuredLogInput,
  writer: StructuredLogWriter = (line) => {
    // oxlint-disable-next-line no-console -- The default server transport is one JSON line on stdout.
    console.log(line);
  },
): StructuredLogRecord {
  const record = createStructuredLog(input);
  try {
    writer(JSON.stringify(record));
  } catch {
    // Telemetry transport failure cannot replace the application outcome.
  }
  return record;
}
