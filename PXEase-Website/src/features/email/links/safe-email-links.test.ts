import { describe, expect, it } from "vitest";

import {
  EMAIL_ACTION_MAX_AGE_MS,
  createEmailLinkBuilder,
  type BuildEmailActionLinkInput,
  type EmailLinkPolicy,
} from "./safe-email-links";

const origin = "https://account.example.invalid";
const now = new Date("2026-08-29T09:00:00.000Z");
const token = "test_only_token_0123456789abcdef0123456789abcdef";

function actionInput(
  overrides: Partial<BuildEmailActionLinkInput> = {},
): BuildEmailActionLinkInput {
  return {
    purpose: "reset_password",
    token,
    singleUse: true,
    issuedAt: now,
    now,
    expiresAt: new Date(now.getTime() + EMAIL_ACTION_MAX_AGE_MS.reset_password),
    ...overrides,
  };
}

function policy(overrides: Partial<EmailLinkPolicy> = {}): EmailLinkPolicy {
  return {
    canonicalOrigin: origin,
    allowedOrigins: [origin],
    actionPaths: {
      verify_email: "/auth/verify-email",
      reset_password: "/auth/reset-password",
      confirm_email_change: "/auth/confirm-email-change",
      accept_organisation_invitation: "/account/organisation/invitations/accept",
      manage_billing: "/account/billing/manage",
      download_release: "/account/downloads/authorise",
      confirm_marketing_opt_in: "/email/preferences/confirm",
    },
    navigationPaths: {
      account_billing: "/account/billing",
      account_devices: "/account/devices",
      account_downloads: "/account/downloads",
      account_licences: "/account/licences",
      account_organisation: "/account/organisation",
      account_security: "/account/security",
      marketing_preferences: "/account/email-preferences",
      release_notes: "/release-notes/current",
      support: "/support",
    },
    ...overrides,
  };
}

describe("safe email links", () => {
  it("builds a direct, single-query, purpose-bound HTTPS action URL", () => {
    const links = createEmailLinkBuilder(policy());
    const value = links.action({
      purpose: "reset_password",
      token,
      singleUse: true,
      issuedAt: now,
      now,
      expiresAt: new Date(now.getTime() + EMAIL_ACTION_MAX_AGE_MS.reset_password),
    });

    const parsed = new URL(value);
    expect(parsed.origin).toBe(origin);
    expect(parsed.pathname).toBe("/auth/reset-password");
    expect([...parsed.searchParams.keys()]).toEqual(["token"]);
    expect(parsed.searchParams.get("token")).toBe(token);
    expect(parsed.hash).toBe("");
    expect(links.redact(value)).toBe(`${origin}/auth/reset-password?[redacted]`);
  });

  it.each([
    "http://account.example.invalid",
    "https://user:password@account.example.invalid",
    "https://account.example.invalid/path",
  ])("rejects an unsafe configured origin: %s", (canonicalOrigin) => {
    expect(() => createEmailLinkBuilder(policy({ canonicalOrigin }))).toThrow(/origin|HTTPS/iu);
  });

  it("rejects action expiry beyond the purpose ceiling", () => {
    const links = createEmailLinkBuilder(policy());
    expect(() =>
      links.action(
        actionInput({
          expiresAt: new Date(now.getTime() + EMAIL_ACTION_MAX_AGE_MS.reset_password + 1),
        }),
      ),
    ).toThrow(/lifetime/u);
  });

  it("fails closed when configured origins or route classes drift", () => {
    expect(() =>
      createEmailLinkBuilder(policy({ allowedOrigins: ["https://different.example.invalid"] })),
    ).toThrow(/canonical email origin.*allowlisted/iu);

    const base = policy();
    expect(() =>
      createEmailLinkBuilder(
        policy({
          actionPaths: {
            ...base.actionPaths,
            verify_email: base.navigationPaths.account_security,
          },
        }),
      ),
    ).toThrow(/must not overlap/iu);

    expect(() =>
      createEmailLinkBuilder(
        policy({
          actionPaths: {
            ...base.actionPaths,
            reset_password: "auth/reset-password",
          },
        }),
      ),
    ).toThrow(/static absolute paths/iu);
  });

  it.each([
    ["short token", actionInput({ token: "too-short" }), /token/iu],
    ["non-finite timestamp", actionInput({ issuedAt: new Date(Number.NaN) }), /timestamps/iu],
    [
      "future issue time",
      actionInput({
        issuedAt: new Date(now.getTime() + 5 * 60 * 1_000 + 1),
        expiresAt: new Date(now.getTime() + 10 * 60 * 1_000),
      }),
      /not currently valid/iu,
    ],
    ["expired action", actionInput({ expiresAt: now }), /not currently valid/iu],
    [
      "expiry before issue time",
      actionInput({
        issuedAt: new Date(now.getTime() + 4 * 60 * 1_000),
        expiresAt: new Date(now.getTime() + 2 * 60 * 1_000),
      }),
      /not currently valid/iu,
    ],
  ] satisfies readonly (readonly [string, BuildEmailActionLinkInput, RegExp])[])(
    "rejects a malformed or inactive action: %s",
    (_name, input, expectedError) => {
      const links = createEmailLinkBuilder(policy());
      expect(() => links.action(input)).toThrow(expectedError);
    },
  );

  it("rejects external hosts, extra query data and analytics redirect paths", () => {
    const links = createEmailLinkBuilder(policy());
    expect(() => links.assertAllowed(`https://evil.example/reset?token=${token}`)).toThrow(
      /allowlisted/u,
    );
    expect(() =>
      links.assertAllowed(`${origin}/auth/reset-password?token=${token}&utm_source=email`),
    ).toThrow(/query/u);
    expect(() =>
      createEmailLinkBuilder(
        policy({
          actionPaths: {
            ...policy().actionPaths,
            reset_password: "/email/redirect",
          },
        }),
      ),
    ).toThrow(/redirect/u);
  });

  it("keeps navigation links free of query strings and fragments", () => {
    const links = createEmailLinkBuilder(policy());
    expect(links.navigation("account_security")).toBe(`${origin}/account/security`);
    expect(links.redact(`${origin}/account/security`)).toBe(`${origin}/account/security`);
    expect(() => links.assertAllowed(`${origin}/auth/reset-password`)).toThrow(/invalid query/iu);
    expect(() => links.assertAllowed(`${origin}/account/security?token=${token}`)).toThrow(
      /allowlisted/u,
    );
    expect(() => links.assertAllowed(`${origin}/account/security#details`)).toThrow(/forbidden/u);
    expect(() => links.assertAllowed("not a URL")).toThrow(/invalid/iu);
  });
});
