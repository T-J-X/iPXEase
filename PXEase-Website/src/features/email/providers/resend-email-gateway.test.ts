import type { EmailIntent } from "@/contracts/email";
import { beforeEach, describe, expect, it, vi } from "vitest";

import { testOnlyCanonicalString } from "../__fixtures__/canonical-email-contract";
import type { RenderedEmail } from "../model/delivery";
import {
  createResendEmailGateway,
  type ResendEmailGatewayConfiguration,
} from "./resend-email-gateway";

const { resendSend } = vi.hoisted(() => ({
  resendSend: vi.fn<(message: unknown, options: unknown) => Promise<unknown>>(),
}));

vi.mock("server-only", () => ({}));
vi.mock("resend", () => ({
  Resend: class {
    readonly emails = { send: resendSend };
  },
}));

const now = testOnlyCanonicalString<EmailIntent["occurredAt"]>("2026-08-29T09:00:00.000Z");
const configuration: ResendEmailGatewayConfiguration = {
  apiKey: "re_test_only_0123456789",
  authorisation: "operator_authorised_staging_sandbox",
  environment: "staging",
  from: "IPXEase <account@mail.example.invalid>",
  sandboxRecipients: ["delivered@resend.dev"],
};
const rendered: RenderedEmail = {
  category: "essential",
  templateId: "password_changed",
  subject: "Your IPXEase password changed",
  preheader: "Review your account security if this was not you.",
  html: "<html><body><h1>Password changed</h1></body></html>",
  text: "Password changed. Review your account security if this was not you.",
};

function canonicalIntent(
  expiresAt?: EmailIntent["occurredAt"],
  recipient = "outside@example.invalid",
): EmailIntent {
  return {
    id: testOnlyCanonicalString<EmailIntent["id"]>("0198f5ab-cc80-7000-8000-000000000010"),
    kind: "password_changed",
    recipient: { address: recipient },
    locale: testOnlyCanonicalString<EmailIntent["locale"]>("en-GB"),
    occurredAt: now,
    ...(expiresAt === undefined ? {} : { expiresAt }),
    dedupeKeyDigest: testOnlyCanonicalString<EmailIntent["dedupeKeyDigest"]>("b".repeat(64)),
    presentation: {},
  };
}

describe("Resend delivery guard", () => {
  beforeEach(() => {
    resendSend.mockReset();
  });

  it("rejects development, test and preview configuration at runtime", () => {
    expect(() =>
      Reflect.apply(createResendEmailGateway, undefined, [
        {
          apiKey: "re_test_only_0123456789",
          authorisation: "operator_authorised_staging_sandbox",
          environment: "development",
          from: "IPXEase <account@mail.example.invalid>",
          sandboxRecipients: ["delivered@resend.dev"],
        },
        { clock: { now: () => now }, render: async () => rendered },
      ]),
    ).toThrow(/fake inbox/u);
  });

  it("requires a distinct production authorisation", () => {
    expect(() =>
      createResendEmailGateway(
        {
          apiKey: "re_test_only_0123456789",
          authorisation: "operator_authorised_staging_sandbox",
          environment: "production",
          from: "IPXEase <account@mail.example.invalid>",
        },
        { clock: { now: () => now }, render: async () => rendered },
      ),
    ).toThrow(/production delivery/iu);
  });

  it("requires staging authorisation, a recipient allowlist and a valid credential", () => {
    const dependencies = {
      clock: { now: () => now },
      render: async () => rendered,
    };

    expect(() =>
      createResendEmailGateway(
        { ...configuration, authorisation: "operator_authorised_production" },
        dependencies,
      ),
    ).toThrow(/staging sandbox delivery/iu);

    expect(() =>
      createResendEmailGateway({ ...configuration, sandboxRecipients: [] }, dependencies),
    ).toThrow(/recipients.*allowlisted/iu);

    expect(() =>
      createResendEmailGateway({ ...configuration, apiKey: "missing" }, dependencies),
    ).toThrow(/credential/iu);

    expect(() =>
      createResendEmailGateway(
        {
          ...configuration,
          replyTo: "support@example.invalid\nBcc: private@example.invalid",
        },
        dependencies,
      ),
    ).toThrow(/reply-to.*delimiter/iu);
  });

  it("expires a canonical intent before rendering or provider delivery", async () => {
    let renderCount = 0;
    const gateway = createResendEmailGateway(configuration, {
      clock: { now: () => now },
      render: async () => {
        renderCount += 1;
        return rendered;
      },
    });

    await expect(gateway.send(canonicalIntent(now))).resolves.toEqual({
      status: "expired",
    });
    expect(renderCount).toBe(0);
  });

  it("fails a malformed canonical expiry closed without rendering", async () => {
    let renderCount = 0;
    const gateway = createResendEmailGateway(configuration, {
      clock: { now: () => now },
      render: async () => {
        renderCount += 1;
        return rendered;
      },
    });

    await expect(
      gateway.send(
        canonicalIntent(testOnlyCanonicalString<EmailIntent["occurredAt"]>("not-a-timestamp")),
      ),
    ).resolves.toEqual({
      status: "rejected_permanent",
      safeErrorCode: "render_policy_rejected",
    });
    expect(renderCount).toBe(0);
  });

  it("maps a pre-provider sandbox rejection to the canonical result", async () => {
    const gateway = createResendEmailGateway(configuration, {
      clock: { now: () => now },
      render: async () => rendered,
    });

    await expect(gateway.send(canonicalIntent())).resolves.toEqual({
      status: "rejected_permanent",
      safeErrorCode: "sandbox_recipient_not_allowlisted",
    });
    expect(resendSend).not.toHaveBeenCalled();
  });

  it("maps an allowlisted mocked provider acceptance without exposing the API key", async () => {
    resendSend.mockResolvedValue({
      data: { id: "provider-message-42" },
      error: null,
    });
    const gateway = createResendEmailGateway(
      {
        ...configuration,
        replyTo: "IPXEase Support <support@mail.example.invalid>",
      },
      {
        clock: { now: () => now },
        render: async () => rendered,
      },
    );

    await expect(gateway.send(canonicalIntent(undefined, "DELIVERED@RESEND.DEV"))).resolves.toEqual(
      {
        status: "accepted",
        providerMessageId: "provider-message-42",
        acceptedAt: now,
      },
    );
    expect(resendSend).toHaveBeenCalledWith(
      expect.objectContaining({
        from: configuration.from,
        to: ["DELIVERED@RESEND.DEV"],
        replyTo: "IPXEase Support <support@mail.example.invalid>",
      }),
      { idempotencyKey: `email/password_changed/${"b".repeat(64)}` },
    );
    expect(JSON.stringify(resendSend.mock.calls)).not.toContain(configuration.apiKey);
  });

  it.each([
    [
      { name: "rate_limit_exceeded", statusCode: 429 },
      { status: "rejected_retryable", safeErrorCode: "rate_limit_exceeded" },
    ],
    [
      { name: "validation_error", statusCode: 422 },
      { status: "rejected_permanent", safeErrorCode: "validation_error" },
    ],
  ] as const)("maps a mocked provider error without throwing: %j", async (error, expected) => {
    resendSend.mockResolvedValue({ data: null, error });
    const gateway = createResendEmailGateway(configuration, {
      clock: { now: () => now },
      render: async () => rendered,
    });

    await expect(gateway.send(canonicalIntent(undefined, "delivered@resend.dev"))).resolves.toEqual(
      expected,
    );
  });

  it("converts a thrown provider failure into a retryable safe result", async () => {
    resendSend.mockRejectedValue(new Error("synthetic provider outage"));
    const gateway = createResendEmailGateway(configuration, {
      clock: { now: () => now },
      render: async () => rendered,
    });

    await expect(gateway.send(canonicalIntent(undefined, "delivered@resend.dev"))).resolves.toEqual(
      {
        status: "rejected_retryable",
        safeErrorCode: "application_error",
      },
    );
  });

  it("fails closed before provider delivery when rendered parity is incomplete", async () => {
    const gateway = createResendEmailGateway(configuration, {
      clock: { now: () => now },
      render: async () => ({ ...rendered, text: "" }),
    });

    await expect(gateway.send(canonicalIntent(undefined, "delivered@resend.dev"))).resolves.toEqual(
      {
        status: "rejected_permanent",
        safeErrorCode: "render_policy_rejected",
      },
    );
    expect(resendSend).not.toHaveBeenCalled();
  });
});
