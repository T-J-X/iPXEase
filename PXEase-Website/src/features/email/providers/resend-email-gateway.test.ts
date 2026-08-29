import type { EmailIntent } from "@/contracts/email";
import { describe, expect, it, vi } from "vitest";

import { testOnlyCanonicalString } from "../__fixtures__/canonical-email-contract";
import type { RenderedEmail } from "../model/delivery";
import {
  createResendEmailGateway,
  type ResendEmailGatewayConfiguration,
} from "./resend-email-gateway";

vi.mock("server-only", () => ({}));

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

function canonicalIntent(expiresAt?: EmailIntent["occurredAt"]): EmailIntent {
  return {
    id: testOnlyCanonicalString<EmailIntent["id"]>("0198f5ab-cc80-7000-8000-000000000010"),
    kind: "password_changed",
    recipient: { address: "outside@example.invalid" },
    locale: testOnlyCanonicalString<EmailIntent["locale"]>("en-GB"),
    occurredAt: now,
    ...(expiresAt === undefined ? {} : { expiresAt }),
    dedupeKeyDigest: testOnlyCanonicalString<EmailIntent["dedupeKeyDigest"]>("b".repeat(64)),
    presentation: {},
  };
}

describe("Resend delivery guard", () => {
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

  it("expires a canonical intent before rendering or provider delivery", async () => {
    let renderCount = 0;
    const gateway = createResendEmailGateway(configuration, {
      clock: { now: () => now },
      render: async () => {
        renderCount += 1;
        return rendered;
      },
    });

    await expect(gateway.send(canonicalIntent(now))).resolves.toEqual({ status: "expired" });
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
  });
});
