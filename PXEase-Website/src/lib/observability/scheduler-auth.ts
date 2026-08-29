import { createHash, createHmac, timingSafeEqual } from "node:crypto";

const SIGNATURE = /^v1=([a-f0-9]{64})$/i;
const NONCE = /^[A-Za-z0-9_-]{16,64}$/;
const MAX_CLOCK_SKEW_SECONDS = 300;
const MIN_SECRET_BYTES = 32;

export interface SchedulerSignatureInput {
  readonly body: string;
  readonly method: "POST";
  readonly nonce: string;
  readonly path: "/api/internal/jobs/drain";
  readonly secret: string;
  readonly timestamp: number;
}

export interface SchedulerAuthHeaders {
  readonly nonce?: string | null;
  readonly signature?: string | null;
  readonly timestamp?: string | null;
}

export type SchedulerAuthResult =
  | {
      readonly authorized: true;
      readonly nonceDigest: string;
      readonly timestamp: number;
    }
  | {
      readonly authorized: false;
      readonly reason:
        "clock-skew" | "invalid-input" | "invalid-signature" | "misconfigured";
    };

function bodyHash(body: string): string {
  return createHash("sha256").update(body, "utf8").digest("hex");
}

function canonicalPayload(
  input: Omit<SchedulerSignatureInput, "secret">,
): string {
  return [
    "v1",
    input.timestamp,
    input.nonce,
    input.method,
    input.path,
    bodyHash(input.body),
  ].join("\n");
}

function validSecret(secret: string): boolean {
  const bytes = Buffer.byteLength(secret, "utf8");
  return bytes >= MIN_SECRET_BYTES && bytes <= 256;
}

export function createSchedulerSignature(
  input: SchedulerSignatureInput,
): string {
  if (
    !validSecret(input.secret) ||
    !NONCE.test(input.nonce) ||
    !Number.isSafeInteger(input.timestamp)
  ) {
    throw new Error("Invalid scheduler signature input");
  }

  const digest = createHmac("sha256", input.secret)
    .update(canonicalPayload(input), "utf8")
    .digest("hex");
  return `v1=${digest}`;
}

export function verifySchedulerRequest(input: {
  readonly body: string;
  readonly headers: SchedulerAuthHeaders;
  readonly method: string;
  readonly now?: number;
  readonly path: string;
  readonly secret?: string;
}): SchedulerAuthResult {
  const { nonce, signature, timestamp: timestampText } = input.headers;
  if (!input.secret || !validSecret(input.secret))
    return { authorized: false, reason: "misconfigured" };
  if (
    input.method !== "POST" ||
    input.path !== "/api/internal/jobs/drain" ||
    input.body !== ""
  ) {
    return { authorized: false, reason: "invalid-input" };
  }
  if (
    !nonce ||
    !NONCE.test(nonce) ||
    !timestampText ||
    !/^\d{10}$/.test(timestampText)
  ) {
    return { authorized: false, reason: "invalid-input" };
  }

  const timestamp = Number(timestampText);
  const now = input.now ?? Math.floor(Date.now() / 1_000);
  if (
    !Number.isSafeInteger(timestamp) ||
    Math.abs(now - timestamp) > MAX_CLOCK_SKEW_SECONDS
  ) {
    return { authorized: false, reason: "clock-skew" };
  }

  if (!signature || !SIGNATURE.test(signature)) {
    return { authorized: false, reason: "invalid-signature" };
  }

  const expected = createSchedulerSignature({
    body: input.body,
    method: "POST",
    nonce,
    path: "/api/internal/jobs/drain",
    secret: input.secret,
    timestamp,
  });
  const suppliedBytes = Buffer.from(signature, "ascii");
  const expectedBytes = Buffer.from(expected, "ascii");

  if (
    suppliedBytes.length !== expectedBytes.length ||
    !timingSafeEqual(suppliedBytes, expectedBytes)
  ) {
    return { authorized: false, reason: "invalid-signature" };
  }

  return {
    authorized: true,
    nonceDigest: createHash("sha256").update(nonce, "utf8").digest("hex"),
    timestamp,
  };
}
