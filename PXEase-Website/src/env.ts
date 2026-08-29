import "server-only";

import { createEnv } from "@t3-oss/env-nextjs";
import { z } from "zod";

const optionalUrl = z.preprocess((value) => (value === "" ? undefined : value), z.url().optional());

const booleanFromString = z.preprocess((value) => {
  if (value === undefined || value === "") {
    return undefined;
  }

  if (value === "true") {
    return true;
  }

  if (value === "false") {
    return false;
  }

  return value;
}, z.boolean().default(false));

const optionalSecret = z.preprocess(
  (value) => (value === "" ? undefined : value),
  z.string().min(1).optional(),
);

export const env = createEnv({
  server: {
    BETTER_AUTH_SECRET: optionalSecret,
    BETTER_AUTH_URL: optionalUrl,
    CSP_REPORT_URI: z.preprocess(
      (value) => (value === "" ? undefined : value),
      z.string().startsWith("/").optional(),
    ),
    DATABASE_URL: optionalUrl,
    DATABASE_URL_UNPOOLED: optionalUrl,
    BETTER_AUTH_RP_ID: optionalSecret,
    BETTER_AUTH_TRUSTED_ORIGINS: optionalSecret,
    IPXEASE_DATA_CLASSIFICATION: z.literal("synthetic-only").optional(),
    IPXEASE_DEPLOYMENT_ENVIRONMENT: z.enum(["test", "sandbox", "production"]).optional(),
    IPXEASE_RATE_LIMIT_HMAC_KEY_V1: optionalSecret,
    KEYGEN_API_TOKEN: optionalSecret,
    KEYGEN_WEBHOOK_SECRET: optionalSecret,
    PADDLE_API_KEY: optionalSecret,
    PADDLE_WEBHOOK_SECRET: optionalSecret,
    IPXEASE_ENABLE_FOUNDATION_SMOKE: booleanFromString,
    IPXEASE_ENABLE_HSTS: booleanFromString,
    IPXEASE_VENDOR_MODE: z.enum(["fake", "sandbox", "live"]).default("fake"),
    RESEND_API_KEY: optionalSecret,
    SENTRY_AUTH_TOKEN: optionalSecret,
  },
  client: {
    NEXT_PUBLIC_PADDLE_CLIENT_TOKEN: optionalSecret,
    NEXT_PUBLIC_PADDLE_ENVIRONMENT: z.enum(["sandbox", "production"]).optional(),
    NEXT_PUBLIC_SENTRY_DSN: optionalUrl,
    NEXT_PUBLIC_SITE_URL: optionalUrl,
  },
  runtimeEnv: {
    BETTER_AUTH_SECRET: process.env.BETTER_AUTH_SECRET,
    BETTER_AUTH_URL: process.env.BETTER_AUTH_URL,
    BETTER_AUTH_RP_ID: process.env.BETTER_AUTH_RP_ID,
    BETTER_AUTH_TRUSTED_ORIGINS: process.env.BETTER_AUTH_TRUSTED_ORIGINS,
    CSP_REPORT_URI: process.env.CSP_REPORT_URI,
    DATABASE_URL: process.env.DATABASE_URL,
    DATABASE_URL_UNPOOLED: process.env.DATABASE_URL_UNPOOLED,
    KEYGEN_API_TOKEN: process.env.KEYGEN_API_TOKEN,
    KEYGEN_WEBHOOK_SECRET: process.env.KEYGEN_WEBHOOK_SECRET,
    NEXT_PUBLIC_PADDLE_CLIENT_TOKEN: process.env.NEXT_PUBLIC_PADDLE_CLIENT_TOKEN,
    NEXT_PUBLIC_PADDLE_ENVIRONMENT: process.env.NEXT_PUBLIC_PADDLE_ENVIRONMENT,
    NEXT_PUBLIC_SENTRY_DSN: process.env.NEXT_PUBLIC_SENTRY_DSN,
    NEXT_PUBLIC_SITE_URL: process.env.NEXT_PUBLIC_SITE_URL,
    PADDLE_API_KEY: process.env.PADDLE_API_KEY,
    PADDLE_WEBHOOK_SECRET: process.env.PADDLE_WEBHOOK_SECRET,
    IPXEASE_ENABLE_FOUNDATION_SMOKE: process.env.IPXEASE_ENABLE_FOUNDATION_SMOKE,
    IPXEASE_ENABLE_HSTS: process.env.IPXEASE_ENABLE_HSTS,
    IPXEASE_DATA_CLASSIFICATION: process.env.IPXEASE_DATA_CLASSIFICATION,
    IPXEASE_DEPLOYMENT_ENVIRONMENT: process.env.IPXEASE_DEPLOYMENT_ENVIRONMENT,
    IPXEASE_RATE_LIMIT_HMAC_KEY_V1: process.env.IPXEASE_RATE_LIMIT_HMAC_KEY_V1,
    IPXEASE_VENDOR_MODE: process.env.IPXEASE_VENDOR_MODE,
    RESEND_API_KEY: process.env.RESEND_API_KEY,
    SENTRY_AUTH_TOKEN: process.env.SENTRY_AUTH_TOKEN,
  },
  emptyStringAsUndefined: true,
  onValidationError(issues) {
    const paths = issues
      .map((issue) => {
        if (!issue.path || issue.path.length === 0) {
          return "<root>";
        }

        return issue.path
          .map((segment) => {
            if (typeof segment === "string") {
              return segment;
            }

            if (typeof segment === "number") {
              return segment.toString();
            }

            if (typeof segment === "symbol") {
              return segment.description ?? "<symbol>";
            }

            return "<segment>";
          })
          .join(".");
      })
      .join(", ");
    throw new Error(`Invalid environment configuration: ${paths}`);
  },
});
