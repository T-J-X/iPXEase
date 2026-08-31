// cspell:words nonnulls uidx uuidv

import { sql } from "drizzle-orm";
import {
  bigint,
  boolean,
  check,
  index,
  integer,
  pgTable,
  text,
  timestamp,
  uniqueIndex,
  uuid,
  varchar,
} from "drizzle-orm/pg-core";
import { organization, user } from "./auth";
import {
  catalogueStatusEnum,
  deploymentEnvironmentEnum,
  entitlementStatusEnum,
  subscriptionStatusEnum,
  supportRequestStatusEnum,
  transactionStatusEnum,
  trialStatusEnum,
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

export const customerProfiles = pgTable(
  "customer_profiles",
  {
    id: appId().primaryKey(),
    userId: text("user_id")
      .notNull()
      .references(() => user.id, { onDelete: "cascade" }),
    displayName: text("display_name").notNull(),
    locale: varchar("locale", { length: 35 }).default("en-GB").notNull(),
    marketingPreference: boolean("marketing_preference").default(false).notNull(),
    profileVersion: version("profile_version"),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("customer_profiles_user_id_uidx").on(table.userId),
    check(
      "customer_profiles_display_name_check",
      sql`char_length(${table.displayName}) between 1 and 120`,
    ),
    check("customer_profiles_version_check", sql`${table.profileVersion} >= 0`),
  ],
);

export const billingCustomers = pgTable(
  "billing_customers",
  {
    id: appId().primaryKey(),
    environment: deploymentEnvironmentEnum("environment").notNull(),
    ownerUserId: text("owner_user_id").references(() => user.id, {
      onDelete: "restrict",
    }),
    ownerOrganizationId: text("owner_organization_id").references(() => organization.id, {
      onDelete: "restrict",
    }),
    paddleCustomerId: text("paddle_customer_id").notNull(),
    state: text("state").default("active").notNull(),
    providerUpdatedAt: dateTime("provider_updated_at"),
    lastEventOccurredAt: dateTime("last_event_occurred_at"),
    projectionVersion: version("projection_version"),
    reconciledAt: dateTime("reconciled_at"),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("billing_customers_provider_uidx").on(table.environment, table.paddleCustomerId),
    uniqueIndex("billing_customers_user_environment_uidx")
      .on(table.ownerUserId, table.environment)
      .where(sql`${table.ownerUserId} is not null`),
    uniqueIndex("billing_customers_org_environment_uidx")
      .on(table.ownerOrganizationId, table.environment)
      .where(sql`${table.ownerOrganizationId} is not null`),
    index("billing_customers_owner_user_idx").on(table.ownerUserId),
    index("billing_customers_owner_org_idx").on(table.ownerOrganizationId),
    check(
      "billing_customers_exactly_one_owner_check",
      sql`num_nonnulls(${table.ownerUserId}, ${table.ownerOrganizationId}) = 1`,
    ),
    check(
      "billing_customers_state_check",
      sql`${table.state} in ('active', 'archived', 'manual_review')`,
    ),
    check("billing_customers_projection_version_check", sql`${table.projectionVersion} >= 0`),
  ],
);

export const catalogProducts = pgTable(
  "catalog_products",
  {
    id: appId().primaryKey(),
    productKey: text("product_key").notNull(),
    plan: text("plan").notNull(),
    displayName: text("display_name").notNull(),
    audience: text("audience").notNull(),
    includedMembers: integer("included_members").default(1).notNull(),
    includedActivations: integer("included_activations").notNull(),
    state: catalogueStatusEnum("state").default("draft").notNull(),
    catalogueVersion: version("catalogue_version"),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("catalog_products_product_key_uidx").on(table.productKey),
    check(
      "catalog_products_plan_check",
      sql`${table.plan} in ('trial', 'personal', 'pro', 'business')`,
    ),
    check(
      "catalog_products_audience_check",
      sql`${table.audience} in ('individual', 'organization')`,
    ),
    check(
      "catalog_products_limits_check",
      sql`${table.includedMembers} >= 1 and ${table.includedActivations} >= 0`,
    ),
    check("catalog_products_version_check", sql`${table.catalogueVersion} >= 0`),
  ],
);

export const catalogPrices = pgTable(
  "catalog_prices",
  {
    id: appId().primaryKey(),
    productId: uuid("product_id")
      .notNull()
      .references(() => catalogProducts.id, { onDelete: "restrict" }),
    environment: deploymentEnvironmentEnum("environment").notNull(),
    paddlePriceId: text("paddle_price_id").notNull(),
    priceKey: text("price_key").notNull(),
    cadence: text("cadence").notNull(),
    amountMinor: bigint("amount_minor", { mode: "bigint" }).notNull(),
    currency: varchar("currency", { length: 3 }).notNull(),
    taxPresentation: text("tax_presentation").notNull(),
    state: catalogueStatusEnum("state").default("draft").notNull(),
    effectiveFrom: dateTime("effective_from").notNull(),
    effectiveUntil: dateTime("effective_until"),
    catalogueVersion: version("catalogue_version"),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("catalog_prices_provider_uidx").on(table.environment, table.paddlePriceId),
    uniqueIndex("catalog_prices_key_environment_uidx").on(table.priceKey, table.environment),
    index("catalog_prices_product_id_idx").on(table.productId),
    check("catalog_prices_cadence_check", sql`${table.cadence} in ('none', 'month', 'year')`),
    check("catalog_prices_amount_check", sql`${table.amountMinor} >= 0`),
    check("catalog_prices_currency_check", sql`${table.currency} ~ '^[A-Z]{3}$'`),
    check(
      "catalog_prices_tax_check",
      sql`${table.taxPresentation} in ('inclusive', 'exclusive', 'not_applicable')`,
    ),
    check(
      "catalog_prices_effective_window_check",
      sql`${table.effectiveUntil} is null or ${table.effectiveUntil} > ${table.effectiveFrom}`,
    ),
    check("catalog_prices_version_check", sql`${table.catalogueVersion} >= 0`),
  ],
);

export const trials = pgTable(
  "trials",
  {
    id: appId().primaryKey(),
    ownerUserId: text("owner_user_id").references(() => user.id, {
      onDelete: "restrict",
    }),
    ownerOrganizationId: text("owner_organization_id").references(() => organization.id, {
      onDelete: "restrict",
    }),
    productId: uuid("product_id")
      .notNull()
      .references(() => catalogProducts.id, { onDelete: "restrict" }),
    status: trialStatusEnum("status").default("eligible").notNull(),
    firstActivationAt: dateTime("first_activation_at"),
    startsAt: dateTime("starts_at"),
    endsAt: dateTime("ends_at"),
    convertedAt: dateTime("converted_at"),
    version: version(),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("trials_owner_user_product_uidx")
      .on(table.ownerUserId, table.productId)
      .where(sql`${table.ownerUserId} is not null`),
    uniqueIndex("trials_owner_org_product_uidx")
      .on(table.ownerOrganizationId, table.productId)
      .where(sql`${table.ownerOrganizationId} is not null`),
    index("trials_product_id_idx").on(table.productId),
    check(
      "trials_exactly_one_owner_check",
      sql`num_nonnulls(${table.ownerUserId}, ${table.ownerOrganizationId}) = 1`,
    ),
    check(
      "trials_activation_start_check",
      sql`${table.startsAt} is null or ${table.firstActivationAt} = ${table.startsAt}`,
    ),
    check(
      "trials_window_check",
      sql`${table.endsAt} is null or (${table.startsAt} is not null and ${table.endsAt} > ${table.startsAt})`,
    ),
    check("trials_version_check", sql`${table.version} >= 0`),
  ],
);

export const transactions = pgTable(
  "transactions",
  {
    id: appId().primaryKey(),
    environment: deploymentEnvironmentEnum("environment").notNull(),
    paddleTransactionId: text("paddle_transaction_id").notNull(),
    billingCustomerId: uuid("billing_customer_id")
      .notNull()
      .references(() => billingCustomers.id, { onDelete: "restrict" }),
    ownerUserId: text("owner_user_id").references(() => user.id, {
      onDelete: "restrict",
    }),
    ownerOrganizationId: text("owner_organization_id").references(() => organization.id, {
      onDelete: "restrict",
    }),
    status: transactionStatusEnum("status").notNull(),
    currency: varchar("currency", { length: 3 }).notNull(),
    subtotalMinor: bigint("subtotal_minor", { mode: "bigint" }).notNull(),
    taxMinor: bigint("tax_minor", { mode: "bigint" }).notNull(),
    totalMinor: bigint("total_minor", { mode: "bigint" }).notNull(),
    catalogueVersion: bigint("catalogue_version", { mode: "bigint" }).notNull(),
    providerUpdatedAt: dateTime("provider_updated_at"),
    lastEventOccurredAt: dateTime("last_event_occurred_at").notNull(),
    projectionVersion: version("projection_version"),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("transactions_provider_uidx").on(table.environment, table.paddleTransactionId),
    index("transactions_billing_customer_id_idx").on(table.billingCustomerId),
    index("transactions_owner_user_idx").on(table.ownerUserId),
    index("transactions_owner_org_idx").on(table.ownerOrganizationId),
    index("transactions_status_updated_idx").on(table.status, table.providerUpdatedAt),
    check(
      "transactions_exactly_one_owner_check",
      sql`num_nonnulls(${table.ownerUserId}, ${table.ownerOrganizationId}) = 1`,
    ),
    check(
      "transactions_money_check",
      sql`${table.subtotalMinor} >= 0 and ${table.taxMinor} >= 0 and ${table.totalMinor} >= 0 and ${table.totalMinor} = ${table.subtotalMinor} + ${table.taxMinor}`,
    ),
    check("transactions_currency_check", sql`${table.currency} ~ '^[A-Z]{3}$'`),
    check(
      "transactions_versions_check",
      sql`${table.catalogueVersion} >= 0 and ${table.projectionVersion} >= 0`,
    ),
  ],
);

export const subscriptions = pgTable(
  "subscriptions",
  {
    id: appId().primaryKey(),
    environment: deploymentEnvironmentEnum("environment").notNull(),
    paddleSubscriptionId: text("paddle_subscription_id").notNull(),
    billingCustomerId: uuid("billing_customer_id")
      .notNull()
      .references(() => billingCustomers.id, { onDelete: "restrict" }),
    ownerUserId: text("owner_user_id").references(() => user.id, {
      onDelete: "restrict",
    }),
    ownerOrganizationId: text("owner_organization_id").references(() => organization.id, {
      onDelete: "restrict",
    }),
    status: subscriptionStatusEnum("status").notNull(),
    currency: varchar("currency", { length: 3 }).notNull(),
    currentPeriodStartsAt: dateTime("current_period_starts_at").notNull(),
    currentPeriodEndsAt: dateTime("current_period_ends_at").notNull(),
    scheduledChangeAction: text("scheduled_change_action"),
    scheduledChangeAt: dateTime("scheduled_change_at"),
    canceledAt: dateTime("canceled_at"),
    providerUpdatedAt: dateTime("provider_updated_at"),
    lastEventOccurredAt: dateTime("last_event_occurred_at").notNull(),
    projectionVersion: version("projection_version"),
    reconciledAt: dateTime("reconciled_at"),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("subscriptions_provider_uidx").on(table.environment, table.paddleSubscriptionId),
    index("subscriptions_billing_customer_id_idx").on(table.billingCustomerId),
    index("subscriptions_owner_user_idx").on(table.ownerUserId),
    index("subscriptions_owner_org_idx").on(table.ownerOrganizationId),
    index("subscriptions_status_period_end_idx").on(table.status, table.currentPeriodEndsAt),
    check(
      "subscriptions_exactly_one_owner_check",
      sql`num_nonnulls(${table.ownerUserId}, ${table.ownerOrganizationId}) = 1`,
    ),
    check("subscriptions_currency_check", sql`${table.currency} ~ '^[A-Z]{3}$'`),
    check(
      "subscriptions_period_check",
      sql`${table.currentPeriodEndsAt} > ${table.currentPeriodStartsAt}`,
    ),
    check(
      "subscriptions_scheduled_change_check",
      sql`(${table.scheduledChangeAction} is null and ${table.scheduledChangeAt} is null) or (${table.scheduledChangeAction} in ('cancel','pause','resume','change') and ${table.scheduledChangeAt} is not null)`,
    ),
    check("subscriptions_version_check", sql`${table.projectionVersion} >= 0`),
  ],
);

export const subscriptionItems = pgTable(
  "subscription_items",
  {
    id: appId().primaryKey(),
    subscriptionId: uuid("subscription_id")
      .notNull()
      .references(() => subscriptions.id, { onDelete: "cascade" }),
    catalogPriceId: uuid("catalog_price_id")
      .notNull()
      .references(() => catalogPrices.id, { onDelete: "restrict" }),
    paddleSubscriptionItemId: text("paddle_subscription_item_id").notNull(),
    quantity: integer("quantity").notNull(),
    providerUpdatedAt: dateTime("provider_updated_at"),
    projectionVersion: version("projection_version"),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("subscription_items_provider_uidx").on(table.paddleSubscriptionItemId),
    index("subscription_items_subscription_id_idx").on(table.subscriptionId),
    index("subscription_items_catalog_price_id_idx").on(table.catalogPriceId),
    check("subscription_items_quantity_check", sql`${table.quantity} > 0`),
    check("subscription_items_version_check", sql`${table.projectionVersion} >= 0`),
  ],
);

export const entitlements = pgTable(
  "entitlements",
  {
    id: appId().primaryKey(),
    ownerUserId: text("owner_user_id").references(() => user.id, {
      onDelete: "restrict",
    }),
    ownerOrganizationId: text("owner_organization_id").references(() => organization.id, {
      onDelete: "restrict",
    }),
    productId: uuid("product_id")
      .notNull()
      .references(() => catalogProducts.id, { onDelete: "restrict" }),
    trialId: uuid("trial_id").references(() => trials.id, {
      onDelete: "restrict",
    }),
    transactionId: uuid("transaction_id").references(() => transactions.id, {
      onDelete: "restrict",
    }),
    subscriptionId: uuid("subscription_id").references(() => subscriptions.id, {
      onDelete: "restrict",
    }),
    status: entitlementStatusEnum("status").notNull(),
    sourceProvider: text("source_provider").notNull(),
    sourceEnvironment: text("source_environment").notNull(),
    sourceEventId: text("source_event_id").notNull(),
    sourceOccurredAt: dateTime("source_occurred_at").notNull(),
    sourceResourceUpdatedAt: dateTime("source_resource_updated_at"),
    catalogueVersion: bigint("catalogue_version", { mode: "bigint" }).notNull(),
    billingTerm: text("billing_term"),
    offlineEntitlement: text("offline_entitlement").default("not_allowed").notNull(),
    currentMajorVersion: integer("current_major_version"),
    validFrom: dateTime("valid_from").notNull(),
    validUntil: dateTime("valid_until"),
    activationLimit: integer("activation_limit").notNull(),
    memberLimit: integer("member_limit").default(1).notNull(),
    billingVersion: version("billing_version"),
    licensingVersion: version("licensing_version"),
    projectionVersion: version("projection_version"),
    reconciliationCursor: text("reconciliation_cursor").notNull(),
    reconciledAt: dateTime("reconciled_at"),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("entitlements_source_event_product_uidx").on(
      table.sourceProvider,
      table.sourceEnvironment,
      table.sourceEventId,
      table.productId,
    ),
    index("entitlements_owner_user_status_idx").on(table.ownerUserId, table.status),
    index("entitlements_owner_org_status_idx").on(table.ownerOrganizationId, table.status),
    index("entitlements_product_id_idx").on(table.productId),
    index("entitlements_trial_id_idx").on(table.trialId),
    index("entitlements_transaction_id_idx").on(table.transactionId),
    index("entitlements_subscription_id_idx").on(table.subscriptionId),
    check(
      "entitlements_exactly_one_owner_check",
      sql`num_nonnulls(${table.ownerUserId}, ${table.ownerOrganizationId}) = 1`,
    ),
    check(
      "entitlements_exactly_one_source_check",
      sql`num_nonnulls(${table.trialId}, ${table.transactionId}, ${table.subscriptionId}) = 1`,
    ),
    check(
      "entitlements_limits_check",
      sql`${table.activationLimit} >= 0 and ${table.memberLimit} >= 1`,
    ),
    check(
      "entitlements_billing_term_check",
      sql`${table.billingTerm} is null or ${table.billingTerm} in ('one_time','monthly','annual')`,
    ),
    check(
      "entitlements_offline_check",
      sql`${table.offlineEntitlement} in ('allowed','not_allowed')`,
    ),
    check(
      "entitlements_current_major_check",
      sql`${table.currentMajorVersion} is null or ${table.currentMajorVersion} > 0`,
    ),
    check(
      "entitlements_source_check",
      sql`(${table.sourceProvider} = 'internal' and ${table.sourceEnvironment} = 'internal') or (${table.sourceProvider} = 'paddle' and ${table.sourceEnvironment} in ('sandbox','live'))`,
    ),
    check(
      "entitlements_window_check",
      sql`${table.validUntil} is null or ${table.validUntil} > ${table.validFrom}`,
    ),
    check(
      "entitlements_versions_check",
      sql`${table.catalogueVersion} >= 0 and ${table.billingVersion} >= 0 and ${table.licensingVersion} >= 0 and ${table.projectionVersion} >= 0`,
    ),
  ],
);

export const consentRecords = pgTable(
  "consent_records",
  {
    id: appId().primaryKey(),
    userId: text("user_id").references(() => user.id, { onDelete: "set null" }),
    purpose: text("purpose").notNull(),
    policyVersion: text("policy_version").notNull(),
    granted: boolean("granted").notNull(),
    source: text("source").notNull(),
    capturedAt: dateTime("captured_at").defaultNow().notNull(),
    withdrawnAt: dateTime("withdrawn_at"),
    requestId: uuid("request_id").notNull(),
  },
  (table) => [
    index("consent_records_user_purpose_idx").on(table.userId, table.purpose),
    index("consent_records_request_id_idx").on(table.requestId),
    check(
      "consent_records_withdrawal_check",
      sql`${table.withdrawnAt} is null or ${table.withdrawnAt} >= ${table.capturedAt}`,
    ),
  ],
);

export const supportRequests = pgTable(
  "support_requests",
  {
    id: appId().primaryKey(),
    reference: text("reference").notNull(),
    userId: text("user_id").references(() => user.id, { onDelete: "set null" }),
    contactEmail: text("contact_email").notNull(),
    displayName: text("display_name"),
    category: text("category").notNull(),
    subject: text("subject").notNull(),
    message: text("message").notNull(),
    locale: varchar("locale", { length: 35 }).notNull(),
    idempotencyKeyDigest: varchar("idempotency_key_digest", {
      length: 64,
    }).notNull(),
    status: supportRequestStatusEnum("status").default("received").notNull(),
    requestId: uuid("request_id").notNull(),
    retentionExpiresAt: dateTime("retention_expires_at").notNull(),
    deletionRequestedAt: dateTime("deletion_requested_at"),
    deletedAt: dateTime("deleted_at"),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("support_requests_reference_uidx").on(table.reference),
    uniqueIndex("support_requests_idempotency_digest_uidx").on(table.idempotencyKeyDigest),
    index("support_requests_user_id_idx").on(table.userId),
    index("support_requests_status_created_idx").on(table.status, table.createdAt),
    index("support_requests_retention_expires_idx").on(table.retentionExpiresAt),
    check(
      "support_requests_category_check",
      sql`${table.category} in ('pre_sales','account','billing','licensing','download','technical','security','privacy','other')`,
    ),
    check(
      "support_requests_size_check",
      sql`char_length(${table.contactEmail}) between 3 and 320 and char_length(${table.subject}) between 1 and 200 and char_length(${table.message}) between 1 and 10000`,
    ),
    check("support_requests_digest_check", sql`${table.idempotencyKeyDigest} ~ '^[0-9a-f]{64}$'`),
    check(
      "support_requests_retention_check",
      sql`${table.retentionExpiresAt} > ${table.createdAt} and (${table.deletedAt} is null or ${table.deletedAt} >= ${table.createdAt})`,
    ),
  ],
);
