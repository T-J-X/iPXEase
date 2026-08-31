// cspell:words diskimage uidx uuidv

import { sql } from "drizzle-orm";
import {
  bigint,
  boolean,
  check,
  date,
  foreignKey,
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
import { entitlements } from "./commerce";
import { releaseStatusEnum } from "./enums";
import { auditEvents } from "./operations";

const dateTime = (name: string) => timestamp(name, { mode: "date", withTimezone: true });
const appId = (name = "id") =>
  uuid(name)
    .default(sql`uuidv7()`)
    .notNull();
const version = (name = "version") =>
  bigint(name, { mode: "bigint" })
    .default(sql`0`)
    .notNull();

export const releases = pgTable(
  "releases",
  {
    id: appId().primaryKey(),
    versionName: text("version_name").notNull(),
    build: text("build").notNull(),
    channel: text("channel").default("stable").notNull(),
    status: releaseStatusEnum("status").default("draft").notNull(),
    manifestCanonicalization: text("manifest_canonicalization").notNull(),
    manifestDigest: varchar("manifest_digest", { length: 64 }).notNull(),
    releaseDate: date("release_date", { mode: "date" }),
    releasedAt: dateTime("released_at"),
    pausedAt: dateTime("paused_at"),
    recalledAt: dateTime("recalled_at"),
    predecessorReleaseId: uuid("predecessor_release_id"),
    minimumMacos: text("minimum_macos").notNull(),
    maximumMacos: text("maximum_macos"),
    releaseNotesId: text("release_notes_id").notNull(),
    knownLimitations: jsonb("known_limitations")
      .default(sql`'[]'::jsonb`)
      .notNull(),
    eligibleProductKeys: text("eligible_product_keys").array().notNull(),
    eligibleEntitlementStates: text("eligible_entitlement_states").array().notNull(),
    stateReasonCode: text("state_reason_code"),
    version: version(),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("releases_version_build_uidx").on(table.versionName, table.build),
    uniqueIndex("releases_manifest_digest_uidx").on(table.manifestDigest),
    index("releases_channel_status_released_idx").on(table.channel, table.status, table.releasedAt),
    foreignKey({
      name: "releases_predecessor_release_fk",
      columns: [table.predecessorReleaseId],
      foreignColumns: [table.id],
    }).onDelete("restrict"),
    check("releases_channel_check", sql`${table.channel} = 'stable'`),
    check(
      "releases_manifest_canonicalization_check",
      sql`${table.manifestCanonicalization} = 'ipxease.release-manifest.v1+jcs'`,
    ),
    check("releases_manifest_digest_check", sql`${table.manifestDigest} ~ '^[0-9a-f]{64}$'`),
    check(
      "releases_known_limitations_check",
      sql`jsonb_typeof(${table.knownLimitations}) = 'array'`,
    ),
    check(
      "releases_eligibility_check",
      sql`cardinality(${table.eligibleProductKeys}) > 0 and cardinality(${table.eligibleEntitlementStates}) > 0 and ${table.eligibleEntitlementStates} <@ array['active','past_due_grace','cancel_scheduled']::text[]`,
    ),
    check(
      "releases_state_timestamps_check",
      sql`(${table.status} = 'available' and ${table.releasedAt} is not null and ${table.pausedAt} is null and ${table.recalledAt} is null) or (${table.status} = 'paused' and ${table.releasedAt} is not null and ${table.pausedAt} is not null and ${table.recalledAt} is null) or (${table.status} = 'recalled' and ${table.releasedAt} is not null and ${table.recalledAt} is not null) or (${table.status} in ('draft','candidate') and ${table.releasedAt} is null and ${table.pausedAt} is null and ${table.recalledAt} is null)`,
    ),
    check("releases_version_check", sql`${table.version} >= 0`),
  ],
);

/** Immutable storage identity and exact build provenance for one distributable. */
export const releaseArtifacts = pgTable(
  "release_artifacts",
  {
    id: appId().primaryKey(),
    releaseId: uuid("release_id")
      .notNull()
      .references(() => releases.id, { onDelete: "restrict" }),
    immutableObjectKey: text("immutable_object_key").notNull(),
    objectVersionId: text("object_version_id").notNull(),
    artifactKind: text("artifact_kind").notNull(),
    fileName: text("file_name").notNull(),
    sizeBytes: bigint("size_bytes", { mode: "bigint" }).notNull(),
    contentType: text("content_type").notNull(),
    sha256: varchar("sha256", { length: 64 }).notNull(),
    provenanceSchemaVersion: integer("provenance_schema_version").notNull(),
    provenanceManifestDigest: varchar("provenance_manifest_digest", {
      length: 64,
    }).notNull(),
    sourceRepository: text("source_repository").notNull(),
    sourceCommit: text("source_commit").notNull(),
    sourceTreeDigest: varchar("source_tree_digest", { length: 64 }).notNull(),
    buildWorkflow: text("build_workflow").notNull(),
    buildRunId: text("build_run_id").notNull(),
    runnerImageDigest: varchar("runner_image_digest", { length: 64 }).notNull(),
    xcodeVersion: text("xcode_version").notNull(),
    macosSdkVersion: text("macos_sdk_version").notNull(),
    swiftVersion: text("swift_version").notNull(),
    provenanceProducedAt: dateTime("provenance_produced_at").notNull(),
    storageState: text("storage_state").default("available").notNull(),
    createdAt: dateTime("created_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("release_artifacts_object_version_uidx").on(
      table.immutableObjectKey,
      table.objectVersionId,
    ),
    uniqueIndex("release_artifacts_release_filename_uidx").on(table.releaseId, table.fileName),
    index("release_artifacts_provenance_digest_idx").on(table.provenanceManifestDigest),
    index("release_artifacts_release_id_idx").on(table.releaseId),
    check("release_artifacts_size_check", sql`${table.sizeBytes} > 0`),
    check(
      "release_artifacts_digests_check",
      sql`${table.sha256} ~ '^[0-9a-f]{64}$' and ${table.provenanceManifestDigest} ~ '^[0-9a-f]{64}$' and ${table.sourceTreeDigest} ~ '^[0-9a-f]{64}$' and ${table.runnerImageDigest} ~ '^[0-9a-f]{64}$'`,
    ),
    check(
      "release_artifacts_source_commit_check",
      sql`${table.sourceCommit} ~ '^[0-9a-f]{40}([0-9a-f]{24})?$'`,
    ),
    check("release_artifacts_provenance_schema_check", sql`${table.provenanceSchemaVersion} > 0`),
    check(
      "release_artifacts_kind_content_type_check",
      sql`(${table.artifactKind} = 'zip' and ${table.contentType} = 'application/zip') or (${table.artifactKind} = 'dmg' and ${table.contentType} = 'application/x-apple-diskimage') or (${table.artifactKind} = 'pkg' and ${table.contentType} = 'application/vnd.apple.installer+xml')`,
    ),
    check(
      "release_artifacts_storage_state_check",
      sql`${table.storageState} in ('available','quarantined','revoked')`,
    ),
  ],
);

/** One row per Mach-O slice; the uniqueness constraint rejects duplicate bindings. */
export const releaseArtifactArchitectures = pgTable(
  "release_artifact_architectures",
  {
    id: appId().primaryKey(),
    artifactId: uuid("artifact_id")
      .notNull()
      .references(() => releaseArtifacts.id, { onDelete: "cascade" }),
    architecture: text("architecture").notNull(),
    sliceSha256: varchar("slice_sha256", { length: 64 }).notNull(),
  },
  (table) => [
    uniqueIndex("release_artifact_architectures_artifact_arch_uidx").on(
      table.artifactId,
      table.architecture,
    ),
    index("release_artifact_architectures_artifact_idx").on(table.artifactId),
    check(
      "release_artifact_architectures_name_check",
      sql`${table.architecture} in ('arm64','x86_64')`,
    ),
    check(
      "release_artifact_architectures_digest_check",
      sql`${table.sliceSha256} ~ '^[0-9a-f]{64}$'`,
    ),
  ],
);

/**
 * Evidence detail is a versioned, typed discriminated object. It contains no
 * command output, certificate, ticket, appcast body, or scanner report bytes.
 */
export const releaseEvidence = pgTable(
  "release_evidence",
  {
    id: appId().primaryKey(),
    artifactId: uuid("artifact_id")
      .notNull()
      .references(() => releaseArtifacts.id, { onDelete: "restrict" }),
    kind: text("kind").notNull(),
    passed: boolean("passed").notNull(),
    evidenceReference: text("evidence_reference").notNull(),
    evidenceDigest: varchar("evidence_digest", { length: 64 }).notNull(),
    targetOsVersion: text("target_os_version"),
    targetArchitecture: text("target_architecture"),
    detailsSchemaVersion: integer("details_schema_version").default(1).notNull(),
    details: jsonb("details").notNull(),
    verifiedAt: dateTime("verified_at").notNull(),
    createdAt: dateTime("created_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("release_evidence_artifact_singleton_kind_uidx")
      .on(table.artifactId, table.kind)
      .where(sql`${table.kind} <> 'clean_machine_install_launch_passed'`),
    uniqueIndex("release_evidence_artifact_clean_target_uidx")
      .on(table.artifactId, table.kind, table.targetOsVersion, table.targetArchitecture)
      .where(sql`${table.kind} = 'clean_machine_install_launch_passed'`),
    check(
      "release_evidence_kind_check",
      sql`${table.kind} in ('artifact_digest_verified','build_provenance_verified','architecture_binding_verified','code_signature_verified','notarization_verified','gatekeeper_verified','sparkle_update_verified','clean_machine_install_launch_passed','malware_scan_passed')`,
    ),
    check(
      "release_evidence_target_check",
      sql`(${table.kind} = 'clean_machine_install_launch_passed' and ${table.targetOsVersion} is not null and ${table.targetArchitecture} in ('arm64','x86_64') and ${table.details}->>'osVersion' = ${table.targetOsVersion} and ${table.details}->>'architecture' = ${table.targetArchitecture}) or (${table.kind} <> 'clean_machine_install_launch_passed' and ${table.targetOsVersion} is null and ${table.targetArchitecture} is null)`,
    ),
    check("release_evidence_digest_check", sql`${table.evidenceDigest} ~ '^[0-9a-f]{64}$'`),
    check(
      "release_evidence_details_check",
      sql`${table.detailsSchemaVersion} > 0 and jsonb_typeof(${table.details}) = 'object'`,
    ),
    check(
      "release_evidence_required_keys_check",
      sql`case ${table.kind} when 'artifact_digest_verified' then ${table.details} ? 'sha256' when 'build_provenance_verified' then ${table.details} ? 'provenanceManifestDigest' when 'architecture_binding_verified' then ${table.details} ? 'binarySlicesDigest' when 'code_signature_verified' then ${table.details} ?& array['developerIdApplication','teamId','designatedRequirement','hardenedRuntime','secureTimestamp','nestedCodeVerified'] when 'notarization_verified' then ${table.details} ?& array['submissionId','logDigest','ticketDigest','stapled'] when 'gatekeeper_verified' then ${table.details} ?& array['assessmentType','authority'] when 'sparkle_update_verified' then ${table.details} ?& array['sparkleVersion','appcastDigest','enclosureEd25519Signature'] when 'clean_machine_install_launch_passed' then ${table.details} ?& array['osVersion','architecture','evidenceDigest'] when 'malware_scan_passed' then ${table.details} ?& array['engine','engineVersion','definitionsVersion','scannedAt'] else false end`,
    ),
    check(
      "release_evidence_required_true_values_check",
      sql`${table.kind} <> 'code_signature_verified' or ((${table.details}->>'hardenedRuntime')::boolean and (${table.details}->>'secureTimestamp')::boolean and (${table.details}->>'nestedCodeVerified')::boolean)`,
    ),
    check(
      "release_evidence_stapled_check",
      sql`${table.kind} <> 'notarization_verified' or (${table.details}->>'stapled')::boolean`,
    ),
  ],
);

/** Reviewer decisions are separate rows and one person cannot fill both roles. */
export const releaseApprovals = pgTable(
  "release_approvals",
  {
    id: appId().primaryKey(),
    releaseId: uuid("release_id")
      .notNull()
      .references(() => releases.id, { onDelete: "restrict" }),
    role: text("role").notNull(),
    reviewerReference: text("reviewer_reference").notNull(),
    approvedManifestDigest: varchar("approved_manifest_digest", {
      length: 64,
    }).notNull(),
    passed: boolean("passed").notNull(),
    approvedAt: dateTime("approved_at").notNull(),
    createdAt: dateTime("created_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("release_approvals_release_role_uidx").on(table.releaseId, table.role),
    uniqueIndex("release_approvals_release_reviewer_uidx").on(
      table.releaseId,
      table.reviewerReference,
    ),
    index("release_approvals_release_id_idx").on(table.releaseId),
    check(
      "release_approvals_role_check",
      sql`${table.role} in ('release_reviewer','security_reviewer')`,
    ),
    check(
      "release_approvals_digest_check",
      sql`${table.approvedManifestDigest} ~ '^[0-9a-f]{64}$'`,
    ),
  ],
);

export const releaseEligibility = pgTable(
  "release_eligibility",
  {
    id: appId().primaryKey(),
    releaseId: uuid("release_id")
      .notNull()
      .references(() => releases.id, { onDelete: "cascade" }),
    entitlementId: uuid("entitlement_id")
      .notNull()
      .references(() => entitlements.id, { onDelete: "cascade" }),
    eligible: boolean("eligible").notNull(),
    reasonCode: text("reason_code"),
    entitlementProjectionVersion: bigint("entitlement_projection_version", {
      mode: "bigint",
    }).notNull(),
    releaseVersion: bigint("release_version", { mode: "bigint" }).notNull(),
    evaluatedAt: dateTime("evaluated_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("release_eligibility_release_entitlement_uidx").on(
      table.releaseId,
      table.entitlementId,
    ),
    index("release_eligibility_entitlement_idx").on(table.entitlementId),
    check(
      "release_eligibility_versions_check",
      sql`${table.entitlementProjectionVersion} >= 0 and ${table.releaseVersion} >= 0`,
    ),
  ],
);

export const releaseStateTransitions = pgTable(
  "release_state_transitions",
  {
    id: appId().primaryKey(),
    releaseId: uuid("release_id")
      .notNull()
      .references(() => releases.id, { onDelete: "restrict" }),
    fromState: releaseStatusEnum("from_state").notNull(),
    toState: releaseStatusEnum("to_state").notNull(),
    expectedVersion: bigint("expected_version", { mode: "bigint" }).notNull(),
    resultingVersion: bigint("resulting_version", { mode: "bigint" }).notNull(),
    auditEventId: uuid("audit_event_id")
      .notNull()
      .references(() => auditEvents.id, { onDelete: "restrict" }),
    reasonCode: text("reason_code"),
    transitionedAt: dateTime("transitioned_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("release_state_transitions_release_version_uidx").on(
      table.releaseId,
      table.resultingVersion,
    ),
    uniqueIndex("release_state_transitions_audit_event_uidx").on(table.auditEventId),
    check(
      "release_state_transitions_versions_check",
      sql`${table.expectedVersion} >= 0 and ${table.resultingVersion} = ${table.expectedVersion} + 1`,
    ),
    check("release_state_transitions_change_check", sql`${table.fromState} <> ${table.toState}`),
  ],
);

/** Append-only catalogue history; each revision names its release and audit. */
export const releaseCatalogueRevisions = pgTable(
  "release_catalogue_revisions",
  {
    id: appId().primaryKey(),
    channel: text("channel").notNull(),
    revision: bigint("revision", { mode: "bigint" }).notNull(),
    releaseId: uuid("release_id")
      .notNull()
      .references(() => releases.id, { onDelete: "restrict" }),
    manifestDigest: varchar("manifest_digest", { length: 64 }).notNull(),
    auditEventId: uuid("audit_event_id")
      .notNull()
      .references(() => auditEvents.id, { onDelete: "restrict" }),
    reason: text("reason").notNull(),
    createdAt: dateTime("created_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("release_catalogue_revisions_channel_revision_uidx").on(
      table.channel,
      table.revision,
    ),
    uniqueIndex("release_catalogue_revisions_audit_event_uidx").on(table.auditEventId),
    index("release_catalogue_revisions_release_idx").on(table.releaseId),
    check("release_catalogue_revisions_channel_check", sql`${table.channel} = 'stable'`),
    check("release_catalogue_revisions_revision_check", sql`${table.revision} > 0`),
    check(
      "release_catalogue_revisions_digest_check",
      sql`${table.manifestDigest} ~ '^[0-9a-f]{64}$'`,
    ),
    check(
      "release_catalogue_revisions_reason_check",
      sql`${table.reason} in ('publish','rollback','recall')`,
    ),
  ],
);

/** Single mutable pointer; transaction code advances it with compare-and-set. */
export const releaseCatalogueHeads = pgTable(
  "release_catalogue_heads",
  {
    channel: text("channel").primaryKey(),
    revision: bigint("revision", { mode: "bigint" }).notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    foreignKey({
      name: "release_catalogue_heads_revision_fk",
      columns: [table.channel, table.revision],
      foreignColumns: [releaseCatalogueRevisions.channel, releaseCatalogueRevisions.revision],
    }).onDelete("restrict"),
    check("release_catalogue_heads_channel_check", sql`${table.channel} = 'stable'`),
    check("release_catalogue_heads_revision_check", sql`${table.revision} > 0`),
  ],
);

/** Only a digest of the short-lived, purpose-bound bounded-replay grant is retained. */
export const downloadGrants = pgTable(
  "download_grants",
  {
    id: appId().primaryKey(),
    grantReferenceDigest: varchar("grant_reference_digest", {
      length: 64,
    }).notNull(),
    artifactId: uuid("artifact_id")
      .notNull()
      .references(() => releaseArtifacts.id, { onDelete: "restrict" }),
    entitlementId: uuid("entitlement_id")
      .notNull()
      .references(() => entitlements.id, { onDelete: "restrict" }),
    beneficiaryUserId: text("beneficiary_user_id")
      .notNull()
      .references(() => user.id, { onDelete: "cascade" }),
    activeOrganizationId: text("active_organization_id").references(() => organization.id, {
      onDelete: "cascade",
    }),
    sessionId: text("session_id").references(() => session.id, {
      onDelete: "set null",
    }),
    requestId: uuid("request_id").notNull(),
    auditEventId: uuid("audit_event_id")
      .notNull()
      .references(() => auditEvents.id, { onDelete: "restrict" }),
    issuedAt: dateTime("issued_at").defaultNow().notNull(),
    expiresAt: dateTime("expires_at").notNull(),
    maxRequests: integer("max_requests").notNull(),
    requestCount: integer("request_count").default(0).notNull(),
    maxBytes: bigint("max_bytes", { mode: "bigint" }).notNull(),
    bytesServed: bigint("bytes_served", { mode: "bigint" })
      .default(sql`0`)
      .notNull(),
    lastAccessedAt: dateTime("last_accessed_at"),
    revokedAt: dateTime("revoked_at"),
    revocationReason: text("revocation_reason"),
  },
  (table) => [
    uniqueIndex("download_grants_reference_digest_uidx").on(table.grantReferenceDigest),
    uniqueIndex("download_grants_audit_event_uidx").on(table.auditEventId),
    index("download_grants_entitlement_idx").on(table.entitlementId),
    index("download_grants_user_expires_idx").on(table.beneficiaryUserId, table.expiresAt),
    index("download_grants_expires_idx").on(table.expiresAt),
    check("download_grants_digest_check", sql`${table.grantReferenceDigest} ~ '^[0-9a-f]{64}$'`),
    check("download_grants_expiry_check", sql`${table.expiresAt} > ${table.issuedAt}`),
    check(
      "download_grants_budget_check",
      sql`${table.maxRequests} > 0 and ${table.requestCount} >= 0 and ${table.requestCount} <= ${table.maxRequests} and ${table.maxBytes} > 0 and ${table.bytesServed} >= 0 and ${table.bytesServed} <= ${table.maxBytes}`,
    ),
    check(
      "download_grants_revocation_check",
      sql`${table.revokedAt} is not null or ${table.revocationReason} is null`,
    ),
  ],
);
