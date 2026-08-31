// cspell:words licen nonnulls uidx uuidv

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
import { member, organization, user } from "./auth";
import { entitlements } from "./commerce";
import {
  activationStatusEnum,
  deploymentEnvironmentEnum,
  licenseStatusEnum,
  reconciliationStatusEnum,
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

export const licenses = pgTable(
  "licenses",
  {
    id: appId().primaryKey(),
    environment: deploymentEnvironmentEnum("environment").notNull(),
    keygenLicenseId: text("keygen_license_id"),
    keygenPolicyId: text("keygen_policy_id").notNull(),
    policyKey: text("policy_key").notNull(),
    ownerUserId: text("owner_user_id").references(() => user.id, {
      onDelete: "restrict",
    }),
    ownerOrganizationId: text("owner_organization_id").references(() => organization.id, {
      onDelete: "restrict",
    }),
    status: licenseStatusEnum("status").default("provisioning").notNull(),
    plan: text("plan").notNull(),
    useScope: text("use_scope").notNull(),
    versionScope: text("version_scope").notNull(),
    currentMajorVersion: integer("current_major_version"),
    updateCoverageEndsAt: dateTime("update_coverage_ends_at"),
    offlineMode: text("offline_mode").notNull(),
    maxOfflineSeconds: integer("max_offline_seconds"),
    keySuffix: varchar("key_suffix", { length: 12 }),
    provisioningKey: text("provisioning_key").notNull(),
    activationLimit: integer("activation_limit").notNull(),
    activeActivationCount: integer("active_activation_count").default(0).notNull(),
    issuedAt: dateTime("issued_at"),
    expiresAt: dateTime("expires_at"),
    lastValidatedAt: dateTime("last_validated_at"),
    providerUpdatedAt: dateTime("provider_updated_at"),
    lastEventOccurredAt: dateTime("last_event_occurred_at").notNull(),
    sourceEventId: text("source_event_id").notNull(),
    sourceProvider: text("source_provider").notNull(),
    sourceProjectionVersion: bigint("source_projection_version", {
      mode: "bigint",
    }).notNull(),
    sourceOccurredAt: dateTime("source_occurred_at").notNull(),
    projectionVersion: version("projection_version"),
    reconciliationVersion: version("reconciliation_version"),
    reconciledAt: dateTime("reconciled_at"),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("licenses_provider_uidx")
      .on(table.environment, table.keygenLicenseId)
      .where(sql`${table.keygenLicenseId} is not null`),
    uniqueIndex("licenses_provisioning_key_uidx").on(table.environment, table.provisioningKey),
    index("licenses_owner_user_status_idx").on(table.ownerUserId, table.status),
    index("licenses_owner_org_status_idx").on(table.ownerOrganizationId, table.status),
    index("licenses_status_expiry_idx").on(table.status, table.expiresAt),
    index("licenses_environment_policy_key_idx").on(table.environment, table.policyKey),
    check(
      "licenses_exactly_one_owner_check",
      sql`num_nonnulls(${table.ownerUserId}, ${table.ownerOrganizationId}) = 1`,
    ),
    check(
      "licenses_activation_counts_check",
      sql`${table.activationLimit} >= 0 and ${table.activeActivationCount} >= 0`,
    ),
    check(
      "licenses_provider_identity_check",
      sql`(${table.status} = 'provisioning' and ${table.keygenLicenseId} is null) or (${table.status} <> 'provisioning' and ${table.keygenLicenseId} is not null)`,
    ),
    check(
      "licenses_plan_owner_check",
      sql`(${table.plan} in ('trial','personal','pro') and ${table.ownerUserId} is not null and ${table.ownerOrganizationId} is null) or (${table.plan} = 'business' and ${table.ownerUserId} is null and ${table.ownerOrganizationId} is not null)`,
    ),
    check(
      "licenses_use_scope_check",
      sql`(${table.plan} = 'trial' and ${table.useScope} = 'evaluation') or (${table.plan} = 'personal' and ${table.useScope} = 'personal_non_commercial') or (${table.plan} = 'pro' and ${table.useScope} = 'commercial') or (${table.plan} = 'business' and ${table.useScope} = 'organisation_commercial')`,
    ),
    check(
      "licenses_version_scope_check",
      sql`(${table.versionScope} = 'current_major' and ${table.currentMajorVersion} > 0) or (${table.versionScope} = 'continuous' and ${table.currentMajorVersion} is null)`,
    ),
    check(
      "licenses_expiry_policy_check",
      sql`(${table.plan} = 'personal' and ${table.expiresAt} is null and ${table.updateCoverageEndsAt} is not null) or (${table.plan} in ('trial','pro','business') and ${table.expiresAt} is not null)`,
    ),
    check(
      "licenses_offline_policy_check",
      sql`(${table.offlineMode} = 'none' and ${table.maxOfflineSeconds} is null) or (${table.offlineMode} in ('bounded','signed_file_optional') and ${table.maxOfflineSeconds} > 0)`,
    ),
    check(
      "licenses_source_check",
      sql`${table.sourceProvider} in ('paddle','internal') and ${table.sourceProjectionVersion} >= 0`,
    ),
    check(
      "licenses_key_suffix_check",
      sql`${table.keySuffix} is null or char_length(${table.keySuffix}) between 4 and 12`,
    ),
    check(
      "licenses_versions_check",
      sql`${table.projectionVersion} >= 0 and ${table.reconciliationVersion} >= 0 and ${table.sourceProjectionVersion} >= 0`,
    ),
  ],
);

export const licenseEntitlements = pgTable(
  "license_entitlements",
  {
    id: appId().primaryKey(),
    licenseId: uuid("license_id")
      .notNull()
      .references(() => licenses.id, { onDelete: "cascade" }),
    entitlementId: uuid("entitlement_id")
      .notNull()
      .references(() => entitlements.id, { onDelete: "restrict" }),
    createdAt: dateTime("created_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("license_entitlements_pair_uidx").on(table.licenseId, table.entitlementId),
    index("license_entitlements_entitlement_id_idx").on(table.entitlementId),
  ],
);

/** Local organisation-member assignment; Keygen remains licence truth. */
export const organisationLicenceAssignments = pgTable(
  "organisation_licence_assignments",
  {
    id: appId().primaryKey(),
    organizationId: text("organization_id")
      .notNull()
      .references(() => organization.id, { onDelete: "restrict" }),
    memberId: text("member_id").references(() => member.id, {
      onDelete: "set null",
    }),
    /** Stable local reference retained after Better Auth deletes membership. */
    membershipReference: text("membership_reference").notNull(),
    licenseId: uuid("license_id")
      .notNull()
      .references(() => licenses.id, { onDelete: "restrict" }),
    state: text("state").default("active").notNull(),
    assignedAt: dateTime("assigned_at").defaultNow().notNull(),
    releasedAt: dateTime("released_at"),
    releasedByRequestId: uuid("released_by_request_id"),
    consequenceRevision: bigint("consequence_revision", {
      mode: "bigint",
    }).notNull(),
    version: version(),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("organisation_licence_assignments_active_member_licence_uidx")
      .on(table.memberId, table.licenseId)
      .where(sql`${table.state} = 'active'`),
    index("organisation_licence_assignments_org_member_state_idx").on(
      table.organizationId,
      table.memberId,
      table.state,
    ),
    index("organisation_licence_assignments_membership_reference_idx").on(
      table.membershipReference,
    ),
    index("organisation_licence_assignments_licence_state_idx").on(table.licenseId, table.state),
    check(
      "organisation_licence_assignments_state_check",
      sql`${table.state} in ('active','released')`,
    ),
    check(
      "organisation_licence_assignments_release_check",
      sql`(${table.state} = 'active' and ${table.memberId} is not null and ${table.releasedAt} is null and ${table.releasedByRequestId} is null) or (${table.state} = 'released' and ${table.releasedAt} is not null and ${table.releasedByRequestId} is not null)`,
    ),
    check(
      "organisation_licence_assignments_versions_check",
      sql`${table.consequenceRevision} >= 0 and ${table.version} >= 0`,
    ),
  ],
);

export const licenseActivations = pgTable(
  "license_activations",
  {
    id: appId().primaryKey(),
    licenseId: uuid("license_id")
      .notNull()
      .references(() => licenses.id, { onDelete: "cascade" }),
    assignmentId: uuid("assignment_id").references(() => organisationLicenceAssignments.id, {
      onDelete: "restrict",
    }),
    environment: deploymentEnvironmentEnum("environment").notNull(),
    keygenMachineId: text("keygen_machine_id").notNull(),
    devicePublicId: text("device_public_id"),
    deviceBindingDigest: varchar("device_binding_digest", { length: 64 }),
    status: activationStatusEnum("status").default("pending").notNull(),
    platform: text("platform").default("macos").notNull(),
    architecture: text("architecture").default("unknown").notNull(),
    activatedAt: dateTime("activated_at").notNull(),
    lastSeenAt: dateTime("last_seen_at"),
    deactivatedAt: dateTime("deactivated_at"),
    providerUpdatedAt: dateTime("provider_updated_at").notNull(),
    lastEventOccurredAt: dateTime("last_event_occurred_at").notNull(),
    sourceEventId: text("source_event_id").notNull(),
    projectionVersion: version("projection_version"),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("license_activations_provider_uidx").on(table.environment, table.keygenMachineId),
    uniqueIndex("license_activations_public_device_uidx")
      .on(table.licenseId, table.devicePublicId)
      .where(sql`${table.devicePublicId} is not null`),
    index("license_activations_license_status_idx").on(table.licenseId, table.status),
    index("license_activations_assignment_status_idx").on(table.assignmentId, table.status),
    index("license_activations_last_seen_idx").on(table.lastSeenAt),
    check(
      "license_activations_digest_check",
      sql`${table.deviceBindingDigest} is null or ${table.deviceBindingDigest} ~ '^[0-9a-f]{64}$'`,
    ),
    check("license_activations_platform_check", sql`${table.platform} = 'macos'`),
    check(
      "license_activations_architecture_check",
      sql`${table.architecture} in ('arm64','x86_64','universal','unknown')`,
    ),
    check(
      "license_activations_deactivation_check",
      sql`(${table.status} in ('deactivated','revoked') and ${table.deactivatedAt} is not null) or (${table.status} not in ('deactivated','revoked') and ${table.deactivatedAt} is null)`,
    ),
    check(
      "license_activations_time_check",
      sql`${table.lastSeenAt} is null or ${table.lastSeenAt} >= ${table.activatedAt}`,
    ),
    check("license_activations_version_check", sql`${table.projectionVersion} >= 0`),
  ],
);

export const deviceLabels = pgTable(
  "device_labels",
  {
    id: appId().primaryKey(),
    activationId: uuid("activation_id")
      .notNull()
      .references(() => licenseActivations.id, { onDelete: "cascade" }),
    label: text("label").notNull(),
    updatedByUserId: text("updated_by_user_id").references(() => user.id, {
      onDelete: "set null",
    }),
    version: version(),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("device_labels_activation_id_uidx").on(table.activationId),
    index("device_labels_updated_by_user_idx").on(table.updatedByUserId),
    check("device_labels_label_check", sql`char_length(${table.label}) between 1 and 255`),
    check("device_labels_version_check", sql`${table.version} >= 0`),
  ],
);

/** Durable local idempotency receipts; provider projections contain no keys. */
export const licensingOperationReceipts = pgTable(
  "licensing_operation_receipts",
  {
    id: appId().primaryKey(),
    kind: text("kind").notNull(),
    requestKeyDigest: varchar("request_key_digest", { length: 64 }).notNull(),
    requestPayloadDigest: varchar("request_payload_digest", {
      length: 64,
    }).notNull(),
    requestPayload: jsonb("request_payload").notNull(),
    status: text("status").default("processing").notNull(),
    outcome: text("outcome"),
    licenseId: uuid("license_id").references(() => licenses.id, {
      onDelete: "set null",
    }),
    activationId: uuid("activation_id").references(() => licenseActivations.id, {
      onDelete: "set null",
    }),
    providerProjection: jsonb("provider_projection")
      .default(sql`'{}'::jsonb`)
      .notNull(),
    bindingPseudonymDigest: varchar("binding_pseudonym_digest", {
      length: 64,
    }),
    availableAt: dateTime("available_at").defaultNow().notNull(),
    leaseExpiresAt: dateTime("lease_expires_at"),
    completedAt: dateTime("completed_at"),
    version: version(),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("licensing_operation_receipts_request_uidx").on(table.kind, table.requestKeyDigest),
    index("licensing_operation_receipts_status_available_idx").on(table.status, table.availableAt),
    index("licensing_operation_receipts_status_lease_idx").on(table.status, table.leaseExpiresAt),
    index("licensing_operation_receipts_license_idx").on(table.licenseId),
    index("licensing_operation_receipts_activation_idx").on(table.activationId),
    check(
      "licensing_operation_receipts_kind_check",
      sql`${table.kind} in ('provision_licence','rotate_licence','revoke_licence','activate_device','deactivate_device')`,
    ),
    check(
      "licensing_operation_receipts_status_check",
      sql`${table.status} in ('processing','queued','succeeded','denied','manual_review')`,
    ),
    check(
      "licensing_operation_receipts_digest_check",
      sql`${table.requestKeyDigest} ~ '^[0-9a-f]{64}$' and ${table.requestPayloadDigest} ~ '^[0-9a-f]{64}$' and (${table.bindingPseudonymDigest} is null or ${table.bindingPseudonymDigest} ~ '^[0-9a-f]{64}$')`,
    ),
    check(
      "licensing_operation_receipts_lease_check",
      sql`(${table.status} = 'processing' and ${table.leaseExpiresAt} is not null and ${table.completedAt} is null) or (${table.status} <> 'processing' and ${table.leaseExpiresAt} is null)`,
    ),
    check(
      "licensing_operation_receipts_completion_check",
      sql`(${table.status} in ('succeeded','denied','manual_review') and ${table.completedAt} is not null) or (${table.status} in ('processing','queued') and ${table.completedAt} is null)`,
    ),
    check(
      "licensing_operation_receipts_schedule_check",
      sql`${table.status} <> 'queued' or ${table.availableAt} > ${table.updatedAt}`,
    ),
    check(
      "licensing_operation_receipts_activation_outcome_check",
      sql`${table.kind} <> 'activate_device' or (${table.status} = 'processing' and ${table.outcome} is null) or (${table.status} = 'queued' and ${table.outcome} in ('vendor_unavailable','ambiguous_activation')) or (${table.status} = 'succeeded' and ${table.outcome} = 'activated' and ${table.activationId} is not null) or (${table.status} = 'denied' and ${table.outcome} in ('limit_reached','fingerprint_conflict')) or (${table.status} = 'manual_review' and ${table.outcome} = 'ambiguous_machines')`,
    ),
    check(
      "licensing_operation_receipts_activation_claim_check",
      sql`${table.kind} <> 'activate_device' or (${table.licenseId} is not null and ${table.bindingPseudonymDigest} is not null and ${table.requestPayload}->>'canonicalization' = 'ipxease.activation-claim.v1+ordered-json' and ${table.requestPayload}->>'action' = 'activate_device' and ${table.requestPayload}#>>'{resource,localLicenceId}' = ${table.licenseId}::text and ${table.requestPayload}#>>'{device,deviceBindingPseudonym}' ~ '^[A-Za-z0-9_-]{43}$' and not (${table.requestPayload}::text ~* '"(raw_?)?(fingerprint|licen[cs]e_?key)"[[:space:]]*:'))`,
    ),
    check(
      "licensing_operation_receipts_version_check",
      sql`${table.version} >= 0 and jsonb_typeof(${table.requestPayload}) = 'object' and jsonb_typeof(${table.providerProjection}) = 'object'`,
    ),
  ],
);

export const licenseReconciliationRuns = pgTable(
  "license_reconciliation_runs",
  {
    id: appId().primaryKey(),
    environment: deploymentEnvironmentEnum("environment").notNull(),
    licenseId: uuid("license_id").references(() => licenses.id, {
      onDelete: "set null",
    }),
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
    index("license_reconciliation_status_created_idx").on(table.status, table.createdAt),
    index("license_reconciliation_license_id_idx").on(table.licenseId),
    check(
      "license_reconciliation_counts_check",
      sql`${table.checkedCount} >= 0 and ${table.repairedCount} >= 0 and ${table.repairedCount} <= ${table.checkedCount}`,
    ),
    check(
      "license_reconciliation_completion_check",
      sql`${table.completedAt} is null or (${table.startedAt} is not null and ${table.completedAt} >= ${table.startedAt})`,
    ),
  ],
);
