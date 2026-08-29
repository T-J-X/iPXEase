// cspell:words upserted

import type { AuthenticatedPrincipal, FreshAuthContext, PrincipalScopedQuery } from "./auth";
import type { EntitlementId } from "./billing";
import type { ActionResult } from "./problem";
import type {
  DeploymentEnvironment,
  IsoDateTime,
  OperationId,
  OwnerRef,
  RequestId,
  Sha256Digest,
  UUID,
  VersionedProjection,
} from "./shared";

export type LicenceId = UUID & { readonly __licenceId: true };
export type ActivationId = UUID & { readonly __activationId: true };

export const LICENCE_STATES = [
  "provisioning",
  "active",
  "suspended",
  "expired",
  "revoked",
  "manual_review",
] as const;
export type LicenceState = (typeof LICENCE_STATES)[number];

export const ACTIVATION_STATES = [
  "pending",
  "active",
  "deactivating",
  "deactivated",
  "revoked",
  "manual_review",
] as const;
export type ActivationState = (typeof ACTIVATION_STATES)[number];

export type LicencePlan = "trial" | "personal" | "pro" | "business";

export type LicenceVersionScope =
  Readonly<{ kind: "current_major"; majorVersion: number }> | Readonly<{ kind: "continuous" }>;

export type OfflineLicenceEntitlement =
  | Readonly<{ mode: "none" }>
  | Readonly<{ mode: "bounded"; maxOfflineSeconds: number }>
  | Readonly<{
      mode: "signed_file_optional";
      maxOfflineSeconds: number;
    }>;

export type LicencePolicySemantics =
  | Readonly<{
      plan: "trial";
      use: "evaluation";
      expiresAt: IsoDateTime;
      versionScope: LicenceVersionScope;
      updateCoverageEndsAt: IsoDateTime;
      offline: OfflineLicenceEntitlement;
    }>
  | Readonly<{
      plan: "personal";
      use: "personal_non_commercial";
      versionScope: Readonly<{ kind: "current_major"; majorVersion: number }>;
      updateCoverageEndsAt: IsoDateTime;
      offline: OfflineLicenceEntitlement;
    }>
  | Readonly<{
      plan: "pro";
      use: "commercial";
      expiresAt: IsoDateTime;
      versionScope: Readonly<{ kind: "continuous" }>;
      offline: OfflineLicenceEntitlement;
    }>
  | Readonly<{
      plan: "business";
      use: "organisation_commercial";
      expiresAt: IsoDateTime;
      versionScope: Readonly<{ kind: "continuous" }>;
      offline: OfflineLicenceEntitlement;
    }>;

export interface LicenceProvisioningSource {
  readonly provider: "paddle" | "internal";
  readonly eventId: string;
  readonly projectionVersion: bigint;
  readonly occurredAt: IsoDateTime;
  readonly resourceUpdatedAt?: IsoDateTime;
}

export interface MaskedLicenceDto {
  readonly displayValue: string;
  readonly suffix: string;
  readonly revealAllowed: boolean;
}

export interface DeviceActivationDto {
  readonly id: ActivationId;
  readonly label: string;
  readonly platform: "macos";
  readonly architecture: "arm64" | "x86_64" | "universal" | "unknown";
  readonly state: ActivationState;
  readonly activatedAt: IsoDateTime;
  readonly lastSeenAt?: IsoDateTime;
  readonly deactivatedAt?: IsoDateTime;
  readonly isCurrentDevice: boolean;
}

export interface LicenceSummaryDto extends VersionedProjection {
  readonly id: LicenceId;
  readonly state: LicenceState;
  readonly maskedKey: MaskedLicenceDto;
  readonly entitlementId: EntitlementId;
  readonly activationLimit: number;
  readonly activeActivationCount: number;
  readonly expiresAt?: IsoDateTime;
  readonly devices: readonly DeviceActivationDto[];
  readonly provisioningDelayed: boolean;
}

export interface GetLicenceSummaryQuery extends PrincipalScopedQuery {}

export interface RevealLicenceKeyCommand {
  readonly principal: AuthenticatedPrincipal;
  readonly licenceId: LicenceId;
  readonly freshAuth: FreshAuthContext;
  readonly requestId: RequestId;
}

/** The secret is delivered out-of-band in a no-store response, not represented here. */
export interface LicenceDisclosureDto {
  readonly disclosureId: OperationId;
  readonly delivery: "one_time_no_store_response";
  readonly expiresAt: IsoDateTime;
}

export type RevealLicenceKeyResult = ActionResult<LicenceDisclosureDto>;

export interface DeactivateDeviceCommand {
  readonly principal: AuthenticatedPrincipal;
  readonly activationId: ActivationId;
  readonly freshAuth: FreshAuthContext;
  readonly requestId: RequestId;
}

export type DeactivateDeviceResult = ActionResult<DeviceActivationDto>;

export interface RenameDeviceCommand {
  readonly principal: AuthenticatedPrincipal;
  readonly activationId: ActivationId;
  readonly label: string;
}

export type RenameDeviceResult = ActionResult<DeviceActivationDto>;

export const KEYGEN_LICENSING_EVENT_TYPES = [
  "license.created",
  "license.updated",
  "license.suspended",
  "license.reinstated",
  "license.revoked",
  "license.deleted",
  "license.expiring-soon",
  "license.expired",
  "machine.created",
  "machine.updated",
  "machine.deleted",
  "machine.heartbeat.ping",
  "machine.heartbeat.dead",
  "machine.heartbeat.resurrected",
] as const;
export type KeygenLicensingEventType = (typeof KEYGEN_LICENSING_EVENT_TYPES)[number];

/**
 * Verified, redacted Keygen event. `resourceUpdatedAt` is the payload resource's
 * `attributes.updated`, not the webhook delivery row's retry/status timestamp.
 */
export interface KeygenLicensingEvent {
  readonly provider: "keygen";
  readonly environment: DeploymentEnvironment;
  readonly providerEventId: string;
  readonly idempotencyTokenDigest: Sha256Digest;
  readonly eventType: KeygenLicensingEventType;
  readonly occurredAt: IsoDateTime;
  readonly resourceType: "license" | "machine";
  readonly resourceId: string;
  readonly resourceUpdatedAt?: IsoDateTime;
  readonly payloadDigest: Sha256Digest;
  readonly owner?: OwnerRef;
  readonly receivedAt: IsoDateTime;
}

export type LicensingProjectionEvent =
  | Readonly<{
      kind: "licence_upserted";
      licenceId: LicenceId;
      owner: OwnerRef;
      state: LicenceState;
      providerEventId: string;
      resourceUpdatedAt: IsoDateTime;
      projectionVersion: bigint;
    }>
  | Readonly<{
      kind: "activation_upserted";
      licenceId: LicenceId;
      activationId: ActivationId;
      state: ActivationState;
      providerEventId: string;
      resourceUpdatedAt: IsoDateTime;
      projectionVersion: bigint;
    }>
  | Readonly<{
      kind: "licensing_reconciliation_requested";
      licenceId?: LicenceId;
      reason: "missing_resource_version" | "projection_gap" | "provider_drift";
      requestedAt: IsoDateTime;
    }>;

interface ProvisionLicenceCommandBase {
  readonly entitlementId: EntitlementId;
  readonly environment: DeploymentEnvironment;
  readonly policyKey: string;
  readonly activationLimit: number;
  readonly provisioningKey: string;
  readonly policy: LicencePolicySemantics;
  readonly source: LicenceProvisioningSource;
  readonly expectedProjectionVersion: bigint;
  readonly requestId: RequestId;
}

/** Ownership and plan pairing is established by trusted entitlement projection. */
export type ProvisionLicenceCommand =
  | (ProvisionLicenceCommandBase &
      Readonly<{
        owner: Extract<OwnerRef, { kind: "user" }>;
        policy: Extract<LicencePolicySemantics, { plan: "trial" | "personal" | "pro" }>;
      }>)
  | (ProvisionLicenceCommandBase &
      Readonly<{
        owner: Extract<OwnerRef, { kind: "organization" }>;
        policy: Extract<LicencePolicySemantics, { plan: "business" }>;
      }>);
