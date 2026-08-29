// cspell:words nonnulls uidx uuidv

import { sql } from "drizzle-orm";
import {
  bigint,
  check,
  index,
  integer,
  jsonb,
  pgTable,
  text,
  timestamp,
  uniqueIndex,
  uuid,
  varchar,
} from "drizzle-orm/pg-core";
import { organization, session, user } from "./auth";
import {
  auditOutcomeEnum,
  deploymentEnvironmentEnum,
  emailIntentStatusEnum,
  jobStatusEnum,
  reconciliationStatusEnum,
  webhookStatusEnum,
} from "./enums";

const dateTime = (name: string) => timestamp(name, { mode: "date", withTimezone: true });
const appId = (name = "id") =>
  uuid(name)
    .default(sql`uuidv7()`)
    .notNull();
const version = (name = "version") =>
  bigint(name, { mode: "bigint" })
    .default(sql`0`)
    .notNull();

/** Raw signed request bodies are verified ephemerally and never persisted here. */
export const webhookEvents = pgTable(
  "webhook_events",
  {
    id: appId().primaryKey(),
    provider: text("provider").notNull(),
    environment: deploymentEnvironmentEnum("environment").notNull(),
    providerEventId: text("provider_event_id").notNull(),
    eventType: text("event_type").notNull(),
    occurredAt: dateTime("occurred_at").notNull(),
    resourceType: text("resource_type").notNull(),
    resourceId: text("resource_id").notNull(),
    resourceUpdatedAt: dateTime("resource_updated_at"),
    payloadDigest: varchar("payload_digest", { length: 64 }).notNull(),
    idempotencyKeyDigest: varchar("idempotency_key_digest", { length: 64 }),
    normalizedPayload: jsonb("normalized_payload")
      .default(sql`'{}'::jsonb`)
      .notNull(),
    status: webhookStatusEnum("status").default("received").notNull(),
    attempts: integer("attempts").default(0).notNull(),
    receivedAt: dateTime("received_at").defaultNow().notNull(),
    verifiedAt: dateTime("verified_at"),
    processedAt: dateTime("processed_at"),
    lastAttemptAt: dateTime("last_attempt_at"),
    nextAttemptAt: dateTime("next_attempt_at"),
    safeErrorCode: text("safe_error_code"),
    version: version(),
  },
  (table) => [
    uniqueIndex("webhook_events_provider_event_uidx").on(
      table.provider,
      table.environment,
      table.providerEventId,
    ),
    uniqueIndex("webhook_events_keygen_idempotency_uidx")
      .on(table.provider, table.environment, table.idempotencyKeyDigest)
      .where(sql`${table.provider} = 'keygen' and ${table.idempotencyKeyDigest} is not null`),
    index("webhook_events_status_next_attempt_idx").on(table.status, table.nextAttemptAt),
    index("webhook_events_resource_order_idx").on(
      table.provider,
      table.environment,
      table.resourceType,
      table.resourceId,
      table.resourceUpdatedAt,
    ),
    index("webhook_events_received_at_idx").on(table.receivedAt),
    check("webhook_events_provider_check", sql`${table.provider} in ('paddle','keygen')`),
    check(
      "webhook_events_digest_check",
      sql`${table.payloadDigest} ~ '^[0-9a-f]{64}$' and (${table.idempotencyKeyDigest} is null or ${table.idempotencyKeyDigest} ~ '^[0-9a-f]{64}$')`,
    ),
    check("webhook_events_attempts_check", sql`${table.attempts} >= 0`),
    check("webhook_events_version_check", sql`${table.version} >= 0`),
    check(
      "webhook_events_processed_check",
      sql`${table.status} <> 'processed' or ${table.processedAt} is not null`,
    ),
  ],
);

export const outboxJobs = pgTable(
  "outbox_jobs",
  {
    id: appId().primaryKey(),
    kind: text("kind").notNull(),
    dedupeKeyDigest: varchar("dedupe_key_digest", { length: 64 }).notNull(),
    aggregateType: text("aggregate_type").notNull(),
    aggregateId: text("aggregate_id").notNull(),
    payloadSchemaVersion: integer("payload_schema_version").notNull(),
    payload: jsonb("payload")
      .default(sql`'{}'::jsonb`)
      .notNull(),
    status: jobStatusEnum("status").default("pending").notNull(),
    attempt: integer("attempt").default(0).notNull(),
    maxAttempts: integer("max_attempts").notNull(),
    availableAt: dateTime("available_at").defaultNow().notNull(),
    leaseOwner: text("lease_owner"),
    leaseExpiresAt: dateTime("lease_expires_at"),
    heartbeatAt: dateTime("heartbeat_at"),
    completedAt: dateTime("completed_at"),
    providerResultId: text("provider_result_id"),
    safeErrorCode: text("safe_error_code"),
    version: version(),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("outbox_jobs_dedupe_key_uidx").on(table.kind, table.dedupeKeyDigest),
    index("outbox_jobs_claim_idx").on(table.status, table.availableAt),
    index("outbox_jobs_expired_lease_idx").on(table.status, table.leaseExpiresAt),
    index("outbox_jobs_aggregate_idx").on(table.aggregateType, table.aggregateId),
    check(
      "outbox_jobs_kind_check",
      sql`${table.kind} in ('project_paddle_event','project_keygen_event','provision_licence','rotate_licence','revoke_licence','activate_device','deactivate_device','apply_organisation_member_consequences','delete_organisation','reconcile_billing','reconcile_licensing','send_email','expire_trial','prune_auth_replay_guards','delete_expired_support_data')`,
    ),
    check("outbox_jobs_digest_check", sql`${table.dedupeKeyDigest} ~ '^[0-9a-f]{64}$'`),
    check(
      "outbox_jobs_attempts_check",
      sql`${table.attempt} >= 0 and ${table.maxAttempts} > 0 and ${table.attempt} <= ${table.maxAttempts}`,
    ),
    check(
      "outbox_jobs_lease_check",
      sql`(${table.status} = 'leased' and ${table.leaseOwner} is not null and ${table.leaseExpiresAt} is not null) or (${table.status} <> 'leased' and ${table.leaseOwner} is null and ${table.leaseExpiresAt} is null)`,
    ),
    check(
      "outbox_jobs_completed_check",
      sql`${table.status} <> 'succeeded' or ${table.completedAt} is not null`,
    ),
    check("outbox_jobs_version_check", sql`${table.version} >= 0`),
  ],
);

export const idempotencyKeys = pgTable(
  "idempotency_keys",
  {
    id: appId().primaryKey(),
    scope: text("scope").notNull(),
    keyDigest: varchar("key_digest", { length: 64 }).notNull(),
    requestDigest: varchar("request_digest", { length: 64 }).notNull(),
    responseStatus: integer("response_status"),
    responseReference: text("response_reference"),
    responseDigest: varchar("response_digest", { length: 64 }),
    state: text("state").default("processing").notNull(),
    lockedUntil: dateTime("locked_until"),
    expiresAt: dateTime("expires_at").notNull(),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("idempotency_keys_scope_digest_uidx").on(table.scope, table.keyDigest),
    index("idempotency_keys_expires_at_idx").on(table.expiresAt),
    check(
      "idempotency_keys_digests_check",
      sql`${table.keyDigest} ~ '^[0-9a-f]{64}$' and ${table.requestDigest} ~ '^[0-9a-f]{64}$' and (${table.responseDigest} is null or ${table.responseDigest} ~ '^[0-9a-f]{64}$')`,
    ),
    check(
      "idempotency_keys_state_check",
      sql`${table.state} in ('processing','completed','failed_retryable','failed_permanent')`,
    ),
    check(
      "idempotency_keys_response_check",
      sql`${table.state} <> 'completed' or (${table.responseStatus} between 200 and 599 and ${table.responseReference} is not null)`,
    ),
  ],
);

export const auditEvents = pgTable(
  "audit_events",
  {
    id: appId().primaryKey(),
    sourceEventId: text("source_event_id"),
    occurredAt: dateTime("occurred_at").defaultNow().notNull(),
    requestId: text("request_id").notNull(),
    actorKind: text("actor_kind").notNull(),
    actorUserId: text("actor_user_id").references(() => user.id, {
      onDelete: "set null",
    }),
    actorSessionId: text("actor_session_id").references(() => session.id, {
      onDelete: "set null",
    }),
    actorOrganizationId: text("actor_organization_id").references(() => organization.id, {
      onDelete: "set null",
    }),
    actorComponent: text("actor_component"),
    action: text("action").notNull(),
    targetType: text("target_type").notNull(),
    targetOpaqueId: text("target_opaque_id"),
    outcome: auditOutcomeEnum("outcome").notNull(),
    reasonCode: text("reason_code"),
    securityEventKind: text("security_event_kind"),
    context: jsonb("context")
      .default(sql`'{}'::jsonb`)
      .notNull(),
  },
  (table) => [
    uniqueIndex("audit_events_source_event_id_uidx").on(table.sourceEventId),
    index("audit_events_actor_user_occurred_idx").on(table.actorUserId, table.occurredAt),
    index("audit_events_actor_org_occurred_idx").on(table.actorOrganizationId, table.occurredAt),
    index("audit_events_target_occurred_idx").on(
      table.targetType,
      table.targetOpaqueId,
      table.occurredAt,
    ),
    index("audit_events_request_id_idx").on(table.requestId),
    check("audit_events_actor_kind_check", sql`${table.actorKind} in ('user','system','provider')`),
    check(
      "audit_events_actor_shape_check",
      sql`(${table.actorKind} = 'user' and ${table.actorUserId} is not null and ${table.actorComponent} is null) or (${table.actorKind} in ('system','provider') and ${table.actorUserId} is null and ${table.actorComponent} is not null)`,
    ),
  ],
);

export const rateLimitBuckets = pgTable(
  "rate_limit_buckets",
  {
    id: appId().primaryKey(),
    namespace: text("namespace").notNull(),
    keyDigest: varchar("key_digest", { length: 64 }).notNull(),
    count: integer("count").default(0).notNull(),
    windowStartsAt: dateTime("window_starts_at").notNull(),
    windowEndsAt: dateTime("window_ends_at").notNull(),
    blockedUntil: dateTime("blocked_until"),
    version: version(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("rate_limit_buckets_namespace_key_window_uidx").on(
      table.namespace,
      table.keyDigest,
      table.windowStartsAt,
    ),
    index("rate_limit_buckets_window_end_idx").on(table.windowEndsAt),
    check("rate_limit_buckets_digest_check", sql`${table.keyDigest} ~ '^[0-9a-f]{64}$'`),
    check(
      "rate_limit_buckets_window_check",
      sql`${table.count} >= 0 and ${table.windowEndsAt} > ${table.windowStartsAt} and ${table.version} >= 0`,
    ),
  ],
);

export const emailIntents = pgTable(
  "email_intents",
  {
    id: appId().primaryKey(),
    sourceOperationId: uuid("source_operation_id").references(() => outboxJobs.id, {
      onDelete: "restrict",
    }),
    kind: text("kind").notNull(),
    recipientAddress: text("recipient_address").notNull(),
    recipientDisplayName: text("recipient_display_name"),
    locale: varchar("locale", { length: 35 }).notNull(),
    occurredAt: dateTime("occurred_at").notNull(),
    expiresAt: dateTime("expires_at"),
    actionPurpose: text("action_purpose"),
    actionReferenceId: text("action_reference_id"),
    actionExpiresAt: dateTime("action_expires_at"),
    presentation: jsonb("presentation")
      .default(sql`'{}'::jsonb`)
      .notNull(),
    dedupeKeyDigest: varchar("dedupe_key_digest", { length: 64 }).notNull(),
    status: emailIntentStatusEnum("status").default("pending").notNull(),
    attempt: integer("attempt").default(0).notNull(),
    maxAttempts: integer("max_attempts").default(8).notNull(),
    availableAt: dateTime("available_at").defaultNow().notNull(),
    leaseOwner: text("lease_owner"),
    leaseExpiresAt: dateTime("lease_expires_at"),
    providerMessageId: text("provider_message_id"),
    sentAt: dateTime("sent_at"),
    safeErrorCode: text("safe_error_code"),
    version: version(),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("email_intents_kind_dedupe_uidx").on(table.kind, table.dedupeKeyDigest),
    uniqueIndex("email_intents_source_operation_uidx")
      .on(table.sourceOperationId)
      .where(sql`${table.sourceOperationId} is not null`),
    uniqueIndex("email_intents_provider_message_uidx")
      .on(table.providerMessageId)
      .where(sql`${table.providerMessageId} is not null`),
    index("email_intents_claim_idx").on(table.status, table.availableAt),
    index("email_intents_expired_lease_idx").on(table.status, table.leaseExpiresAt),
    check("email_intents_digest_check", sql`${table.dedupeKeyDigest} ~ '^[0-9a-f]{64}$'`),
    check(
      "email_intents_kind_check",
      sql`${table.kind} in ('verification_requested','password_reset_requested','password_reset_completed','password_changed','email_change_requested','email_change_completed','passkey_added','passkey_removed','mfa_enabled','mfa_disabled','recovery_codes_regenerated','recovery_code_used','suspicious_sign_in','sessions_revoked','organisation_invitation_created','organisation_invitation_accepted','organisation_invitation_revoked','organisation_member_role_changed','organisation_member_removed','organisation_ownership_transferred','purchase_confirmed','provisioning_delayed','provisioning_completed','renewal_upcoming','renewal_completed','past_due','cancellation_scheduled','cancellation_completed','refund','licence_rotated','licence_revoked','device_activated','device_deactivated','release_available','download_ready','release_recalled','support_acknowledgement','marketing_double_opt_in','marketing_preference_confirmation')`,
    ),
    check(
      "email_intents_action_shape_check",
      sql`num_nonnulls(${table.actionPurpose}, ${table.actionReferenceId}, ${table.actionExpiresAt}) in (0,3)`,
    ),
    check(
      "email_intents_attempts_check",
      sql`${table.attempt} >= 0 and ${table.maxAttempts} > 0 and ${table.attempt} <= ${table.maxAttempts}`,
    ),
    check(
      "email_intents_lease_check",
      sql`(${table.status} = 'leased' and ${table.leaseOwner} is not null and ${table.leaseExpiresAt} is not null) or (${table.status} <> 'leased' and ${table.leaseOwner} is null and ${table.leaseExpiresAt} is null)`,
    ),
    check(
      "email_intents_sent_check",
      sql`${table.status} <> 'sent' or (${table.sentAt} is not null and ${table.providerMessageId} is not null)`,
    ),
  ],
);

export const securityNotifications = pgTable(
  "security_notifications",
  {
    id: appId().primaryKey(),
    userId: text("user_id")
      .notNull()
      .references(() => user.id, { onDelete: "cascade" }),
    eventType: text("event_type").notNull(),
    auditEventId: uuid("audit_event_id")
      .notNull()
      .references(() => auditEvents.id, { onDelete: "restrict" }),
    emailIntentId: uuid("email_intent_id").references(() => emailIntents.id, {
      onDelete: "set null",
    }),
    status: text("status").default("pending").notNull(),
    visibleAt: dateTime("visible_at").defaultNow().notNull(),
    acknowledgedAt: dateTime("acknowledged_at"),
    createdAt: dateTime("created_at").defaultNow().notNull(),
  },
  (table) => [
    index("security_notifications_user_visible_idx").on(table.userId, table.visibleAt),
    index("security_notifications_audit_event_idx").on(table.auditEventId),
    check(
      "security_notifications_status_check",
      sql`${table.status} in ('pending','sent','acknowledged','failed')`,
    ),
  ],
);

export const billingReconciliationRuns = pgTable(
  "billing_reconciliation_runs",
  {
    id: appId().primaryKey(),
    environment: deploymentEnvironmentEnum("environment").notNull(),
    status: reconciliationStatusEnum("status").default("pending").notNull(),
    cursorReference: text("cursor_reference"),
    checkedCount: integer("checked_count").default(0).notNull(),
    repairedCount: integer("repaired_count").default(0).notNull(),
    driftSummary: jsonb("drift_summary")
      .default(sql`'{}'::jsonb`)
      .notNull(),
    safeErrorCode: text("safe_error_code"),
    startedAt: dateTime("started_at"),
    completedAt: dateTime("completed_at"),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    index("billing_reconciliation_status_created_idx").on(table.status, table.createdAt),
    check(
      "billing_reconciliation_counts_check",
      sql`${table.checkedCount} >= 0 and ${table.repairedCount} >= 0 and ${table.repairedCount} <= ${table.checkedCount}`,
    ),
    check(
      "billing_reconciliation_completion_check",
      sql`${table.completedAt} is null or (${table.startedAt} is not null and ${table.completedAt} >= ${table.startedAt})`,
    ),
  ],
);
