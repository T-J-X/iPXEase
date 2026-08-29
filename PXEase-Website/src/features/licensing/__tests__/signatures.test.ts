// @vitest-environment node
// cspell:words ipxease keyid

import { Buffer } from "node:buffer";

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
} from "../server/keygen/signatures";

const VECTOR_BODY = '{"data":{"id":"vector"}}';
const VECTOR_DIGEST = "sha-256=8jC8fqxnvYwqtN3td0KJK1bni2tIkJlED4FuUEBOqw8=";
const VECTOR_SIGNATURE =
  "pBmr0NX9scjE9O8VCLi47s2HhsNqGNuBt6O3CZ+GyqmfgAYJvVBHa+9s7gGwFx2t69K2LMFrYab7OuyRjGilAQ==";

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
});
