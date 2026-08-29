import { enforceLicensingServerOnly } from "../server/only";
enforceLicensingServerOnly();

import {
  LICENSING_RETRY_DELAY_FALLBACK_SECONDS,
  LICENSING_RETRY_DELAY_MAX_SECONDS,
} from "@/contracts/gateways/licensing-repository";
import type { IsoDateTime } from "@/contracts/shared";

import { KeygenRequestError } from "../server/keygen/errors";

const RETRY_JITTER_MAX_MILLISECONDS = 250;

export interface KeygenRetrySchedulingDependencies {
  readonly now: () => Date;
  readonly random: () => number;
}

/**
 * Converts provider guidance into a trusted, bounded absolute eligibility time.
 * Jitter is additive, so a valid Retry-After minimum is never shortened.
 */
export function deriveKeygenRetryAt(
  error: unknown,
  dependencies: Readonly<KeygenRetrySchedulingDependencies>,
): IsoDateTime {
  const now = dependencies.now();
  if (!Number.isFinite(now.getTime())) {
    throw new TypeError("Licensing retry clock must return a valid date");
  }
  const random = dependencies.random();
  if (!Number.isFinite(random) || random < 0 || random >= 1) {
    throw new TypeError("Licensing retry random source must return a value in [0, 1)");
  }

  const providerDelay = error instanceof KeygenRequestError ? error.retryAfterSeconds : null;
  const positiveProviderDelay =
    providerDelay !== null && Number.isFinite(providerDelay) && providerDelay > 0
      ? Math.ceil(providerDelay)
      : LICENSING_RETRY_DELAY_FALLBACK_SECONDS;
  const delaySeconds = Math.min(positiveProviderDelay, LICENSING_RETRY_DELAY_MAX_SECONDS);
  const baseDelayMilliseconds = delaySeconds * 1_000;
  const jitterRoom = Math.max(0, LICENSING_RETRY_DELAY_MAX_SECONDS * 1_000 - baseDelayMilliseconds);
  const jitterMilliseconds = Math.floor(
    random * Math.min(RETRY_JITTER_MAX_MILLISECONDS, jitterRoom),
  );
  const retryAt = new Date(now.getTime() + baseDelayMilliseconds + jitterMilliseconds);

  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- Date#toISOString is the canonical W05 date-time branding boundary.
  return retryAt.toISOString() as IsoDateTime;
}
