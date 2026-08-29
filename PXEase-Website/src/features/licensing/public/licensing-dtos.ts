import type { SensitiveResponsePolicy } from "@/lib/security/cache-policy";
import type { SecurityActionResult } from "@/lib/security/safe-problem";

import type {
  LicenceDeviceSummary,
  LicencePlan,
  LicenceState,
  MaskedLicenceSummary,
} from "../domain/licensing-types";

export type LicensingActionFailure = Exclude<
  SecurityActionResult<never>,
  Readonly<{ state: "success"; requestId: string; data: never }>
>;

export interface PrincipalLicenceCapabilities {
  /** Existing secret access; the action still requires fresh authentication and MFA. */
  readonly canReveal: boolean;
  /** Creates replacement authority, so degraded/grace states fail closed. */
  readonly canRotate: boolean;
  /** Owner-only destructive authority; organisation admins and members are false. */
  readonly canRevoke: boolean;
}

export type MaskedLicenceSummaryResult = SecurityActionResult<
  Readonly<{
    summary: MaskedLicenceSummary | null;
    capabilities: PrincipalLicenceCapabilities;
    responsePolicy: SensitiveResponsePolicy;
  }>
>;

export type LicenceDeviceListResult = SecurityActionResult<
  | Readonly<{
      licence: "present";
      devices: readonly LicenceDeviceSummary[];
      responsePolicy: SensitiveResponsePolicy;
    }>
  | Readonly<{
      licence: "absent";
      devices: readonly [];
      responsePolicy: SensitiveResponsePolicy;
    }>
>;

export interface OrganisationLicensingLinks {
  readonly licence?: "/account/licence";
  readonly devices?: "/account/devices";
}

export type OrganisationLicensingLinksResult = SecurityActionResult<
  Readonly<{
    organisationId: string;
    links: OrganisationLicensingLinks;
    responsePolicy: SensitiveResponsePolicy;
  }>
>;

export type RotateLicenceKeyResult = SecurityActionResult<
  Readonly<{
    outcome: "rotated" | "duplicate";
    summary: MaskedLicenceSummary;
    responsePolicy: SensitiveResponsePolicy;
  }>
>;

export type RevokeLicenceResult = SecurityActionResult<
  Readonly<{
    outcome: "revoked" | "already_revoked";
    responsePolicy: SensitiveResponsePolicy;
  }>
>;

export type DeactivateLicenceDeviceResult = SecurityActionResult<
  Readonly<{
    outcome: "deactivated" | "already_deactivated";
    deviceId: string;
    responsePolicy: SensitiveResponsePolicy;
  }>
>;

export type DownloadEntitlementDecision = "eligible" | "ineligible" | "revoked" | "degraded";

export type DownloadOwnerRelationship =
  | Readonly<{
      owner: "user";
      relationship: "self";
    }>
  | Readonly<{
      owner: "organisation";
      relationship: "verified_member";
      organisationId: string;
      membershipRequired: true;
    }>;

export interface DownloadCompatibilityConstraints {
  readonly productCodes: readonly string[];
  readonly releaseChannels: readonly string[];
  readonly architectures: readonly string[];
  readonly maximumMajorVersion: number | null;
  readonly updateCoverageEndsAt: string | null;
}

export interface DownloadEntitlementFreshness {
  readonly source:
    "keygen_reconciled_projection" | "bounded_signed_lease" | "provisioning_projection";
  readonly status: "fresh" | "stale_bounded" | "stale_blocked";
  readonly observedAt: string;
  readonly staleAfter: string;
}

export interface PrincipalDownloadEntitlement {
  readonly decision: DownloadEntitlementDecision;
  readonly canDownload: boolean;
  readonly reason:
    | "active"
    | "provisioning"
    | "past_due"
    | "expired"
    | "refunded"
    | "chargeback"
    | "revoked"
    | "manual_review"
    | "stale_projection";
  readonly licenceId: string;
  readonly plan: LicencePlan;
  readonly state: LicenceState;
  readonly ownerRelationship: DownloadOwnerRelationship;
  readonly compatibility: DownloadCompatibilityConstraints;
  readonly freshness: DownloadEntitlementFreshness;
}

export type PrincipalDownloadEntitlementResult = SecurityActionResult<
  Readonly<{
    entitlement: PrincipalDownloadEntitlement;
    responsePolicy: SensitiveResponsePolicy;
  }>
>;
