import type { SecurityActionResult } from "@/lib/security/safe-problem";

/**
 * Account-only presentation models.
 *
 * These are deliberately narrower than the W05/W13/W16-W18 DTOs. They model
 * fields rendered by W14 and never establish identity, ownership, entitlement,
 * or step-up authority. Server route adapters must derive them from the
 * canonical principal-scoped producer queries.
 */

export type IsoDateTime = string;

export type AccountReturnPath =
  | "/account"
  | "/account/profile"
  | "/account/licence"
  | "/account/devices"
  | "/account/downloads"
  | "/account/billing"
  | "/account/security";

export type AccountEntitlementState =
  | "pending_payment"
  | "paid_provisioning"
  | "trial"
  | "active"
  | "past_due_grace"
  | "cancel_scheduled"
  | "cancelled"
  | "expired"
  | "refunded"
  | "chargeback_hold"
  | "revoked"
  | "manual_review";

export type AccountDataAvailability = "ready" | "degraded" | "offline";

export interface SafeProblemViewModel {
  readonly title: string;
  readonly detail: string;
  readonly requestId: string;
  readonly retryable: boolean;
}

export interface EntitlementViewModel {
  readonly state: AccountEntitlementState;
  readonly planName: string;
  readonly commercialUseLabel: string;
  readonly accessStartsAt: IsoDateTime | null;
  readonly accessEndsAt: IsoDateTime | null;
  readonly updatesThrough: IsoDateTime | null;
  readonly activeActivations: number | null;
  readonly activationLimit: number | null;
}

export interface CompactLicenceViewModel {
  readonly state:
    | "provisioning"
    | "active"
    | "past_due_grace"
    | "cancel_scheduled"
    | "expired"
    | "refunded"
    | "chargeback_hold"
    | "revoked"
    | "manual_review"
    | "unavailable";
  readonly maskedKey: string | null;
  readonly policyLabel: string | null;
}

export interface CompactReleaseViewModel {
  readonly availability:
    | "available"
    | "paused"
    | "recalled"
    | "no_compatible_release"
    | "ineligible"
    | "degraded";
  readonly version: string | null;
  readonly publishedAt: IsoDateTime | null;
}

export interface AccountOverviewViewModel {
  readonly displayName: string;
  readonly maskedEmail: string;
  readonly availability: AccountDataAvailability;
  readonly entitlement: EntitlementViewModel | null;
  readonly licence: CompactLicenceViewModel | null;
  readonly release: CompactReleaseViewModel | null;
  readonly problem: SafeProblemViewModel | null;
}

export interface AccountProfileViewModel {
  readonly displayName: string;
  readonly maskedEmail: string;
  readonly locale: string | null;
  readonly emailVerified: boolean;
  readonly productUpdatesEnabled: boolean;
  readonly securityNoticesRequired: true;
  readonly availability: AccountDataAvailability;
  readonly problem: SafeProblemViewModel | null;
}

export interface LicenceViewModel {
  readonly availability: AccountDataAvailability;
  readonly state:
    | "provisioning"
    | "active"
    | "past_due_grace"
    | "cancel_scheduled"
    | "expired"
    | "refunded"
    | "chargeback_hold"
    | "revoked"
    | "manual_review"
    | "unavailable";
  readonly planName: string | null;
  readonly maskedKey: string | null;
  readonly policyLabel: string | null;
  readonly issuedAt: IsoDateTime | null;
  readonly expiresAt: IsoDateTime | null;
  readonly updatesThrough: IsoDateTime | null;
  readonly activeActivations: number;
  readonly activationLimit: number;
  readonly lastReconciledAt: IsoDateTime | null;
  readonly revealAllowed: boolean;
  readonly rotateAllowed: boolean;
  readonly problem: SafeProblemViewModel | null;
}

export interface DeviceViewModel {
  readonly id: string;
  readonly requestKey: string;
  readonly label: string;
  readonly platform: string;
  readonly architecture: string;
  readonly activatedAt: IsoDateTime;
  readonly lastSeenAt: IsoDateTime | null;
  readonly state:
    "active" | "deactivating" | "deactivated" | "blocked" | "unknown";
  readonly isCurrentDevice: boolean | null;
  readonly canDeactivate: boolean;
}

export interface DevicesViewModel {
  readonly availability: AccountDataAvailability;
  readonly activeCount: number;
  readonly activationLimit: number;
  readonly devices: readonly DeviceViewModel[];
  readonly problem: SafeProblemViewModel | null;
}

export interface DownloadArtifactViewModel {
  readonly releaseId: string;
  readonly version: string;
  readonly build: string | null;
  readonly publishedAt: IsoDateTime;
  readonly supportedMacOS: string;
  readonly architectures: readonly string[];
  readonly sizeBytes: number;
  readonly sha256: string;
  readonly verificationLabel: string;
  readonly releaseNotesPath: string;
}

export interface DownloadsViewModel {
  readonly availability: AccountDataAvailability;
  readonly releaseState:
    | "available"
    | "paused"
    | "recalled"
    | "no_compatible_release"
    | "ineligible"
    | "degraded";
  readonly reason: string;
  readonly artifacts: readonly DownloadArtifactViewModel[];
  readonly problem: SafeProblemViewModel | null;
}

export interface BillingHistoryItemViewModel {
  readonly id: string;
  readonly reference: string;
  readonly description: string;
  readonly issuedAt: IsoDateTime;
  readonly total: string;
  readonly status:
    "paid" | "completed" | "refunded" | "partially_refunded" | "disputed";
  readonly invoiceAvailable: boolean;
}

export interface PlanChangeOptionViewModel {
  readonly id: string;
  readonly value: string;
  readonly label: string;
  readonly description: string;
  readonly disabled: boolean;
}

export interface PlanChangePreviewViewModel {
  /** Canonical public offer code only; W16 re-derives ownership and price. */
  readonly targetOffer: string;
  readonly targetLabel: string;
  readonly chargeNow: string | null;
  readonly chargeNowTaxDisclosure: string | null;
  readonly nextCharge: string | null;
  readonly nextChargeAt: IsoDateTime | null;
  readonly nextChargeTaxDisclosure: string | null;
  readonly effectiveAt: IsoDateTime;
  readonly expiresAt: IsoDateTime;
}

export interface CancellationPreviewViewModel {
  readonly accessEndsAt: IsoDateTime;
  readonly effectiveAt: IsoDateTime;
  readonly expiresAt: IsoDateTime;
}

export interface BillingViewModel {
  readonly availability: AccountDataAvailability;
  readonly planName: string | null;
  readonly status:
    | "unavailable"
    | "none"
    | "trial"
    | "active"
    | "past_due"
    | "paused"
    | "cancel_scheduled"
    | "cancelled"
    | "refunded"
    | "manual_review";
  readonly recurringTotal: string | null;
  readonly billingInterval: string | null;
  readonly renewsAt: IsoDateTime | null;
  readonly accessEndsAt: IsoDateTime | null;
  readonly canOpenPortal: boolean;
  readonly canChangePlan: boolean;
  readonly canCancel: boolean;
  readonly history: readonly BillingHistoryItemViewModel[];
  readonly planChangeOptions: readonly PlanChangeOptionViewModel[];
  readonly problem: SafeProblemViewModel | null;
}

export interface SessionViewModel {
  readonly id: string;
  readonly label: string;
  readonly browser: string;
  readonly platform: string;
  readonly approximateLocation: string | null;
  readonly firstSeenAt: IsoDateTime;
  readonly lastSeenAt: IsoDateTime;
  readonly expiresAt: IsoDateTime;
  readonly isCurrent: boolean;
}

export interface PasskeyViewModel {
  readonly id: string;
  readonly label: string;
  readonly createdAt: IsoDateTime;
  readonly lastUsedAt: IsoDateTime | null;
}

export interface SecurityViewModel {
  readonly availability: AccountDataAvailability;
  readonly passwordConfigured: boolean | null;
  readonly totpEnabled: boolean | null;
  readonly recoveryCodesRemaining: number | null;
  readonly passkeys: readonly PasskeyViewModel[];
  readonly sessions: readonly SessionViewModel[];
  readonly problem: SafeProblemViewModel | null;
}

export type StepUpRequirement = "fresh_auth" | "mfa" | "fresh_auth_and_mfa";

export interface AccountActionSuccess {
  readonly completed: true;
}

export type AccountActionResult<T = AccountActionSuccess> =
  SecurityActionResult<T>;

export type AccountFormAction<T = AccountActionSuccess> = (
  previousState: AccountActionResult<T> | null,
  formData: FormData,
) => Promise<AccountActionResult<T>>;
