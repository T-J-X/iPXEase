// cspell:words enrollment uidx uuidv

import { sql } from "drizzle-orm";
import {
  bigint,
  check,
  index,
  jsonb,
  pgEnum,
  pgTable,
  text,
  timestamp,
  uniqueIndex,
  uuid,
  varchar,
} from "drizzle-orm/pg-core";
import { session, user } from "./auth";

const dateTime = (name: string) => timestamp(name, { mode: "date", withTimezone: true });
const appId = (name = "id") =>
  uuid(name)
    .default(sql`uuidv7()`)
    .notNull();

export const authSingleUsePurposeEnum = pgEnum("auth_single_use_purpose", [
  "email_verification",
  "password_reset",
]);

export const authCeremonyPurposeEnum = pgEnum("auth_ceremony_purpose", [
  "password_reset",
  "passkey_enrollment",
  "email_change",
  "fresh_auth",
  "recovery_reveal",
]);

export const authCeremonyStateEnum = pgEnum("auth_ceremony_state", [
  "pending",
  "consumed",
  "expired",
  "revoked",
]);

export const recoveryRevealPurposeEnum = pgEnum("recovery_reveal_purpose", [
  "totp_enrolment",
  "rotation",
]);

export const recoveryRevealStateEnum = pgEnum("recovery_reveal_state", [
  "not_started",
  "pending",
  "completed",
  "failed",
]);

export const authAssuranceLevelEnum = pgEnum("auth_assurance_level", [
  "aal1",
  "aal2",
  "phishing_resistant",
]);

export const authSecurityEventKindEnum = pgEnum("auth_security_event_kind", [
  "sign_in_succeeded",
  "sign_in_failed",
  "step_up_succeeded",
  "step_up_failed",
  "password_changed",
  "email_changed",
  "passkey_added",
  "passkey_removed",
  "mfa_enabled",
  "mfa_disabled",
  "recovery_codes_regenerated",
  "recovery_code_used",
  "sessions_revoked",
]);

/** Digest-only registration for links that must be consumed exactly once. */
export const authSingleUseTokens = pgTable(
  "auth_single_use_tokens",
  {
    id: appId().primaryKey(),
    purpose: authSingleUsePurposeEnum("purpose").notNull(),
    userId: text("user_id")
      .notNull()
      .references(() => user.id, { onDelete: "cascade" }),
    tokenDigest: varchar("token_digest", { length: 64 }).notNull(),
    bindingDigest: varchar("binding_digest", { length: 64 }),
    registeredAt: dateTime("registered_at").defaultNow().notNull(),
    expiresAt: dateTime("expires_at").notNull(),
    consumedAt: dateTime("consumed_at"),
    consumedRequestId: uuid("consumed_request_id"),
    version: bigint("version", { mode: "bigint" })
      .default(sql`0`)
      .notNull(),
  },
  (table) => [
    uniqueIndex("auth_single_use_tokens_purpose_digest_uidx").on(table.purpose, table.tokenDigest),
    index("auth_single_use_tokens_user_id_idx").on(table.userId),
    index("auth_single_use_tokens_expires_at_idx").on(table.expiresAt),
    check(
      "auth_single_use_tokens_digest_check",
      sql`${table.tokenDigest} ~ '^[0-9a-f]{64}$' and (${table.bindingDigest} is null or ${table.bindingDigest} ~ '^[0-9a-f]{64}$')`,
    ),
    check(
      "auth_single_use_tokens_time_check",
      sql`${table.expiresAt} > ${table.registeredAt} and (${table.consumedAt} is null or ${table.consumedAt} >= ${table.registeredAt})`,
    ),
    check("auth_single_use_tokens_version_check", sql`${table.version} >= 0`),
  ],
);

/** HttpOnly-cookie ceremonies store only a digest of the cookie secret. */
export const authCeremonies = pgTable(
  "auth_ceremonies",
  {
    id: appId().primaryKey(),
    purpose: authCeremonyPurposeEnum("purpose").notNull(),
    state: authCeremonyStateEnum("state").default("pending").notNull(),
    userId: text("user_id")
      .notNull()
      .references(() => user.id, { onDelete: "cascade" }),
    sessionId: text("session_id").references(() => session.id, {
      onDelete: "cascade",
    }),
    sourceTokenId: uuid("source_token_id").references(() => authSingleUseTokens.id, {
      onDelete: "restrict",
    }),
    secretDigest: varchar("secret_digest", { length: 64 }).notNull(),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    expiresAt: dateTime("expires_at").notNull(),
    consumedAt: dateTime("consumed_at"),
    consumedRequestId: uuid("consumed_request_id"),
    version: bigint("version", { mode: "bigint" })
      .default(sql`0`)
      .notNull(),
  },
  (table) => [
    uniqueIndex("auth_ceremonies_secret_digest_uidx").on(table.secretDigest),
    index("auth_ceremonies_user_purpose_state_idx").on(table.userId, table.purpose, table.state),
    index("auth_ceremonies_session_id_idx").on(table.sessionId),
    index("auth_ceremonies_expires_at_idx").on(table.expiresAt),
    check("auth_ceremonies_digest_check", sql`${table.secretDigest} ~ '^[0-9a-f]{64}$'`),
    check(
      "auth_ceremonies_state_time_check",
      sql`(${table.state} = 'consumed' and ${table.consumedAt} is not null) or (${table.state} <> 'consumed' and ${table.consumedAt} is null)`,
    ),
    check("auth_ceremonies_expiry_check", sql`${table.expiresAt} > ${table.createdAt}`),
    check("auth_ceremonies_version_check", sql`${table.version} >= 0`),
  ],
);

/** Secret-free, one-attempt recovery/TOTP reveal lifecycle. */
export const authRecoveryRevealOperations = pgTable(
  "auth_recovery_reveal_operations",
  {
    id: appId().primaryKey(),
    operationReferenceDigest: varchar("operation_reference_digest", { length: 64 }).notNull(),
    userId: text("user_id")
      .notNull()
      .references(() => user.id, { onDelete: "cascade" }),
    sessionId: text("session_id")
      .notNull()
      .references(() => session.id, { onDelete: "cascade" }),
    purpose: recoveryRevealPurposeEnum("purpose").notNull(),
    ceremonyId: uuid("ceremony_id")
      .notNull()
      .references(() => authCeremonies.id, { onDelete: "restrict" }),
    state: recoveryRevealStateEnum("state").default("not_started").notNull(),
    startedAt: dateTime("started_at"),
    leaseExpiresAt: dateTime("lease_expires_at"),
    startedRequestId: uuid("started_request_id"),
    completedAt: dateTime("completed_at"),
    completedRequestId: uuid("completed_request_id"),
    failedAt: dateTime("failed_at"),
    failedRequestId: uuid("failed_request_id"),
    expiresAt: dateTime("expires_at").notNull(),
    version: bigint("version", { mode: "bigint" })
      .default(sql`0`)
      .notNull(),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("auth_recovery_reveal_operations_reference_uidx").on(
      table.operationReferenceDigest,
    ),
    uniqueIndex("auth_recovery_reveal_operations_ceremony_uidx").on(table.ceremonyId),
    index("auth_recovery_reveal_operations_binding_idx").on(
      table.userId,
      table.sessionId,
      table.operationReferenceDigest,
    ),
    index("auth_recovery_reveal_operations_pending_lease_idx").on(
      table.state,
      table.leaseExpiresAt,
    ),
    index("auth_recovery_reveal_operations_expires_at_idx").on(table.expiresAt),
    check(
      "auth_recovery_reveal_operations_digest_check",
      sql`${table.operationReferenceDigest} ~ '^[0-9a-f]{64}$'`,
    ),
    check(
      "auth_recovery_reveal_operations_expiry_check",
      sql`${table.expiresAt} > ${table.createdAt}`,
    ),
    check(
      "auth_recovery_reveal_operations_state_time_check",
      sql`(${table.state} = 'not_started' and ${table.startedAt} is null and ${table.leaseExpiresAt} is null and ${table.completedAt} is null and ${table.failedAt} is null) or (${table.state} = 'pending' and ${table.startedAt} is not null and ${table.leaseExpiresAt} > ${table.startedAt} and ${table.leaseExpiresAt} <= ${table.expiresAt} and ${table.startedRequestId} is not null and ${table.completedAt} is null and ${table.failedAt} is null) or (${table.state} = 'completed' and ${table.startedAt} is not null and ${table.leaseExpiresAt} is null and ${table.completedAt} >= ${table.startedAt} and ${table.completedRequestId} is not null and ${table.failedAt} is null) or (${table.state} = 'failed' and ${table.startedAt} is not null and ${table.leaseExpiresAt} is null and ${table.completedAt} is null and ${table.failedAt} >= ${table.startedAt} and ${table.failedRequestId} is not null)`,
    ),
    check("auth_recovery_reveal_operations_version_check", sql`${table.version} >= 0`),
  ],
);

/**
 * One accepted TOTP timestep per user. The caller must insert the actual matched
 * timestep (including any accepted skew), never merely the server's current step.
 */
export const authTotpReplayGuards = pgTable(
  "auth_totp_replay_guards",
  {
    id: appId().primaryKey(),
    userId: text("user_id")
      .notNull()
      .references(() => user.id, { onDelete: "cascade" }),
    sessionId: text("session_id")
      .notNull()
      .references(() => session.id, { onDelete: "cascade" }),
    timestep: bigint("timestep", { mode: "bigint" }).notNull(),
    acceptedAt: dateTime("accepted_at").defaultNow().notNull(),
    expiresAt: dateTime("expires_at").notNull(),
    requestId: uuid("request_id").notNull(),
  },
  (table) => [
    uniqueIndex("auth_totp_replay_guards_user_timestep_uidx").on(table.userId, table.timestep),
    index("auth_totp_replay_guards_expires_at_idx").on(table.expiresAt),
    check("auth_totp_replay_guards_step_check", sql`${table.timestep} >= 0`),
    check("auth_totp_replay_guards_expiry_check", sql`${table.expiresAt} > ${table.acceptedAt}`),
  ],
);

export const authSessionAssurance = pgTable(
  "auth_session_assurance",
  {
    sessionId: text("session_id")
      .primaryKey()
      .references(() => session.id, { onDelete: "cascade" }),
    userId: text("user_id")
      .notNull()
      .references(() => user.id, { onDelete: "cascade" }),
    level: authAssuranceLevelEnum("level").notNull(),
    methods: text("methods").array().notNull(),
    authenticatedAt: dateTime("authenticated_at").notNull(),
    lastStepUpAt: dateTime("last_step_up_at"),
    freshUntil: dateTime("fresh_until").notNull(),
    revokedAt: dateTime("revoked_at"),
    version: bigint("version", { mode: "bigint" })
      .default(sql`0`)
      .notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    index("auth_session_assurance_user_id_idx").on(table.userId),
    index("auth_session_assurance_fresh_until_idx").on(table.freshUntil),
    check(
      "auth_session_assurance_methods_check",
      sql`cardinality(${table.methods}) > 0 and ${table.methods} <@ array['password','totp','passkey','recovery_code']::text[]`,
    ),
    check(
      "auth_session_assurance_time_check",
      sql`${table.freshUntil} >= coalesce(${table.lastStepUpAt}, ${table.authenticatedAt})`,
    ),
    check("auth_session_assurance_version_check", sql`${table.version} >= 0`),
  ],
);

export const authSecurityEvents = pgTable(
  "auth_security_events",
  {
    id: appId().primaryKey(),
    userId: text("user_id").references(() => user.id, { onDelete: "set null" }),
    sessionId: text("session_id").references(() => session.id, {
      onDelete: "set null",
    }),
    kind: authSecurityEventKindEnum("kind").notNull(),
    outcome: text("outcome").notNull(),
    reasonCode: text("reason_code"),
    requestId: uuid("request_id").notNull(),
    context: jsonb("context").default({}).notNull(),
    occurredAt: dateTime("occurred_at").defaultNow().notNull(),
  },
  (table) => [
    index("auth_security_events_user_occurred_idx").on(table.userId, table.occurredAt),
    index("auth_security_events_request_id_idx").on(table.requestId),
    check(
      "auth_security_events_outcome_check",
      sql`${table.outcome} in ('succeeded', 'denied', 'failed', 'pending')`,
    ),
  ],
);
