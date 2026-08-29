import "server-only";

// cspell:words Passwordless Pwned
import { passkey } from "@better-auth/passkey";
import { APIError } from "better-auth/api";
import { betterAuth, type BetterAuthOptions } from "better-auth";
import { haveIBeenPwned, organization, twoFactor } from "better-auth/plugins";
import { createAccessControl } from "better-auth/plugins/access";

import { BETTER_AUTH_ORGANISATION_POLICY } from "@/features/organisations/public/better-auth-policy";

import {
  AUTH_APP_NAME,
  AUTH_BASE_PATH,
  EMAIL_VERIFICATION_SECONDS,
  HOST_ONLY_COOKIE_OPTIONS,
  PASSWORD_RESET_SECONDS,
  SECOND_FACTOR_CEREMONY_SECONDS,
  SESSION_OPTIONS,
  type AuthEnvironment,
} from "./config";
import { DISABLED_BETTER_AUTH_PATHS } from "./route-policy";
import type { AuthRuntimeDependencies, BetterAuthDatabase } from "./ports";

interface BetterAuthUserIdentity {
  readonly id: string;
  readonly email: string;
  readonly name: string;
}

export interface BetterAuthNotificationBridge {
  verificationRequested(input: {
    readonly user: BetterAuthUserIdentity;
    readonly token: string;
    readonly expiresAt: Date;
    readonly request?: Request;
  }): Promise<void>;
  passwordResetRequested(input: {
    readonly user: BetterAuthUserIdentity;
    readonly token: string;
    readonly expiresAt: Date;
    readonly request?: Request;
  }): Promise<void>;
  passwordResetCompleted(input: {
    readonly user: BetterAuthUserIdentity;
    readonly request?: Request;
  }): Promise<void>;
  emailChangeRequested(input: {
    readonly user: BetterAuthUserIdentity;
    readonly newEmail: string;
    readonly token: string;
    readonly expiresAt: Date;
    readonly request?: Request;
  }): Promise<void>;
  organisationInvitationRequested(input: {
    readonly invitationId: string;
    readonly organisationId: string;
    readonly recipientEmail: string;
    readonly inviterUserId: string;
    readonly role: string;
    readonly expiresAt: Date;
    readonly request?: Request;
  }): Promise<void>;
}

export interface BetterAuthPasskeySecurityBridge {
  authorizeRegistration(input: {
    readonly userId: string;
    readonly name: string | null;
    readonly userVerified: boolean;
    readonly request?: Request;
  }): Promise<Readonly<{ allowed: true; name?: string }> | Readonly<{ allowed: false }>>;
  authorizeAuthentication(input: {
    readonly credentialId: string;
    readonly userVerified: boolean;
    readonly request?: Request;
  }): Promise<boolean>;
}

export interface BetterAuthSessionSecurityBridge {
  sessionCreated(input: {
    readonly sessionId: string;
    readonly userId: string;
    readonly createdAt: Date;
    readonly authPath: string | null;
    readonly request?: Request;
  }): Promise<void>;
}

export interface BetterAuthOrganisationAuthority {
  allowCreation(userId: string): Promise<boolean>;
  organisationLimitReached(userId: string): Promise<boolean>;
  membershipLimit(input: {
    readonly userId: string;
    readonly organisationId: string;
  }): Promise<number>;
  invitationLimit(input: {
    readonly userId: string;
    readonly organisationId: string;
  }): Promise<number>;
}

export interface BetterAuthRuntimeInput {
  readonly environment: AuthEnvironment;
  readonly database: BetterAuthDatabase;
  readonly rateLimit: AuthRuntimeDependencies["betterAuthRateLimit"];
  readonly notifications: BetterAuthNotificationBridge;
  readonly passkeys: BetterAuthPasskeySecurityBridge;
  readonly sessions: BetterAuthSessionSecurityBridge;
  readonly organisations: BetterAuthOrganisationAuthority;
  readonly now?: () => Date;
}

function identity(user: BetterAuthUserIdentity): BetterAuthUserIdentity {
  return Object.freeze({ id: user.id, email: user.email, name: user.name });
}

function optionalRequest(request: Request | undefined): Readonly<{ request?: Request }> {
  return request === undefined ? Object.freeze({}) : Object.freeze({ request });
}

function passkeyName(context: unknown): string | null {
  if (typeof context !== "object" || context === null || !("body" in context)) return null;
  const body = (context as Readonly<{ body?: unknown }>).body;
  if (typeof body !== "object" || body === null || !("name" in body)) return null;
  const name = (body as Readonly<{ name?: unknown }>).name;
  return typeof name === "string" ? name : null;
}

function contextRequest(context: unknown): Request | undefined {
  if (typeof context !== "object" || context === null || !("request" in context)) return undefined;
  const request = (context as Readonly<{ request?: unknown }>).request;
  return request instanceof Request ? request : undefined;
}

function contextPath(context: unknown): string | null {
  if (typeof context !== "object" || context === null || !("path" in context)) return null;
  const path = (context as Readonly<{ path?: unknown }>).path;
  return typeof path === "string" && path.length <= 200 ? path : null;
}

function requireFiniteLimit(value: number): number {
  if (!Number.isSafeInteger(value) || value < 1 || value > 10_000) {
    throw new Error("Organisation authority returned an invalid limit");
  }
  return value;
}

export function createBetterAuthOptions(input: BetterAuthRuntimeInput) {
  const now = input.now ?? (() => new Date());
  const policy = BETTER_AUTH_ORGANISATION_POLICY;
  if (
    policy.publicHttpEndpoints !== "deny-all" ||
    policy.allowUnwrappedUserCreation ||
    policy.teamsEnabled ||
    policy.dynamicRolesEnabled ||
    policy.deletionEnabled ||
    Object.keys(policy.additionalFields).length !== 0
  ) {
    throw new Error(
      "Organisation policy is incompatible with the reviewed authentication boundary",
    );
  }

  const organisationAc = createAccessControl({
    organization: ["update"],
    member: ["create", "update", "delete"],
    invitation: ["create", "cancel"],
  } as const);
  const roles = {
    owner: organisationAc.newRole({
      organization: [...policy.roles.owner.organization],
      member: [...policy.roles.owner.member],
      invitation: [...policy.roles.owner.invitation],
    }),
    admin: organisationAc.newRole({
      organization: [...policy.roles.admin.organization],
      member: [...policy.roles.admin.member],
      invitation: [...policy.roles.admin.invitation],
    }),
    billing: organisationAc.newRole({
      organization: [...policy.roles.billing.organization],
      member: [...policy.roles.billing.member],
      invitation: [...policy.roles.billing.invitation],
    }),
    member: organisationAc.newRole({
      organization: [...policy.roles.member.organization],
      member: [...policy.roles.member.member],
      invitation: [...policy.roles.member.invitation],
    }),
  };

  return {
    appName: AUTH_APP_NAME,
    baseURL: input.environment.baseURL,
    basePath: AUTH_BASE_PATH,
    secret: input.environment.secret,
    trustedOrigins: [...input.environment.trustedOrigins],
    database: input.database,
    logger: { disabled: true },
    disabledPaths: [...DISABLED_BETTER_AUTH_PATHS],
    advanced: {
      ...HOST_ONLY_COOKIE_OPTIONS,
      trustedProxyHeaders: false,
    },
    session: SESSION_OPTIONS,
    account: {
      updateAccountOnSignIn: false,
      accountLinking: {
        enabled: false,
        disableImplicitLinking: true,
        allowDifferentEmails: false,
        allowUnlinkingAll: false,
        trustedProviders: ["email-password"],
      },
    },
    user: {
      changeEmail: {
        enabled: true,
        updateEmailWithoutVerification: false,
        async sendChangeEmailConfirmation({ user, newEmail, token }, request) {
          await input.notifications.emailChangeRequested({
            user: identity(user),
            newEmail,
            token,
            expiresAt: new Date(now().getTime() + EMAIL_VERIFICATION_SECONDS * 1_000),
            ...optionalRequest(request),
          });
        },
      },
      deleteUser: { enabled: false },
    },
    emailVerification: {
      expiresIn: EMAIL_VERIFICATION_SECONDS,
      sendOnSignUp: true,
      sendOnSignIn: true,
      autoSignInAfterVerification: false,
      async sendVerificationEmail({ user, token }, request) {
        await input.notifications.verificationRequested({
          user: identity(user),
          token,
          expiresAt: new Date(now().getTime() + EMAIL_VERIFICATION_SECONDS * 1_000),
          ...optionalRequest(request),
        });
      },
    },
    emailAndPassword: {
      enabled: true,
      disableSignUp: false,
      requireEmailVerification: true,
      autoSignIn: false,
      minPasswordLength: 12,
      maxPasswordLength: 128,
      resetPasswordTokenExpiresIn: PASSWORD_RESET_SECONDS,
      revokeSessionsOnPasswordReset: true,
      async sendResetPassword({ user, token }, request) {
        await input.notifications.passwordResetRequested({
          user: identity(user),
          token,
          expiresAt: new Date(now().getTime() + PASSWORD_RESET_SECONDS * 1_000),
          ...optionalRequest(request),
        });
      },
      async onPasswordReset({ user }, request) {
        await input.notifications.passwordResetCompleted({
          user: identity(user),
          ...optionalRequest(request),
        });
      },
    },
    rateLimit: {
      enabled: true,
      customStorage: input.rateLimit,
      storage: "database",
      window: 60,
      max: 100,
    },
    databaseHooks: {
      session: {
        create: {
          async after(session, context) {
            await input.sessions.sessionCreated({
              sessionId: session.id,
              userId: session.userId,
              createdAt: session.createdAt,
              authPath: contextPath(context),
              ...optionalRequest(contextRequest(context)),
            });
          },
        },
      },
    },
    socialProviders: {},
    plugins: [
      haveIBeenPwned({
        enabled: true,
        paths: ["/sign-up/email", "/change-password", "/reset-password"],
      }),
      twoFactor({
        issuer: AUTH_APP_NAME,
        totpOptions: { digits: 6, period: 30 },
        skipVerificationOnEnable: false,
        allowPasswordless: true,
        twoFactorCookieMaxAge: SECOND_FACTOR_CEREMONY_SECONDS,
        accountLockout: {
          enabled: true,
          maxFailedAttempts: 10,
          durationSeconds: 15 * 60,
        },
      }),
      passkey({
        rpID: input.environment.rpID,
        rpName: AUTH_APP_NAME,
        origin: input.environment.origin,
        authenticatorSelection: {
          residentKey: "required",
          requireResidentKey: true,
          userVerification: "required",
        },
        registration: {
          requireSession: true,
          async afterVerification({ ctx, verification, user }) {
            const userVerified = verification.registrationInfo?.userVerified === true;
            const decision = await input.passkeys.authorizeRegistration({
              userId: user.id,
              name: passkeyName(ctx),
              userVerified,
              ...optionalRequest(contextRequest(ctx)),
            });
            if (!decision.allowed || !userVerified) {
              throw new APIError("UNAUTHORIZED", {
                message: "Passkey registration was rejected",
              });
            }
            return decision.name === undefined ? undefined : { name: decision.name };
          },
        },
        authentication: {
          async afterVerification({ ctx, verification, clientData }) {
            const userVerified = verification.authenticationInfo.userVerified;
            const allowed = await input.passkeys.authorizeAuthentication({
              credentialId: clientData.id,
              userVerified,
              ...optionalRequest(contextRequest(ctx)),
            });
            if (!allowed || !userVerified) {
              throw new APIError("UNAUTHORIZED", {
                message: "Passkey authentication was rejected",
              });
            }
          },
        },
      }),
      organization({
        ac: organisationAc,
        roles,
        creatorRole: policy.creatorRole,
        requireEmailVerificationOnInvitation: policy.requireEmailVerificationOnInvitation,
        invitationExpiresIn: policy.invitationExpiresInSeconds,
        cancelPendingInvitationsOnReInvite: policy.cancelPendingInvitationsOnReInvite,
        teams: { enabled: policy.teamsEnabled },
        dynamicAccessControl: { enabled: policy.dynamicRolesEnabled },
        disableOrganizationDeletion: !policy.deletionEnabled,
        allowUserToCreateOrganization: (user) => input.organisations.allowCreation(user.id),
        organizationLimit: (user) => input.organisations.organisationLimitReached(user.id),
        membershipLimit: async (user, organisation) =>
          requireFiniteLimit(
            await input.organisations.membershipLimit({
              userId: user.id,
              organisationId: organisation.id,
            }),
          ),
        invitationLimit: async ({ user, organization: organisation }) =>
          requireFiniteLimit(
            await input.organisations.invitationLimit({
              userId: user.id,
              organisationId: organisation.id,
            }),
          ),
        async sendInvitationEmail(data, request) {
          await input.notifications.organisationInvitationRequested({
            invitationId: data.id,
            organisationId: data.organization.id,
            recipientEmail: data.email,
            inviterUserId: data.inviter.user.id,
            role: data.role,
            expiresAt: data.invitation.expiresAt,
            ...optionalRequest(request),
          });
        },
      }),
    ],
  } satisfies BetterAuthOptions;
}

export function createBetterAuthRuntime(input: BetterAuthRuntimeInput) {
  return betterAuth(createBetterAuthOptions(input));
}

export type BetterAuthRuntime = ReturnType<typeof createBetterAuthRuntime>;
