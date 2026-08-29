import { describe, expect, it } from "vitest";

import { createSafeSentryBuildOptions } from "./build-options";
import {
  createBrowserSentryOptions,
  createEdgeSentryOptions,
  createServerSentryOptions,
} from "./options";

describe("Sentry privacy options", () => {
  it("stays disabled without explicit approval", () => {
    const options = createBrowserSentryOptions({
      approved: false,
      dsn: "https://public@example.ingest.sentry.io/123",
      environment: "production",
    });
    expect(options.enabled).toBe(false);
    expect(options.maxBreadcrumbs).toBe(0);
    expect(options.enableLogs).toBe(false);
    expect(options.enableMetrics).toBe(false);
    expect(options).not.toHaveProperty("tracesSampleRate");
    expect(options.dataCollection).toMatchObject({
      cookies: false,
      httpBodies: [],
      urlQueryParams: false,
      stackFrameVariables: false,
      frameContextLines: 0,
    });
  });

  it("disables Node local-variable capture", () => {
    expect(createServerSentryOptions({ approved: false }).includeLocalVariables).toBe(false);
  });

  it("enables only an approved HTTPS DSN and keeps every send hook scrubbed", () => {
    expect(createEdgeSentryOptions({ approved: true, dsn: "not a URL" })).toMatchObject({
      enabled: false,
    });
    expect(
      createEdgeSentryOptions({
        approved: true,
        dsn: "http://public@example.ingest.sentry.io/123",
      }),
    ).toMatchObject({ enabled: false });

    const options = createEdgeSentryOptions({
      approved: true,
      dsn: "https://public@example.ingest.sentry.io/123",
      environment: "preview",
    });
    expect(options).toMatchObject({ enabled: true, environment: "preview" });
    expect(options.beforeBreadcrumb?.({}, {})).toBeNull();
    expect(
      options.beforeSend?.(
        {
          type: undefined,
          message: "Bearer private-token",
        },
        {},
      ),
    ).toMatchObject({ level: "error", platform: "javascript" });
    expect(
      options.beforeSendTransaction?.(
        {
          type: "transaction",
          transaction: "GET /account/private-value",
        },
        {},
      ),
    ).toBeNull();
  });

  it("deletes uploaded source maps and disables automatic monitors", () => {
    expect(createSafeSentryBuildOptions({})).toMatchObject({
      telemetry: false,
      sourcemaps: { deleteSourcemapsAfterUpload: true },
      webpack: {
        automaticVercelMonitors: false,
        treeshake: { removeDebugLogging: true, removeTracing: true },
      },
    });
  });
});
