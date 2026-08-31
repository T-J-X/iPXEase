/** Immutable, bounded audit context. No request state is retained in this module. */

export const SECURITY_AUDIT_EVENTS = Object.freeze([
  "auth.register",
  "auth.login",
  "auth.logout",
  "auth.passkey_authenticate",
  "auth.passkey_enrol",
  "auth.passkey_remove",
  "auth.session_revoke",
  "auth.verification_request",
  "auth.verification_complete",
  "auth.password_reset_request",
  "auth.password_reset_complete",
  "auth.email_change",
  "auth.profile_update",
  "auth.password_change",
  "auth.mfa_enrol",
  "auth.mfa_verify",
  "auth.recovery_code_generate",
  "auth.recovery_code_use",
  "licence.reveal",
  "licence.rotate",
  "licence.revoke",
  "licence.activate",
  "download.issue",
  "download.transfer",
  "device.deactivate",
  "billing.checkout_create",
  "billing.portal_create",
  "billing.subscription_change",
  "organisation.create",
  "organisation.select",
  "organisation.update",
  "organisation.private_read",
  "organisation.invitation_read",
  "organisation.invitation_manage",
  "organisation.invitation_accept",
  "organisation.member_change",
  "organisation.role_change",
  "organisation.ownership_transfer",
  "organisation.delete",
  "account.export",
  "account.delete",
  "webhook.accept",
  "webhook.reject",
  "support.submit",
] as const);

export type SecurityAuditEvent = (typeof SECURITY_AUDIT_EVENTS)[number];
export const AUDIT_OUTCOMES = Object.freeze(["succeeded", "denied", "failed"] as const);
export type AuditOutcome = (typeof AUDIT_OUTCOMES)[number];
export const AUDIT_REASONS = Object.freeze([
  "allowed",
  "authentication_required",
  "session_expired",
  "fresh_auth_required",
  "mfa_required",
  "permission_denied",
  "scope_denied",
  "object_denied",
  "origin_denied",
  "csrf_denied",
  "rate_limited",
  "signature_invalid",
  "conflict",
  "dependency_failure",
  "internal_failure",
] as const);
export type AuditReason = (typeof AUDIT_REASONS)[number];
export const AUDIT_TARGET_TYPES = Object.freeze([
  "account",
  "organisation",
  "member",
  "licence",
  "device",
  "subscription",
  "release",
  "artifact",
  "webhook",
  "support_request",
] as const);
export type AuditTargetType = (typeof AUDIT_TARGET_TYPES)[number];
export const AUDIT_AUTHENTICATION_METHODS = Object.freeze([
  "password",
  "passkey",
  "social",
  "session",
  "native_oauth",
  "webhook_signature",
] as const);
export type AuditAuthenticationMethod = (typeof AUDIT_AUTHENTICATION_METHODS)[number];

export interface AuditEventInput {
  readonly eventId: string;
  readonly requestId: string;
  readonly event: SecurityAuditEvent;
  readonly outcome: AuditOutcome;
  readonly reason: AuditReason;
  readonly actorId?: string;
  readonly organisationId?: string;
  readonly targetType?: AuditTargetType;
  readonly targetId?: string;
  /** Versioned HMAC/pseudonym, never a raw IP address. */
  readonly networkKey?: string;
  readonly authenticationMethod?: AuditAuthenticationMethod;
  readonly mfaSatisfied?: boolean;
  readonly freshAuthAgeSeconds?: number;
  readonly occurredAt?: Date;
}

export interface SecurityAuditContext extends Omit<AuditEventInput, "occurredAt"> {
  readonly occurredAt: string;
}

const SAFE_ID = /^[A-Za-z0-9][A-Za-z0-9._:-]{0,199}$/u;
const SAFE_REQUEST_ID = /^[A-Za-z0-9][A-Za-z0-9._:-]{7,127}$/u;
const SAFE_NETWORK_KEY = /^h1_[A-Za-z0-9_-]{20,128}$/u;

function assertSafeId(label: string, value: string | undefined): void {
  if (value !== undefined && !SAFE_ID.test(value))
    throw new Error(`${label} is not a safe opaque identifier`);
}

export function createAuditContext(input: AuditEventInput): SecurityAuditContext {
  assertSafeId("eventId", input.eventId);
  if (!SAFE_REQUEST_ID.test(input.requestId))
    throw new Error("requestId is not a safe correlation identifier");
  assertSafeId("actorId", input.actorId);
  assertSafeId("organisationId", input.organisationId);
  assertSafeId("targetId", input.targetId);
  if (input.networkKey !== undefined && !SAFE_NETWORK_KEY.test(input.networkKey)) {
    throw new Error("networkKey must be pseudonymous");
  }
  if (!SECURITY_AUDIT_EVENTS.includes(input.event))
    throw new Error("event is not an allowlisted audit event");
  if (!AUDIT_OUTCOMES.includes(input.outcome)) throw new Error("outcome is not allowlisted");
  if (!AUDIT_REASONS.includes(input.reason)) throw new Error("reason is not allowlisted");
  if (input.targetType !== undefined && !AUDIT_TARGET_TYPES.includes(input.targetType)) {
    throw new Error("targetType is not allowlisted");
  }
  if (
    input.authenticationMethod !== undefined &&
    !AUDIT_AUTHENTICATION_METHODS.includes(input.authenticationMethod)
  ) {
    throw new Error("authenticationMethod is not allowlisted");
  }
  if (input.mfaSatisfied !== undefined && typeof input.mfaSatisfied !== "boolean") {
    throw new Error("mfaSatisfied must be boolean");
  }
  if (
    input.freshAuthAgeSeconds !== undefined &&
    (!Number.isFinite(input.freshAuthAgeSeconds) || input.freshAuthAgeSeconds < 0)
  ) {
    throw new Error("freshAuthAgeSeconds must be non-negative");
  }

  if (input.occurredAt !== undefined && !(input.occurredAt instanceof Date)) {
    throw new Error("occurredAt must be a Date");
  }
  let occurredAt: string;
  try {
    occurredAt = (input.occurredAt ?? new Date()).toISOString();
  } catch {
    throw new Error("occurredAt must be a valid Date");
  }
  return Object.freeze({
    eventId: input.eventId,
    requestId: input.requestId,
    event: input.event,
    outcome: input.outcome,
    reason: input.reason,
    ...(input.actorId === undefined ? {} : { actorId: input.actorId }),
    ...(input.organisationId === undefined ? {} : { organisationId: input.organisationId }),
    ...(input.targetType === undefined ? {} : { targetType: input.targetType }),
    ...(input.targetId === undefined ? {} : { targetId: input.targetId }),
    ...(input.networkKey === undefined ? {} : { networkKey: input.networkKey }),
    ...(input.authenticationMethod === undefined
      ? {}
      : { authenticationMethod: input.authenticationMethod }),
    ...(input.mfaSatisfied === undefined ? {} : { mfaSatisfied: input.mfaSatisfied }),
    ...(input.freshAuthAgeSeconds === undefined
      ? {}
      : { freshAuthAgeSeconds: Math.floor(input.freshAuthAgeSeconds) }),
    occurredAt,
  });
}

export interface SecurityAuditSink {
  emit(event: SecurityAuditContext): Promise<void>;
}
