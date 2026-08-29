import { describe, expect, it } from "vitest";

// cspell:words vars

import { scrubSentryEvent } from "./scrub-event";

describe("Sentry event scrubbing", () => {
  it("reconstructs events from an allowlist", () => {
    const scrubbed = scrubSentryEvent({
      type: undefined,
      event_id: "a".repeat(32),
      level: "error",
      message: "licence key SECRET-LICENCE-KEY",
      request: {
        url: "https://ipxease.test/account?token=secret",
        headers: { authorization: "Bearer secret" },
        data: { email: "person@example.com" },
      },
      user: { email: "person@example.com", ip_address: "127.0.0.1" },
      breadcrumbs: [{ message: "payment 4111111111111111" }],
      extra: { webhookBody: "raw payload" },
      fingerprint: ["customer-specific"],
      tags: {
        "ipxease.component": "licensing",
        "ipxease.error_code": "licensing_unavailable",
        customer: "person@example.com",
      },
      contexts: {
        ipxease: { reference: "abc_123-XYZ" },
        response: { body: "raw" },
      },
      release: "a".repeat(40),
      environment: "production",
      debug_meta: {
        images: [
          {
            type: "sourcemap",
            code_file: "https://ipxease.test/_next/static/chunks/app.js?token=secret",
            debug_id: "12345678-1234-4123-8123-123456789abc",
          },
          {
            type: "wasm",
            code_file: "https://ipxease.test/private/person@example.com",
            debug_id: "12345678-1234-4123-8123-123456789abc",
          },
        ],
      },
      exception: {
        values: [
          {
            type: "VendorError",
            value: "Bearer secret",
            stacktrace: {
              frames: [
                {
                  filename: "app:///src/licensing.ts?key=secret",
                  function: "issueLicence",
                  lineno: 12,
                  colno: 4,
                  vars: { token: "secret" },
                  context_line: "const secret = token",
                },
              ],
            },
          },
        ],
      },
    });

    const serialized = JSON.stringify(scrubbed);
    expect(scrubbed).toMatchObject({
      event_id: "a".repeat(32),
      exception: {
        values: [{ type: "IPXEaseSafeError", value: "The control path failed safely" }],
      },
      tags: {
        "ipxease.component": "licensing",
        "ipxease.error_code": "licensing_unavailable",
      },
      contexts: { ipxease: { reference: "abc_123-XYZ" } },
      release: "a".repeat(40),
      environment: "production",
      debug_meta: {
        images: [
          {
            type: "sourcemap",
            code_file: "https://ipxease.test/_next/static/chunks/app.js",
            debug_id: "12345678-1234-4123-8123-123456789abc",
          },
        ],
      },
    });
    expect(serialized).not.toMatch(
      /SECRET-LICENCE-KEY|Bearer secret|person@example\.com|4111111111111111|webhookBody|customer-specific|context_line|vars|key=secret/,
    );
    expect(scrubbed).not.toHaveProperty("request");
    expect(scrubbed).not.toHaveProperty("user");
    expect(scrubbed).not.toHaveProperty("breadcrumbs");
  });
});
