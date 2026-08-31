import type { SecurityPermission } from "./authorize";

/** Fresh-auth and MFA policy. Better Auth integration belongs to W13. */

export const FRESH_AUTH_WINDOW_SECONDS = 15 * 60;
export const ELEVATED_RISK_FRESH_AUTH_WINDOW_SECONDS = 5 * 60;

export const SENSITIVE_OPERATIONS = Object.freeze([
  "licence.reveal",
  "licence.rotate_or_revoke",
  "device.deactivate",
  "account.change_email",
  "account.change_password",
  "account.manage_passkeys",
  "account.manage_sessions",
  "account.manage_totp",
  "account.generate_recovery_codes",
  "billing.change_subscription",
  "organisation.transfer_ownership",
  "organisation.delete",
  "account.export_or_delete",
] as const);

export type SensitiveOperation = (typeof SENSITIVE_OPERATIONS)[number];
export type MfaRequirement = "required" | "if_enrolled" | "risk_based";

export interface StepUpRequirement {
  readonly freshWithinSeconds: number;
  readonly mfa: MfaRequirement;
}

const REQUIRED_MFA: StepUpRequirement = Object.freeze({
  freshWithinSeconds: FRESH_AUTH_WINDOW_SECONDS,
  mfa: "required",
});

const ENROLLED_MFA: StepUpRequirement = Object.freeze({
  freshWithinSeconds: FRESH_AUTH_WINDOW_SECONDS,
  mfa: "if_enrolled",
});

const RISK_MFA: StepUpRequirement = Object.freeze({
  freshWithinSeconds: FRESH_AUTH_WINDOW_SECONDS,
  mfa: "risk_based",
});

export const STEP_UP_REQUIREMENTS = Object.freeze({
  "licence.reveal": REQUIRED_MFA,
  "licence.rotate_or_revoke": REQUIRED_MFA,
  "device.deactivate": RISK_MFA,
  "account.change_email": ENROLLED_MFA,
  "account.change_password": ENROLLED_MFA,
  "account.manage_passkeys": ENROLLED_MFA,
  "account.manage_sessions": ENROLLED_MFA,
  "account.manage_totp": ENROLLED_MFA,
  "account.generate_recovery_codes": REQUIRED_MFA,
  "billing.change_subscription": RISK_MFA,
  "organisation.transfer_ownership": REQUIRED_MFA,
  "organisation.delete": REQUIRED_MFA,
  "account.export_or_delete": REQUIRED_MFA,
} satisfies Readonly<Record<SensitiveOperation, StepUpRequirement>>);

export const ORGANISATION_MFA_ENROLMENT_PERMISSIONS = Object.freeze([
  "organisation:update",
  "members:invite",
  "members:remove",
  "members:role:update",
  "organisation:transfer",
  "organisation:delete",
] as const satisfies readonly SecurityPermission[]);

export type OrganisationMfaEnrolmentPermission =
  (typeof ORGANISATION_MFA_ENROLMENT_PERMISSIONS)[number];

const ORGANISATION_MFA_ENROLMENT_PERMISSION_SET: ReadonlySet<SecurityPermission> = new Set(
  ORGANISATION_MFA_ENROLMENT_PERMISSIONS,
);

export type MfaEnrolmentDecision =
  Readonly<{ allowed: true }> | Readonly<{ allowed: false; requirement: "mfa_enrolment" }>;

/**
 * Organisation administration requires an enrolled factor independently of
 * whether the individual operation also requires a fresh MFA assertion.
 */
export function evaluateOrganisationMfaEnrolment(
  permission: SecurityPermission,
  mfaEnrolled: boolean,
): MfaEnrolmentDecision {
  if (ORGANISATION_MFA_ENROLMENT_PERMISSION_SET.has(permission) && !mfaEnrolled) {
    return Object.freeze({ allowed: false, requirement: "mfa_enrolment" });
  }
  return Object.freeze({ allowed: true });
}

export interface AuthenticationAssurance {
  /** Epoch milliseconds from server-verified session evidence, never client input. */
  readonly primaryAuthenticatedAt: number;
  /** Epoch milliseconds for the latest verified second factor in this session. */
  readonly mfaAuthenticatedAt?: number;
  readonly mfaEnrolled: boolean;
  readonly risk: "normal" | "elevated";
}

export type StepUpDecision =
  | Readonly<{
      allowed: true;
      operation: SensitiveOperation;
      freshAgeSeconds: number;
      mfaSatisfied: boolean;
    }>
  | Readonly<{
      allowed: false;
      operation: SensitiveOperation;
      requirement: "fresh_auth" | "mfa";
      maxAgeSeconds: number;
    }>;

function ageInSeconds(now: number, timestamp: number): number {
  if (!Number.isFinite(now) || !Number.isFinite(timestamp) || timestamp > now)
    return Number.POSITIVE_INFINITY;
  return (now - timestamp) / 1_000;
}

export function getStepUpRequirement(operation: SensitiveOperation): StepUpRequirement {
  return STEP_UP_REQUIREMENTS[operation];
}

export function evaluateStepUp(
  operation: SensitiveOperation,
  assurance: AuthenticationAssurance,
  now = Date.now(),
): StepUpDecision {
  const configured = STEP_UP_REQUIREMENTS[operation];
  if (assurance.risk !== "normal" && assurance.risk !== "elevated") {
    return Object.freeze({
      allowed: false,
      operation,
      requirement: "fresh_auth",
      maxAgeSeconds: ELEVATED_RISK_FRESH_AUTH_WINDOW_SECONDS,
    });
  }
  const maxAgeSeconds =
    assurance.risk === "elevated"
      ? Math.min(configured.freshWithinSeconds, ELEVATED_RISK_FRESH_AUTH_WINDOW_SECONDS)
      : configured.freshWithinSeconds;
  const freshAgeSeconds = ageInSeconds(now, assurance.primaryAuthenticatedAt);

  if (freshAgeSeconds > maxAgeSeconds) {
    return Object.freeze({
      allowed: false,
      operation,
      requirement: "fresh_auth",
      maxAgeSeconds,
    });
  }

  const mfaRequired =
    configured.mfa === "required" ||
    (configured.mfa === "if_enrolled" && assurance.mfaEnrolled) ||
    (configured.mfa === "risk_based" && assurance.risk === "elevated");
  const mfaAgeSeconds =
    assurance.mfaEnrolled &&
    assurance.mfaAuthenticatedAt !== undefined &&
    assurance.mfaAuthenticatedAt >= assurance.primaryAuthenticatedAt
      ? ageInSeconds(now, assurance.mfaAuthenticatedAt)
      : Number.POSITIVE_INFINITY;

  if (mfaRequired && mfaAgeSeconds > maxAgeSeconds) {
    return Object.freeze({
      allowed: false,
      operation,
      requirement: "mfa",
      maxAgeSeconds,
    });
  }

  return Object.freeze({
    allowed: true,
    operation,
    freshAgeSeconds,
    mfaSatisfied: Number.isFinite(mfaAgeSeconds) && mfaAgeSeconds <= maxAgeSeconds,
  });
}

export class StepUpPolicyError extends Error {
  override readonly name = "StepUpPolicyError";
  readonly decision: Extract<StepUpDecision, { allowed: false }>;

  constructor(decision: Extract<StepUpDecision, { allowed: false }>) {
    super("Additional authentication is required");
    this.decision = decision;
  }
}

export function requireStepUp(decision: StepUpDecision): void {
  if (!decision.allowed) throw new StepUpPolicyError(decision);
}
