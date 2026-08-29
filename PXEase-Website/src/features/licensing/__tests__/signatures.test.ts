// @vitest-environment node
// cspell:words ipxease keyid

import { Buffer } from "node:buffer";
import { constants, generateKeyPairSync, sign as cryptoSign, type KeyObject } from "node:crypto";

import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

import {
  TEST_ACCOUNT_ID,
  TEST_HTTP_DATE,
  TEST_KEYGEN_PUBLIC_KEY,
  TEST_NOW,
  signedKeygenHeaders,
} from "../__fixtures__/keygen";
import {
  KeygenSignatureError,
  createKeygenDigestHeader,
  createKeygenSigningData,
  parseKeygenSignatureHeader,
  verifyKeygenMessageSignature,
  type KeygenSignatureAlgorithm,
  type KeygenSignatureVerificationInput,
} from "../server/keygen/signatures";

const VECTOR_BODY = '{"data":{"id":"vector"}}';
const VECTOR_DIGEST = "sha-256=8jC8fqxnvYwqtN3td0KJK1bni2tIkJlED4FuUEBOqw8=";
const VECTOR_SIGNATURE =
  "pBmr0NX9scjE9O8VCLi47s2HhsNqGNuBt6O3CZ+GyqmfgAYJvVBHa+9s7gGwFx2t69K2LMFrYab7OuyRjGilAQ==";

function signatureHeader(
  algorithm: KeygenSignatureAlgorithm,
  signature: Buffer,
  keyId = TEST_ACCOUNT_ID,
): string {
  return [
    `keyid="${keyId}"`,
    `algorithm="${algorithm}"`,
    `signature="${signature.toString("base64")}"`,
    'headers="(request-target) host date digest"',
  ].join(",");
}

function asymmetricVerificationInput(
  algorithm: Exclude<KeygenSignatureAlgorithm, "ed25519">,
  privateKey: KeyObject,
  publicKey: KeyObject,
): KeygenSignatureVerificationInput {
  const body = Buffer.from(VECTOR_BODY);
  const digest = createKeygenDigestHeader(body);
  const data = Buffer.from(
    createKeygenSigningData({
      method: "POST",
      requestTarget: "/api/webhooks/keygen",
      host: "app.ipxease.test",
      date: TEST_HTTP_DATE,
      digest,
    }),
  );
  const signature =
    algorithm === "rsa-pss-sha256"
      ? cryptoSign("sha256", data, {
          key: privateKey,
          padding: constants.RSA_PKCS1_PSS_PADDING,
          saltLength: constants.RSA_PSS_SALTLEN_DIGEST,
        })
      : cryptoSign("sha256", data, privateKey);
  return {
    method: "POST",
    requestTarget: "/api/webhooks/keygen",
    host: "app.ipxease.test",
    rawBody: body,
    dateHeader: TEST_HTTP_DATE,
    digestHeader: digest,
    signatureHeader: signatureHeader(algorithm, signature),
    expectedKeyId: TEST_ACCOUNT_ID,
    expectedAlgorithm: algorithm,
    publicKey: publicKey.export({ type: "spki", format: "pem" }),
    now: TEST_NOW,
  };
}

describe("Keygen HTTP message signatures", () => {
  it("matches the fixed RFC 8032 Ed25519 response vector", () => {
    const body = Buffer.from(VECTOR_BODY, "utf8");
    expect(createKeygenDigestHeader(body)).toBe(VECTOR_DIGEST);
    expect(
      createKeygenSigningData({
        method: "POST",
        requestTarget: "/api/webhooks/keygen",
        host: "app.ipxease.test",
        date: TEST_HTTP_DATE,
        digest: VECTOR_DIGEST,
      }),
    ).toBe(
      [
        "(request-target): post /api/webhooks/keygen",
        "host: app.ipxease.test",
        `date: ${TEST_HTTP_DATE}`,
        `digest: ${VECTOR_DIGEST}`,
      ].join("\n"),
    );

    verifyKeygenMessageSignature({
      method: "POST",
      requestTarget: "/api/webhooks/keygen",
      host: "app.ipxease.test",
      rawBody: body,
      dateHeader: TEST_HTTP_DATE,
      digestHeader: VECTOR_DIGEST,
      signatureHeader: [
        `keyid="${TEST_ACCOUNT_ID}"`,
        'algorithm="ed25519"',
        `signature="${VECTOR_SIGNATURE}"`,
        'headers="(request-target) host date digest"',
      ].join(","),
      expectedKeyId: TEST_ACCOUNT_ID,
      expectedAlgorithm: "ed25519",
      publicKey: TEST_KEYGEN_PUBLIC_KEY,
      now: TEST_NOW,
    });
  });

  it.each([
    ["forged body", Buffer.from('{"data":{"id":"forged"}}'), TEST_NOW],
    [
      "replayed after the five-minute window",
      Buffer.from(VECTOR_BODY),
      new Date("2026-08-29T12:05:01.000Z"),
    ],
  ])("rejects %s", (_label, rawBody, now) => {
    expect(() =>
      verifyKeygenMessageSignature({
        method: "POST",
        requestTarget: "/api/webhooks/keygen",
        host: "app.ipxease.test",
        rawBody,
        dateHeader: TEST_HTTP_DATE,
        digestHeader: VECTOR_DIGEST,
        signatureHeader: [
          `keyid="${TEST_ACCOUNT_ID}"`,
          'algorithm="ed25519"',
          `signature="${VECTOR_SIGNATURE}"`,
          'headers="(request-target) host date digest"',
        ].join(","),
        expectedKeyId: TEST_ACCOUNT_ID,
        expectedAlgorithm: "ed25519",
        publicKey: TEST_KEYGEN_PUBLIC_KEY,
        now,
      }),
    ).toThrow(KeygenSignatureError);
  });

  it("rejects altered signed-header order and non-canonical base64", () => {
    const headers = signedKeygenHeaders({
      method: "POST",
      requestTarget: "/api/webhooks/keygen",
      host: "app.ipxease.test",
      body: VECTOR_BODY,
    });
    const signature = headers.get("keygen-signature")!;

    expect(() =>
      parseKeygenSignatureHeader(
        signature.replace("(request-target) host date digest", "host (request-target) date digest"),
      ),
    ).toThrow(KeygenSignatureError);
    expect(() =>
      parseKeygenSignatureHeader(
        signature.replace(/signature="[^"]+"/u, 'signature="***not-base64***"'),
      ),
    ).not.toThrow();
    expect(() =>
      verifyKeygenMessageSignature({
        method: "POST",
        requestTarget: "/api/webhooks/keygen",
        host: "app.ipxease.test",
        rawBody: Buffer.from(VECTOR_BODY),
        dateHeader: headers.get("date"),
        digestHeader: headers.get("digest"),
        signatureHeader: signature.replace(/signature="[^"]+"/u, 'signature="***not-base64***"'),
        expectedKeyId: TEST_ACCOUNT_ID,
        expectedAlgorithm: "ed25519",
        publicKey: TEST_KEYGEN_PUBLIC_KEY,
        now: TEST_NOW,
      }),
    ).toThrowError(expect.objectContaining({ code: "SIGNATURE_ENCODING_INVALID" }));
  });

  it.each([
    [null, "SIGNATURE_HEADER_MISSING_OR_INVALID"],
    ["keyid=unquoted", "SIGNATURE_HEADER_MALFORMED"],
    ['keyid="one",keyid="two"', "SIGNATURE_HEADER_MALFORMED"],
    ['keyid="one",algorithm="ed25519",signature="AAAA"', "SIGNATURE_HEADER_FIELDS_INVALID"],
    [
      'keyid="one",algorithm="future",signature="AAAA",headers="(request-target) host date digest"',
      "SIGNATURE_ALGORITHM_UNSUPPORTED",
    ],
  ] as const)("rejects malformed signature header %s", (header, code) => {
    expect(() => parseKeygenSignatureHeader(header)).toThrowError(
      expect.objectContaining({ code }),
    );
  });

  it.each([
    ["method", { method: "POST 2" }],
    ["target", { requestTarget: "relative" }],
    ["long target", { requestTarget: `/${"x".repeat(8_192)}` }],
    ["host newline", { host: "app.ipxease.test\nforged" }],
    ["date newline", { date: `${TEST_HTTP_DATE}\nforged` }],
    ["digest newline", { digest: `${VECTOR_DIGEST}\nforged` }],
  ])("rejects invalid signing-data %s", (_label, override) => {
    expect(() =>
      createKeygenSigningData({
        method: "POST",
        requestTarget: "/api/webhooks/keygen",
        host: "app.ipxease.test",
        date: TEST_HTTP_DATE,
        digest: VECTOR_DIGEST,
        ...override,
      }),
    ).toThrowError(expect.objectContaining({ code: "SIGNING_DATA_INVALID" }));
  });

  it("distinguishes key identity, algorithm, digest, date, key, and signature failures", () => {
    const headers = signedKeygenHeaders({
      method: "POST",
      requestTarget: "/api/webhooks/keygen",
      host: "app.ipxease.test",
      body: VECTOR_BODY,
    });
    const base: KeygenSignatureVerificationInput = {
      method: "POST",
      requestTarget: "/api/webhooks/keygen",
      host: "app.ipxease.test",
      rawBody: Buffer.from(VECTOR_BODY),
      dateHeader: headers.get("date"),
      digestHeader: headers.get("digest"),
      signatureHeader: headers.get("keygen-signature"),
      expectedKeyId: TEST_ACCOUNT_ID,
      expectedAlgorithm: "ed25519",
      publicKey: TEST_KEYGEN_PUBLIC_KEY,
      now: TEST_NOW,
    };
    const cases: readonly [Partial<KeygenSignatureVerificationInput>, string][] = [
      [{ expectedKeyId: "different-account" }, "SIGNATURE_KEY_ID_MISMATCH"],
      [{ expectedAlgorithm: "ecdsa-p256" }, "SIGNATURE_ALGORITHM_MISMATCH"],
      [{ digestHeader: null }, "SIGNATURE_DIGEST_MISMATCH"],
      [{ dateHeader: null }, "SIGNATURE_DATE_INVALID"],
      [{ publicKey: "not-an-ed25519-key" }, "SIGNATURE_PUBLIC_KEY_INVALID"],
      [
        {
          signatureHeader: signatureHeader("ed25519", Buffer.alloc(64)),
        },
        "SIGNATURE_INVALID",
      ],
    ];
    for (const [override, code] of cases) {
      expect(() => verifyKeygenMessageSignature({ ...base, ...override })).toThrowError(
        expect.objectContaining({ code }),
      );
    }
  });

  it("verifies ECDSA, RSA-PSS, and RSA PKCS#1 signatures with their declared public keys", () => {
    const ec = generateKeyPairSync("ec", { namedCurve: "prime256v1" });
    const rsa = generateKeyPairSync("rsa", { modulusLength: 2_048 });
    const cases = [
      asymmetricVerificationInput("ecdsa-p256", ec.privateKey, ec.publicKey),
      asymmetricVerificationInput("rsa-pss-sha256", rsa.privateKey, rsa.publicKey),
      asymmetricVerificationInput("rsa-sha256", rsa.privateKey, rsa.publicKey),
    ];
    for (const input of cases) expect(() => verifyKeygenMessageSignature(input)).not.toThrow();
  });

  it("maps malformed non-Ed25519 public keys to a stable verification error", () => {
    const rsa = generateKeyPairSync("rsa", { modulusLength: 2_048 });
    const input = asymmetricVerificationInput("rsa-sha256", rsa.privateKey, rsa.publicKey);
    expect(() =>
      verifyKeygenMessageSignature({ ...input, publicKey: "not-a-public-key" }),
    ).toThrowError(expect.objectContaining({ code: "SIGNATURE_PUBLIC_KEY_INVALID" }));
  });
});
