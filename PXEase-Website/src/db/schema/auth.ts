// cspell:words aaguid dpop uidx

import { sql } from "drizzle-orm";
import {
  bigint,
  boolean,
  check,
  index,
  integer,
  jsonb,
  pgTable,
  text,
  timestamp,
  uniqueIndex,
} from "drizzle-orm/pg-core";

const dateTime = (name: string) => timestamp(name, { mode: "date", withTimezone: true });

/**
 * Better Auth 1.7.2 schema snapshot for the Drizzle adapter with organization,
 * two-factor, passkey, OAuth Provider and database rate-limit plugins enabled.
 *
 * Deliberate adaptations from the official generated shape:
 * - all timestamps are timestamptz;
 * - account includes 1.7.2's `issuer` and unique (issuer, accountId);
 * - IDs remain opaque text because oauthClientAssertion.id is a base64url digest;
 * - load-bearing per-user/member/credential uniqueness is enforced below.
 *
 * Secret/token columns in this file are framework-owned authentication state.
 * IPXEase application tables never reference or project their values.
 */
export const user = pgTable("user", {
  id: text("id").primaryKey(),
  name: text("name").notNull(),
  email: text("email").notNull().unique(),
  emailVerified: boolean("email_verified").default(false).notNull(),
  image: text("image"),
  createdAt: dateTime("created_at").defaultNow().notNull(),
  updatedAt: dateTime("updated_at").defaultNow().notNull(),
  twoFactorEnabled: boolean("two_factor_enabled").default(false),
});

export const organization = pgTable(
  "organization",
  {
    id: text("id").primaryKey(),
    name: text("name").notNull(),
    slug: text("slug").notNull(),
    logo: text("logo"),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    metadata: text("metadata"),
    aggregateVersion: bigint("aggregate_version", { mode: "bigint" })
      .default(sql`0`)
      .notNull(),
    consequenceRevision: bigint("consequence_revision", { mode: "bigint" })
      .default(sql`0`)
      .notNull(),
    deletionState: text("deletion_state").default("active").notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("organization_slug_uidx").on(table.slug),
    check(
      "organization_versions_check",
      sql`${table.aggregateVersion} >= 0 and ${table.consequenceRevision} >= 0`,
    ),
    check(
      "organization_deletion_state_check",
      sql`${table.deletionState} in ('active','deletion_blocked','deletion_pending','deleted')`,
    ),
  ],
);

export const session = pgTable(
  "session",
  {
    id: text("id").primaryKey(),
    expiresAt: dateTime("expires_at").notNull(),
    token: text("token").notNull().unique(),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
    ipAddress: text("ip_address"),
    userAgent: text("user_agent"),
    userId: text("user_id")
      .notNull()
      .references(() => user.id, { onDelete: "cascade" }),
    activeOrganizationId: text("active_organization_id").references(() => organization.id, {
      onDelete: "set null",
    }),
  },
  (table) => [
    index("session_user_id_idx").on(table.userId),
    index("session_active_organization_id_idx").on(table.activeOrganizationId),
    index("session_expires_at_idx").on(table.expiresAt),
  ],
);

export const account = pgTable(
  "account",
  {
    id: text("id").primaryKey(),
    issuer: text("issuer").notNull(),
    accountId: text("account_id").notNull(),
    providerId: text("provider_id").notNull(),
    userId: text("user_id")
      .notNull()
      .references(() => user.id, { onDelete: "cascade" }),
    accessToken: text("access_token"),
    refreshToken: text("refresh_token"),
    idToken: text("id_token"),
    accessTokenExpiresAt: dateTime("access_token_expires_at"),
    refreshTokenExpiresAt: dateTime("refresh_token_expires_at"),
    scope: text("scope"),
    password: text("password"),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("account_issuer_account_id_uidx").on(table.issuer, table.accountId),
    index("account_user_id_idx").on(table.userId),
    index("account_provider_id_idx").on(table.providerId),
  ],
);

export const verification = pgTable(
  "verification",
  {
    id: text("id").primaryKey(),
    identifier: text("identifier").notNull(),
    value: text("value").notNull(),
    expiresAt: dateTime("expires_at").notNull(),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    updatedAt: dateTime("updated_at").defaultNow().notNull(),
  },
  (table) => [
    index("verification_identifier_idx").on(table.identifier),
    index("verification_expires_at_idx").on(table.expiresAt),
  ],
);

export const member = pgTable(
  "member",
  {
    id: text("id").primaryKey(),
    organizationId: text("organization_id")
      .notNull()
      .references(() => organization.id, { onDelete: "cascade" }),
    userId: text("user_id")
      .notNull()
      .references(() => user.id, { onDelete: "cascade" }),
    role: text("role").default("member").notNull(),
    createdAt: dateTime("created_at").defaultNow().notNull(),
  },
  (table) => [
    uniqueIndex("member_organization_user_uidx").on(table.organizationId, table.userId),
    uniqueIndex("member_single_owner_per_organization_uidx")
      .on(table.organizationId)
      .where(sql`${table.role} = 'owner'`),
    index("member_user_id_idx").on(table.userId),
    check("member_role_check", sql`${table.role} in ('owner', 'admin', 'billing', 'member')`),
  ],
);

export const invitation = pgTable(
  "invitation",
  {
    id: text("id").primaryKey(),
    organizationId: text("organization_id")
      .notNull()
      .references(() => organization.id, { onDelete: "cascade" }),
    email: text("email").notNull(),
    role: text("role"),
    status: text("status").default("pending").notNull(),
    expiresAt: dateTime("expires_at").notNull(),
    createdAt: dateTime("created_at").defaultNow().notNull(),
    inviterId: text("inviter_id")
      .notNull()
      .references(() => user.id, { onDelete: "cascade" }),
  },
  (table) => [
    index("invitation_organization_id_idx").on(table.organizationId),
    index("invitation_email_idx").on(table.email),
    index("invitation_inviter_id_idx").on(table.inviterId),
    uniqueIndex("invitation_pending_organization_email_uidx")
      .on(table.organizationId, table.email)
      .where(sql`${table.status} = 'pending'`),
    check(
      "invitation_status_check",
      sql`${table.status} in ('pending', 'accepted', 'rejected', 'canceled')`,
    ),
    check(
      "invitation_role_check",
      sql`${table.role} is null or ${table.role} in ('owner', 'admin', 'billing', 'member')`,
    ),
  ],
);

export const twoFactor = pgTable(
  "two_factor",
  {
    id: text("id").primaryKey(),
    secret: text("secret").notNull(),
    backupCodes: text("backup_codes").notNull(),
    userId: text("user_id")
      .notNull()
      .references(() => user.id, { onDelete: "cascade" }),
    verified: boolean("verified").default(true),
    failedVerificationCount: integer("failed_verification_count").default(0),
    lockedUntil: dateTime("locked_until"),
  },
  (table) => [
    index("two_factor_secret_idx").on(table.secret),
    uniqueIndex("two_factor_user_id_uidx").on(table.userId),
    check(
      "two_factor_failed_count_check",
      sql`${table.failedVerificationCount} is null or ${table.failedVerificationCount} >= 0`,
    ),
  ],
);

export const passkey = pgTable(
  "passkey",
  {
    id: text("id").primaryKey(),
    name: text("name"),
    publicKey: text("public_key").notNull(),
    userId: text("user_id")
      .notNull()
      .references(() => user.id, { onDelete: "cascade" }),
    credentialID: text("credential_id").notNull(),
    counter: integer("counter").notNull(),
    deviceType: text("device_type").notNull(),
    backedUp: boolean("backed_up").notNull(),
    transports: text("transports"),
    createdAt: dateTime("created_at"),
    aaguid: text("aaguid"),
  },
  (table) => [
    index("passkey_user_id_idx").on(table.userId),
    uniqueIndex("passkey_credential_id_uidx").on(table.credentialID),
    check("passkey_counter_check", sql`${table.counter} >= 0`),
  ],
);

export const oauthClient = pgTable(
  "oauth_client",
  {
    id: text("id").primaryKey(),
    clientId: text("client_id").notNull().unique(),
    clientSecret: text("client_secret"),
    clientDiscoveryId: text("client_discovery_id"),
    disabled: boolean("disabled").default(false),
    skipConsent: boolean("skip_consent"),
    enableEndSession: boolean("enable_end_session"),
    subjectType: text("subject_type"),
    scopes: text("scopes").array(),
    clientCredentialsScopes: text("client_credentials_scopes")
      .array()
      .default(sql`'{}'::text[]`),
    userId: text("user_id").references(() => user.id, { onDelete: "cascade" }),
    createdAt: dateTime("created_at"),
    updatedAt: dateTime("updated_at"),
    name: text("name"),
    uri: text("uri"),
    icon: text("icon"),
    contacts: text("contacts").array(),
    tos: text("tos"),
    policy: text("policy"),
    softwareId: text("software_id"),
    softwareVersion: text("software_version"),
    softwareStatement: text("software_statement"),
    redirectUris: text("redirect_uris").array().notNull(),
    postLogoutRedirectUris: text("post_logout_redirect_uris").array(),
    backchannelLogoutUri: text("backchannel_logout_uri"),
    backchannelLogoutSessionRequired: boolean("backchannel_logout_session_required"),
    tokenEndpointAuthMethod: text("token_endpoint_auth_method"),
    applicationType: text("application_type"),
    jwks: text("jwks"),
    jwksUri: text("jwks_uri"),
    grantTypes: text("grant_types").array(),
    responseTypes: text("response_types").array(),
    requirePKCE: boolean("require_pkce"),
    dpopBoundAccessTokens: boolean("dpop_bound_access_tokens").default(false),
    referenceId: text("reference_id"),
    metadata: jsonb("metadata"),
  },
  (table) => [index("oauth_client_user_id_idx").on(table.userId)],
);

export const oauthResource = pgTable("oauth_resource", {
  id: text("id").primaryKey(),
  identifier: text("identifier").notNull().unique(),
  name: text("name").notNull(),
  accessTokenTtl: integer("access_token_ttl"),
  refreshTokenTtl: integer("refresh_token_ttl"),
  signingAlgorithm: text("signing_algorithm"),
  signingKeyId: text("signing_key_id"),
  allowedScopes: text("allowed_scopes").array(),
  customClaims: jsonb("custom_claims"),
  dpopBoundAccessTokensRequired: boolean("dpop_bound_access_tokens_required").default(false),
  disabled: boolean("disabled").default(false),
  createdAt: dateTime("created_at"),
  updatedAt: dateTime("updated_at"),
  policyVersion: integer("policy_version").default(1),
  metadata: jsonb("metadata"),
});

export const oauthClientResource = pgTable(
  "oauth_client_resource",
  {
    id: text("id").primaryKey(),
    clientId: text("client_id")
      .notNull()
      .references(() => oauthClient.clientId, { onDelete: "cascade" }),
    resourceId: text("resource_id")
      .notNull()
      .references(() => oauthResource.identifier, { onDelete: "cascade" }),
    metadata: jsonb("metadata"),
    createdAt: dateTime("created_at"),
  },
  (table) => [
    uniqueIndex("oauth_client_resource_client_resource_uidx").on(table.clientId, table.resourceId),
    index("oauth_client_resource_resource_id_idx").on(table.resourceId),
  ],
);

export const oauthRefreshToken = pgTable(
  "oauth_refresh_token",
  {
    id: text("id").primaryKey(),
    token: text("token").notNull().unique(),
    clientId: text("client_id")
      .notNull()
      .references(() => oauthClient.clientId, { onDelete: "cascade" }),
    sessionId: text("session_id").references(() => session.id, {
      onDelete: "set null",
    }),
    userId: text("user_id")
      .notNull()
      .references(() => user.id, { onDelete: "cascade" }),
    referenceId: text("reference_id"),
    authorizationCodeId: text("authorization_code_id"),
    resources: text("resources").array(),
    requestedUserInfoClaims: text("requested_user_info_claims").array(),
    expiresAt: dateTime("expires_at"),
    createdAt: dateTime("created_at"),
    revoked: dateTime("revoked"),
    rotatedAt: dateTime("rotated_at"),
    rotationReplayResponse: text("rotation_replay_response"),
    rotationReplayExpiresAt: dateTime("rotation_replay_expires_at"),
    authTime: dateTime("auth_time"),
    confirmation: jsonb("confirmation"),
    scopes: text("scopes").array().notNull(),
  },
  (table) => [
    index("oauth_refresh_token_client_id_idx").on(table.clientId),
    index("oauth_refresh_token_session_id_idx").on(table.sessionId),
    index("oauth_refresh_token_user_id_idx").on(table.userId),
    index("oauth_refresh_token_authorization_code_id_idx").on(table.authorizationCodeId),
    index("oauth_refresh_token_expires_at_idx").on(table.expiresAt),
  ],
);

export const oauthAccessToken = pgTable(
  "oauth_access_token",
  {
    id: text("id").primaryKey(),
    token: text("token").unique(),
    clientId: text("client_id")
      .notNull()
      .references(() => oauthClient.clientId, { onDelete: "cascade" }),
    sessionId: text("session_id").references(() => session.id, {
      onDelete: "set null",
    }),
    userId: text("user_id").references(() => user.id, { onDelete: "cascade" }),
    referenceId: text("reference_id"),
    authorizationCodeId: text("authorization_code_id"),
    resources: text("resources").array(),
    requestedUserInfoClaims: text("requested_user_info_claims").array(),
    refreshId: text("refresh_id").references(() => oauthRefreshToken.id, {
      onDelete: "cascade",
    }),
    expiresAt: dateTime("expires_at"),
    createdAt: dateTime("created_at"),
    revoked: dateTime("revoked"),
    confirmation: jsonb("confirmation"),
    scopes: text("scopes").array().notNull(),
  },
  (table) => [
    index("oauth_access_token_client_id_idx").on(table.clientId),
    index("oauth_access_token_session_id_idx").on(table.sessionId),
    index("oauth_access_token_user_id_idx").on(table.userId),
    index("oauth_access_token_authorization_code_id_idx").on(table.authorizationCodeId),
    index("oauth_access_token_refresh_id_idx").on(table.refreshId),
    index("oauth_access_token_expires_at_idx").on(table.expiresAt),
  ],
);

export const oauthConsent = pgTable(
  "oauth_consent",
  {
    id: text("id").primaryKey(),
    clientId: text("client_id")
      .notNull()
      .references(() => oauthClient.clientId, { onDelete: "cascade" }),
    userId: text("user_id").references(() => user.id, { onDelete: "cascade" }),
    referenceId: text("reference_id"),
    resources: text("resources").array(),
    requestedUserInfoClaims: text("requested_user_info_claims").array(),
    scopes: text("scopes").array().notNull(),
    createdAt: dateTime("created_at"),
    updatedAt: dateTime("updated_at"),
  },
  (table) => [
    index("oauth_consent_client_id_idx").on(table.clientId),
    index("oauth_consent_user_id_idx").on(table.userId),
  ],
);

/** The primary key is Better Auth's digest of (method, clientId, jti). */
export const oauthClientAssertion = pgTable(
  "oauth_client_assertion",
  {
    id: text("id").primaryKey(),
    expiresAt: dateTime("expires_at").notNull(),
  },
  (table) => [index("oauth_client_assertion_expires_at_idx").on(table.expiresAt)],
);

export const rateLimit = pgTable(
  "rate_limit",
  {
    id: text("id").primaryKey(),
    key: text("key").notNull().unique(),
    count: integer("count").notNull(),
    lastRequest: bigint("last_request", { mode: "number" }).notNull(),
  },
  (table) => [
    check("rate_limit_count_check", sql`${table.count} >= 0`),
    check("rate_limit_last_request_check", sql`${table.lastRequest} >= 0`),
  ],
);

/** Exact object supplied to Better Auth's Drizzle adapter schema option. */
export const betterAuthSchemaTables = {
  user,
  session,
  account,
  verification,
  organization,
  member,
  invitation,
  twoFactor,
  passkey,
  oauthClient,
  oauthResource,
  oauthClientResource,
  oauthRefreshToken,
  oauthAccessToken,
  oauthConsent,
  oauthClientAssertion,
  rateLimit,
} as const;
