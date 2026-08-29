import { BillingError } from "../domain/errors";
import type { BillingDependencies } from "./ports";

export const MAX_PADDLE_WEBHOOK_BYTES = 1_048_576;

export interface PaddleWebhookIngressResult {
  state: "accepted" | "duplicate" | "manual_review";
  receiptId: string;
}

/**
 * Verifies first, then commits the unique durable receipt before acknowledging.
 * Projection and vendor calls are intentionally excluded from the request path.
 */
export async function ingestPaddleWebhook(
  dependencies: BillingDependencies,
  input: { rawBody: string; signature: string; receivedAt?: Date },
): Promise<PaddleWebhookIngressResult> {
  const byteLength = Buffer.byteLength(input.rawBody, "utf8");
  if (byteLength === 0 || byteLength > MAX_PADDLE_WEBHOOK_BYTES) {
    throw new BillingError(
      "payload_too_large",
      "Invalid Paddle webhook body size",
      {
        httpStatus: 413,
      },
    );
  }
  const receivedAt = input.receivedAt ?? dependencies.clock.now();
  const started = performance.now();
  const verified = await dependencies.paddle.verifyWebhook({
    rawBody: input.rawBody,
    signature: input.signature,
    receivedAt,
  });
  const receipt = await dependencies.store.recordWebhookReceipt({
    event: verified.event,
    receivedAt: receivedAt.toISOString(),
  });
  const elapsed = performance.now() - started;
  dependencies.telemetry.timing("billing.webhook_ingress_ms", elapsed, {
    environment: dependencies.paddle.environment,
    duplicate: receipt.state === "duplicate",
  });
  if (elapsed >= 5_000) {
    dependencies.telemetry.count("billing.webhook_ack_budget_exceeded", {
      environment: dependencies.paddle.environment,
    });
  }
  if (receipt.state === "conflict") {
    dependencies.telemetry.count("billing.webhook_identity_conflict", {
      environment: dependencies.paddle.environment,
    });
    return { state: "manual_review", receiptId: receipt.receiptId };
  }
  return {
    state: receipt.state === "inserted" ? "accepted" : "duplicate",
    receiptId: receipt.receiptId,
  };
}
