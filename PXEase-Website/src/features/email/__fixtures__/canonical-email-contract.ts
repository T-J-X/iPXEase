// integration-seam: Phase A test-only double for W05's missing EmailIntent.
export type IsoDateTime = string & { readonly __isoDateTime: true };
export type Sha256Digest = string & { readonly __sha256Digest: true };

export type EmailIntentKind =
  | "verification_requested"
  | "password_reset_requested"
  | "password_reset_completed"
  | "password_changed"
  | "email_change_requested"
  | "email_change_completed"
  | "passkey_added"
  | "passkey_removed"
  | "mfa_enabled"
  | "mfa_disabled"
  | "recovery_codes_regenerated"
  | "recovery_code_used"
  | "suspicious_sign_in"
  | "sessions_revoked"
  | "organisation_invitation_created"
  | "organisation_invitation_accepted"
  | "organisation_invitation_revoked"
  | "organisation_member_role_changed"
  | "organisation_member_removed"
  | "organisation_ownership_transferred"
  | "purchase_confirmed"
  | "provisioning_delayed"
  | "provisioning_completed"
  | "renewal_upcoming"
  | "renewal_completed"
  | "past_due"
  | "cancellation_scheduled"
  | "cancellation_completed"
  | "refund"
  | "licence_rotated"
  | "licence_revoked"
  | "device_activated"
  | "device_deactivated"
  | "release_available"
  | "download_ready"
  | "release_recalled"
  | "support_acknowledgement"
  | "marketing_double_opt_in"
  | "marketing_preference_confirmation";

export interface PurposeBoundActionReference {
  readonly purpose:
    | "verify_email"
    | "reset_password"
    | "confirm_email_change"
    | "accept_organisation_invitation"
    | "manage_billing"
    | "download_release"
    | "confirm_marketing_opt_in";
  readonly referenceId: string;
  readonly expiresAt: IsoDateTime;
}

interface SecurityChangePresentation {
  readonly deviceLabel?: string;
  readonly approximateLocation?: string;
}

interface PlanPresentation {
  readonly planName: string;
}

interface DevicePresentation {
  readonly deviceLabel: string;
  readonly platform: "macOS";
  readonly occurredFrom?: string;
}

export interface EmailPresentationByKind {
  readonly verification_requested: Readonly<{ requestedFrom?: string }>;
  readonly password_reset_requested: SecurityChangePresentation;
  readonly password_reset_completed: SecurityChangePresentation;
  readonly password_changed: SecurityChangePresentation;
  readonly email_change_requested: Readonly<{ maskedNewEmail: string }>;
  readonly email_change_completed: Readonly<{ maskedOldEmail: string; maskedNewEmail: string }>;
  readonly passkey_added: Readonly<{ passkeyName: string }>;
  readonly passkey_removed: Readonly<{ passkeyName: string }>;
  readonly mfa_enabled: Readonly<{ method: "authenticator_app" }>;
  readonly mfa_disabled: Readonly<{ method: "authenticator_app" }>;
  readonly recovery_codes_regenerated: Readonly<{ remainingCount: number }>;
  readonly recovery_code_used: Readonly<{ remainingCount: number }>;
  readonly suspicious_sign_in: SecurityChangePresentation;
  readonly sessions_revoked: Readonly<{ revokedCount: number }>;
  readonly organisation_invitation_created: Readonly<{
    organisationDisplayName: string;
    inviterDisplayName?: string;
    roleLabel: string;
  }>;
  readonly organisation_invitation_accepted: Readonly<{
    organisationDisplayName: string;
    memberDisplayName: string;
  }>;
  readonly organisation_invitation_revoked: Readonly<{ organisationDisplayName: string }>;
  readonly organisation_member_role_changed: Readonly<{
    organisationDisplayName: string;
    roleLabel: string;
  }>;
  readonly organisation_member_removed: Readonly<{ organisationDisplayName: string }>;
  readonly organisation_ownership_transferred: Readonly<{
    organisationDisplayName: string;
    recipientRole: "previous_owner" | "new_owner";
  }>;
  readonly purchase_confirmed: PlanPresentation &
    Readonly<{ totalDisplay: string; receiptAvailable: boolean }>;
  readonly provisioning_delayed: PlanPresentation & Readonly<{ statusReference: string }>;
  readonly provisioning_completed: PlanPresentation;
  readonly renewal_upcoming: PlanPresentation &
    Readonly<{ renewalDate: string; totalDisplay?: string }>;
  readonly renewal_completed: PlanPresentation & Readonly<{ totalDisplay: string }>;
  readonly past_due: PlanPresentation & Readonly<{ retryDate?: string }>;
  readonly cancellation_scheduled: PlanPresentation & Readonly<{ accessEndsOn: string }>;
  readonly cancellation_completed: PlanPresentation & Readonly<{ accessEndedOn: string }>;
  readonly refund: PlanPresentation & Readonly<{ amountDisplay: string }>;
  readonly licence_rotated: PlanPresentation & Readonly<{ maskedLicence: string }>;
  readonly licence_revoked: PlanPresentation & Readonly<{ maskedLicence: string }>;
  readonly device_activated: DevicePresentation;
  readonly device_deactivated: DevicePresentation;
  readonly release_available: Readonly<{ version: string; minimumMacOS: string }>;
  readonly download_ready: Readonly<{
    version: string;
    fileName: string;
    sizeDisplay: string;
  }>;
  readonly release_recalled: Readonly<{ version: string; publicNoticeReference: string }>;
  readonly support_acknowledgement: Readonly<{
    supportReference: string;
    categoryLabel: string;
  }>;
  readonly marketing_double_opt_in: Readonly<{ preferenceLabel: string }>;
  readonly marketing_preference_confirmation: Readonly<{
    preferenceLabel: string;
    enabled: boolean;
  }>;
}

export interface EmailIntentBase<Kind extends EmailIntentKind> {
  readonly id: string;
  readonly kind: Kind;
  readonly recipient: { readonly address: string; readonly displayName?: string };
  readonly locale: string;
  readonly occurredAt: IsoDateTime;
  readonly expiresAt?: IsoDateTime;
  readonly action?: PurposeBoundActionReference;
  readonly dedupeKeyDigest: Sha256Digest;
  readonly presentation: EmailPresentationByKind[Kind];
}

export type EmailIntent = {
  readonly [Kind in EmailIntentKind]: EmailIntentBase<Kind>;
}[EmailIntentKind];

export type EmailSendResult =
  | {
      readonly status: "accepted";
      readonly providerMessageId?: string;
      readonly acceptedAt?: IsoDateTime;
    }
  | { readonly status: "deduplicated" }
  | {
      readonly status: "rejected_retryable";
      readonly safeErrorCode?: string;
      readonly retryAfter?: IsoDateTime;
    }
  | { readonly status: "rejected_permanent"; readonly safeErrorCode?: string }
  | { readonly status: "expired" };

/** Constructs compile-time brands only for synthetic Phase A contract fixtures. */
export function testOnlyCanonicalString<Value extends string>(
  value: string,
  _typeWitness?: Value,
): Value {
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- Brand construction is isolated to this test-only double.
  return value as Value;
}
