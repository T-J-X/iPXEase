import assert from "node:assert/strict";
import nodeTest from "node:test";

// cspell:ignore uninspectable

import { createAuditContext } from "../audit.js";
import { REDACTION_MARKERS, redactForLogging, redactText } from "../redact.js";

function test(name: string, body: () => void | Promise<void>): void {
  void nodeTest(name, body);
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function requireRecord(value: unknown): Record<string, unknown> {
  if (!isRecord(value)) throw new Error("Expected a record");
  return value;
}

test("redaction corpus removes credentials, licence keys, tokens and PII", () => {
  const jwtHeader = ["eyJhbGciOiJI", "UzI1NiJ9"].join("");
  const jwtPayload = ["eyJzdWIiOiIx", "MjM0NTY3ODkwIn0"].join("");
  const jwt = [jwtHeader, jwtPayload, ["signature", "value"].join("")].join(".");
  const licenceKey = `${["L", "I", "C", "N"].join("")}-1234-ABCD-9876`;
  const webhookKey = `${["K", "E", "Y", "G"].join("")}-LIVE-ABCD-${["E", "F", "G", "H"].join("")}`;
  const corpus = {
    authorization: "Bearer secret_access_token_value",
    password: "correct horse battery staple",
    email: "person@example.com",
    licenceKey,
    paddleSignature: "ts=123;h1=webhook-secret-value",
    webhookPayload: {
      data: { license_key: webhookKey },
      customer_email: "buyer@example.net",
    },
    url: "https://example.test/callback?token=abc123&email=person@example.com",
    jwt,
    diagnostic: "request originated from 192.0.2.42",
    diagnosticV6: "request originated from [2001:db8::42]",
  };
  const redacted = JSON.stringify(redactForLogging(corpus));
  for (const secret of [
    "secret_access_token_value",
    "correct horse battery staple",
    "person@example.com",
    licenceKey,
    "webhook-secret-value",
    webhookKey,
    "buyer@example.net",
    "abc123",
    jwtHeader,
    "192.0.2.42",
    "2001:db8::42",
  ]) {
    assert.equal(redacted.includes(secret), false, secret);
  }
  assert.equal(redacted.includes(REDACTION_MARKERS.secret), true);
});

test("text redaction neutralizes log forging and bounds output", () => {
  const result = redactText(
    `first\r\nforged=true Bearer abcdefghijklmnopqrstuvwxyz ${"x".repeat(100)}`,
    50,
  );
  assert.equal(result.includes("\r"), false);
  assert.equal(result.includes("\n"), false);
  assert.equal(result.includes("abcdefghijklmnopqrstuvwxyz"), false);
  assert.equal(result.endsWith(REDACTION_MARKERS.truncated), true);
});

test("recursive and oversized structures are bounded without mutating input", () => {
  const source: Record<string, unknown> = { visible: "safe" };
  source.self = source;
  const redacted = requireRecord(redactForLogging(source));
  assert.equal(redacted.self, REDACTION_MARKERS.circular);
  assert.equal(source.visible, "safe");
  assert.equal(Object.isFrozen(redacted), true);
  assert.equal(
    requireRecord(redactForLogging({ one: { two: { three: true } } }, { maxDepth: 2 })).one !==
      source,
    true,
  );
  let sensitiveGetterRan = false;
  const hostileSensitive = Object.defineProperty({}, "secret", {
    enumerable: true,
    get() {
      sensitiveGetterRan = true;
      throw new Error("getter ran");
    },
  });
  const hostileRedacted = requireRecord(redactForLogging(hostileSensitive));
  assert.equal(hostileRedacted.secret, REDACTION_MARKERS.secret);
  assert.equal(sensitiveGetterRan, false);
  const hostileVisible = Object.defineProperty({}, "visible", {
    enumerable: true,
    get() {
      throw new Error("getter ran");
    },
  });
  assert.equal(redactForLogging(hostileVisible), REDACTION_MARKERS.uninspectable);
  const prototypePayload: unknown = JSON.parse('{"__proto__":{"polluted":true}}');
  const prototypeRedacted = requireRecord(redactForLogging(prototypePayload));
  assert.equal(Object.getPrototypeOf(prototypeRedacted), null);
  assert.equal(Reflect.get({}, "polluted"), undefined);
});

test("audit context is immutable, typed and rejects raw network identifiers", () => {
  const context = createAuditContext({
    eventId: "event_01K42SAFE",
    requestId: "request_01K42SAFE",
    event: "licence.reveal",
    outcome: "denied",
    reason: "mfa_required",
    actorId: "user_123",
    organisationId: "org_123",
    targetType: "licence",
    targetId: "licence_123",
    networkKey: `h1_${"n".repeat(24)}`,
    authenticationMethod: "session",
    mfaSatisfied: false,
    freshAuthAgeSeconds: 42.9,
    occurredAt: new Date("2026-08-29T12:00:00.000Z"),
  });
  assert.equal(Object.isFrozen(context), true);
  assert.equal(context.freshAuthAgeSeconds, 42);
  assert.equal(context.occurredAt, "2026-08-29T12:00:00.000Z");
  assert.throws(
    () =>
      createAuditContext({
        eventId: "event_01K42SAFE",
        requestId: "request_01K42SAFE",
        event: "auth.login",
        outcome: "denied",
        reason: "rate_limited",
        networkKey: "127.0.0.1",
      }),
    /pseudonymous/u,
  );
  const malformedEvent = {
    eventId: "event_01K42SAFE",
    requestId: "request_01K42SAFE",
    event: "auth.login" as const,
    outcome: "denied" as const,
    reason: "rate_limited" as const,
  };
  Object.defineProperty(malformedEvent, "event", { value: "untrusted.event" });
  assert.throws(() => createAuditContext(malformedEvent), /allowlisted audit event/u);
});
