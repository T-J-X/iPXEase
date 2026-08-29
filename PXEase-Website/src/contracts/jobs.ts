import type {
  IsoDateTime,
  JobId,
  JsonValue,
  ProviderName,
  ProviderEnvironment,
  Sha256Digest,
  WebhookEventId,
} from "./shared";

export const WEBHOOK_EVENT_STATES = [
  "received",
  "verified",
  "rejected",
  "queued",
  "processing",
  "processed",
  "ignored",
  "failed",
  "manual_review",
] as const;
export type WebhookEventState = (typeof WEBHOOK_EVENT_STATES)[number];

export const JOB_STATES = [
  "pending",
  "leased",
  "retry_wait",
  "succeeded",
  "dead_letter",
  "manual_review",
  "canceled",
] as const;
export type JobState = (typeof JOB_STATES)[number];

export const JOB_KINDS = [
  "project_paddle_event",
  "project_keygen_event",
  "provision_licence",
  "rotate_licence",
  "revoke_licence",
  "activate_device",
  "deactivate_device",
  "apply_organisation_member_consequences",
  "delete_organisation",
  "reconcile_billing",
  "reconcile_licensing",
  "send_email",
  "expire_trial",
  "prune_auth_replay_guards",
  "delete_expired_support_data",
] as const;
export type JobKind = (typeof JOB_KINDS)[number];

export interface PersistWebhookEventCommand {
  readonly provider: Extract<ProviderName, "paddle" | "keygen">;
  readonly environment: ProviderEnvironment;
  readonly providerEventId: string;
  readonly eventType: string;
  readonly occurredAt: IsoDateTime;
  readonly resourceType: string;
  readonly resourceId: string;
  readonly resourceUpdatedAt?: IsoDateTime;
  readonly payloadDigest: Sha256Digest;
  readonly idempotencyKeyDigest?: Sha256Digest;
  readonly normalizedPayload: Readonly<Record<string, JsonValue>>;
  readonly receivedAt: IsoDateTime;
}

export type PersistWebhookEventResult =
  | Readonly<{ disposition: "inserted"; eventId: WebhookEventId }>
  | Readonly<{
      disposition: "duplicate";
      eventId: WebhookEventId;
      /** Keygen retry identity may match even when its delivery event ID changes. */
      matchedIdentity: "provider_event_id" | "idempotency_key";
    }>
  | Readonly<{
      disposition: "conflict";
      eventId: WebhookEventId;
      /** Keygen retry identity may match even when its delivery event ID changes. */
      matchedIdentity: "provider_event_id" | "idempotency_key";
    }>;

export interface WebhookEventRecord extends PersistWebhookEventCommand {
  readonly id: WebhookEventId;
  readonly state: WebhookEventState;
  readonly attempts: number;
}

export interface OutboxJobPayload {
  readonly schemaVersion: number;
  readonly data: Readonly<Record<string, JsonValue>>;
}

export interface EnqueueOutboxJobCommand {
  readonly kind: JobKind;
  readonly dedupeKeyDigest: Sha256Digest;
  readonly aggregateType: string;
  readonly aggregateId: string;
  readonly payload: OutboxJobPayload;
  readonly availableAt: IsoDateTime;
  readonly maxAttempts: number;
}

export interface LeasedJob {
  readonly id: JobId;
  readonly kind: JobKind;
  readonly state: "leased";
  readonly payload: OutboxJobPayload;
  readonly attempt: number;
  readonly leaseOwner: string;
  readonly leaseExpiresAt: IsoDateTime;
  readonly version: bigint;
}

export interface ClaimJobsCommand {
  readonly workerId: string;
  readonly kinds: readonly JobKind[];
  readonly limit: number;
  readonly leaseSeconds: number;
  readonly now: IsoDateTime;
}

export interface RetryJobCommand {
  readonly jobId: JobId;
  readonly workerId: string;
  readonly expectedVersion: bigint;
  readonly availableAt: IsoDateTime;
  readonly safeErrorCode: string;
}

export interface CompleteJobCommand {
  readonly jobId: JobId;
  readonly workerId: string;
  readonly expectedVersion: bigint;
  readonly completedAt: IsoDateTime;
  readonly providerResultId?: string;
}
