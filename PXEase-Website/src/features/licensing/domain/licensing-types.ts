export const LICENCE_PLANS = ["trial", "personal", "pro", "business"] as const;

export type LicencePlan = (typeof LICENCE_PLANS)[number];

export const LICENCE_STATES = [
  "paid_provisioning",
  "active",
  "past_due_grace",
  "cancel_scheduled",
  "expired",
  "refunded",
  "chargeback_hold",
  "revoked",
  "manual_review",
] as const;

export type LicenceState = (typeof LICENCE_STATES)[number];

export type LicenceOwnerReference =
  Readonly<{ kind: "user"; id: string }> | Readonly<{ kind: "organisation"; id: string }>;

export interface EntitlementProjection {
  readonly entitlementId: string;
  readonly sourceEventId: string;
  readonly sourceOccurredAt: string;
  readonly sourceVersion: string;
  readonly owner: LicenceOwnerReference;
  readonly plan: LicencePlan;
  readonly state: LicenceState;
  readonly validFrom: string;
  readonly validUntil: string | null;
  readonly currentMajorVersion: number | null;
  readonly maxDevices: number;
  readonly offlineAccess: boolean;
}

export interface KeygenLicenceProjection {
  readonly externalLicenceId: string;
  readonly externalPolicyId: string;
  /** Null when Keygen correctly omits bearer-key material from ordinary reads. */
  readonly keySuffix: string | null;
  readonly status: string;
  readonly suspended: boolean;
  readonly expiresAt: string | null;
  readonly maxDevices: number;
  readonly createdAt: string;
  readonly updatedAt: string;
}

export interface MaskedLicenceSummary {
  readonly licenceId: string;
  readonly plan: LicencePlan;
  readonly state: LicenceState;
  readonly maskedKey: string | null;
  readonly issuedAt: string | null;
  readonly expiresAt: string | null;
  readonly updateCoverageEndsAt: string | null;
  readonly maxDevices: number;
  readonly activeDevices: number;
  readonly offlineAccess: boolean;
  readonly provisioningMessage: string | null;
  readonly lastReconciledAt: string | null;
}

export interface LicenceDeviceSummary {
  readonly deviceId: string;
  readonly label: string;
  readonly platform: string | null;
  readonly architecture: string | null;
  readonly activatedAt: string;
  readonly lastSeenAt: string | null;
  readonly status: "active" | "deactivating" | "deactivated" | "unknown";
  readonly isCurrentDevice: boolean | null;
}

export interface SignedLicenceMaterial {
  readonly certificate: string;
  readonly algorithm:
    | "base64+ed25519"
    | "base64+ecdsa-p256"
    | "base64+rsa-pss-sha256"
    | "base64+rsa-sha256"
    | "aes-256-gcm+ed25519"
    | "aes-256-gcm+ecdsa-p256"
    | "aes-256-gcm+rsa-pss-sha256"
    | "aes-256-gcm+rsa-sha256";
  readonly includedRelationships: readonly string[];
  readonly issuedAt: string;
  readonly expiresAt: string;
  /** Paid entitlement/cancellation boundary that signed material must not exceed. */
  readonly entitlementEndsAt: string;
  readonly ttlSeconds: number;
}
