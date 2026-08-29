import { describe, expect, it } from "vitest";

import { createSafeSentryBuildOptions } from "./build-options";
import {
  createBrowserSentryOptions,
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
    expect(
      createServerSentryOptions({ approved: false }).includeLocalVariables,
    ).toBe(false);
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
