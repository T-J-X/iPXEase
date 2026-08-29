import { BillingError } from "../domain/errors";
import type { BillingEnvironment } from "../domain/types";

export interface PaddleServerConfig {
  environment: BillingEnvironment;
  apiKey: string;
  webhookSecret: string;
}

function requiredSecret(environment: NodeJS.ProcessEnv, key: string): string {
  const value = environment[key];
  if (value === undefined || value.trim().length < 16) {
    throw new BillingError(
      "billing_not_configured",
      `${key} is not configured`,
      {
        httpStatus: 503,
      },
    );
  }
  return value;
}

/**
 * Sandbox is the fail-closed default. Live requires an explicit second switch,
 * preventing an accidental environment-variable copy from enabling live calls.
 */
export function readPaddleServerConfig(
  environment: NodeJS.ProcessEnv = process.env,
): PaddleServerConfig {
  const selected = environment.PADDLE_ENVIRONMENT ?? "sandbox";
  if (selected !== "sandbox" && selected !== "live") {
    throw new BillingError(
      "billing_not_configured",
      "Invalid PADDLE_ENVIRONMENT",
      {
        httpStatus: 503,
      },
    );
  }
  if (
    selected === "live" &&
    environment.IPXEASE_PADDLE_LIVE_ENABLED !== "true"
  ) {
    throw new BillingError(
      "billing_not_configured",
      "Live Paddle access is disabled",
      {
        httpStatus: 503,
      },
    );
  }
  const apiKey = requiredSecret(
    environment,
    selected === "sandbox" ? "PADDLE_SANDBOX_API_KEY" : "PADDLE_LIVE_API_KEY",
  );
  const webhookSecret = requiredSecret(
    environment,
    selected === "sandbox"
      ? "PADDLE_SANDBOX_WEBHOOK_SECRET"
      : "PADDLE_LIVE_WEBHOOK_SECRET",
  );

  if (selected === "sandbox" && apiKey.includes("live")) {
    throw new BillingError(
      "billing_not_configured",
      "Live Paddle key rejected in sandbox",
      {
        httpStatus: 503,
      },
    );
  }
  if (selected === "live" && apiKey.includes("sdbx")) {
    throw new BillingError(
      "billing_not_configured",
      "Sandbox Paddle key rejected in live",
      {
        httpStatus: 503,
      },
    );
  }
  return { environment: selected, apiKey, webhookSecret };
}
