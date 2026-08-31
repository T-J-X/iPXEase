import "server-only";

import type { AuthEnumerationOperation, AuthEnumerationTimingPolicy } from "./ports";

export const AUTH_ENUMERATION_MINIMUM_DURATION_MS = 500;

interface EnumerationTimingOptions {
  readonly minimumDurationMs?: number;
  readonly now?: () => number;
  readonly delay?: (milliseconds: number) => Promise<void>;
}

function defaultDelay(milliseconds: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, milliseconds));
}

/**
 * Equalizes valid account-sensitive requests below a fixed floor. Rate limits
 * remain the primary abuse control; the delay is outcome-independent and has
 * no process-global counters or mutable calibration state.
 */
export function createAuthEnumerationTimingPolicy(
  options: EnumerationTimingOptions = {},
): AuthEnumerationTimingPolicy {
  const minimumDurationMs = options.minimumDurationMs ?? AUTH_ENUMERATION_MINIMUM_DURATION_MS;
  if (
    !Number.isSafeInteger(minimumDurationMs) ||
    minimumDurationMs < 100 ||
    minimumDurationMs > 2_000
  ) {
    throw new Error("Authentication timing floor must be between 100 and 2000 milliseconds");
  }
  const now = options.now ?? (() => performance.now());
  const delay = options.delay ?? defaultDelay;

  return Object.freeze({
    start: now,
    async complete(_input: {
      readonly operation: AuthEnumerationOperation;
      readonly startedAt: number;
    }) {
      const elapsed = now() - _input.startedAt;
      if (!Number.isFinite(elapsed) || elapsed < 0) {
        throw new Error("Authentication timing clock moved backwards");
      }
      const remaining = Math.ceil(minimumDurationMs - elapsed);
      if (remaining > 0) await delay(remaining);
    },
  });
}
