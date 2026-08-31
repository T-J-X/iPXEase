/* oxlint-disable typescript/no-unsafe-type-assertion -- captured plugin configs are protocol-shaped test doubles */
import assert from "node:assert/strict";
// cspell:words pwned
import { describe, test, vi } from "vitest";

const captures = vi.hoisted(() => ({
  passkey: vi.fn<(options: unknown) => Readonly<{ id: "passkey" }>>(() => ({
    id: "passkey",
  })),
  organization: vi.fn<(options: unknown) => Readonly<{ id: "organization" }>>(() => ({
    id: "organization",
  })),
  newRole: vi.fn<(permissions: unknown) => unknown>((permissions) => permissions),
}));

vi.mock("server-only", () => ({}));
vi.mock("@better-auth/passkey", () => ({ passkey: captures.passkey }));
vi.mock("better-auth", () => ({
  betterAuth: (options: unknown) => ({ options }),
}));
vi.mock("better-auth/plugins", () => ({
  haveIBeenPwned: () => ({ id: "have-i-been-pwned" }),
  twoFactor: () => ({ id: "two-factor" }),
  organization: captures.organization,
}));
vi.mock("better-auth/plugins/access", () => ({
  createAccessControl: () => ({ newRole: captures.newRole }),
}));

import { createBetterAuthOptions, createBetterAuthRuntime } from "../server/better-auth-runtime";

const NOW = new Date("2026-08-29T12:00:00.000Z");

function runtimeInput() {
  const events: string[] = [];
  let membershipLimit = 5;
  const input = {
    environment: {
      deployment: "test" as const,
      baseURL: "https://auth.test.invalid",
      origin: "https://auth.test.invalid",
      rpID: "auth.test.invalid",
      trustedOrigins: ["https://auth.test.invalid"],
      secret: "s".repeat(64),
    },
    database: {} as never,
    rateLimit: {} as never,
    notifications: {
      async verificationRequested() {
        events.push("verification");
      },
      async passwordResetRequested() {
        events.push("password-reset-request");
      },
      async passwordResetCompleted() {
        events.push("password-reset-complete");
      },
      async emailChangeRequested() {
        events.push("email-change");
      },
      async organisationInvitationRequested() {
        events.push("invitation");
      },
    },
    passkeys: {
      async authorizeRegistration(value: { name: string | null; userVerified: boolean }) {
        events.push(`passkey-register:${String(value.userVerified)}`);
        return value.userVerified
          ? {
              allowed: true as const,
              ...(value.name === null ? {} : { name: value.name }),
            }
          : { allowed: false as const };
      },
      async authorizeAuthentication(value: { userVerified: boolean }) {
        events.push(`passkey-authenticate:${String(value.userVerified)}`);
        return value.userVerified;
      },
    },
    sessions: {
      async sessionCreated() {
        events.push("session-created");
      },
    },
    organisations: {
      async allowCreation() {
        events.push("organisation-create");
        return true;
      },
      async organisationLimitReached() {
        return false;
      },
      async membershipLimit() {
        return membershipLimit;
      },
      async invitationLimit() {
        return 5;
      },
    },
    now: () => NOW,
  };
  return {
    input,
    events,
    setMembershipLimit(value: number) {
      membershipLimit = value;
    },
  };
}

describe("Better Auth runtime callback wiring", () => {
  test("forwards lifecycle hooks only through reviewed notification and session bridges", async () => {
    const state = runtimeInput();
    const options = createBetterAuthOptions(state.input);
    const user = { id: "user_1", email: "person@example.com", name: "Person" };
    const request = new Request("https://auth.test.invalid/api/auth/callback");

    await options.emailVerification?.sendVerificationEmail?.(
      {
        user,
        token: "verification_token",
        url: "https://unused.invalid",
      } as never,
      request,
    );
    await options.emailAndPassword?.sendResetPassword?.(
      { user, token: "reset_token", url: "https://unused.invalid" } as never,
      request,
    );
    await options.emailAndPassword?.onPasswordReset?.({ user } as never, request);
    await options.user?.changeEmail?.sendChangeEmailConfirmation?.(
      {
        user,
        newEmail: "new@example.com",
        token: "email_change_token",
      } as never,
      request,
    );
    await options.databaseHooks?.session?.create?.after?.(
      {
        id: "session_1",
        userId: "user_1",
        createdAt: NOW,
      } as never,
      { path: "/sign-in/email", request } as never,
    );

    assert.deepEqual(state.events, [
      "verification",
      "password-reset-request",
      "password-reset-complete",
      "email-change",
      "session-created",
    ]);
    assert.equal(options.emailVerification?.autoSignInAfterVerification, false);
    assert.equal(options.socialProviders !== undefined, true);
  });

  test("enforces user verification in passkey registration and authentication hooks", async () => {
    const state = runtimeInput();
    createBetterAuthOptions(state.input);
    const passkeyOptions = captures.passkey.mock.calls.at(-1)?.[0] as {
      registration: { afterVerification(input: unknown): Promise<unknown> };
      authentication: { afterVerification(input: unknown): Promise<void> };
    };
    const request = new Request("https://auth.test.invalid/api/auth/passkey");

    assert.deepEqual(
      await passkeyOptions.registration.afterVerification({
        ctx: { body: { name: "Laptop" }, request },
        verification: { registrationInfo: { userVerified: true } },
        user: { id: "user_1" },
      }),
      { name: "Laptop" },
    );
    await passkeyOptions.authentication.afterVerification({
      ctx: { request },
      verification: { authenticationInfo: { userVerified: true } },
      clientData: { id: "credential_1" },
    });

    await assert.rejects(() =>
      passkeyOptions.registration.afterVerification({
        ctx: {},
        verification: { registrationInfo: { userVerified: false } },
        user: { id: "user_1" },
      }),
    );
    await assert.rejects(() =>
      passkeyOptions.authentication.afterVerification({
        ctx: null,
        verification: { authenticationInfo: { userVerified: false } },
        clientData: { id: "credential_1" },
      }),
    );
  });

  test("keeps organisation limits server-derived and rejects invalid authority output", async () => {
    const state = runtimeInput();
    const runtime = createBetterAuthRuntime(state.input);
    assert.equal("options" in runtime, true);
    const organisationOptions = captures.organization.mock.calls.at(-1)?.[0] as {
      allowUserToCreateOrganization(user: { id: string }): Promise<boolean>;
      organizationLimit(user: { id: string }): Promise<boolean>;
      membershipLimit(user: { id: string }, organisation: { id: string }): Promise<number>;
      invitationLimit(input: {
        user: { id: string };
        organization: { id: string };
      }): Promise<number>;
      sendInvitationEmail(input: unknown, request?: Request): Promise<void>;
    };
    assert.equal(await organisationOptions.allowUserToCreateOrganization({ id: "user_1" }), true);
    assert.equal(await organisationOptions.organizationLimit({ id: "user_1" }), false);
    assert.equal(await organisationOptions.membershipLimit({ id: "user_1" }, { id: "org_1" }), 5);
    assert.equal(
      await organisationOptions.invitationLimit({
        user: { id: "user_1" },
        organization: { id: "org_1" },
      }),
      5,
    );
    await organisationOptions.sendInvitationEmail({
      id: "invitation_1",
      organization: { id: "org_1" },
      email: "person@example.com",
      inviter: { user: { id: "user_2" } },
      role: "member",
      invitation: { expiresAt: new Date(NOW.getTime() + 60_000) },
    });
    assert.equal(state.events.includes("invitation"), true);

    state.setMembershipLimit(0);
    await assert.rejects(() =>
      organisationOptions.membershipLimit({ id: "user_1" }, { id: "org_1" }),
    );
  });
});
