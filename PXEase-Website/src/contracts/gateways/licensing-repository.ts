import type { AuditEvent } from "../audit";
import type {
  ActivationId,
  LicenceId,
  LicencePlan,
  LicensingProjectionEvent,
  ProvisionLicenceCommand,
} from "../licensing";
import type { ClaimJobsCommand, LeasedJob, RetryJobCommand } from "../jobs";
import type { IsoDateTime, JobId, OwnerRef, RequestId } from "../shared";
import type {
  KeygenLicenceId,
  KeygenLicenceSnapshot,
  KeygenMachineId,
  KeygenMachineSnapshot,
  KeygenPolicyId,
} from "./licensing";

/** Exact plan-to-policy map loaded only from validated server configuration. */
export type LicencePolicyIdMap = Readonly<Record<LicencePlan, string>>;

export const LICENCE_ROTATION_MANUAL_REVIEW_REASONS = [
  "duplicate_successors",
  "predecessor_revoke_unconfirmed",
  "successor_policy_mismatch",
] as const;
export type LicenceRotationManualReviewReason =
  (typeof LICENCE_ROTATION_MANUAL_REVIEW_REASONS)[number];

export interface ActivationReplayMachine {
  readonly externalMachineId: string;
  readonly externalLicenceId: string;
  readonly label: string;
  readonly platform: string | null;
  readonly architecture: string | null;
  readonly activatedAt: string;
  readonly lastSeenAt: string | null;
  readonly updatedAt: string;
}

export type ActivationTerminalDenial = "limit_reached" | "fingerprint_conflict";

export type ActivationClaim =
  | Readonly<{ status: "acquired"; operationId: string }>
  | Readonly<{
      status: "duplicate";
      outcome:
        | Readonly<{ status: "activated"; machine: ActivationReplayMachine }>
        | Readonly<{ status: ActivationTerminalDenial }>;
    }>
  | Readonly<{ status: "busy" }>;

/**
 * Durable activation idempotency contract. Successful and denied terminal
 * outcomes are replayable; no raw device fingerprint crosses this boundary.
 */
export interface ActivationStore {
  claim(requestKey: string): Promise<ActivationClaim>;
  complete(
    input: Readonly<{
      operationId: string;
      machine: ActivationReplayMachine;
      fingerprintPseudonym: string;
    }>,
  ): Promise<void>;
  completeDenied(
    input: Readonly<{
      operationId: string;
      outcome: ActivationTerminalDenial;
    }>,
  ): Promise<void>;
  queue(
    input: Readonly<{
      operationId: string;
      reason: "vendor_unavailable" | "ambiguous_activation";
    }>,
  ): Promise<void>;
  markManualReview(
    input: Readonly<{
      operationId: string;
      externalMachineIds: readonly string[];
    }>,
  ): Promise<void>;
}

export interface LicenceVendorTarget {
  readonly licenceId: LicenceId;
  readonly owner: OwnerRef;
  readonly environment: "test" | "sandbox" | "production";
  readonly provisioningKey: string;
  readonly keygenLicenceId?: KeygenLicenceId;
  readonly keygenPolicyId: KeygenPolicyId;
  readonly projectionVersion: bigint;
}

export interface ActivationVendorTarget {
  readonly activationId: ActivationId;
  readonly licenceId: LicenceId;
  readonly environment: "test" | "sandbox" | "production";
  readonly keygenLicenceId: KeygenLicenceId;
  readonly keygenMachineId?: KeygenMachineId;
  readonly projectionVersion: bigint;
}

/** Trusted local/external identifier mapper; never accepts client owner IDs. */
export interface LicensingProjectionRepository {
  getLicenceTarget(id: LicenceId): Promise<LicenceVendorTarget | undefined>;
  getActivationTarget(id: ActivationId): Promise<ActivationVendorTarget | undefined>;
  findLicenceByProviderId(
    environment: "test" | "sandbox" | "production",
    id: KeygenLicenceId,
  ): Promise<LicenceVendorTarget | undefined>;
  findLicenceByProvisioningKey(
    environment: "test" | "sandbox" | "production",
    provisioningKey: string,
  ): Promise<LicenceVendorTarget | undefined>;
}

export type LicensingJobKind =
  | "provision_licence"
  | "rotate_licence"
  | "revoke_licence"
  | "activate_device"
  | "deactivate_device"
  | "reconcile_licensing";

export interface LicensingOperationClaim extends Omit<LeasedJob, "kind"> {
  readonly kind: LicensingJobKind;
}

export interface ClaimLicensingOperationsCommand extends Omit<ClaimJobsCommand, "kinds"> {}

interface CompleteLicensingOperationBase {
  readonly jobId: JobId;
  readonly workerId: string;
  readonly expectedJobVersion: bigint;
  readonly expectedProjectionVersion: bigint;
  readonly completedAt: IsoDateTime;
  readonly auditEvent: AuditEvent;
}

export interface CompleteProvisioningOperationCommand extends CompleteLicensingOperationBase {
  readonly kind: "provision_licence";
  readonly licenceId: LicenceId;
  readonly provisioning: ProvisionLicenceCommand;
  readonly provider: KeygenLicenceSnapshot;
}

export interface CompleteRotationOperationCommand extends CompleteLicensingOperationBase {
  readonly kind: "rotate_licence";
  readonly licenceId: LicenceId;
  readonly provider: KeygenLicenceSnapshot;
}

export interface CompleteRevocationOperationCommand extends CompleteLicensingOperationBase {
  readonly kind: "revoke_licence";
  readonly licenceId: LicenceId;
  readonly provider: KeygenLicenceSnapshot;
}

export interface CompleteActivationOperationCommand extends CompleteLicensingOperationBase {
  readonly kind: "activate_device";
  readonly licenceId: LicenceId;
  readonly activationId: ActivationId;
  readonly provider: KeygenMachineSnapshot;
}

export interface CompleteDeactivationOperationCommand extends CompleteLicensingOperationBase {
  readonly kind: "deactivate_device";
  readonly licenceId: LicenceId;
  readonly activationId: ActivationId;
  readonly provider: KeygenMachineSnapshot;
}

export interface CompleteReconciliationOperationCommand extends CompleteLicensingOperationBase {
  readonly kind: "reconcile_licensing";
  readonly licenceId: LicenceId;
  readonly providerLicence: KeygenLicenceSnapshot;
  readonly providerMachines: readonly KeygenMachineSnapshot[];
}

export type CompleteLicensingOperationCommand =
  | CompleteProvisioningOperationCommand
  | CompleteRotationOperationCommand
  | CompleteRevocationOperationCommand
  | CompleteActivationOperationCommand
  | CompleteDeactivationOperationCommand
  | CompleteReconciliationOperationCommand;

export type CompleteLicensingOperationResult =
  | Readonly<{
      outcome: "completed";
      events: readonly LicensingProjectionEvent[];
      resultingProjectionVersion: bigint;
    }>
  | Readonly<{
      outcome: "conflict";
      reason: "lease_lost" | "projection_changed" | "provider_identity_changed";
    }>;

export interface FailLicensingOperationCommand {
  readonly jobId: JobId;
  readonly workerId: string;
  readonly expectedJobVersion: bigint;
  readonly disposition: "retry" | "manual_review";
  readonly safeErrorCode: string;
  readonly retryAt?: IsoDateTime;
  readonly failedAt: IsoDateTime;
  readonly auditEvent: AuditEvent;
}

/** Projection, audit, and job state are committed atomically by every method. */
export interface LicensingOperationRepository {
  claim(command: ClaimLicensingOperationsCommand): Promise<readonly LicensingOperationClaim[]>;
  complete(command: CompleteLicensingOperationCommand): Promise<CompleteLicensingOperationResult>;
  fail(command: FailLicensingOperationCommand): Promise<boolean>;
  recordDisclosureWithAudit(
    licenceId: LicenceId,
    requestId: RequestId,
    disclosedAt: IsoDateTime,
    auditEvent: AuditEvent,
  ): Promise<boolean>;
}

/** Compatibility shape for generic outbox retry implementations. */
export type LicensingRetryJobCommand = RetryJobCommand;
