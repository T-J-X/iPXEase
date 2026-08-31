// cspell:words dtos

import { enforceLicensingServerOnly } from "../server/only";
enforceLicensingServerOnly();

import type { AuthorizationPrincipal, ObjectAuthorizationContext } from "@/lib/security/authorize";
import type { AuthenticationAssurance } from "@/lib/security/fresh-auth";
import type { RateLimitOperation, RateLimitSubjects } from "@/lib/security/rate-limit";
import type { SecurityFailure } from "@/lib/security/safe-problem";
import type { SensitiveResponseKind } from "@/lib/security/cache-policy";
import type { SecurityAuditContext } from "@/lib/security/audit";
import type { IsoDateTime } from "@/contracts/shared";

import type {
  EntitlementProjection,
  KeygenLicenceProjection,
  LicenceDeviceSummary,
  LicenceOwnerReference,
  MaskedLicenceSummary,
  SignedLicenceMaterial,
} from "../domain/licensing-types";
import type {
  DownloadCompatibilityConstraints,
  DownloadEntitlementFreshness,
} from "../public/licensing-dtos";

export interface AuthenticatedLicensingSecurityContext {
  readonly principal: AuthorizationPrincipal;
  readonly assurance: AuthenticationAssurance;
}

export type LicensingSessionResolution =
  | Readonly<{
      authenticated: true;
      context: AuthenticatedLicensingSecurityContext;
    }>
  | Readonly<{
      authenticated: false;
      failure: Extract<SecurityFailure, "unauthenticated" | "session_expired">;
    }>;

/**
 * W13/request adapter. Implementations derive all facts from the active server
 * request; browser callers never supply principals, roles, assurance, or rate
 * subjects.
 */
export interface LicensingRequestSecurityProvider {
  getRequestId(): Promise<string>;
  verifySensitiveTransport(
    input: Readonly<{
      responseKind: SensitiveResponseKind;
      mutation: boolean;
    }>,
  ): Promise<Readonly<{ allowed: true }> | Readonly<{ allowed: false; failure: SecurityFailure }>>;
  getRateLimitSubjects(operation: RateLimitOperation): Promise<RateLimitSubjects>;
  resolveCurrentPrincipal(): Promise<LicensingSessionResolution>;
}

export interface PrincipalLicenceRecord {
  readonly licenceId: string;
  readonly owner: LicenceOwnerReference;
  readonly authorization: ObjectAuthorizationContext;
  readonly externalLicenceId: string;
  readonly summary: MaskedLicenceSummary;
}

export interface PrincipalDeviceRecord {
  readonly licenceId: string;
  readonly owner: LicenceOwnerReference;
  readonly authorization: ObjectAuthorizationContext;
  readonly device: LicenceDeviceSummary;
  readonly externalMachineId: string;
}

export interface PrincipalLicensingReadStore {
  /** Must be a tenant/subject-scoped query, never a global lookup then filter. */
  readCurrentLicenceForPrincipal(
    principal: AuthorizationPrincipal,
  ): Promise<PrincipalLicenceRecord | null>;
  listDevicesForPrincipal(principal: AuthorizationPrincipal): Promise<Readonly<{
    authorization: ObjectAuthorizationContext;
    devices: readonly LicenceDeviceSummary[];
  }> | null>;
  readDeviceForPrincipal(
    principal: AuthorizationPrincipal,
    deviceId: string,
  ): Promise<PrincipalDeviceRecord | null>;
}

export interface LicensingNotificationIntent {
  readonly eventKey: string;
  readonly event: "licence_rotated" | "licence_revoked" | "device_deactivated";
  readonly licenceId: string;
  readonly actorSubjectId: string;
  readonly organisationId?: string;
  readonly occurredAt: string;
}

export type RotationClaim =
  | Readonly<{
      status: "acquired";
      operationId: string;
      current: PrincipalLicenceRecord;
      entitlement: EntitlementProjection;
    }>
  | Readonly<{ status: "duplicate"; summary: MaskedLicenceSummary }>
  | Readonly<{ status: "busy" }>
  | Readonly<{ status: "payload_mismatch" }>;

export interface LicenceRotationStore {
  claim(
    input: Readonly<{
      principal: AuthorizationPrincipal;
      licenceId: string;
      requestKey: string;
    }>,
  ): Promise<RotationClaim>;
  recordSuccessor(
    input: Readonly<{
      operationId: string;
      successor: KeygenLicenceProjection;
    }>,
  ): Promise<void>;
  complete(
    input: Readonly<{
      operationId: string;
      predecessorExternalLicenceId: string;
      successor: KeygenLicenceProjection;
      /** Must be inserted in the same transaction as operation completion. */
      notification: LicensingNotificationIntent;
      /** Must be inserted in that same transaction for durable dispatch. */
      audit: SecurityAuditContext;
    }>,
  ): Promise<MaskedLicenceSummary>;
  queue(
    input: Readonly<{
      operationId: string;
      reason: "vendor_unavailable" | "ambiguous_create" | "predecessor_revoke_pending";
      retryAt: IsoDateTime;
    }>,
  ): Promise<void>;
  markManualReview(
    input: Readonly<{
      operationId: string;
      externalLicenceIds: readonly string[];
      reason:
        "duplicate_successors" | "predecessor_revoke_unconfirmed" | "successor_policy_mismatch";
    }>,
  ): Promise<void>;
}

export type RevocationClaim =
  | Readonly<{
      status: "acquired";
      operationId: string;
      current: PrincipalLicenceRecord;
    }>
  | Readonly<{
      status: "duplicate";
      disposition: "revoked" | "already_revoked";
    }>
  | Readonly<{ status: "busy" }>
  | Readonly<{ status: "payload_mismatch" }>;

export interface LicenceRevocationStore {
  claim(
    input: Readonly<{
      principal: AuthorizationPrincipal;
      licenceId: string;
      requestKey: string;
    }>,
  ): Promise<RevocationClaim>;
  complete(
    input: Readonly<{
      operationId: string;
      disposition: "revoked" | "already_revoked";
      /** Must be inserted in the same transaction as operation completion. */
      notification: LicensingNotificationIntent;
      /** Must be inserted in that same transaction for durable dispatch. */
      audit: SecurityAuditContext;
    }>,
  ): Promise<void>;
  queue(
    input: Readonly<{
      operationId: string;
      reason: "vendor_unavailable" | "ambiguous_revoke";
      retryAt: IsoDateTime;
    }>,
  ): Promise<void>;
  markManualReview(
    input: Readonly<{
      operationId: string;
      externalLicenceId: string;
    }>,
  ): Promise<void>;
}

export type DeviceDeactivationClaim =
  | Readonly<{
      status: "acquired";
      operationId: string;
      device: PrincipalDeviceRecord;
    }>
  | Readonly<{
      status: "duplicate";
      disposition: "deactivated" | "already_deactivated";
    }>
  | Readonly<{ status: "busy" }>
  | Readonly<{ status: "payload_mismatch" }>;

export interface DeviceDeactivationStore {
  claim(
    input: Readonly<{
      principal: AuthorizationPrincipal;
      deviceId: string;
      requestKey: string;
    }>,
  ): Promise<DeviceDeactivationClaim>;
  complete(
    input: Readonly<{
      operationId: string;
      disposition: "deactivated" | "already_deactivated";
      /** Must be inserted in the same transaction as operation completion. */
      notification: LicensingNotificationIntent;
      /** Must be inserted in that same transaction for durable dispatch. */
      audit: SecurityAuditContext;
    }>,
  ): Promise<void>;
  queue(
    input: Readonly<{
      operationId: string;
      reason: "vendor_unavailable" | "ambiguous_deactivation";
      retryAt: IsoDateTime;
    }>,
  ): Promise<void>;
}

export interface DownloadEntitlementProjection {
  readonly licenceId: string;
  readonly owner: LicenceOwnerReference;
  readonly authorization: ObjectAuthorizationContext;
  readonly entitlement: EntitlementProjection;
  readonly compatibility: DownloadCompatibilityConstraints;
  readonly freshness: DownloadEntitlementFreshness;
}

export interface PrincipalDownloadEntitlementStore {
  readForPrincipal(
    principal: AuthorizationPrincipal,
  ): Promise<DownloadEntitlementProjection | null>;
}

export interface PrincipalKeygenGateway {
  retrieveSensitiveLicenceKey(externalLicenceId: string): Promise<{
    expose<T>(consumer: (key: string) => T): T;
  }>;
  findLicenceByProvisioningKey(key: string): Promise<readonly KeygenLicenceProjection[]>;
  createLicence(
    input: Readonly<{
      plan: EntitlementProjection["plan"];
      provisioningKey: string;
      entitlementId: string;
      owner: EntitlementProjection["owner"];
      sourceVersion: string;
      expiresAt: string | null;
      maxDevices: number;
      idempotencyKey: string;
    }>,
  ): Promise<KeygenLicenceProjection>;
  revokeLicence(externalLicenceId: string, idempotencyKey: string): Promise<void>;
  deactivateMachine(externalMachineId: string, idempotencyKey: string): Promise<void>;
  checkOutLicenceFile(
    input: Readonly<{
      externalLicenceId: string;
      ttlSeconds: number;
      notAfter: string;
      idempotencyKey: string;
      algorithm?:
        "base64+ed25519" | "base64+ecdsa-p256" | "base64+rsa-pss-sha256" | "base64+rsa-sha256";
    }>,
  ): Promise<SignedLicenceMaterial>;
}
