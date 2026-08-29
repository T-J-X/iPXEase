import { createHmac, timingSafeEqual } from "node:crypto";

import { BillingError } from "../domain/errors";

const MAX_SIGNATURE_HEADER_LENGTH = 1_024;

export interface PaddleSignatureEnvelope {
  timestampSeconds: number;
  signatures: readonly string[];
}

/** ASVS V3.5/V13.2: bounded, strict parsing before cryptographic work. */
export function parsePaddleSignature(value: string): PaddleSignatureEnvelope {
  if (value.length === 0 || value.length > MAX_SIGNATURE_HEADER_LENGTH) {
    throw new BillingError(
      "webhook_invalid",
      "Invalid Paddle signature header",
      {
        httpStatus: 400,
      },
    );
  }

  let timestamp: number | null = null;
  const signatures: string[] = [];
  for (const component of value.split(";")) {
    const separator = component.indexOf("=");
    if (separator <= 0) continue;
    const key = component.slice(0, separator).trim();
    const candidate = component.slice(separator + 1).trim();
    if (key === "ts" && /^\d{1,12}$/.test(candidate))
      timestamp = Number(candidate);
    if (key === "h1" && /^[a-f0-9]{64}$/i.test(candidate))
      signatures.push(candidate.toLowerCase());
  }

  if (
    timestamp === null ||
    !Number.isSafeInteger(timestamp) ||
    signatures.length === 0
  ) {
    throw new BillingError(
      "webhook_invalid",
      "Malformed Paddle signature header",
      {
        httpStatus: 400,
      },
    );
  }
  return { timestampSeconds: timestamp, signatures };
}

/** ASVS V3.5.3: reject stale and implausibly future-dated signed messages. */
export function assertPaddleSignatureFresh(
  envelope: PaddleSignatureEnvelope,
  receivedAt: Date,
  toleranceSeconds = 5,
): void {
  const receivedSeconds = Math.floor(receivedAt.getTime() / 1_000);
  if (
    !Number.isFinite(receivedSeconds) ||
    Math.abs(receivedSeconds - envelope.timestampSeconds) > toleranceSeconds
  ) {
    throw new BillingError("webhook_stale", "Stale Paddle webhook signature", {
      httpStatus: 400,
    });
  }
}

/**
 * Independent fixture verifier. Production also calls the official Paddle SDK
 * unmarshaller, which remains the authoritative signature implementation.
 */
export function verifyPaddleSignatureHmac(input: {
  rawBody: string;
  secret: string;
  signatureHeader: string;
  receivedAt: Date;
  toleranceSeconds?: number;
}): void {
  const envelope = parsePaddleSignature(input.signatureHeader);
  assertPaddleSignatureFresh(
    envelope,
    input.receivedAt,
    input.toleranceSeconds,
  );
  const expected = createHmac("sha256", input.secret)
    .update(`${envelope.timestampSeconds}:${input.rawBody}`, "utf8")
    .digest();
  const matched = envelope.signatures.some((signature) => {
    const candidate = Buffer.from(signature, "hex");
    return (
      candidate.length === expected.length &&
      timingSafeEqual(candidate, expected)
    );
  });
  if (!matched) {
    throw new BillingError(
      "webhook_invalid",
      "Paddle webhook signature mismatch",
      {
        httpStatus: 400,
      },
    );
  }
}
