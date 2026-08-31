import type { AuditActor, AuditEvent } from "../audit";
import type { EmailIntentBase, EmailIntentKind } from "../email";
import type {
  ActivationId,
  LicenceId,
  LicencePlan,
  LicensingProjectionEvent,
  ProvisionLicenceCommand,
} from "../licensing";
import type { ClaimJobsCommand, LeasedJob, RetryJobCommand } from "../jobs";
import type {
  DeploymentEnvironment,
  IsoDateTime,
  JobId,
  OwnerRef,
  RequestId,
  Sha256Digest,
} from "../shared";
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

export const ACTIVATION_CLAIM_CANONICALIZATION =
  "ipxease.activation-claim.v1+ordered-json" as const;

/**
 * Server adapters use the fallback when Retry-After is absent, malformed, or
 * non-positive, and cap valid provider delays at the maximum before deriving
 * the trusted absolute retryAt value.
 */
export const LICENSING_RETRY_DELAY_FALLBACK_SECONDS = 30 as const;
export const LICENSING_RETRY_DELAY_MAX_SECONDS = 3_600 as const;

export type ActivationClaimActor = Extract<AuditActor, { kind: "user" | "system" }>;

/**
 * Secret-free durable input. The pseudonym is an HMAC output produced by W17;
 * a raw hardware fingerprint is never accepted by this persistence boundary.
 */
export interface ActivationClaimPayloadV1 {
  readonly schemaVersion: 1;
  readonly canonicalization: typeof ACTIVATION_CLAIM_CANONICALIZATION;
  readonly actor: ActivationClaimActor;
  readonly action: "activate_device";
  readonly resource: Readonly<{
    localLicenceId: LicenceId;
    externalLicenceId: KeygenLicenceId;
  }>;
  readonly environment: DeploymentEnvironment;
  readonly device: Readonly<{
    deviceBindingPseudonym: string;
    label: string;
    platform: "macos";
    architecture: string | null;
  }>;
}

export interface ActivationClaimInput {
  readonly requestKey: string;
  readonly payload: ActivationClaimPayloadV1;
}

export interface DurableActivationClaim {
  readonly operationId: string;
  readonly payloadDigest: Sha256Digest;
  readonly payload: ActivationClaimPayloadV1;
  readonly state: "processing" | "queued" | "succeeded" | "denied" | "manual_review";
  readonly availableAt: IsoDateTime;
}

export type ActivationClaim =
  | Readonly<{
      status: "acquired";
      operationId: string;
      payloadDigest: Sha256Digest;
    }>
  | Readonly<{
      status: "duplicate";
      outcome:
        | Readonly<{ status: "activated"; machine: ActivationReplayMachine }>
        | Readonly<{ status: ActivationTerminalDenial }>;
    }>
  | Readonly<{ status: "busy" }>
  | Readonly<{ status: "payload_mismatch" }>;

/**
 * Durable activation idempotency contract. Successful and denied terminal
 * outcomes are replayable; no raw device fingerprint crosses this boundary.
 */
export interface ActivationStore {
  claim(input: ActivationClaimInput): Promise<ActivationClaim>;
  getDurableClaim(operationId: string): Promise<DurableActivationClaim | undefined>;
  complete(
    input: Readonly<{
      operationId: string;
      machine: ActivationReplayMachine;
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
      /** Trusted, bounded absolute retry time; never derived from an unvalidated client value. */
      retryAt: IsoDateTime;
    }>,
  ): Promise<void>;
  markManualReview(
    input: Readonly<{
      operationId: string;
      externalMachineIds: readonly string[];
    }>,
  ): Promise<void>;
}

export interface LicensingOperationNotification<Kind extends EmailIntentKind> {
  /** Must equal the enclosing completion command's jobId. */
  readonly sourceOperationId: JobId;
  readonly intent: EmailIntentBase<Kind>;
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
  readonly notification: LicensingOperationNotification<"provisioning_completed">;
}

export interface CompleteRotationOperationCommand extends CompleteLicensingOperationBase {
  readonly kind: "rotate_licence";
  readonly predecessorLicenceId: LicenceId;
  readonly successorLicenceId: LicenceId;
  readonly predecessor: KeygenLicenceSnapshot;
  readonly successor: KeygenLicenceSnapshot;
  readonly notification: LicensingOperationNotification<"licence_rotated">;
}

export interface CompleteRevocationOperationCommand extends CompleteLicensingOperationBase {
  readonly kind: "revoke_licence";
  readonly licenceId: LicenceId;
  readonly provider: KeygenLicenceSnapshot;
  readonly notification: LicensingOperationNotification<"licence_revoked">;
}

export interface CompleteActivationOperationCommand extends CompleteLicensingOperationBase {
  readonly kind: "activate_device";
  readonly licenceId: LicenceId;
  readonly activationId: ActivationId;
  readonly provider: KeygenMachineSnapshot;
  readonly notification: LicensingOperationNotification<"device_activated">;
}

export interface CompleteDeactivationOperationCommand extends CompleteLicensingOperationBase {
  readonly kind: "deactivate_device";
  readonly licenceId: LicenceId;
  readonly activationId: ActivationId;
  readonly provider: KeygenMachineSnapshot;
  readonly notification: LicensingOperationNotification<"device_deactivated">;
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

/**
 * Projection, success audit, operation-keyed notification intent, and job state
 * are committed atomically. Notifications are inserted with
 * email_intents.source_operation_id = command.jobId.
 */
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
