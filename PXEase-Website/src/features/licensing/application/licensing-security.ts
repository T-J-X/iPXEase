// cspell:words dtos

import { enforceLicensingServerOnly } from "../server/only";
enforceLicensingServerOnly();

import {
  authorizeObject,
  authorizePermission,
  createAuthorizationPrincipal,
  requireAuthorization,
  type AuthorizationDenialReason,
  type AuthorizationPrincipal,
  type ObjectAuthorizationContext,
  type SecurityPermission,
} from "@/lib/security/authorize";
import {
  createAuditContext,
  type AuditReason,
  type SecurityAuditContext,
  type SecurityAuditEvent,
  type SecurityAuditSink,
} from "@/lib/security/audit";
import type { SensitiveResponseKind } from "@/lib/security/cache-policy";
import {
  evaluateStepUp,
  requireStepUp,
  type AuthenticationAssurance,
  type SensitiveOperation,
} from "@/lib/security/fresh-auth";
import {
  consumeRateLimit,
  type AtomicRateLimitStore,
  type RateLimitOperation,
} from "@/lib/security/rate-limit";
import {
  mapSecurityFailure,
  problemActionResult,
  type SecurityFailure,
} from "@/lib/security/safe-problem";

import type { LicensingActionFailure } from "../public/licensing-dtos";
import type { LicensingRequestSecurityProvider } from "./principal-licensing-ports";

export interface LicensingSecurityDependencies {
  readonly security: LicensingRequestSecurityProvider;
  readonly rateLimits: AtomicRateLimitStore;
  readonly audit: SecurityAuditSink;
  readonly createAuditEventId: () => string;
  readonly now: () => Date;
}

export interface LicensingOperationContext {
  readonly requestId: string;
  readonly principal: AuthorizationPrincipal;
  readonly assurance: AuthenticationAssurance;
}

export type BeginBoundaryResult =
  | Readonly<{ allowed: true; context: LicensingOperationContext }>
  | Readonly<{ allowed: false; result: LicensingActionFailure }>;

export async function beginReadBoundary(
  dependencies: LicensingSecurityDependencies,
  responseKind: SensitiveResponseKind,
): Promise<BeginBoundaryResult> {
  return beginBoundary(dependencies, {
    responseKind,
    mutation: false,
    rateLimitOperation: null,
    auditEvent: null,
  });
}

export async function beginActionBoundary(
  dependencies: LicensingSecurityDependencies,
  input: Readonly<{
    responseKind: SensitiveResponseKind;
    rateLimitOperation: RateLimitOperation;
    auditEvent: SecurityAuditEvent;
  }>,
): Promise<BeginBoundaryResult> {
  return beginBoundary(dependencies, {
    ...input,
    mutation: true,
  });
}

async function beginBoundary(
  dependencies: LicensingSecurityDependencies,
  input: Readonly<{
    responseKind: SensitiveResponseKind;
    mutation: boolean;
    rateLimitOperation: RateLimitOperation | null;
    auditEvent: SecurityAuditEvent | null;
  }>,
): Promise<BeginBoundaryResult> {
  const requestId = await dependencies.security.getRequestId();
  const transport = await dependencies.security.verifySensitiveTransport({
    responseKind: input.responseKind,
    mutation: input.mutation,
  });
  if (!transport.allowed) {
    if (input.auditEvent !== null) {
      await emitAudit(dependencies, {
        requestId,
        event: input.auditEvent,
        outcome: "denied",
        reason: transportFailureAuditReason(transport.failure),
      });
    }
    return {
      allowed: false,
      result: securityFailure(transport.failure, requestId),
    };
  }

  if (input.rateLimitOperation !== null) {
    try {
      const subjects = await dependencies.security.getRateLimitSubjects(input.rateLimitOperation);
      const rateDecision = await consumeRateLimit(
        dependencies.rateLimits,
        input.rateLimitOperation,
        subjects,
      );
      if (!rateDecision.allowed) {
        if (input.auditEvent !== null) {
          await emitAudit(dependencies, {
            requestId,
            event: input.auditEvent,
            outcome: "denied",
            reason: "rate_limited",
          });
        }
        return {
          allowed: false,
          result: securityFailure("rate_limited", requestId, rateDecision.retryAfterSeconds),
        };
      }
    } catch {
      if (input.auditEvent !== null) {
        await emitAudit(dependencies, {
          requestId,
          event: input.auditEvent,
          outcome: "failed",
          reason: "dependency_failure",
        });
      }
      return {
        allowed: false,
        result: securityFailure("dependency_unavailable", requestId),
      };
    }
  }

  const resolution = await dependencies.security.resolveCurrentPrincipal();
  if (!resolution.authenticated) {
    if (input.auditEvent !== null) {
      await emitAudit(dependencies, {
        requestId,
        event: input.auditEvent,
        outcome: "denied",
        reason:
          resolution.failure === "session_expired" ? "session_expired" : "authentication_required",
      });
    }
    return {
      allowed: false,
      result: securityFailure(resolution.failure, requestId),
    };
  }

  return {
    allowed: true,
    context: {
      requestId,
      principal: createAuthorizationPrincipal(resolution.context.principal),
      assurance: resolution.context.assurance,
    },
  };
}

export async function authorizeLicensingObject(
  dependencies: LicensingSecurityDependencies,
  context: LicensingOperationContext,
  input: Readonly<{
    permission: SecurityPermission;
    object: ObjectAuthorizationContext;
    auditEvent?: SecurityAuditEvent;
    targetType?: "licence" | "device" | "release";
    targetId?: string;
  }>,
): Promise<LicensingActionFailure | null> {
  const decision = authorizeObject(context.principal, input.permission, input.object);
  if (!decision.allowed) {
    if (input.auditEvent !== undefined) {
      await emitAudit(dependencies, {
        context,
        event: input.auditEvent,
        outcome: "denied",
        reason: authorizationAuditReason(decision.reason),
        ...(input.targetType === undefined ? {} : { targetType: input.targetType }),
        ...(input.targetId === undefined ? {} : { targetId: input.targetId }),
      });
    }
    return securityFailure("object_not_found_or_forbidden", context.requestId);
  }
  requireAuthorization(decision);
  return null;
}

export function authorizeLicensingPermission(
  context: LicensingOperationContext,
  permission: SecurityPermission,
): LicensingActionFailure | null {
  const decision = authorizePermission(context.principal, permission);
  if (!decision.allowed) {
    return securityFailure("object_not_found_or_forbidden", context.requestId);
  }
  requireAuthorization(decision);
  return null;
}

/** Pure capability projection over the same W07 permission and BOLA policy. */
export function isLicensingObjectAuthorized(
  context: LicensingOperationContext,
  permission: SecurityPermission,
  object: ObjectAuthorizationContext,
): boolean {
  const decision = authorizeObject(context.principal, permission, object);
  if (!decision.allowed) return false;
  requireAuthorization(decision);
  return true;
}

export async function requireLicensingStepUp(
  dependencies: LicensingSecurityDependencies,
  context: LicensingOperationContext,
  input: Readonly<{
    operation: SensitiveOperation;
    auditEvent: SecurityAuditEvent;
    targetType: "licence" | "device";
    targetId: string;
  }>,
): Promise<
  | Readonly<{
      denied: false;
      mfaSatisfied: boolean;
      freshAgeSeconds: number;
    }>
  | Readonly<{ denied: true; result: LicensingActionFailure }>
> {
  const decision = evaluateStepUp(
    input.operation,
    context.assurance,
    validNow(dependencies.now).getTime(),
  );
  if (!decision.allowed) {
    const failure = decision.requirement === "fresh_auth" ? "fresh_auth_required" : "mfa_required";
    await emitAudit(dependencies, {
      context,
      event: input.auditEvent,
      outcome: "denied",
      reason: failure,
      targetType: input.targetType,
      targetId: input.targetId,
    });
    return {
      denied: true,
      result: securityFailure(failure, context.requestId),
    };
  }
  requireStepUp(decision);
  return {
    denied: false,
    mfaSatisfied: decision.mfaSatisfied,
    freshAgeSeconds: decision.freshAgeSeconds,
  };
}

export async function emitOperationAudit(
  dependencies: LicensingSecurityDependencies,
  context: LicensingOperationContext,
  input: Readonly<{
    event: SecurityAuditEvent;
    outcome: "succeeded" | "denied" | "failed";
    reason: AuditReason;
    targetType: "licence" | "device" | "release";
    targetId: string;
    mfaSatisfied?: boolean;
    freshAuthAgeSeconds?: number;
  }>,
): Promise<void> {
  await dependencies.audit.emit(createLicensingOperationAuditIntent(dependencies, context, input));
}

/** Secret-free intent suitable for an atomic operation/audit outbox commit. */
export function createLicensingOperationAuditIntent(
  dependencies: LicensingSecurityDependencies,
  context: LicensingOperationContext,
  input: Readonly<{
    event: SecurityAuditEvent;
    outcome: "succeeded" | "denied" | "failed";
    reason: AuditReason;
    targetType: "licence" | "device" | "release";
    targetId: string;
    mfaSatisfied?: boolean;
    freshAuthAgeSeconds?: number;
  }>,
): SecurityAuditContext {
  const now = validNow(dependencies.now);
  return createAuditContext({
    eventId: dependencies.createAuditEventId(),
    requestId: context.requestId,
    event: input.event,
    outcome: input.outcome,
    reason: input.reason,
    actorId: context.principal.subjectId,
    ...(context.principal.organisationId === undefined
      ? {}
      : { organisationId: context.principal.organisationId }),
    targetType: input.targetType,
    targetId: input.targetId,
    ...(input.mfaSatisfied === undefined ? {} : { mfaSatisfied: input.mfaSatisfied }),
    ...(input.freshAuthAgeSeconds === undefined
      ? {}
      : { freshAuthAgeSeconds: input.freshAuthAgeSeconds }),
    authenticationMethod: context.principal.kind === "native_oauth" ? "native_oauth" : "session",
    occurredAt: now,
  });
}

export function securityFailure(
  failure: SecurityFailure,
  requestId: string,
  retryAfterSeconds?: number,
): LicensingActionFailure {
  const problem = mapSecurityFailure(
    failure,
    requestId,
    retryAfterSeconds === undefined ? {} : { retryAfterSeconds },
  );
  const result = problemActionResult(problem);
  if (result.state === "success") throw new Error("A security problem unexpectedly succeeded");
  return result;
}

async function emitAudit(
  dependencies: LicensingSecurityDependencies,
  input: Readonly<{
    requestId?: string;
    context?: LicensingOperationContext;
    event: SecurityAuditEvent;
    outcome: "succeeded" | "denied" | "failed";
    reason: AuditReason;
    targetType?: "licence" | "device" | "release";
    targetId?: string;
    mfaSatisfied?: boolean;
    freshAuthAgeSeconds?: number;
  }>,
): Promise<void> {
  const now = validNow(dependencies.now);
  const principal = input.context?.principal;
  await dependencies.audit.emit(
    createAuditContext({
      eventId: dependencies.createAuditEventId(),
      requestId: input.context?.requestId ?? input.requestId ?? "invalid-request-id",
      event: input.event,
      outcome: input.outcome,
      reason: input.reason,
      ...(principal === undefined ? {} : { actorId: principal.subjectId }),
      ...(principal?.organisationId === undefined
        ? {}
        : { organisationId: principal.organisationId }),
      ...(input.targetType === undefined ? {} : { targetType: input.targetType }),
      ...(input.targetId === undefined ? {} : { targetId: input.targetId }),
      ...(input.mfaSatisfied === undefined ? {} : { mfaSatisfied: input.mfaSatisfied }),
      ...(input.freshAuthAgeSeconds === undefined
        ? {}
        : { freshAuthAgeSeconds: input.freshAuthAgeSeconds }),
      authenticationMethod: principal?.kind === "native_oauth" ? "native_oauth" : "session",
      occurredAt: now,
    }),
  );
}

function authorizationAuditReason(reason: AuthorizationDenialReason): AuditReason {
  if (reason === "authentication_required") return "authentication_required";
  if (reason === "scope_denied") return "scope_denied";
  if (reason === "permission_denied" || reason === "invalid_principal") return "permission_denied";
  return "object_denied";
}

function transportFailureAuditReason(failure: SecurityFailure): AuditReason {
  if (failure === "forbidden" || failure === "object_not_found_or_forbidden")
    return "origin_denied";
  if (failure === "invalid_request" || failure === "validation_failed") return "csrf_denied";
  if (failure === "rate_limited") return "rate_limited";
  if (failure === "dependency_unavailable") return "dependency_failure";
  return "internal_failure";
}

function validNow(now: () => Date): Date {
  const value = now();
  if (!Number.isFinite(value.getTime()))
    throw new TypeError("Licensing clock returned an invalid time");
  return value;
}
