import assert from "node:assert/strict";
import test from "node:test";

import { ingestPaddleWebhook } from "../application/webhook-ingress";
import { BillingError } from "../domain/errors";
import {
  createFakeBillingHarness,
  FAKE_WEBHOOK_SECRET,
} from "../__fixtures__/fake-runtime";
import { signedPaddleFixture } from "../__fixtures__/paddle-events";
import { verifyPaddleSignatureHmac } from "../server/paddle-signature";

test("static fixture matches Paddle's documented ts:raw-body signing construction", () => {
  verifyPaddleSignatureHmac({
    rawBody: '{"event_id":"evt_static"}',
    secret: FAKE_WEBHOOK_SECRET,
    signatureHeader:
      "ts=1777464000;h1=23aacdcbca7a1ac99482db06c4dc8b4db9af3f26f3ef8bb830db4bcd4a36c655",
    receivedAt: new Date("2026-04-29T12:00:00.000Z"),
  });
});

test("valid raw-body signature commits before a fast acknowledgement", async () => {
  const harness = createFakeBillingHarness();
  const fixture = signedPaddleFixture();
  const started = performance.now();
  const result = await ingestPaddleWebhook(harness.dependencies, fixture);
  const elapsed = performance.now() - started;
  assert.equal(result.state, "accepted");
  assert.equal(harness.store.webhookEvents.size, 1);
  assert(elapsed < 5_000);
  assert(
    harness.telemetry.events.some(
      (event) => event.name === "billing.webhook_ingress_ms",
    ),
  );
});

test("forged, stale, and raw-body-mutated signatures are rejected", async () => {
  const harness = createFakeBillingHarness();
  const fixture = signedPaddleFixture();
  await assert.rejects(
    () =>
      ingestPaddleWebhook(harness.dependencies, {
        ...fixture,
        signature: fixture.signature.replace(/h1=./, "h1=0"),
      }),
    (error: unknown) =>
      error instanceof BillingError && error.code === "webhook_invalid",
  );
  await assert.rejects(
    () =>
      ingestPaddleWebhook(harness.dependencies, {
        ...fixture,
        receivedAt: new Date(fixture.receivedAt.getTime() + 6_000),
      }),
    (error: unknown) =>
      error instanceof BillingError && error.code === "webhook_stale",
  );
  await assert.rejects(
    () =>
      ingestPaddleWebhook(harness.dependencies, {
        ...fixture,
        rawBody: `${fixture.rawBody} `,
      }),
    (error: unknown) =>
      error instanceof BillingError && error.code === "webhook_invalid",
  );
  assert.equal(harness.store.webhookEvents.size, 0);
});

test("duplicate valid delivery is idempotent and receives the same success class", async () => {
  const harness = createFakeBillingHarness();
  const fixture = signedPaddleFixture();
  assert.equal(
    (await ingestPaddleWebhook(harness.dependencies, fixture)).state,
    "accepted",
  );
  assert.equal(
    (await ingestPaddleWebhook(harness.dependencies, fixture)).state,
    "duplicate",
  );
  assert.equal(harness.store.webhookEvents.size, 1);
});

test("event-id reuse with a different signed body is durably escalated and acknowledged", async () => {
  const harness = createFakeBillingHarness();
  const first = signedPaddleFixture({ eventId: "evt_reused_fixture" });
  const second = signedPaddleFixture({
    eventId: "evt_reused_fixture",
    status: "past_due",
  });
  await ingestPaddleWebhook(harness.dependencies, first);
  assert.equal(
    (await ingestPaddleWebhook(harness.dependencies, second)).state,
    "manual_review",
  );
  assert.equal(harness.store.webhookEvents.size, 1);
  assert.equal(
    [...harness.store.webhookEvents.values()][0]?.processingState,
    "manual_review",
  );
});
