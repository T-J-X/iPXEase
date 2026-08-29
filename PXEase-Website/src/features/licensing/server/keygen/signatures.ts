// cspell:words FIXDATE keyid

import { enforceLicensingServerOnly } from "../only";
enforceLicensingServerOnly();

import {
  constants,
  createHash,
  createPublicKey,
  timingSafeEqual,
  verify as cryptoVerify,
  type KeyObject,
} from "node:crypto";

export type KeygenSignatureAlgorithm = "ed25519" | "ecdsa-p256" | "rsa-pss-sha256" | "rsa-sha256";

export interface KeygenSignatureVerificationInput {
  readonly method: string;
  readonly requestTarget: string;
  readonly host: string;
  readonly rawBody: Uint8Array;
  readonly dateHeader: string | null;
  readonly digestHeader: string | null;
  readonly signatureHeader: string | null;
  readonly expectedKeyId: string;
  readonly expectedAlgorithm: KeygenSignatureAlgorithm;
  readonly publicKey: string;
  readonly now: Date;
  readonly maximumClockSkewMs?: number;
}

export interface ParsedKeygenSignature {
  readonly keyId: string;
  readonly algorithm: KeygenSignatureAlgorithm;
  readonly signature: string;
  readonly headers: "(request-target) host date digest";
}

const ED25519_SPKI_PREFIX = Buffer.from("302a300506032b6570032100", "hex");
const EXPECTED_SIGNED_HEADERS = "(request-target) host date digest" as const;
const DEFAULT_MAXIMUM_CLOCK_SKEW_MS = 5 * 60 * 1_000;
const CANONICAL_BASE64 = /^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/u;
const IMF_FIXDATE =
  /^(?:Mon|Tue|Wed|Thu|Fri|Sat|Sun), [0-9]{2} (?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) [0-9]{4} [0-9]{2}:[0-9]{2}:[0-9]{2} GMT$/u;

export class KeygenSignatureError extends Error {
  readonly code: string;

  constructor(code: string) {
    super("Keygen message signature verification failed");
    this.name = "KeygenSignatureError";
    this.code = code;
  }
}

export function parseKeygenSignatureHeader(header: string | null): ParsedKeygenSignature {
  if (header === null || header.length > 8_192 || /[\r\n]/u.test(header)) {
    throw new KeygenSignatureError("SIGNATURE_HEADER_MISSING_OR_INVALID");
  }

  const parts = header.split(/\s*,\s*/u);
  const values = new Map<string, string>();

  for (const part of parts) {
    const match = /^([a-z][a-z0-9-]*)="([^"]+)"$/u.exec(part);
    if (match === null || values.has(match[1]!)) {
      throw new KeygenSignatureError("SIGNATURE_HEADER_MALFORMED");
    }
    values.set(match[1]!, match[2]!);
  }

  if (
    values.size !== 4 ||
    !values.has("keyid") ||
    !values.has("algorithm") ||
    !values.has("signature") ||
    !values.has("headers")
  ) {
    throw new KeygenSignatureError("SIGNATURE_HEADER_FIELDS_INVALID");
  }

  const algorithm = values.get("algorithm");
  if (
    algorithm !== "ed25519" &&
    algorithm !== "ecdsa-p256" &&
    algorithm !== "rsa-pss-sha256" &&
    algorithm !== "rsa-sha256"
  ) {
    throw new KeygenSignatureError("SIGNATURE_ALGORITHM_UNSUPPORTED");
  }

  const signedHeaders = values.get("headers");
  if (signedHeaders !== EXPECTED_SIGNED_HEADERS) {
    throw new KeygenSignatureError("SIGNATURE_HEADERS_UNEXPECTED");
  }

  return {
    keyId: values.get("keyid")!,
    algorithm,
    signature: values.get("signature")!,
    headers: signedHeaders,
  };
}

export function createKeygenDigestHeader(rawBody: Uint8Array): string {
  return `sha-256=${createHash("sha256").update(rawBody).digest("base64")}`;
}

export function createKeygenSigningData(input: {
  readonly method: string;
  readonly requestTarget: string;
  readonly host: string;
  readonly date: string;
  readonly digest: string;
}): string {
  const method = input.method.toLowerCase();
  if (
    !/^[a-z]+$/u.test(method) ||
    !input.requestTarget.startsWith("/") ||
    input.requestTarget.length > 8_192 ||
    /[\r\n]/u.test(input.requestTarget) ||
    /[\r\n]/u.test(input.host) ||
    /[\r\n]/u.test(input.date) ||
    /[\r\n]/u.test(input.digest)
  ) {
    throw new KeygenSignatureError("SIGNING_DATA_INVALID");
  }

  return [
    `(request-target): ${method} ${input.requestTarget}`,
    `host: ${input.host}`,
    `date: ${input.date}`,
    `digest: ${input.digest}`,
  ].join("\n");
}

export function verifyKeygenMessageSignature(input: KeygenSignatureVerificationInput): void {
  const parsed = parseKeygenSignatureHeader(input.signatureHeader);
  if (parsed.keyId !== input.expectedKeyId) {
    throw new KeygenSignatureError("SIGNATURE_KEY_ID_MISMATCH");
  }
  if (parsed.algorithm !== input.expectedAlgorithm) {
    throw new KeygenSignatureError("SIGNATURE_ALGORITHM_MISMATCH");
  }

  const date = parseSignedDate(input.dateHeader, input.now, input.maximumClockSkewMs);
  const computedDigest = createKeygenDigestHeader(input.rawBody);
  if (!constantTimeTextEqual(computedDigest, input.digestHeader ?? "")) {
    throw new KeygenSignatureError("SIGNATURE_DIGEST_MISMATCH");
  }

  const signingData = createKeygenSigningData({
    method: input.method,
    requestTarget: input.requestTarget,
    host: input.host,
    date,
    digest: computedDigest,
  });

  let signatureBytes: Buffer;
  try {
    if (!CANONICAL_BASE64.test(parsed.signature)) {
      throw new KeygenSignatureError("SIGNATURE_ENCODING_INVALID");
    }
    signatureBytes = Buffer.from(parsed.signature, "base64");
  } catch {
    throw new KeygenSignatureError("SIGNATURE_ENCODING_INVALID");
  }
  if (signatureBytes.length === 0) {
    throw new KeygenSignatureError("SIGNATURE_ENCODING_INVALID");
  }

  const key = createVerificationKey(parsed.algorithm, input.publicKey);
  const data = Buffer.from(signingData, "utf8");
  const verified = verifyWithAlgorithm(parsed.algorithm, key, data, signatureBytes);
  if (!verified) {
    throw new KeygenSignatureError("SIGNATURE_INVALID");
  }
}

function parseSignedDate(value: string | null, now: Date, maximumClockSkewMs?: number): string {
  if (value === null || value.length > 128 || !IMF_FIXDATE.test(value)) {
    throw new KeygenSignatureError("SIGNATURE_DATE_INVALID");
  }

  const timestamp = Date.parse(value);
  const maximumSkew = maximumClockSkewMs ?? DEFAULT_MAXIMUM_CLOCK_SKEW_MS;
  if (!Number.isFinite(timestamp) || Math.abs(now.getTime() - timestamp) > maximumSkew) {
    throw new KeygenSignatureError("SIGNATURE_DATE_STALE");
  }
  return value;
}

function createVerificationKey(algorithm: KeygenSignatureAlgorithm, publicKey: string): KeyObject {
  try {
    if (algorithm === "ed25519") {
      if (!/^[a-fA-F0-9]{64}$/u.test(publicKey)) {
        throw new KeygenSignatureError("SIGNATURE_PUBLIC_KEY_INVALID");
      }
      return createPublicKey({
        key: Buffer.concat([ED25519_SPKI_PREFIX, Buffer.from(publicKey, "hex")]),
        format: "der",
        type: "spki",
      });
    }

    return createPublicKey(publicKey);
  } catch (error) {
    if (error instanceof KeygenSignatureError) throw error;
    throw new KeygenSignatureError("SIGNATURE_PUBLIC_KEY_INVALID");
  }
}

function verifyWithAlgorithm(
  algorithm: KeygenSignatureAlgorithm,
  key: KeyObject,
  data: Buffer,
  signature: Buffer,
): boolean {
  if (algorithm === "ed25519") {
    return cryptoVerify(null, data, key, signature);
  }
  if (algorithm === "ecdsa-p256") {
    return cryptoVerify("sha256", data, key, signature);
  }
  if (algorithm === "rsa-pss-sha256") {
    return cryptoVerify(
      "sha256",
      data,
      {
        key,
        padding: constants.RSA_PKCS1_PSS_PADDING,
        saltLength: constants.RSA_PSS_SALTLEN_AUTO,
      },
      signature,
    );
  }
  return cryptoVerify("sha256", data, { key, padding: constants.RSA_PKCS1_PADDING }, signature);
}

function constantTimeTextEqual(left: string, right: string): boolean {
  const leftBytes = Buffer.from(left, "utf8");
  const rightBytes = Buffer.from(right, "utf8");
  return leftBytes.length === rightBytes.length && timingSafeEqual(leftBytes, rightBytes);
}
