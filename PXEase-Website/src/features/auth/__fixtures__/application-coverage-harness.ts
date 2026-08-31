/* oxlint-disable typescript/no-unsafe-type-assertion -- synthetic branded values stay inside this test-only harness */
// cspell:words enrollment enrollments otpauth
import type { AtomicRateLimitStore } from "@/lib/security/rate-limit";

import { createAuthApplication } from "../server/create-auth-application";
import type {
  AuthGatewayResult,
  AuthIdentityGateway,
  AuthRuntimeDependencies,
  AuthRuntimePrincipal,
  AuthSecurityTransaction,
  PrincipalResolution,
} from "../server/ports";

export const COVERAGE_NOW = new Date("2026-08-29T12:00:00.000Z");
export const COVERAGE_REQUEST_ID = "01234567-89ab-4def-8abc-0123456789ab";
export const COVERAGE_NETWORK = "h1_network_abcdefghijklmnopqrstuvwxyz" as never;
export const COVERAGE_CREDENTIAL = "h1_credential_abcdefghijklmnopqrstuvw" as never;
export const COVERAGE_RESOURCE = "h1_resource_abcdefghijklmnopqrstuvwxyz" as never;
export const COVERAGE_CODES = Object.freeze([
  "AAAA-BBBB-CCCC",
  "DDDD-EEEE-FFFF",
  "GGGG-HHHH-IIII",
  "JJJJ-KKKK-LLLL",
  "MMMM-NNNN-OOOO",
  "PPPP-QQQQ-RRRR",
]);

export function gatewaySuccess<Value>(
  value: Value,
  setCookies: readonly string[] = [],
): AuthGatewayResult<Value> {
  return Object.freeze({
    ok: true as const,
    value,
    setCookies: Object.freeze([...setCookies]),
  });
}

export function coverageForm(values: Readonly<Record<string, string>>): FormData {
  const formData = new FormData();
  for (const [name, value] of Object.entries(values)) formData.set(name, value);
  return formData;
}

export function coveragePrincipal(
  overrides: Partial<AuthRuntimePrincipal> = {},
): AuthRuntimePrincipal {
  return {
    userId: "user_1",
    sessionId: "session_current",
    email: "person@example.com",
    emailVerified: true,
    displayName: "Person",
    activeOrganisationId: null,
    role: null,
    assurance: {
      primaryAuthenticatedAt: COVERAGE_NOW.getTime(),
      mfaAuthenticatedAt: COVERAGE_NOW.getTime(),
      mfaEnrolled: true,
      risk: "normal",
    },
    canonicalAssurance: {
      level: "aal2",
      methods: ["password", "totp"],
      authenticatedAt: COVERAGE_NOW.toISOString(),
      lastStepUpAt: COVERAGE_NOW.toISOString(),
      freshUntil: new Date(COVERAGE_NOW.getTime() + 15 * 60 * 1_000).toISOString(),
    } as unknown as AuthRuntimePrincipal["canonicalAssurance"],
    ...overrides,
  };
}

const profile = Object.freeze({
  displayName: "Person",
  maskedEmail: "p•••@example.com",
  locale: "en-GB",
  emailVerified: true,
  productUpdatesEnabled: false,
  securityNoticesRequired: true as const,
  createdAt: COVERAGE_NOW.toISOString(),
  updatedAt: COVERAGE_NOW.toISOString(),
});

const passkey = Object.freeze({
  id: "passkey_1",
  name: "Laptop",
  createdAt: COVERAGE_NOW.toISOString(),
  lastUsedAt: null,
});

const session = Object.freeze({
  id: "session_current",
  label: "This session",
  browser: "Safari",
  platform: "macOS",
  approximateLocation: null,
  firstSeenAt: COVERAGE_NOW.toISOString(),
  lastSeenAt: COVERAGE_NOW.toISOString(),
  expiresAt: new Date(COVERAGE_NOW.getTime() + 60 * 60 * 1_000).toISOString(),
  isCurrent: true,
});

const securitySummary = Object.freeze({
  passwordConfigured: true,
  passkeys: Object.freeze([passkey]),
  totp: Object.freeze({
    enabled: true,
    enrolledAt: COVERAGE_NOW.toISOString(),
  }),
  recoveryCodes: Object.freeze({
    remaining: 6,
    lastRegeneratedAt: COVERAGE_NOW.toISOString(),
  }),
});

export interface ApplicationCoverageOptions {
  readonly identity?: Partial<AuthIdentityGateway>;
  readonly principalResolution?: PrincipalResolution;
  readonly transportFailure?: boolean;
  readonly rateLimitFailure?: boolean;
  readonly rateLimitAllowed?: boolean;
  readonly auditFailure?: boolean;
  readonly timingStartFailure?: boolean;
  readonly timingCompleteFailure?: boolean;
  readonly transactionFailure?: boolean;
  readonly csrfVerified?: boolean;
  readonly prefetch?: boolean;
  readonly trustedNetworkAddress?: string | null;
}

export function createApplicationCoverageHarness(options: ApplicationCoverageOptions = {}) {
  const events: string[] = [];
  const ceremonyCookies = new Map<string, string>([
    ["email_verification", "email_ceremony"],
    ["password_reset", "reset_ceremony"],
    ["second_factor", "second_factor_ceremony"],
    ["totp_enrolment", "totp_ceremony"],
  ]);
  const reviewedCookies: string[][] = [];
  let credentialSubject = COVERAGE_CREDENTIAL;
  let principalResolution: PrincipalResolution =
    options.principalResolution ??
    Object.freeze({
      state: "authenticated" as const,
      principal: coveragePrincipal(),
    });

  const transaction = {
    grants: {
      async consume() {
        events.push("grant-consume");
        return {
          state: "consumed" as const,
          userId: "user_1",
          secret: "opaque_better_auth_token",
          expiresAt: new Date(COVERAGE_NOW.getTime() + 60_000),
        };
      },
      async exchangeForBrowserCeremony() {
        events.push("grant-exchange");
        return {
          state: "created" as const,
          ceremonyId: "reset_ceremony",
          expiresAt: new Date(COVERAGE_NOW.getTime() + 60_000),
        };
      },
      async consumeBrowserCeremony() {
        events.push("browser-ceremony-consume");
        return {
          state: "consumed" as const,
          userId: "user_1",
          secret: "reset_token",
        };
      },
      async createOutcomeCeremony() {
        return { ceremonyId: "email_ceremony" };
      },
    },
    secondFactorCeremonies: {
      async create() {
        events.push("second-factor-create");
        return { ceremonyId: "second_factor_ceremony" };
      },
      async completeTotp() {
        events.push("second-factor-totp");
        return { state: "completed" as const, returnPath: "/account" };
      },
      async markRecoveryUsed() {
        events.push("second-factor-recovery");
        return { state: "replacement_required" as const };
      },
    },
    totpEnrollments: {
      async create() {
        events.push("totp-enrolment-create");
        return { ceremonyId: "totp_ceremony" };
      },
      async markVerified() {
        events.push("totp-enrolment-verified");
        return { state: "verified" as const };
      },
      async complete() {
        events.push("totp-enrolment-complete");
        return true;
      },
    },
    totpReplay: {
      async reserveAcceptedStep() {
        events.push("totp-step-reserved");
        return true;
      },
    },
    passkeyGrants: {
      async create() {
        events.push("passkey-grant-create");
        return { grantId: "passkey_grant" };
      },
      async verify() {
        return true;
      },
      async consume() {
        return true;
      },
    },
    assurance: {
      async recordPrimaryAuthentication() {
        events.push("primary-assurance");
      },
      async recordMfaAuthentication() {
        events.push("mfa-assurance");
      },
      async rotateSessionAfterSensitiveChange() {
        events.push("session-rotation");
      },
    },
    async enqueueEmailIntent() {
      return { deduplicated: false, outboxJobId: "outbox_1" };
    },
    async createSecurityEventReference() {
      return "security_event_1";
    },
    async createEmailIntent() {
      throw new Error("Email intent creation is not used by the application service harness");
    },
  } as unknown as AuthSecurityTransaction;

  const defaultIdentity: AuthIdentityGateway = {
    async registerWithPassword(input) {
      return gatewaySuccess({ userId: "user_1", email: input.email }, [
        "__Host-ipxease.session=registered; Path=/; Secure; HttpOnly; SameSite=Lax",
      ]);
    },
    async signInWithPassword() {
      return gatewaySuccess(
        {
          userId: "user_1",
          sessionId: "session_1",
          secondFactorRequired: false as const,
        },
        ["__Host-ipxease.session=signed-in; Path=/; Secure; HttpOnly; SameSite=Lax"],
      );
    },
    async requestVerificationEmail() {
      return gatewaySuccess({ accepted: true as const });
    },
    async requestPasswordReset() {
      return gatewaySuccess({ accepted: true as const });
    },
    async verifyEmailToken() {
      return gatewaySuccess({ verified: true as const });
    },
    async resetPassword() {
      return gatewaySuccess({ completed: true as const }, [
        "__Host-ipxease.session=reset; Path=/; Secure; HttpOnly; SameSite=Lax",
      ]);
    },
    async changePassword() {
      return gatewaySuccess({ changed: true as const }, [
        "__Host-ipxease.session=changed; Path=/; Secure; HttpOnly; SameSite=Lax",
      ]);
    },
    async requestEmailChange() {
      return gatewaySuccess({ maskedNewEmail: "n•••@example.com" });
    },
    async signOut() {
      return gatewaySuccess({ signedOut: true as const }, [
        "__Host-ipxease.session=; Path=/; Max-Age=0; Secure; HttpOnly; SameSite=Lax",
      ]);
    },
    async verifyTotp() {
      return gatewaySuccess(
        {
          userId: "user_1",
          sessionId: "session_mfa",
          acceptedTimeStep: 1_788_764_399,
        },
        ["__Host-ipxease.session=mfa; Path=/; Secure; HttpOnly; SameSite=Lax"],
      );
    },
    async verifyRecoveryCode() {
      return gatewaySuccess({ userId: "user_1", sessionId: "session_recovery" }, [
        "__Host-ipxease.session=recovery; Path=/; Secure; HttpOnly; SameSite=Lax",
      ]);
    },
    async beginTotpEnrollment() {
      return gatewaySuccess({
        provisioningUri:
          "otpauth://totp/IPXEase:person%40example.com?secret=ABCDEFGHIJKLMNOP&issuer=IPXEase",
        recoveryCodes: COVERAGE_CODES,
      });
    },
    async disableTotp() {
      return gatewaySuccess({ disabled: true as const });
    },
    async regenerateRecoveryCodes() {
      return gatewaySuccess({ recoveryCodes: COVERAGE_CODES });
    },
    async listSessions() {
      return gatewaySuccess(Object.freeze([session]));
    },
    async revokeSession() {
      return gatewaySuccess({ revoked: true });
    },
    async revokeOtherSessions() {
      return gatewaySuccess({ revokedCount: 2 });
    },
    async listPasskeys() {
      return gatewaySuccess(Object.freeze([passkey]));
    },
    async renamePasskey(input) {
      return gatewaySuccess(Object.freeze({ ...passkey, id: input.passkeyId, name: input.name }));
    },
    async deletePasskey() {
      return gatewaySuccess({ deleted: true });
    },
    async readProfile() {
      return gatewaySuccess(profile);
    },
    async updateProfile(input) {
      return gatewaySuccess(
        Object.freeze({
          ...profile,
          displayName: input.displayName,
          locale: input.locale,
          productUpdatesEnabled: input.productUpdatesEnabled,
        }),
      );
    },
    async readSecuritySummary() {
      return gatewaySuccess(securitySummary);
    },
  };
  const identity = Object.freeze({ ...defaultIdentity, ...options.identity });

  const rateLimits: AtomicRateLimitStore = {
    async consume(requests) {
      events.push("rate-limit");
      if (options.rateLimitFailure) throw new Error("synthetic limiter failure");
      return requests.map((request) => ({
        key: request.key,
        allowed: options.rateLimitAllowed ?? true,
        remaining: options.rateLimitAllowed === false ? 0 : request.max - 1,
        retryAfterSeconds: options.rateLimitAllowed === false ? 30 : null,
      }));
    },
  };

  const dependencies = {
    rateLimits,
    audit: {
      async emit() {
        events.push("audit");
        if (options.auditFailure) throw new Error("synthetic audit failure");
      },
    },
    ids: {
      async create() {
        return "audit_event_1";
      },
    },
    transport: {
      async read(request?: Request) {
        events.push("transport");
        if (options.transportFailure) throw new Error("synthetic transport failure");
        const headers = new Headers(request?.headers);
        headers.set("origin", "https://auth.test.invalid");
        headers.set("sec-fetch-site", "same-origin");
        if (options.prefetch) headers.set("next-router-prefetch", "1");
        return {
          requestId: COVERAGE_REQUEST_ID,
          method: request?.method ?? "POST",
          headers,
          csrf: { mechanism: "next_server_action" as const, verified: true },
          now: COVERAGE_NOW,
          networkSubject: COVERAGE_NETWORK,
          trustedNetworkAddress: (options.trustedNetworkAddress === undefined
            ? "203.0.113.10"
            : options.trustedNetworkAddress) as never,
          credentialSubject,
        };
      },
    },
    subjects: {
      async forAccount() {
        return "h1_account_abcdefghijklmnopqrstuvwxyz" as never;
      },
      async forPrincipal() {
        return "h1_principal_abcdefghijklmnopqrstuvwxyz" as never;
      },
      async forResource() {
        return COVERAGE_RESOURCE;
      },
    },
    enumerationTiming: {
      start() {
        events.push("timing-start");
        if (options.timingStartFailure) throw new Error("synthetic timing start failure");
        return 1;
      },
      async complete() {
        events.push("timing-complete");
        if (options.timingCompleteFailure) throw new Error("synthetic timing completion failure");
      },
    },
    principals: {
      async resolve() {
        events.push("principal");
        return principalResolution;
      },
    },
    identity,
    cookies: {
      async writeReviewed(values: readonly string[]) {
        events.push("write-cookies");
        reviewedCookies.push([...values]);
        if (values.some((value) => value.startsWith("__Host-ipxease.two_factor="))) {
          credentialSubject = COVERAGE_RESOURCE;
        }
      },
      async setOpaqueCeremonyCookie(input: { name: string; value: string }) {
        ceremonyCookies.set(input.name, input.value);
      },
      async readOpaqueCeremonyCookie(name: string) {
        return ceremonyCookies.get(name) ?? null;
      },
      async clearCeremonyCookie(name: string) {
        ceremonyCookies.delete(name);
      },
    },
    csrf: {
      async issue() {
        return {
          token: "csrf_token",
          expiresAt: new Date(COVERAGE_NOW.getTime() + 60_000),
          setCookie: "__Host-ipxease.csrf=value; Path=/; Secure; HttpOnly; SameSite=Strict",
        };
      },
      async verify() {
        return {
          mechanism: "signed_double_submit" as const,
          verified: options.csrfVerified ?? true,
        };
      },
    },
    recoveryRevealOperations: {
      async create(input: { expiresAt: Date }) {
        events.push("recovery-reveal-create");
        return {
          state: "created" as const,
          operationReference: "r".repeat(43),
          expiresAt: input.expiresAt,
        };
      },
      async claimAndComplete() {
        events.push("recovery-reveal-complete");
        return { state: "revealed" as const, recoveryCodes: COVERAGE_CODES };
      },
      async getStatus() {
        events.push("recovery-reveal-status");
        return {
          status: "not_started" as const,
          purpose: "rotation" as const,
          expiresAt: new Date(COVERAGE_NOW.getTime() + 60_000).toISOString(),
          version: 0n,
        };
      },
    },
    security: {
      async transaction<Value>(work: (value: AuthSecurityTransaction) => Promise<Value>) {
        events.push("transaction");
        if (options.transactionFailure) throw new Error("synthetic transaction failure");
        return work(transaction);
      },
      ceremonies: {
        async readEmailVerification() {
          return {
            state: "verified" as const,
            maskedEmail: "p•••@example.com",
          };
        },
        async readPasswordReset() {
          return { state: "ready" as const };
        },
        async readSecondFactor() {
          return {
            state: "required" as const,
            methods: ["totp", "recovery_code"] as const,
            expiresAt: new Date(COVERAGE_NOW.getTime() + 60_000).toISOString(),
          };
        },
      },
      freshAuthProofs: {
        async resolve() {
          return {
            verificationId: "verification_123",
            verifiedAt: COVERAGE_NOW.toISOString(),
            validUntil: new Date(COVERAGE_NOW.getTime() + 15 * 60 * 1_000).toISOString(),
            assurance: "aal2" as const,
            methods: ["password", "totp"] as const,
          };
        },
      },
    },
    database: {},
    betterAuthRateLimit: {},
  } as unknown as AuthRuntimeDependencies;

  const application = createAuthApplication(dependencies, {
    deployment: "test",
    baseURL: "https://auth.test.invalid",
    origin: "https://auth.test.invalid",
    rpID: "auth.test.invalid",
    trustedOrigins: ["https://auth.test.invalid"],
    secret: "s".repeat(64),
  });

  return {
    application,
    dependencies,
    transaction,
    events,
    ceremonyCookies,
    reviewedCookies,
    setPrincipalResolution(value: PrincipalResolution) {
      principalResolution = value;
    },
  };
}
