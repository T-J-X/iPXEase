// cspell:words Enrollment Enrollments
import {
  createAuditContext,
  type AuditOutcome,
  type AuditReason,
  type SecurityAuditEvent,
} from "@/lib/security/audit";
import { evaluateSensitiveRequest } from "@/lib/security/cache-policy";
import { createAuthorizationPrincipal } from "@/lib/security/authorize";
import {
  ELEVATED_RISK_FRESH_AUTH_WINDOW_SECONDS,
  evaluateStepUp,
  getStepUpRequirement,
  type SensitiveOperation,
} from "@/lib/security/fresh-auth";
import { sanitizeAuthReturnPath, verifyBrowserMutation } from "@/lib/security/origin";
import {
  consumeRateLimit,
  type RateLimitOperation,
  type RateLimitSubjects,
} from "@/lib/security/rate-limit";
import {
  mapSecurityFailure,
  problemActionResult,
  successActionResult,
  validationActionResult,
  type SafeFieldErrorCode,
  type SecurityActionResult,
  type SecurityFailure,
} from "@/lib/security/safe-problem";
import { createRequestId } from "@/lib/observability/request-id";
import type {
  AuthAssurance,
  AuthenticatedPrincipal,
  FreshAuthContext,
  StepUpReason,
} from "@/contracts/auth";

import type {
  BeginTotpEnrollmentResult,
  ChangePasswordResult,
  ConfirmRecoveryCodesSavedResult,
  ConfirmTotpEnrollmentResult,
  DeletePasskeyResult,
  DisableTotpResult,
  EmailChangeResult,
  EmailVerificationStateResult,
  GenericEmailRequestResult,
  OAuthConsentActionResult,
  OAuthConsentRequestResult,
  OAuthResult,
  PasskeyListResult,
  PasskeySetupStateResult,
  PasswordResetResult,
  PasswordResetStateResult,
  PasswordSignInResult,
  ProfileResult,
  RecoveryCodeVerificationResult,
  PrepareRecoveryCodeRegenerationResult,
  RegistrationResult,
  RenamePasskeyResult,
  RevokeOtherSessionsResult,
  RevokeSessionResult,
  SecondFactorChallengeResult,
  SecondFactorVerificationResult,
  SecuritySummaryResult,
  SessionsResult,
  SignOutResult,
  TotpEnrollmentStateResult,
  UpdateProfileResult,
} from "../public/contracts";
import type {
  CurrentAuthPrincipalResult,
  CurrentAuthenticatedPrincipalResult,
  CurrentOrganisationFreshAuthResult,
  CurrentTrustedRequestNetworkResult,
  OrganisationActorContext,
  OrganisationFreshAuthOperation,
} from "../public/models";
import type {
  BrowserMutationCsrfTokenResult,
  BrowserMutationCsrfVerification,
} from "../public/browser-mutation-csrf";
import {
  RECOVERY_CODES_OPERATION_HEADER_NAME,
  RECOVERY_CODES_REVEAL_ENDPOINT,
  RECOVERY_CODES_REVEAL_METHOD,
  RECOVERY_CODES_REVEAL_STATUS_ENDPOINT,
  RECOVERY_CODES_REVEAL_STATUS_METHOD,
  RECOVERY_CODES_PURPOSE_HEADER_NAME,
  type RecoveryCodesRevealHttpResult,
  type RecoveryCodesRevealPurpose,
  type RecoveryCodesRevealStatusDto,
  type RecoveryCodesRevealStatusHttpResult,
} from "../public/recovery-code-reveal-contract";
import type { AuthProblemResult } from "../public/action-result";
import {
  EMAIL_VERIFICATION_DESTINATION,
  PASSWORD_RESET_DESTINATION,
  type AuthActionLinkOutcome,
} from "../public/action-link-contract";
import type { AuthApplication } from "./application";
import {
  AUTH_COOKIE_PREFIX,
  PASSKEY_ENROLMENT_GRANT_SECONDS,
  PASSWORD_RESET_SECONDS,
  SECOND_FACTOR_CEREMONY_SECONDS,
  TOTP_ENROLMENT_SECONDS,
  type AuthEnvironment,
} from "./config";
import { readReviewedAuthCookieValue } from "./cookie-policy";
import type {
  AuthCsrfPurpose,
  AuthEnumerationOperation,
  AuthGatewayFailure,
  AuthRuntimeDependencies,
  AuthRuntimePrincipal,
  AuthSecurityTransaction,
  AuthTransportContext,
} from "./ports";
import { AUTH_CSRF_FIELD_NAME, AUTH_CSRF_HEADER_NAME } from "./csrf";
import {
  isSafeRecoveryCodeSet,
  isOpaqueActionReference,
  isOpaqueRecoveryOperationReference,
  manualKeyFromProvisioningUri,
  normalizeEmail,
  validateEmailForm,
  validateNewPassword,
  validateOpaqueFormId,
  validatePasskeyName,
  validatePasswordChange,
  validatePasswordSignIn,
  validateProfileForm,
  validateRecoveryCodeForm,
  validateRegistration,
  validateTotpForm,
  type FieldErrors,
} from "./validation";

type TransportGuard =
  | Readonly<{ allowed: true; transport: AuthTransportContext }>
  | Readonly<{ allowed: false; result: AuthProblemResult }>;

type PrincipalGuard =
  | Readonly<{ allowed: true; principal: AuthRuntimePrincipal }>
  | Readonly<{ allowed: false; result: AuthProblemResult }>;

type TransactionPrincipalResolution =
  | Readonly<{
      state: "authenticated";
      principal: AuthenticatedPrincipal;
      runtimePrincipal: AuthRuntimePrincipal;
    }>
  | Readonly<{
      state: "anonymous" | "expired" | "verification_required" | "degraded";
      requestId: string;
    }>;

const AUTH_METHOD_SET = new Set(["password", "totp", "passkey", "recovery_code"] as const);
const AUTH_ASSURANCE_LEVEL_SET = new Set(["aal1", "aal2", "phishing_resistant"] as const);
const VERIFICATION_ID_PATTERN = /^[A-Za-z0-9][A-Za-z0-9._:-]{7,199}$/u;
const OPAQUE_ID_PATTERN = /^[A-Za-z0-9][A-Za-z0-9._:-]{0,199}$/u;
const REQUEST_ID_PATTERN =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[47][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/iu;
const TWO_FACTOR_CHALLENGE_COOKIE_NAME = `${AUTH_COOKIE_PREFIX}.two_factor`;

function parseIsoDateTime(value: unknown): number | null {
  if (typeof value !== "string") return null;
  const timestamp = Date.parse(value);
  return Number.isFinite(timestamp) && new Date(timestamp).toISOString() === value
    ? timestamp
    : null;
}

function copyCanonicalAssurance(value: AuthAssurance): AuthAssurance | null {
  const authenticatedAt = parseIsoDateTime(value.authenticatedAt);
  const freshUntil = parseIsoDateTime(value.freshUntil);
  const lastStepUpAt =
    value.lastStepUpAt === undefined ? undefined : parseIsoDateTime(value.lastStepUpAt);
  if (
    !AUTH_ASSURANCE_LEVEL_SET.has(value.level) ||
    value.methods.length === 0 ||
    value.methods.some((method) => !AUTH_METHOD_SET.has(method)) ||
    authenticatedAt === null ||
    freshUntil === null ||
    freshUntil < authenticatedAt ||
    lastStepUpAt === null ||
    (lastStepUpAt !== undefined && (lastStepUpAt < authenticatedAt || freshUntil < lastStepUpAt))
  ) {
    return null;
  }
  return Object.freeze({
    level: value.level,
    methods: Object.freeze([...value.methods]),
    authenticatedAt: value.authenticatedAt,
    ...(value.lastStepUpAt === undefined ? {} : { lastStepUpAt: value.lastStepUpAt }),
    freshUntil: value.freshUntil,
  });
}

function toAuthenticatedPrincipal(
  transport: AuthTransportContext,
  principal: AuthRuntimePrincipal,
): AuthenticatedPrincipal | null {
  if (
    (principal.activeOrganisationId === null) !== (principal.role === null) ||
    !REQUEST_ID_PATTERN.test(transport.requestId) ||
    !OPAQUE_ID_PATTERN.test(principal.userId) ||
    !OPAQUE_ID_PATTERN.test(principal.sessionId) ||
    (principal.activeOrganisationId !== null &&
      !OPAQUE_ID_PATTERN.test(principal.activeOrganisationId))
  ) {
    return null;
  }
  const assurance = copyCanonicalAssurance(principal.canonicalAssurance);
  if (assurance === null) return null;
  const activeOrganisation =
    principal.activeOrganisationId === null || principal.role === null
      ? {}
      : {
          activeOrganisation: Object.freeze({
            // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- validated as the canonical bounded Better Auth opaque identifier above
            id: principal.activeOrganisationId as NonNullable<
              AuthenticatedPrincipal["activeOrganisation"]
            >["id"],
            role: principal.role,
          }),
        };
  return Object.freeze({
    kind: "authenticated",
    // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- validated as a UUID v4/v7 request ID above and produced by W20
    requestId: transport.requestId as AuthenticatedPrincipal["requestId"],
    // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- validated as a bounded Better Auth opaque user identifier above
    userId: principal.userId as AuthenticatedPrincipal["userId"],
    // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- validated as a bounded Better Auth opaque session identifier above
    sessionId: principal.sessionId as AuthenticatedPrincipal["sessionId"],
    emailVerified: true,
    ...activeOrganisation,
    assurance,
  });
}

function organisationFreshAuthReason(operation: OrganisationFreshAuthOperation): StepUpReason {
  return operation === "organisation.transfer_ownership"
    ? "organisation_ownership_transfer"
    : "organisation_administration";
}

function isOrganisationFreshAuthOperation(value: unknown): value is OrganisationFreshAuthOperation {
  return value === "organisation.transfer_ownership" || value === "organisation.delete";
}

function copyEffectiveFreshAuth(
  value: FreshAuthContext,
  operation: OrganisationFreshAuthOperation,
  principal: AuthRuntimePrincipal,
  now: Date,
): FreshAuthContext | null {
  const verifiedAt = parseIsoDateTime(value.verifiedAt);
  const validUntil = parseIsoDateTime(value.validUntil);
  const latestMfaAt = principal.assurance.mfaAuthenticatedAt;
  const configuredWindow = getStepUpRequirement(operation).freshWithinSeconds;
  const effectiveWindow =
    principal.assurance.risk === "elevated"
      ? Math.min(configuredWindow, ELEVATED_RISK_FRESH_AUTH_WINDOW_SECONDS)
      : configuredWindow;
  if (
    !VERIFICATION_ID_PATTERN.test(value.verificationId) ||
    !AUTH_ASSURANCE_LEVEL_SET.has(value.assurance) ||
    value.assurance === "aal1" ||
    value.methods.length === 0 ||
    value.methods.some((method) => !AUTH_METHOD_SET.has(method)) ||
    !value.methods.some((method) => method === "totp" || method === "recovery_code") ||
    verifiedAt === null ||
    validUntil === null ||
    latestMfaAt === undefined ||
    verifiedAt < latestMfaAt ||
    verifiedAt > now.getTime() ||
    validUntil <= now.getTime() ||
    verifiedAt + effectiveWindow * 1_000 <= now.getTime()
  ) {
    return null;
  }
  const effectiveValidUntil = Math.min(validUntil, verifiedAt + effectiveWindow * 1_000);
  if (effectiveValidUntil <= now.getTime()) return null;
  return Object.freeze({
    verificationId: value.verificationId,
    verifiedAt: value.verifiedAt,
    // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- Date.toISOString creates the exact canonical ISO representation required by W05
    validUntil: new Date(effectiveValidUntil).toISOString() as FreshAuthContext["validUntil"],
    assurance: value.assurance,
    methods: Object.freeze([...value.methods]),
  });
}

function asResult<Data, Field extends string = string>(
  result: AuthProblemResult,
): SecurityActionResult<Data, Field> {
  return result;
}

function failureResult(
  failure: SecurityFailure,
  requestId: string,
  retryAfterSeconds?: number,
): AuthProblemResult {
  const problem = mapSecurityFailure(
    failure,
    requestId,
    retryAfterSeconds === undefined ? {} : { retryAfterSeconds },
  );
  const result = problemActionResult(problem);
  if (result.state === "success") throw new Error("Problem mapping returned success");
  return result;
}

function fieldFailure<Data, Field extends string>(
  requestId: string,
  fieldErrors: FieldErrors<Field>,
): SecurityActionResult<Data, Field> {
  const result = validationActionResult(
    mapSecurityFailure("validation_failed", requestId),
    fieldErrors,
  );
  if (result.state !== "validation_error") {
    throw new Error("Validation mapping returned a non-validation state");
  }
  return result;
}

function success<Data, Field extends string = string>(
  requestId: string,
  data: Data,
): SecurityActionResult<Data, Field> {
  const result = successActionResult(data, requestId);
  if (result.state !== "success") throw new Error("Success mapping returned a problem state");
  return result;
}

function browserRecoveryRevealStatus(
  operation: Awaited<ReturnType<AuthRuntimeDependencies["recoveryRevealOperations"]["getStatus"]>>,
): RecoveryCodesRevealStatusDto {
  return Object.freeze({
    status: operation.status,
    ...(operation.purpose === undefined ? {} : { purpose: operation.purpose }),
    ...(operation.expiresAt === undefined ? {} : { expiresAt: operation.expiresAt }),
  });
}

function recoveryRevealHandoff(
  purpose: RecoveryCodesRevealPurpose,
  operationReference: string,
  expiresAt: Date,
) {
  return Object.freeze({
    state: "ready" as const,
    endpoint: RECOVERY_CODES_REVEAL_ENDPOINT,
    method: RECOVERY_CODES_REVEAL_METHOD,
    statusEndpoint: RECOVERY_CODES_REVEAL_STATUS_ENDPOINT,
    statusMethod: RECOVERY_CODES_REVEAL_STATUS_METHOD,
    purposeHeaderName: RECOVERY_CODES_PURPOSE_HEADER_NAME,
    operationHeaderName: RECOVERY_CODES_OPERATION_HEADER_NAME,
    purpose,
    operationReference,
    expiresAt: expiresAt.toISOString(),
  });
}

function boundedFormValue(formData: FormData, name: string, maximum: number): string {
  const value = formData.get(name);
  return typeof value === "string" ? value.slice(0, maximum) : "<invalid>";
}

function gatewayFailure(
  failure: AuthGatewayFailure,
  fallback: SecurityFailure = "internal",
): SecurityFailure {
  switch (failure) {
    case "invalid_credentials":
      return "unauthenticated";
    case "invalid_or_expired":
      return "session_expired";
    case "verification_required":
      return "unauthenticated";
    case "second_factor_required":
      return "mfa_required";
    case "password_rejected":
      return "validation_failed";
    case "already_exists":
      return "conflict";
    case "not_found_or_forbidden":
      return "object_not_found_or_forbidden";
    case "conflict":
      return "conflict";
    case "rate_limited":
      return "rate_limited";
    case "dependency_unavailable":
      return "dependency_unavailable";
    case "internal":
      return fallback;
    default:
      return fallback;
  }
}

function auditEventForRateOperation(operation: RateLimitOperation): SecurityAuditEvent | null {
  switch (operation) {
    case "auth.register":
      return "auth.register";
    case "auth.login":
      return "auth.login";
    case "auth.passkey.authenticate":
      return "auth.passkey_authenticate";
    case "auth.passkey.enrol":
      return "auth.passkey_enrol";
    case "auth.session.revoke":
      return "auth.session_revoke";
    case "auth.profile.update":
      return "auth.profile_update";
    case "auth.password_change":
      return "auth.password_change";
    case "auth.email_change":
      return "auth.email_change";
    case "auth.verification.request":
      return "auth.verification_request";
    case "auth.verification.consume":
      return "auth.verification_complete";
    case "auth.password_reset.request":
      return "auth.password_reset_request";
    case "auth.password_reset.consume":
      return "auth.password_reset_complete";
    case "auth.mfa.verify":
      return "auth.mfa_verify";
    case "auth.mfa.recovery":
      return "auth.recovery_code_use";
    default:
      return null;
  }
}

class AuthApplicationService implements AuthApplication {
  readonly #dependencies: AuthRuntimeDependencies;
  readonly #environment: AuthEnvironment;

  constructor(dependencies: AuthRuntimeDependencies, environment: AuthEnvironment) {
    this.#dependencies = dependencies;
    this.#environment = environment;
  }

  async #enumerationGuard<Value>(
    operation: AuthEnumerationOperation,
    work: () => Promise<Value>,
  ): Promise<Readonly<{ ok: true; value: Value }> | Readonly<{ ok: false }>> {
    let startedAt: number;
    try {
      startedAt = this.#dependencies.enumerationTiming.start();
    } catch {
      return Object.freeze({ ok: false });
    }
    let value: Value;
    try {
      value = await work();
    } catch {
      try {
        await this.#dependencies.enumerationTiming.complete({
          operation,
          startedAt,
        });
      } catch {
        // The closed failure below deliberately hides timing-policy internals.
      }
      return Object.freeze({ ok: false });
    }
    try {
      await this.#dependencies.enumerationTiming.complete({
        operation,
        startedAt,
      });
      return Object.freeze({ ok: true, value });
    } catch {
      return Object.freeze({ ok: false });
    }
  }

  async #mutationTransport(
    operation: RateLimitOperation,
    subjects: (transport: AuthTransportContext) => Promise<RateLimitSubjects> | RateLimitSubjects,
  ): Promise<TransportGuard> {
    let transport: AuthTransportContext;
    try {
      transport = await this.#dependencies.transport.read();
    } catch {
      const requestId = createRequestId();
      return Object.freeze({
        allowed: false,
        result: failureResult("dependency_unavailable", requestId),
      });
    }

    const origin = verifyBrowserMutation({
      method: transport.method,
      headers: transport.headers,
      trustedOrigins: this.#environment.trustedOrigins,
      csrf: transport.csrf,
    });
    if (!origin.allowed) {
      const event = auditEventForRateOperation(operation);
      if (event !== null) {
        await this.#audit(
          transport,
          event,
          "denied",
          origin.reason === "csrf_unverified" ? "csrf_denied" : "origin_denied",
        );
      }
      return Object.freeze({
        allowed: false,
        result: failureResult("forbidden", transport.requestId),
      });
    }

    try {
      const decision = await consumeRateLimit(
        this.#dependencies.rateLimits,
        operation,
        await subjects(transport),
      );
      if (!decision.allowed) {
        const event = auditEventForRateOperation(operation);
        if (event !== null) {
          await this.#audit(transport, event, "denied", "rate_limited");
        }
        return Object.freeze({
          allowed: false,
          result: failureResult("rate_limited", transport.requestId, decision.retryAfterSeconds),
        });
      }
    } catch {
      return Object.freeze({
        allowed: false,
        result: failureResult("dependency_unavailable", transport.requestId),
      });
    }

    return Object.freeze({ allowed: true, transport });
  }

  async #routeMutationTransport(
    request: Request,
    purpose: AuthCsrfPurpose,
    operation: RateLimitOperation,
    subjects: (transport: AuthTransportContext) => Promise<RateLimitSubjects> | RateLimitSubjects,
  ): Promise<TransportGuard> {
    let transport: AuthTransportContext | undefined;
    try {
      transport = await this.#dependencies.transport.read(request);
      const csrf = await this.#dependencies.csrf.verify({
        purpose,
        credentialSubject: transport.credentialSubject,
        request,
        now: transport.now,
      });
      const origin = verifyBrowserMutation({
        method: transport.method,
        headers: transport.headers,
        trustedOrigins: this.#environment.trustedOrigins,
        csrf,
      });
      if (!origin.allowed) {
        const event = auditEventForRateOperation(operation);
        if (event !== null) {
          await this.#audit(
            transport,
            event,
            "denied",
            origin.reason === "csrf_unverified" ? "csrf_denied" : "origin_denied",
          );
        }
        return Object.freeze({
          allowed: false,
          result: failureResult("forbidden", transport.requestId),
        });
      }
      const decision = await consumeRateLimit(
        this.#dependencies.rateLimits,
        operation,
        await subjects(transport),
      );
      if (!decision.allowed) {
        const event = auditEventForRateOperation(operation);
        if (event !== null) {
          await this.#audit(transport, event, "denied", "rate_limited");
        }
        return Object.freeze({
          allowed: false,
          result: failureResult("rate_limited", transport.requestId, decision.retryAfterSeconds),
        });
      }
      return Object.freeze({ allowed: true, transport });
    } catch {
      return Object.freeze({
        allowed: false,
        result: failureResult("dependency_unavailable", transport?.requestId ?? createRequestId()),
      });
    }
  }

  async #readTransport(): Promise<TransportGuard> {
    try {
      const transport = await this.#dependencies.transport.read();
      if (!evaluateSensitiveRequest(transport.headers).allowed) {
        return Object.freeze({
          allowed: false,
          result: failureResult("forbidden", transport.requestId),
        });
      }
      return Object.freeze({
        allowed: true,
        transport,
      });
    } catch {
      return Object.freeze({
        allowed: false,
        result: failureResult("dependency_unavailable", createRequestId()),
      });
    }
  }

  async #actionLinkTransport(
    request: Request,
    operation: "auth.verification.consume" | "auth.password_reset.consume",
    referenceId: string,
  ): Promise<TransportGuard> {
    let transport: AuthTransportContext | undefined;
    try {
      transport = await this.#dependencies.transport.read(request);
      const account = await this.#dependencies.subjects.forResource(referenceId);
      const decision = await consumeRateLimit(this.#dependencies.rateLimits, operation, {
        network: transport.networkSubject,
        account,
      });
      if (decision.allowed) return Object.freeze({ allowed: true, transport });
      const event = auditEventForRateOperation(operation);
      if (event !== null) await this.#audit(transport, event, "denied", "rate_limited");
      return Object.freeze({
        allowed: false,
        result: failureResult("rate_limited", transport.requestId, decision.retryAfterSeconds),
      });
    } catch {
      return Object.freeze({
        allowed: false,
        result: failureResult("dependency_unavailable", transport?.requestId ?? createRequestId()),
      });
    }
  }

  async #principal(transport: AuthTransportContext): Promise<PrincipalGuard> {
    try {
      const resolution = await this.#dependencies.principals.resolve(transport.headers);
      if (resolution.state === "expired") {
        return Object.freeze({
          allowed: false,
          result: failureResult("session_expired", transport.requestId),
        });
      }
      if (resolution.state === "anonymous" || !resolution.principal.emailVerified) {
        return Object.freeze({
          allowed: false,
          result: failureResult("unauthenticated", transport.requestId),
        });
      }
      if (
        (resolution.principal.activeOrganisationId === null) !==
        (resolution.principal.role === null)
      ) {
        return Object.freeze({
          allowed: false,
          result: failureResult("dependency_unavailable", transport.requestId),
        });
      }
      return Object.freeze({ allowed: true, principal: resolution.principal });
    } catch {
      return Object.freeze({
        allowed: false,
        result: failureResult("dependency_unavailable", transport.requestId),
      });
    }
  }

  async #transactionPrincipal(
    transport: AuthTransportContext,
  ): Promise<TransactionPrincipalResolution> {
    try {
      const resolution = await this.#dependencies.principals.resolve(transport.headers);
      if (resolution.state === "anonymous") {
        return Object.freeze({
          state: "anonymous",
          requestId: transport.requestId,
        });
      }
      if (resolution.state === "expired") {
        return Object.freeze({
          state: "expired",
          requestId: transport.requestId,
        });
      }
      if (!resolution.principal.emailVerified) {
        return Object.freeze({
          state: "verification_required",
          requestId: transport.requestId,
        });
      }
      const principal = toAuthenticatedPrincipal(transport, resolution.principal);
      if (principal === null) {
        return Object.freeze({
          state: "degraded",
          requestId: transport.requestId,
        });
      }
      return Object.freeze({
        state: "authenticated",
        principal,
        runtimePrincipal: resolution.principal,
      });
    } catch {
      return Object.freeze({
        state: "degraded",
        requestId: transport.requestId,
      });
    }
  }

  #stepUp(
    principal: AuthRuntimePrincipal,
    operation: SensitiveOperation,
    requestId: string,
    now: Date,
  ): AuthProblemResult | null {
    const decision = evaluateStepUp(operation, principal.assurance, now.getTime());
    if (decision.allowed) return null;
    return failureResult(
      decision.requirement === "mfa" ? "mfa_required" : "fresh_auth_required",
      requestId,
    );
  }

  async #audit(
    transport: AuthTransportContext,
    event: SecurityAuditEvent,
    outcome: AuditOutcome,
    reason: AuditReason,
    principal?: Pick<AuthRuntimePrincipal, "userId" | "activeOrganisationId">,
    authenticationMethod?: "password" | "passkey" | "session",
  ): Promise<boolean> {
    try {
      await this.#dependencies.audit.emit(
        createAuditContext({
          eventId: await this.#dependencies.ids.create("audit_event"),
          requestId: transport.requestId,
          event,
          outcome,
          reason,
          ...(principal === undefined ? {} : { actorId: principal.userId }),
          ...(principal?.activeOrganisationId === null ||
          principal?.activeOrganisationId === undefined
            ? {}
            : { organisationId: principal.activeOrganisationId }),
          targetType: "account",
          networkKey: transport.networkSubject,
          ...(authenticationMethod === undefined ? {} : { authenticationMethod }),
          occurredAt: transport.now,
        }),
      );
      return true;
    } catch {
      return false;
    }
  }

  async #revokeUncommittedSession(
    transport: AuthTransportContext,
    sessionId: string,
  ): Promise<boolean> {
    try {
      const result = await this.#dependencies.identity.revokeSession({
        sessionId,
        headers: transport.headers,
      });
      return result.ok && result.value.revoked;
    } catch {
      return false;
    }
  }

  async resolveCurrentPrincipal(): Promise<CurrentAuthPrincipalResult> {
    const transport = await this.#readTransport();
    if (!transport.allowed) {
      return Object.freeze({
        state: "degraded",
        requestId: transport.result.requestId,
      });
    }
    try {
      const resolution = await this.#dependencies.principals.resolve(transport.transport.headers);
      if (resolution.state === "anonymous") return Object.freeze({ state: "anonymous" });
      if (resolution.state === "expired") return Object.freeze({ state: "expired" });
      if (!resolution.principal.emailVerified)
        return Object.freeze({ state: "verification_required" });
      if (
        (resolution.principal.activeOrganisationId === null) !==
        (resolution.principal.role === null)
      ) {
        return Object.freeze({
          state: "degraded",
          requestId: transport.transport.requestId,
        });
      }
      const activeOrganisation =
        resolution.principal.activeOrganisationId === null || resolution.principal.role === null
          ? {}
          : {
              organisationId: resolution.principal.activeOrganisationId,
              role: resolution.principal.role,
            };
      return Object.freeze({
        state: "authenticated",
        principal: createAuthorizationPrincipal({
          kind: "browser_session",
          subjectId: resolution.principal.userId,
          sessionId: resolution.principal.sessionId,
          ...activeOrganisation,
        }),
        emailVerified: true,
        assurance: Object.freeze({ ...resolution.principal.assurance }),
      });
    } catch {
      return Object.freeze({
        state: "degraded",
        requestId: transport.transport.requestId,
      });
    }
  }

  async resolveCurrentAuthenticatedPrincipal(): Promise<CurrentAuthenticatedPrincipalResult> {
    const transport = await this.#readTransport();
    if (!transport.allowed) {
      return Object.freeze({
        state: "degraded",
        requestId: transport.result.requestId,
      });
    }
    const resolution = await this.#transactionPrincipal(transport.transport);
    if (resolution.state !== "authenticated") return resolution;
    return Object.freeze({
      state: "authenticated",
      principal: resolution.principal,
    });
  }

  async resolveCurrentOrganisationFreshAuth(
    operation: OrganisationFreshAuthOperation,
  ): Promise<CurrentOrganisationFreshAuthResult> {
    const transport = await this.#readTransport();
    if (!transport.allowed) {
      return Object.freeze({
        state: "degraded",
        requestId: transport.result.requestId,
      });
    }
    if (!isOrganisationFreshAuthOperation(operation)) {
      return Object.freeze({
        state: "degraded",
        requestId: transport.transport.requestId,
      });
    }
    const resolution = await this.#transactionPrincipal(transport.transport);
    if (resolution.state !== "authenticated") {
      const state =
        resolution.state === "anonymous"
          ? "authentication_required"
          : resolution.state === "expired"
            ? "session_expired"
            : resolution.state;
      return Object.freeze({ state, requestId: resolution.requestId });
    }
    const decision = evaluateStepUp(
      operation,
      resolution.runtimePrincipal.assurance,
      transport.transport.now.getTime(),
    );
    if (!decision.allowed) {
      return Object.freeze({
        state: decision.requirement === "mfa" ? "mfa_required" : "fresh_auth_required",
        requestId: transport.transport.requestId,
      });
    }
    try {
      const proof = await this.#dependencies.security.freshAuthProofs.resolve({
        userId: resolution.runtimePrincipal.userId,
        sessionId: resolution.runtimePrincipal.sessionId,
        reason: organisationFreshAuthReason(operation),
        now: transport.transport.now,
      });
      if (proof === null) {
        return Object.freeze({
          state: "fresh_auth_required",
          requestId: transport.transport.requestId,
        });
      }
      const freshAuth = copyEffectiveFreshAuth(
        proof,
        operation,
        resolution.runtimePrincipal,
        transport.transport.now,
      );
      if (freshAuth === null) {
        return Object.freeze({
          state: "fresh_auth_required",
          requestId: transport.transport.requestId,
        });
      }
      return Object.freeze({
        state: "verified",
        principal: resolution.principal,
        freshAuth,
      });
    } catch {
      return Object.freeze({
        state: "degraded",
        requestId: transport.transport.requestId,
      });
    }
  }

  async resolveCurrentTrustedRequestNetwork(): Promise<CurrentTrustedRequestNetworkResult> {
    const transport = await this.#readTransport();
    if (!transport.allowed) {
      return Object.freeze({
        state: "degraded",
        requestId: transport.result.requestId,
      });
    }
    const networkAddress = transport.transport.trustedNetworkAddress;
    if (
      networkAddress === null ||
      networkAddress.length === 0 ||
      networkAddress.length > 255 ||
      networkAddress !== networkAddress.trim() ||
      // oxlint-disable-next-line eslint/no-control-regex -- trusted platform output still fails closed on C0 controls and DEL
      /[\u0000-\u001f\u007f]/u.test(networkAddress)
    ) {
      return Object.freeze({
        state: "degraded",
        requestId: transport.transport.requestId,
      });
    }
    return Object.freeze({
      state: "resolved",
      requestId: transport.transport.requestId,
      networkAddress,
    });
  }

  async resolveOrganisationActorContext(): Promise<OrganisationActorContext | null> {
    const transport = await this.#readTransport();
    if (!transport.allowed) return null;
    const principal = await this.#principal(transport.transport);
    if (!principal.allowed) return null;
    const organisationPair =
      principal.principal.activeOrganisationId === null || principal.principal.role === null
        ? {}
        : {
            organisationId: principal.principal.activeOrganisationId,
            role: principal.principal.role,
          };
    return Object.freeze({
      principal: createAuthorizationPrincipal({
        kind: "browser_session",
        subjectId: principal.principal.userId,
        sessionId: principal.principal.sessionId,
        ...organisationPair,
      }),
      userId: principal.principal.userId,
      email: principal.principal.email,
      sessionId: principal.principal.sessionId,
      activeOrganisationId: principal.principal.activeOrganisationId,
      emailVerified: true,
      mfaEnrolled: principal.principal.assurance.mfaEnrolled,
      assurance: Object.freeze({ ...principal.principal.assurance }),
    });
  }

  async consumeEmailVerificationReference(
    request: Request,
    referenceId: string,
  ): Promise<AuthActionLinkOutcome> {
    const unavailable = Object.freeze({
      state: "unavailable" as const,
      destination: EMAIL_VERIFICATION_DESTINATION,
    });
    if (!isOpaqueActionReference(referenceId)) return unavailable;
    const guard = await this.#actionLinkTransport(
      request,
      "auth.verification.consume",
      referenceId,
    );
    if (!guard.allowed) return unavailable;

    try {
      const expiresAt = new Date(
        guard.transport.now.getTime() + SECOND_FACTOR_CEREMONY_SECONDS * 1_000,
      );
      const verified = await this.#dependencies.security.transaction(async (transaction) => {
        const grant = await transaction.grants.consume({
          purpose: "verify_email",
          referenceId,
          now: guard.transport.now,
        });
        if (grant.state !== "consumed") return null;
        const result = await this.#dependencies.identity.verifyEmailToken({
          token: grant.secret,
          headers: guard.transport.headers,
        });
        if (!result.ok || !result.value.verified) return null;
        const outcome = await transaction.grants.createOutcomeCeremony({
          purpose: "email_verification",
          userId: grant.userId,
          state: "verified",
          expiresAt,
        });
        return Object.freeze({
          outcome,
          setCookies: result.setCookies,
          userId: grant.userId,
        });
      });
      if (verified === null) {
        await this.#dependencies.cookies.clearCeremonyCookie("email_verification");
        return unavailable;
      }
      await this.#dependencies.cookies.writeReviewed(verified.setCookies);
      await this.#dependencies.cookies.setOpaqueCeremonyCookie({
        name: "email_verification",
        value: verified.outcome.ceremonyId,
        expiresAt,
      });
      await this.#audit(guard.transport, "auth.verification_complete", "succeeded", "allowed", {
        userId: verified.userId,
        activeOrganisationId: null,
      });
      return Object.freeze({
        state: "accepted" as const,
        destination: EMAIL_VERIFICATION_DESTINATION,
      });
    } catch {
      return unavailable;
    }
  }

  async exchangePasswordResetReference(
    request: Request,
    referenceId: string,
  ): Promise<AuthActionLinkOutcome> {
    const unavailable = Object.freeze({
      state: "unavailable" as const,
      destination: PASSWORD_RESET_DESTINATION,
    });
    if (!isOpaqueActionReference(referenceId)) return unavailable;
    const guard = await this.#actionLinkTransport(
      request,
      "auth.password_reset.consume",
      referenceId,
    );
    if (!guard.allowed) return unavailable;
    try {
      const ceremonyExpiresAt = new Date(
        guard.transport.now.getTime() + PASSWORD_RESET_SECONDS * 1_000,
      );
      const exchanged = await this.#dependencies.security.transaction((transaction) =>
        transaction.grants.exchangeForBrowserCeremony({
          purpose: "reset_password",
          referenceId,
          now: guard.transport.now,
          ceremonyExpiresAt,
        }),
      );
      if (exchanged.state !== "created") {
        await this.#dependencies.cookies.clearCeremonyCookie("password_reset");
        return unavailable;
      }
      await this.#dependencies.cookies.setOpaqueCeremonyCookie({
        name: "password_reset",
        value: exchanged.ceremonyId,
        expiresAt: exchanged.expiresAt,
      });
      return Object.freeze({
        state: "accepted" as const,
        destination: PASSWORD_RESET_DESTINATION,
      });
    } catch {
      return unavailable;
    }
  }

  async readBrowserMutationCsrfToken(
    purpose: AuthCsrfPurpose,
  ): Promise<BrowserMutationCsrfTokenResult> {
    const transport = await this.#readTransport();
    if (!transport.allowed) return asResult(transport.result);
    const principal = await this.#principal(transport.transport);
    if (!principal.allowed) return asResult(principal.result);
    try {
      const issued = await this.#dependencies.csrf.issue({
        purpose,
        credentialSubject: transport.transport.credentialSubject,
        now: transport.transport.now,
      });
      await this.#dependencies.cookies.writeReviewed([issued.setCookie]);
      return success(
        transport.transport.requestId,
        Object.freeze({
          fieldName: AUTH_CSRF_FIELD_NAME,
          headerName: AUTH_CSRF_HEADER_NAME,
          token: issued.token,
          expiresAt: issued.expiresAt.toISOString(),
        }),
      );
    } catch {
      return failureResult("dependency_unavailable", transport.transport.requestId);
    }
  }

  async verifyBrowserMutationCsrf(
    request: Request,
    purpose: AuthCsrfPurpose,
  ): Promise<BrowserMutationCsrfVerification> {
    let transport: AuthTransportContext;
    try {
      transport = await this.#dependencies.transport.read(request);
      const csrf = await this.#dependencies.csrf.verify({
        purpose,
        credentialSubject: transport.credentialSubject,
        request,
        now: transport.now,
      });
      const decision = verifyBrowserMutation({
        method: transport.method,
        headers: transport.headers,
        trustedOrigins: this.#environment.trustedOrigins,
        csrf,
      });
      if (!decision.allowed) {
        return Object.freeze({
          allowed: false,
          result: failureResult("forbidden", transport.requestId),
        });
      }
      return Object.freeze({ allowed: true, requestId: transport.requestId });
    } catch {
      return Object.freeze({
        allowed: false,
        result: failureResult("dependency_unavailable", createRequestId()),
      });
    }
  }

  async revealRecoveryCodes(request: Request): Promise<RecoveryCodesRevealHttpResult> {
    const purpose = request.headers.get(RECOVERY_CODES_PURPOSE_HEADER_NAME);
    const operationReference = request.headers.get(RECOVERY_CODES_OPERATION_HEADER_NAME);
    if (
      (purpose !== "totp_enrolment" && purpose !== "rotation") ||
      !isOpaqueRecoveryOperationReference(operationReference)
    ) {
      return failureResult("invalid_request", createRequestId());
    }
    const guard = await this.#routeMutationTransport(
      request,
      `recovery_codes_reveal:${purpose}`,
      "auth.mfa.recovery",
      (transport) => ({
        network: transport.networkSubject,
        account: transport.credentialSubject,
      }),
    );
    if (!guard.allowed) return guard.result;
    const principal = await this.#principal(guard.transport);
    if (!principal.allowed) return principal.result;
    const stepUp = this.#stepUp(
      principal.principal,
      "account.generate_recovery_codes",
      guard.transport.requestId,
      guard.transport.now,
    );
    if (stepUp !== null) return stepUp;

    let reveal;
    try {
      reveal = await this.#dependencies.recoveryRevealOperations.claimAndComplete({
        operationReference,
        purpose,
        userId: principal.principal.userId,
        sessionId: principal.principal.sessionId,
        requestId: guard.transport.requestId,
        now: guard.transport.now,
      });
    } catch {
      return failureResult("dependency_unavailable", guard.transport.requestId);
    }
    if (reveal.state === "unavailable") {
      return failureResult("dependency_unavailable", guard.transport.requestId);
    }
    if (reveal.state === "status") {
      return Object.freeze({
        state: "status" as const,
        requestId: guard.transport.requestId,
        operation: browserRecoveryRevealStatus(reveal.operation),
      });
    }
    if (!isSafeRecoveryCodeSet(reveal.recoveryCodes)) {
      return failureResult("dependency_unavailable", guard.transport.requestId);
    }
    return Object.freeze({
      state: "revealed" as const,
      requestId: guard.transport.requestId,
      purpose,
      recoveryCodes: Object.freeze([...reveal.recoveryCodes]),
    });
  }

  async readRecoveryCodesRevealStatus(
    request: Request,
  ): Promise<RecoveryCodesRevealStatusHttpResult> {
    const operationReference = request.headers.get(RECOVERY_CODES_OPERATION_HEADER_NAME);
    if (!isOpaqueRecoveryOperationReference(operationReference)) {
      return failureResult("invalid_request", createRequestId());
    }
    const guard = await this.#routeMutationTransport(
      request,
      "recovery_codes_reveal:status",
      "auth.mfa.recovery",
      (transport) => ({
        network: transport.networkSubject,
        account: transport.credentialSubject,
      }),
    );
    if (!guard.allowed) return guard.result;
    const principal = await this.#principal(guard.transport);
    if (!principal.allowed) return principal.result;
    try {
      const operation = await this.#dependencies.recoveryRevealOperations.getStatus({
        operationReference,
        userId: principal.principal.userId,
        sessionId: principal.principal.sessionId,
        now: guard.transport.now,
      });
      return Object.freeze({
        state: "status" as const,
        requestId: guard.transport.requestId,
        operation: browserRecoveryRevealStatus(operation),
      });
    } catch {
      return failureResult("dependency_unavailable", guard.transport.requestId);
    }
  }

  async registerWithPassword(formData: FormData): Promise<RegistrationResult> {
    const emailSubject = boundedFormValue(formData, "email", 254).trim().toLowerCase();
    const guard = await this.#mutationTransport("auth.register", async (transport) => ({
      network: transport.networkSubject,
      account: await this.#dependencies.subjects.forAccount(emailSubject),
    }));
    if (!guard.allowed) return asResult(guard.result);

    const parsed = validateRegistration(formData);
    if (!parsed.valid) return fieldFailure(guard.transport.requestId, parsed.fieldErrors);

    const returnPath = sanitizeAuthReturnPath(parsed.value.returnTo, this.#environment.origin);
    const guardedResult = await this.#enumerationGuard("register", () =>
      this.#dependencies.identity.registerWithPassword({
        name: parsed.value.name,
        email: parsed.value.email,
        password: parsed.value.password,
        returnPath,
        headers: guard.transport.headers,
      }),
    );
    if (!guardedResult.ok) {
      return failureResult("dependency_unavailable", guard.transport.requestId);
    }
    const result = guardedResult.value;

    const navigation = Object.freeze({
      kind: "internal" as const,
      path: `/verify-email?${new URLSearchParams({ returnTo: returnPath }).toString()}`,
    });

    // Existing-account sign-up is deliberately indistinguishable from a new
    // registration, including its response shape and next navigation.
    if (!result.ok && result.failure === "already_exists") {
      await this.#audit(guard.transport, "auth.register", "succeeded", "allowed");
      return success(
        guard.transport.requestId,
        Object.freeze({
          verificationPending: true as const,
          completed: true as const,
          navigation,
        }),
      );
    }
    if (!result.ok && result.failure === "password_rejected") {
      return fieldFailure(guard.transport.requestId, {
        password: Object.freeze(["invalid"] as const),
      });
    }
    if (!result.ok) {
      await this.#audit(guard.transport, "auth.register", "failed", "internal_failure");
      return failureResult(gatewayFailure(result.failure), guard.transport.requestId);
    }

    await this.#dependencies.cookies.writeReviewed(result.setCookies);
    if (
      !(await this.#audit(
        guard.transport,
        "auth.register",
        "succeeded",
        "allowed",
        {
          userId: result.value.userId,
          activeOrganisationId: null,
        },
        "password",
      ))
    ) {
      return failureResult("dependency_unavailable", guard.transport.requestId);
    }

    return success(
      guard.transport.requestId,
      Object.freeze({
        verificationPending: true as const,
        completed: true as const,
        navigation,
      }),
    );
  }

  async signInWithPassword(formData: FormData): Promise<PasswordSignInResult> {
    const emailSubject = boundedFormValue(formData, "email", 254).trim().toLowerCase();
    const guard = await this.#mutationTransport("auth.login", async (transport) => ({
      network: transport.networkSubject,
      account: await this.#dependencies.subjects.forAccount(emailSubject),
    }));
    if (!guard.allowed) return asResult(guard.result);
    const parsed = validatePasswordSignIn(formData);
    if (!parsed.valid) return fieldFailure(guard.transport.requestId, parsed.fieldErrors);

    const returnPath = sanitizeAuthReturnPath(parsed.value.returnTo, this.#environment.origin);
    const guardedResult = await this.#enumerationGuard("login", () =>
      this.#dependencies.identity.signInWithPassword({
        email: parsed.value.email,
        password: parsed.value.password,
        headers: guard.transport.headers,
      }),
    );
    if (!guardedResult.ok) {
      return failureResult("dependency_unavailable", guard.transport.requestId);
    }
    const result = guardedResult.value;
    if (!result.ok && result.failure === "verification_required") {
      return success(
        guard.transport.requestId,
        Object.freeze({
          secondFactorRequired: false as const,
          completed: true as const,
          navigation: Object.freeze({
            kind: "internal" as const,
            path: "/verify-email",
          }),
        }),
      );
    }
    if (!result.ok) {
      await this.#audit(
        guard.transport,
        "auth.login",
        "failed",
        "authentication_required",
        undefined,
        "password",
      );
      return failureResult(gatewayFailure(result.failure), guard.transport.requestId);
    }

    const authenticatedSessionId = result.value.sessionId;
    if (!result.value.secondFactorRequired && authenticatedSessionId !== null) {
      await this.#dependencies.security.transaction(async (transaction) => {
        await transaction.assurance.recordPrimaryAuthentication({
          sessionId: authenticatedSessionId,
          method: "password",
          authenticatedAt: guard.transport.now,
        });
      });
    }
    if (result.value.secondFactorRequired) {
      try {
        const challengeCookie = readReviewedAuthCookieValue(
          result.setCookies,
          TWO_FACTOR_CHALLENGE_COOKIE_NAME,
        );
        if (challengeCookie === null) {
          return failureResult("dependency_unavailable", guard.transport.requestId);
        }
        const challengeSubject = await this.#dependencies.subjects.forResource(challengeCookie);
        const expiresAt = new Date(
          guard.transport.now.getTime() + SECOND_FACTOR_CEREMONY_SECONDS * 1_000,
        );
        const ceremony = await this.#dependencies.security.transaction((transaction) =>
          transaction.secondFactorCeremonies.create({
            challengeSubject,
            returnPath,
            expiresAt,
          }),
        );
        await this.#dependencies.cookies.setOpaqueCeremonyCookie({
          name: "second_factor",
          value: ceremony.ceremonyId,
          expiresAt,
        });
      } catch {
        return failureResult("dependency_unavailable", guard.transport.requestId);
      }
    }
    await this.#dependencies.cookies.writeReviewed(result.setCookies);
    const auditPrincipal =
      result.value.userId === null
        ? undefined
        : { userId: result.value.userId, activeOrganisationId: null };
    if (
      !(await this.#audit(
        guard.transport,
        "auth.login",
        "succeeded",
        "allowed",
        auditPrincipal,
        "password",
      ))
    ) {
      return failureResult("dependency_unavailable", guard.transport.requestId);
    }

    const path = result.value.secondFactorRequired ? "/two-factor" : returnPath;
    return success(
      guard.transport.requestId,
      Object.freeze({
        secondFactorRequired: result.value.secondFactorRequired,
        completed: true as const,
        navigation: Object.freeze({ kind: "internal" as const, path }),
      }),
    );
  }

  async requestPasswordReset(formData: FormData): Promise<GenericEmailRequestResult> {
    const emailSubject = boundedFormValue(formData, "email", 254).trim().toLowerCase();
    const guard = await this.#mutationTransport(
      "auth.password_reset.request",
      async (transport) => ({
        network: transport.networkSubject,
        account: await this.#dependencies.subjects.forAccount(emailSubject),
      }),
    );
    if (!guard.allowed) return asResult(guard.result);
    const parsed = validateEmailForm(formData);
    if (!parsed.valid) return fieldFailure(guard.transport.requestId, parsed.fieldErrors);

    const returnPath = sanitizeAuthReturnPath(
      boundedFormValue(formData, "returnTo", 2_048),
      this.#environment.origin,
    );
    await this.#enumerationGuard("password_reset_request", () =>
      this.#dependencies.identity.requestPasswordReset({
        email: parsed.value.email,
        returnPath,
        headers: guard.transport.headers,
      }),
    );
    await this.#audit(guard.transport, "auth.password_reset_request", "succeeded", "allowed");
    // Request responses are generic even if Better Auth or email storage says
    // the account does not exist. Provider failure is observable only inside
    // audit/operations, never through this account-existence oracle.
    return success(guard.transport.requestId, Object.freeze({ accepted: true as const }));
  }

  async resendVerificationEmail(formData: FormData): Promise<GenericEmailRequestResult> {
    const emailSubject = boundedFormValue(formData, "email", 254).trim().toLowerCase();
    const guard = await this.#mutationTransport("auth.verification.request", async (transport) => ({
      network: transport.networkSubject,
      account: await this.#dependencies.subjects.forAccount(emailSubject),
    }));
    if (!guard.allowed) return asResult(guard.result);
    const parsed = validateEmailForm(formData);
    if (!parsed.valid) return fieldFailure(guard.transport.requestId, parsed.fieldErrors);
    await this.#enumerationGuard("verification_request", () =>
      this.#dependencies.identity.requestVerificationEmail({
        email: parsed.value.email,
        headers: guard.transport.headers,
      }),
    );
    await this.#audit(guard.transport, "auth.verification_request", "succeeded", "allowed");
    return success(guard.transport.requestId, Object.freeze({ accepted: true as const }));
  }

  async resetPassword(formData: FormData): Promise<PasswordResetResult> {
    const guard = await this.#mutationTransport("auth.password_reset.consume", (transport) => ({
      network: transport.networkSubject,
      account: transport.credentialSubject,
    }));
    if (!guard.allowed) return asResult(guard.result);
    const parsed = validateNewPassword(formData);
    if (!parsed.valid) return fieldFailure(guard.transport.requestId, parsed.fieldErrors);
    sanitizeAuthReturnPath(parsed.value.returnTo, this.#environment.origin);
    const ceremonyId = await this.#dependencies.cookies.readOpaqueCeremonyCookie("password_reset");
    if (ceremonyId === null) return failureResult("session_expired", guard.transport.requestId);

    const reset = await this.#dependencies.security.transaction(async (transaction) => {
      const ceremony = await transaction.grants.consumeBrowserCeremony({
        purpose: "reset_password",
        ceremonyId,
        now: guard.transport.now,
      });
      if (ceremony.state !== "consumed") return ceremony;
      const result = await this.#dependencies.identity.resetPassword({
        token: ceremony.secret,
        password: parsed.value.password,
        headers: guard.transport.headers,
      });
      if (!result.ok) return Object.freeze({ gateway: result, userId: ceremony.userId });
      await transaction.assurance.rotateSessionAfterSensitiveChange({
        userId: ceremony.userId,
        currentSessionId: null,
        reason: "password_reset",
      });
      return Object.freeze({ gateway: result, userId: ceremony.userId });
    });

    await this.#dependencies.cookies.clearCeremonyCookie("password_reset");
    if ("state" in reset) return failureResult("session_expired", guard.transport.requestId);
    if (!reset.gateway.ok && reset.gateway.failure === "password_rejected") {
      return fieldFailure(guard.transport.requestId, {
        password: Object.freeze(["invalid"] as const),
      });
    }
    if (!reset.gateway.ok) {
      return failureResult(gatewayFailure(reset.gateway.failure), guard.transport.requestId);
    }
    await this.#dependencies.cookies.writeReviewed(reset.gateway.setCookies);
    await this.#audit(
      guard.transport,
      "auth.password_reset_complete",
      "succeeded",
      "allowed",
      {
        userId: reset.userId,
        activeOrganisationId: null,
      },
      "password",
    );
    return success(
      guard.transport.requestId,
      Object.freeze({
        completed: true as const,
        navigation: Object.freeze({
          kind: "internal" as const,
          path: "/login",
        }),
      }),
    );
  }

  async readEmailVerificationState(): Promise<EmailVerificationStateResult> {
    const transport = await this.#readTransport();
    if (!transport.allowed) return asResult(transport.result);
    const ceremonyId =
      await this.#dependencies.cookies.readOpaqueCeremonyCookie("email_verification");
    try {
      return success(
        transport.transport.requestId,
        await this.#dependencies.security.ceremonies.readEmailVerification({
          ceremonyId,
          now: transport.transport.now,
        }),
      );
    } catch {
      return failureResult("dependency_unavailable", transport.transport.requestId);
    }
  }

  async readPasswordResetState(): Promise<PasswordResetStateResult> {
    const transport = await this.#readTransport();
    if (!transport.allowed) return asResult(transport.result);
    const ceremonyId = await this.#dependencies.cookies.readOpaqueCeremonyCookie("password_reset");
    try {
      return success(
        transport.transport.requestId,
        await this.#dependencies.security.ceremonies.readPasswordReset({
          ceremonyId,
          now: transport.transport.now,
        }),
      );
    } catch {
      return failureResult("dependency_unavailable", transport.transport.requestId);
    }
  }

  async signOut(): Promise<SignOutResult> {
    const guard = await this.#mutationTransport("auth.session.revoke", (transport) => ({
      principal: transport.credentialSubject,
      account: transport.credentialSubject,
    }));
    if (!guard.allowed) return asResult(guard.result);
    const principal = await this.#principal(guard.transport);
    if (!principal.allowed) return asResult(principal.result);
    const result = await this.#dependencies.identity.signOut({
      headers: guard.transport.headers,
    });
    if (!result.ok || !result.value.signedOut) {
      return failureResult(
        result.ok ? "conflict" : gatewayFailure(result.failure),
        guard.transport.requestId,
      );
    }
    await this.#dependencies.cookies.writeReviewed(result.setCookies);
    await this.#audit(
      guard.transport,
      "auth.logout",
      "succeeded",
      "allowed",
      principal.principal,
      "session",
    );
    return success(
      guard.transport.requestId,
      Object.freeze({
        completed: true as const,
        navigation: Object.freeze({
          kind: "internal" as const,
          path: "/login",
        }),
      }),
    );
  }

  async readSecondFactorChallenge(): Promise<SecondFactorChallengeResult> {
    const transport = await this.#readTransport();
    if (!transport.allowed) return asResult(transport.result);
    const ceremonyId = await this.#dependencies.cookies.readOpaqueCeremonyCookie("second_factor");
    try {
      return success(
        transport.transport.requestId,
        await this.#dependencies.security.ceremonies.readSecondFactor({
          ceremonyId,
          now: transport.transport.now,
        }),
      );
    } catch {
      return failureResult("dependency_unavailable", transport.transport.requestId);
    }
  }

  async verifyTotp(formData: FormData): Promise<SecondFactorVerificationResult> {
    const guard = await this.#mutationTransport("auth.mfa.verify", (transport) => ({
      network: transport.networkSubject,
      account: transport.credentialSubject,
    }));
    if (!guard.allowed) return asResult(guard.result);
    const parsed = validateTotpForm(formData);
    if (!parsed.valid) return fieldFailure(guard.transport.requestId, parsed.fieldErrors);
    const ceremonyId = await this.#dependencies.cookies.readOpaqueCeremonyCookie("second_factor");
    if (ceremonyId === null) return failureResult("session_expired", guard.transport.requestId);
    const result = await this.#dependencies.identity.verifyTotp({
      code: parsed.value.code,
      headers: guard.transport.headers,
      trustDevice: false,
      now: guard.transport.now,
    });
    if (!result.ok) return failureResult(gatewayFailure(result.failure), guard.transport.requestId);

    let accepted:
      | false
      | Awaited<ReturnType<AuthSecurityTransaction["secondFactorCeremonies"]["completeTotp"]>>;
    try {
      accepted = await this.#dependencies.security.transaction(async (transaction) => {
        const reserved = await transaction.totpReplay.reserveAcceptedStep({
          userId: result.value.userId,
          timeStep: result.value.acceptedTimeStep,
          acceptedAt: guard.transport.now,
        });
        if (!reserved) return false;
        if (result.value.sessionId !== null) {
          await transaction.assurance.recordMfaAuthentication({
            sessionId: result.value.sessionId,
            method: "totp",
            authenticatedAt: guard.transport.now,
          });
        }
        return transaction.secondFactorCeremonies.completeTotp({
          ceremonyId,
          challengeSubject: guard.transport.credentialSubject,
          userId: result.value.userId,
          now: guard.transport.now,
        });
      });
    } catch {
      if (result.value.sessionId !== null) {
        await this.#revokeUncommittedSession(guard.transport, result.value.sessionId);
      }
      return failureResult("dependency_unavailable", guard.transport.requestId);
    }
    if (accepted === false || accepted.state !== "completed") {
      if (result.value.sessionId !== null) {
        await this.#revokeUncommittedSession(guard.transport, result.value.sessionId);
      }
      return failureResult("unauthenticated", guard.transport.requestId);
    }

    await this.#dependencies.cookies.writeReviewed(result.setCookies);
    await this.#dependencies.cookies.clearCeremonyCookie("second_factor");
    await this.#audit(guard.transport, "auth.mfa_verify", "succeeded", "allowed", {
      userId: result.value.userId,
      activeOrganisationId: null,
    });
    return success(
      guard.transport.requestId,
      Object.freeze({
        completed: true as const,
        navigation: Object.freeze({
          kind: "internal" as const,
          path: accepted.returnPath,
        }),
      }),
    );
  }

  async verifyRecoveryCode(formData: FormData): Promise<RecoveryCodeVerificationResult> {
    const guard = await this.#mutationTransport("auth.mfa.recovery", (transport) => ({
      network: transport.networkSubject,
      account: transport.credentialSubject,
    }));
    if (!guard.allowed) return asResult(guard.result);
    const parsed = validateRecoveryCodeForm(formData);
    if (!parsed.valid) return fieldFailure(guard.transport.requestId, parsed.fieldErrors);
    const ceremonyId = await this.#dependencies.cookies.readOpaqueCeremonyCookie("second_factor");
    if (ceremonyId === null) return failureResult("session_expired", guard.transport.requestId);
    const result = await this.#dependencies.identity.verifyRecoveryCode({
      code: parsed.value.recoveryCode,
      headers: guard.transport.headers,
      trustDevice: false,
    });
    if (!result.ok) return failureResult(gatewayFailure(result.failure), guard.transport.requestId);

    const handoff = await this.#dependencies.security.transaction(async (transaction) => {
      if (result.value.sessionId !== null) {
        await transaction.assurance.recordMfaAuthentication({
          sessionId: result.value.sessionId,
          method: "recovery_code",
          authenticatedAt: guard.transport.now,
        });
      }
      await transaction.assurance.rotateSessionAfterSensitiveChange({
        userId: result.value.userId,
        currentSessionId: result.value.sessionId,
        reason: "recovery_code",
      });
      return transaction.secondFactorCeremonies.markRecoveryUsed({
        ceremonyId,
        challengeSubject: guard.transport.credentialSubject,
        userId: result.value.userId,
        now: guard.transport.now,
      });
    });
    if (handoff.state !== "replacement_required") {
      return failureResult("session_expired", guard.transport.requestId);
    }
    await this.#dependencies.cookies.writeReviewed(result.setCookies);
    await this.#dependencies.cookies.clearCeremonyCookie("second_factor");
    await this.#audit(guard.transport, "auth.recovery_code_use", "succeeded", "allowed", {
      userId: result.value.userId,
      activeOrganisationId: null,
    });
    return success(
      guard.transport.requestId,
      Object.freeze({
        replacementRequired: true as const,
        completed: true as const,
        navigation: Object.freeze({
          kind: "internal" as const,
          path: "/account/security?recovery=replace",
        }),
      }),
    );
  }

  async readTotpEnrollmentState(): Promise<TotpEnrollmentStateResult> {
    const transport = await this.#readTransport();
    if (!transport.allowed) return asResult(transport.result);
    const principal = await this.#principal(transport.transport);
    if (!principal.allowed) return asResult(principal.result);
    const stepUp = this.#stepUp(
      principal.principal,
      "account.manage_totp",
      transport.transport.requestId,
      transport.transport.now,
    );
    if (stepUp !== null) return asResult(stepUp);
    const summary = await this.#dependencies.identity.readSecuritySummary({
      principal: principal.principal,
      headers: transport.transport.headers,
    });
    if (!summary.ok) {
      return failureResult(gatewayFailure(summary.failure), transport.transport.requestId);
    }
    return success(
      transport.transport.requestId,
      Object.freeze({
        state: "ready" as const,
        requiresPassword: summary.value.passwordConfigured,
      }),
    );
  }

  async beginTotpEnrollment(formData: FormData): Promise<BeginTotpEnrollmentResult> {
    const guard = await this.#mutationTransport("auth.mfa.verify", (transport) => ({
      network: transport.networkSubject,
      account: transport.credentialSubject,
    }));
    if (!guard.allowed) return asResult(guard.result);
    const principal = await this.#principal(guard.transport);
    if (!principal.allowed) return asResult(principal.result);
    const stepUp = this.#stepUp(
      principal.principal,
      "account.manage_totp",
      guard.transport.requestId,
      guard.transport.now,
    );
    if (stepUp !== null) return asResult(stepUp);

    const rawPassword = formData.get("password");
    const password =
      typeof rawPassword === "string" && rawPassword.length <= 128 ? rawPassword : undefined;
    const result = await this.#dependencies.identity.beginTotpEnrollment({
      ...(password === undefined || password === "" ? {} : { password }),
      headers: guard.transport.headers,
    });
    if (!result.ok) return failureResult(gatewayFailure(result.failure), guard.transport.requestId);

    let manualKey: string;
    try {
      manualKey = manualKeyFromProvisioningUri(result.value.provisioningUri);
    } catch {
      return failureResult("internal", guard.transport.requestId);
    }

    const expiresAt = new Date(guard.transport.now.getTime() + TOTP_ENROLMENT_SECONDS * 1_000);
    const ceremony = await this.#dependencies.security.transaction((transaction) =>
      transaction.totpEnrollments.create({
        userId: principal.principal.userId,
        sessionId: principal.principal.sessionId,
        recoveryCodes: result.value.recoveryCodes,
        expiresAt,
      }),
    );
    await this.#dependencies.cookies.setOpaqueCeremonyCookie({
      name: "totp_enrolment",
      value: ceremony.ceremonyId,
      expiresAt,
    });
    return success(
      guard.transport.requestId,
      Object.freeze({
        provisioningUri: result.value.provisioningUri,
        manualKey,
      }),
    );
  }

  async confirmTotpEnrollment(formData: FormData): Promise<ConfirmTotpEnrollmentResult> {
    const guard = await this.#mutationTransport("auth.mfa.verify", (transport) => ({
      network: transport.networkSubject,
      account: transport.credentialSubject,
    }));
    if (!guard.allowed) return asResult(guard.result);
    const principal = await this.#principal(guard.transport);
    if (!principal.allowed) return asResult(principal.result);
    const stepUp = this.#stepUp(
      principal.principal,
      "account.manage_totp",
      guard.transport.requestId,
      guard.transport.now,
    );
    if (stepUp !== null) return asResult(stepUp);
    const parsed = validateTotpForm(formData);
    if (!parsed.valid) return fieldFailure(guard.transport.requestId, parsed.fieldErrors);
    const ceremonyId = await this.#dependencies.cookies.readOpaqueCeremonyCookie("totp_enrolment");
    if (ceremonyId === null) return failureResult("session_expired", guard.transport.requestId);

    const verified = await this.#dependencies.identity.verifyTotp({
      code: parsed.value.code,
      headers: guard.transport.headers,
      trustDevice: false,
      now: guard.transport.now,
    });
    if (!verified.ok)
      return failureResult(gatewayFailure(verified.failure), guard.transport.requestId);
    if (verified.value.sessionId === null) {
      return failureResult("dependency_unavailable", guard.transport.requestId);
    }
    const authenticatedSessionId = verified.value.sessionId;

    let reveal: Awaited<ReturnType<AuthSecurityTransaction["totpEnrollments"]["markVerified"]>>;
    try {
      reveal = await this.#dependencies.security.transaction(async (transaction) => {
        const reserved = await transaction.totpReplay.reserveAcceptedStep({
          userId: principal.principal.userId,
          timeStep: verified.value.acceptedTimeStep,
          acceptedAt: guard.transport.now,
        });
        if (!reserved) return Object.freeze({ state: "unavailable" as const });
        await transaction.assurance.recordMfaAuthentication({
          sessionId: authenticatedSessionId,
          method: "totp",
          authenticatedAt: guard.transport.now,
        });
        return transaction.totpEnrollments.markVerified({
          ceremonyId,
          userId: principal.principal.userId,
          sessionId: principal.principal.sessionId,
          authenticatedSessionId,
          now: guard.transport.now,
        });
      });
    } catch {
      await this.#revokeUncommittedSession(guard.transport, authenticatedSessionId);
      return failureResult("dependency_unavailable", guard.transport.requestId);
    }
    if (reveal.state !== "verified") {
      await this.#revokeUncommittedSession(guard.transport, authenticatedSessionId);
      return failureResult("session_expired", guard.transport.requestId);
    }
    const expiresAt = new Date(guard.transport.now.getTime() + TOTP_ENROLMENT_SECONDS * 1_000);
    let operation;
    try {
      operation = await this.#dependencies.recoveryRevealOperations.create({
        purpose: "totp_enrolment",
        userId: principal.principal.userId,
        sessionId: authenticatedSessionId,
        requestId: guard.transport.requestId,
        now: guard.transport.now,
        expiresAt,
      });
    } catch {
      await this.#revokeUncommittedSession(guard.transport, authenticatedSessionId);
      return failureResult("dependency_unavailable", guard.transport.requestId);
    }
    if (operation.state !== "created") {
      await this.#revokeUncommittedSession(guard.transport, authenticatedSessionId);
      return failureResult("dependency_unavailable", guard.transport.requestId);
    }
    await this.#dependencies.cookies.writeReviewed(verified.setCookies);
    await this.#audit(
      guard.transport,
      "auth.mfa_enrol",
      "succeeded",
      "allowed",
      principal.principal,
    );
    return success(
      guard.transport.requestId,
      recoveryRevealHandoff("totp_enrolment", operation.operationReference, operation.expiresAt),
    );
  }

  async confirmRecoveryCodesSaved(): Promise<ConfirmRecoveryCodesSavedResult> {
    const guard = await this.#mutationTransport("auth.mfa.verify", (transport) => ({
      network: transport.networkSubject,
      account: transport.credentialSubject,
    }));
    if (!guard.allowed) return asResult(guard.result);
    const principal = await this.#principal(guard.transport);
    if (!principal.allowed) return asResult(principal.result);
    const ceremonyId = await this.#dependencies.cookies.readOpaqueCeremonyCookie("totp_enrolment");
    if (ceremonyId === null) return failureResult("session_expired", guard.transport.requestId);
    const completed = await this.#dependencies.security.transaction((transaction) =>
      transaction.totpEnrollments.complete({
        ceremonyId,
        userId: principal.principal.userId,
        sessionId: principal.principal.sessionId,
      }),
    );
    await this.#dependencies.cookies.clearCeremonyCookie("totp_enrolment");
    return completed
      ? success(guard.transport.requestId, Object.freeze({ completed: true as const }))
      : failureResult("session_expired", guard.transport.requestId);
  }

  async readPasskeySetupState(): Promise<PasskeySetupStateResult> {
    const transport = await this.#readTransport();
    if (!transport.allowed) return asResult(transport.result);
    const principal = await this.#principal(transport.transport);
    if (!principal.allowed) return asResult(principal.result);
    const stepUp = this.#stepUp(
      principal.principal,
      "account.manage_passkeys",
      transport.transport.requestId,
      transport.transport.now,
    );
    if (stepUp !== null) return asResult(stepUp);
    return success(transport.transport.requestId, Object.freeze({ state: "ready" as const }));
  }

  async preparePasskeyEnrollment(name: string): Promise<PasskeySetupStateResult> {
    const guard = await this.#mutationTransport("auth.passkey.enrol", (transport) => ({
      principal: transport.credentialSubject,
    }));
    if (!guard.allowed) return asResult(guard.result);
    const parsed = validatePasskeyName(name);
    if (!parsed.valid) return fieldFailure(guard.transport.requestId, parsed.fieldErrors);
    const principal = await this.#principal(guard.transport);
    if (!principal.allowed) return asResult(principal.result);
    const stepUp = this.#stepUp(
      principal.principal,
      "account.manage_passkeys",
      guard.transport.requestId,
      guard.transport.now,
    );
    if (stepUp !== null) return asResult(stepUp);
    const expiresAt = new Date(
      guard.transport.now.getTime() + PASSKEY_ENROLMENT_GRANT_SECONDS * 1_000,
    );
    const grant = await this.#dependencies.security.transaction((transaction) =>
      transaction.passkeyGrants.create({
        userId: principal.principal.userId,
        sessionId: principal.principal.sessionId,
        expiresAt,
      }),
    );
    await this.#dependencies.cookies.setOpaqueCeremonyCookie({
      name: "passkey_enrolment",
      value: grant.grantId,
      expiresAt,
    });
    return success(guard.transport.requestId, Object.freeze({ state: "ready" as const }));
  }

  async readProfile(): Promise<ProfileResult> {
    const transport = await this.#readTransport();
    if (!transport.allowed) return asResult(transport.result);
    const principal = await this.#principal(transport.transport);
    if (!principal.allowed) return asResult(principal.result);
    const result = await this.#dependencies.identity.readProfile({
      principal: principal.principal,
    });
    return result.ok
      ? success(transport.transport.requestId, result.value)
      : failureResult(gatewayFailure(result.failure), transport.transport.requestId);
  }

  async updateProfile(formData: FormData): Promise<UpdateProfileResult> {
    const guard = await this.#mutationTransport("auth.profile.update", (transport) => ({
      principal: transport.credentialSubject,
      account: transport.credentialSubject,
    }));
    if (!guard.allowed) return asResult(guard.result);
    const parsed = validateProfileForm(formData);
    if (!parsed.valid) return fieldFailure(guard.transport.requestId, parsed.fieldErrors);
    const principal = await this.#principal(guard.transport);
    if (!principal.allowed) return asResult(principal.result);
    const result = await this.#dependencies.identity.updateProfile({
      principal: principal.principal,
      displayName: parsed.value.displayName,
      locale: parsed.value.locale,
      productUpdatesEnabled: parsed.value.productUpdatesEnabled,
    });
    if (!result.ok) return failureResult(gatewayFailure(result.failure), guard.transport.requestId);
    await this.#audit(
      guard.transport,
      "auth.profile_update",
      "succeeded",
      "allowed",
      principal.principal,
      "session",
    );
    return success(guard.transport.requestId, result.value);
  }

  async requestEmailChange(formData: FormData): Promise<EmailChangeResult> {
    const email = normalizeEmail(boundedFormValue(formData, "email", 254)) ?? "<invalid>";
    const guard = await this.#mutationTransport("auth.email_change", async (transport) => ({
      network: transport.networkSubject,
      principal: transport.credentialSubject,
      account: transport.credentialSubject,
      resource: await this.#dependencies.subjects.forResource(email),
    }));
    if (!guard.allowed) return asResult(guard.result);
    const parsed = validateEmailForm(formData);
    if (!parsed.valid) return fieldFailure(guard.transport.requestId, parsed.fieldErrors);
    const principal = await this.#principal(guard.transport);
    if (!principal.allowed) return asResult(principal.result);
    const stepUp = this.#stepUp(
      principal.principal,
      "account.change_email",
      guard.transport.requestId,
      guard.transport.now,
    );
    if (stepUp !== null) return asResult(stepUp);
    // Better Auth's stock change-email hook cannot join both-address
    // confirmation, action-grant consumption, session rotation, audit, and
    // notification outbox state in one C1 transaction. Keep the mutation
    // disabled until that reviewed adapter exists; never send an unusable or
    // partially committed confirmation.
    await this.#audit(
      guard.transport,
      "auth.email_change",
      "failed",
      "internal_failure",
      principal.principal,
      "session",
    );
    return failureResult("dependency_unavailable", guard.transport.requestId);
  }

  async changePassword(formData: FormData): Promise<ChangePasswordResult> {
    const guard = await this.#mutationTransport("auth.password_change", (transport) => ({
      network: transport.networkSubject,
      principal: transport.credentialSubject,
      account: transport.credentialSubject,
    }));
    if (!guard.allowed) return asResult(guard.result);
    const parsed = validatePasswordChange(formData);
    if (!parsed.valid) return fieldFailure(guard.transport.requestId, parsed.fieldErrors);
    const principal = await this.#principal(guard.transport);
    if (!principal.allowed) return asResult(principal.result);
    const stepUp = this.#stepUp(
      principal.principal,
      "account.change_password",
      guard.transport.requestId,
      guard.transport.now,
    );
    if (stepUp !== null) return asResult(stepUp);
    const result = await this.#dependencies.identity.changePassword({
      currentPassword: parsed.value.currentPassword,
      newPassword: parsed.value.password,
      headers: guard.transport.headers,
    });
    if (!result.ok && result.failure === "password_rejected") {
      return fieldFailure(guard.transport.requestId, {
        password: Object.freeze(["invalid"] as const),
      });
    }
    if (!result.ok) return failureResult(gatewayFailure(result.failure), guard.transport.requestId);
    await this.#dependencies.security.transaction((transaction) =>
      transaction.assurance.rotateSessionAfterSensitiveChange({
        userId: principal.principal.userId,
        currentSessionId: principal.principal.sessionId,
        reason: "password_change",
      }),
    );
    await this.#dependencies.cookies.writeReviewed(result.setCookies);
    await this.#audit(
      guard.transport,
      "auth.password_change",
      "succeeded",
      "allowed",
      principal.principal,
      "password",
    );
    return success(
      guard.transport.requestId,
      Object.freeze({
        completed: true as const,
        navigation: Object.freeze({
          kind: "internal" as const,
          path: "/login",
        }),
      }),
    );
  }

  async listSessions(): Promise<SessionsResult> {
    const transport = await this.#readTransport();
    if (!transport.allowed) return asResult(transport.result);
    const principal = await this.#principal(transport.transport);
    if (!principal.allowed) return asResult(principal.result);
    const result = await this.#dependencies.identity.listSessions({
      currentSessionId: principal.principal.sessionId,
      headers: transport.transport.headers,
    });
    return result.ok
      ? success(transport.transport.requestId, Object.freeze([...result.value]))
      : failureResult(gatewayFailure(result.failure), transport.transport.requestId);
  }

  async revokeSession(formData: FormData): Promise<RevokeSessionResult> {
    const guard = await this.#mutationTransport("auth.session.revoke", (transport) => ({
      principal: transport.credentialSubject,
      account: transport.credentialSubject,
    }));
    if (!guard.allowed) return asResult(guard.result);
    const parsed = validateOpaqueFormId(formData, "sessionId");
    if (!parsed.valid) return fieldFailure(guard.transport.requestId, parsed.fieldErrors);
    const principal = await this.#principal(guard.transport);
    if (!principal.allowed) return asResult(principal.result);
    const stepUp = this.#stepUp(
      principal.principal,
      "account.manage_sessions",
      guard.transport.requestId,
      guard.transport.now,
    );
    if (stepUp !== null) return asResult(stepUp);
    const sessions = await this.#dependencies.identity.listSessions({
      currentSessionId: principal.principal.sessionId,
      headers: guard.transport.headers,
    });
    if (!sessions.ok || !sessions.value.some((session) => session.id === parsed.value.id)) {
      return failureResult("object_not_found_or_forbidden", guard.transport.requestId);
    }
    const result = await this.#dependencies.identity.revokeSession({
      sessionId: parsed.value.id,
      headers: guard.transport.headers,
    });
    if (!result.ok || !result.value.revoked) {
      return failureResult(
        result.ok ? "conflict" : gatewayFailure(result.failure),
        guard.transport.requestId,
      );
    }
    await this.#dependencies.cookies.writeReviewed(result.setCookies);
    const currentSessionEnded = parsed.value.id === principal.principal.sessionId;
    await this.#audit(
      guard.transport,
      "auth.session_revoke",
      "succeeded",
      "allowed",
      principal.principal,
      "session",
    );
    return success(
      guard.transport.requestId,
      Object.freeze({
        revokedSessionId: parsed.value.id,
        currentSessionEnded,
      }),
    );
  }

  async revokeOtherSessions(): Promise<RevokeOtherSessionsResult> {
    const guard = await this.#mutationTransport("auth.session.revoke", (transport) => ({
      principal: transport.credentialSubject,
      account: transport.credentialSubject,
    }));
    if (!guard.allowed) return asResult(guard.result);
    const principal = await this.#principal(guard.transport);
    if (!principal.allowed) return asResult(principal.result);
    const stepUp = this.#stepUp(
      principal.principal,
      "account.manage_sessions",
      guard.transport.requestId,
      guard.transport.now,
    );
    if (stepUp !== null) return asResult(stepUp);
    const result = await this.#dependencies.identity.revokeOtherSessions({
      currentSessionId: principal.principal.sessionId,
      headers: guard.transport.headers,
    });
    if (!result.ok) return failureResult(gatewayFailure(result.failure), guard.transport.requestId);
    await this.#dependencies.cookies.writeReviewed(result.setCookies);
    await this.#audit(
      guard.transport,
      "auth.session_revoke",
      "succeeded",
      "allowed",
      principal.principal,
      "session",
    );
    return success(
      guard.transport.requestId,
      Object.freeze({ revokedCount: result.value.revokedCount }),
    );
  }

  async readSecuritySummary(): Promise<SecuritySummaryResult> {
    const transport = await this.#readTransport();
    if (!transport.allowed) return asResult(transport.result);
    const principal = await this.#principal(transport.transport);
    if (!principal.allowed) return asResult(principal.result);
    const result = await this.#dependencies.identity.readSecuritySummary({
      principal: principal.principal,
      headers: transport.transport.headers,
    });
    return result.ok
      ? success(transport.transport.requestId, result.value)
      : failureResult(gatewayFailure(result.failure), transport.transport.requestId);
  }

  async listPasskeys(): Promise<PasskeyListResult> {
    const transport = await this.#readTransport();
    if (!transport.allowed) return asResult(transport.result);
    const principal = await this.#principal(transport.transport);
    if (!principal.allowed) return asResult(principal.result);
    const result = await this.#dependencies.identity.listPasskeys({
      headers: transport.transport.headers,
    });
    return result.ok
      ? success(transport.transport.requestId, Object.freeze([...result.value]))
      : failureResult(gatewayFailure(result.failure), transport.transport.requestId);
  }

  async renamePasskey(formData: FormData): Promise<RenamePasskeyResult> {
    const guard = await this.#mutationTransport("auth.passkey.enrol", (transport) => ({
      principal: transport.credentialSubject,
    }));
    if (!guard.allowed) return asResult(guard.result);
    const id = validateOpaqueFormId(formData, "passkeyId");
    const name = validatePasskeyName(formData.get("name"));
    if (!id.valid || !name.valid) {
      const fieldErrors: Partial<Record<"passkeyId" | "name", readonly SafeFieldErrorCode[]>> = {};
      if (!id.valid) Object.assign(fieldErrors, id.fieldErrors);
      if (!name.valid) Object.assign(fieldErrors, name.fieldErrors);
      return fieldFailure(guard.transport.requestId, Object.freeze(fieldErrors));
    }
    const principal = await this.#principal(guard.transport);
    if (!principal.allowed) return asResult(principal.result);
    const stepUp = this.#stepUp(
      principal.principal,
      "account.manage_passkeys",
      guard.transport.requestId,
      guard.transport.now,
    );
    if (stepUp !== null) return asResult(stepUp);
    const result = await this.#dependencies.identity.renamePasskey({
      passkeyId: id.value.id,
      name: name.value.name,
      headers: guard.transport.headers,
    });
    return result.ok
      ? success(guard.transport.requestId, result.value)
      : failureResult(gatewayFailure(result.failure), guard.transport.requestId);
  }

  async deletePasskey(formData: FormData): Promise<DeletePasskeyResult> {
    const guard = await this.#mutationTransport("auth.passkey.enrol", (transport) => ({
      principal: transport.credentialSubject,
    }));
    if (!guard.allowed) return asResult(guard.result);
    const id = validateOpaqueFormId(formData, "passkeyId");
    if (!id.valid) return fieldFailure(guard.transport.requestId, id.fieldErrors);
    const principal = await this.#principal(guard.transport);
    if (!principal.allowed) return asResult(principal.result);
    const stepUp = this.#stepUp(
      principal.principal,
      "account.manage_passkeys",
      guard.transport.requestId,
      guard.transport.now,
    );
    if (stepUp !== null) return asResult(stepUp);
    const result = await this.#dependencies.identity.deletePasskey({
      passkeyId: id.value.id,
      headers: guard.transport.headers,
    });
    if (!result.ok || !result.value.deleted) {
      return failureResult(
        result.ok ? "conflict" : gatewayFailure(result.failure),
        guard.transport.requestId,
      );
    }
    await this.#audit(
      guard.transport,
      "auth.passkey_remove",
      "succeeded",
      "allowed",
      principal.principal,
      "passkey",
    );
    return success(guard.transport.requestId, Object.freeze({ deletedPasskeyId: id.value.id }));
  }

  async disableTotp(): Promise<DisableTotpResult> {
    const guard = await this.#mutationTransport("auth.mfa.verify", (transport) => ({
      network: transport.networkSubject,
      account: transport.credentialSubject,
    }));
    if (!guard.allowed) return asResult(guard.result);
    const principal = await this.#principal(guard.transport);
    if (!principal.allowed) return asResult(principal.result);
    const stepUp = this.#stepUp(
      principal.principal,
      "account.manage_totp",
      guard.transport.requestId,
      guard.transport.now,
    );
    if (stepUp !== null) return asResult(stepUp);
    const result = await this.#dependencies.identity.disableTotp({
      headers: guard.transport.headers,
    });
    if (!result.ok || !result.value.disabled) {
      return failureResult(
        result.ok ? "conflict" : gatewayFailure(result.failure),
        guard.transport.requestId,
      );
    }
    await this.#audit(
      guard.transport,
      "auth.mfa_enrol",
      "succeeded",
      "allowed",
      principal.principal,
      "session",
    );
    return success(guard.transport.requestId, Object.freeze({ completed: true as const }));
  }

  async prepareRecoveryCodeRegeneration(): Promise<PrepareRecoveryCodeRegenerationResult> {
    const guard = await this.#mutationTransport("auth.mfa.recovery", (transport) => ({
      network: transport.networkSubject,
      account: transport.credentialSubject,
    }));
    if (!guard.allowed) return asResult(guard.result);
    const principal = await this.#principal(guard.transport);
    if (!principal.allowed) return asResult(principal.result);
    const stepUp = this.#stepUp(
      principal.principal,
      "account.generate_recovery_codes",
      guard.transport.requestId,
      guard.transport.now,
    );
    if (stepUp !== null) return asResult(stepUp);
    const expiresAt = new Date(guard.transport.now.getTime() + TOTP_ENROLMENT_SECONDS * 1_000);
    let operation;
    try {
      operation = await this.#dependencies.recoveryRevealOperations.create({
        purpose: "rotation",
        userId: principal.principal.userId,
        sessionId: principal.principal.sessionId,
        requestId: guard.transport.requestId,
        now: guard.transport.now,
        expiresAt,
      });
    } catch {
      return failureResult("dependency_unavailable", guard.transport.requestId);
    }
    if (operation.state !== "created") {
      return failureResult("dependency_unavailable", guard.transport.requestId);
    }
    return success(
      guard.transport.requestId,
      recoveryRevealHandoff("rotation", operation.operationReference, operation.expiresAt),
    );
  }

  async readOAuthConsentRequest(): Promise<OAuthConsentRequestResult> {
    const transport = await this.#readTransport();
    if (!transport.allowed) return asResult(transport.result);
    return success(transport.transport.requestId, Object.freeze({ state: "disabled" as const }));
  }

  async submitOAuthConsent(_formData: FormData): Promise<OAuthConsentActionResult> {
    const transport = await this.#readTransport();
    if (!transport.allowed) return asResult(transport.result);
    return failureResult("dependency_unavailable", transport.transport.requestId);
  }

  async readOAuthResult(): Promise<OAuthResult> {
    const transport = await this.#readTransport();
    if (!transport.allowed) return asResult(transport.result);
    return success(transport.transport.requestId, Object.freeze({ state: "disabled" as const }));
  }
}

export function createAuthApplication(
  dependencies: AuthRuntimeDependencies,
  environment: AuthEnvironment,
): AuthApplication {
  return new AuthApplicationService(dependencies, environment);
}
