import type {
  AuditEventId,
  IsoDateTime,
  JobId,
  RequestId,
  Sha256Digest,
  WebhookEventId,
} from "../shared";
import type {
  PersistWebhookEventCommand,
  PersistWebhookEventResult,
  WebhookEventRecord,
} from "../jobs";

export interface KeygenWebhookAcceptedAuditIntent {
  readonly id: AuditEventId;
  readonly occurredAt: IsoDateTime;
  readonly requestId: RequestId;
  readonly actor: Readonly<{ kind: "provider"; provider: "keygen" }>;
  readonly action: "webhook.keygen.accepted";
  readonly outcome: "succeeded";
}

export interface KeygenWebhookReconciliationRequest {
  /** Digest of the canonical provider/environment/retry identity. */
  readonly dedupeKeyDigest: Sha256Digest;
  readonly availableAt: IsoDateTime;
  readonly maxAttempts: number;
}

export interface PersistKeygenWebhookAcceptanceCommand {
  readonly receipt: PersistWebhookEventCommand & Readonly<{ provider: "keygen" }>;
  readonly auditIntent: KeygenWebhookAcceptedAuditIntent;
  readonly reconciliation: KeygenWebhookReconciliationRequest;
}

export interface WebhookPersistenceOptions {
  /** Propagated to the database driver so an acknowledgement deadline rolls back work. */
  readonly signal?: AbortSignal;
}

export type PersistKeygenWebhookAcceptanceResult =
  | Readonly<{
      disposition: "inserted";
      eventId: WebhookEventId;
      auditEventId: AuditEventId;
      reconciliationJobId: JobId;
    }>
  | Readonly<{
      disposition: "duplicate";
      eventId: WebhookEventId;
      auditEventId: AuditEventId;
      reconciliationJobId: JobId;
      matchedIdentity: "provider_event_id" | "idempotency_key";
    }>
  | Readonly<{
      disposition: "conflict";
      eventId: WebhookEventId;
      matchedIdentity: "provider_event_id" | "idempotency_key";
    }>;

export interface WebhookRepository {
  /**
   * Generic receipt persistence is intentionally Paddle-only. Verified Keygen
   * delivery must use persistKeygenAcceptance so its consequences cannot split.
   */
  persist(
    command: PersistWebhookEventCommand & Readonly<{ provider: "paddle" }>,
  ): Promise<PersistWebhookEventResult>;

  /**
   * One short transaction with no provider I/O. It matches provider event ID
   * first and then a non-null Keygen idempotency digest. On insertion it stores
   * the redacted receipt, derives a `webhook_event` audit target, inserts the
   * accepted audit event, and enqueues one `reconcile_licensing` job whose
   * payload references only the local webhook event ID. Equal-payload retries
   * return the existing three IDs. Changed payloads mark the matched receipt
   * `manual_review` and return conflict. Receipt, audit, and job either all
   * commit or all roll back. Implementations reject an already-aborted signal
   * and propagate later aborts to driver cancellation; a commit race is safely
   * resolved by retrying through the same dual identities.
   */
  persistKeygenAcceptance(
    command: PersistKeygenWebhookAcceptanceCommand,
    options?: WebhookPersistenceOptions,
  ): Promise<PersistKeygenWebhookAcceptanceResult>;
  getById(id: WebhookEventId): Promise<WebhookEventRecord | undefined>;
}
