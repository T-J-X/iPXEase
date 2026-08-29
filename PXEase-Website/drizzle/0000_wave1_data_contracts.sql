CREATE TYPE "public"."auth_assurance_level" AS ENUM('aal1', 'aal2', 'phishing_resistant');--> statement-breakpoint
CREATE TYPE "public"."auth_ceremony_purpose" AS ENUM('password_reset', 'passkey_enrollment', 'email_change', 'fresh_auth');--> statement-breakpoint
CREATE TYPE "public"."auth_ceremony_state" AS ENUM('pending', 'consumed', 'expired', 'revoked');--> statement-breakpoint
CREATE TYPE "public"."auth_security_event_kind" AS ENUM('sign_in_succeeded', 'sign_in_failed', 'step_up_succeeded', 'step_up_failed', 'password_changed', 'email_changed', 'passkey_added', 'passkey_removed', 'mfa_enabled', 'mfa_disabled', 'recovery_codes_regenerated', 'recovery_code_used', 'sessions_revoked');--> statement-breakpoint
CREATE TYPE "public"."auth_single_use_purpose" AS ENUM('email_verification', 'password_reset');--> statement-breakpoint
-- cspell:words aaguid dedupe diskimage dpop enrollment keygen nonnulls trialing uidx uuidv

CREATE TYPE "public"."activation_status" AS ENUM('pending', 'active', 'deactivating', 'deactivated', 'revoked', 'manual_review');--> statement-breakpoint
CREATE TYPE "public"."audit_outcome" AS ENUM('succeeded', 'denied', 'failed', 'pending');--> statement-breakpoint
CREATE TYPE "public"."catalogue_status" AS ENUM('draft', 'active', 'archived');--> statement-breakpoint
CREATE TYPE "public"."deployment_environment" AS ENUM('test', 'sandbox', 'production', 'live');--> statement-breakpoint
CREATE TYPE "public"."email_intent_status" AS ENUM('pending', 'leased', 'sent', 'deduplicated', 'retry_wait', 'failed', 'manual_review', 'expired');--> statement-breakpoint
CREATE TYPE "public"."entitlement_status" AS ENUM('pending_payment', 'paid_provisioning', 'active', 'past_due_grace', 'cancel_scheduled', 'expired', 'refunded', 'chargeback_hold', 'revoked', 'manual_review');--> statement-breakpoint
CREATE TYPE "public"."job_status" AS ENUM('pending', 'leased', 'retry_wait', 'succeeded', 'dead_letter', 'manual_review', 'canceled');--> statement-breakpoint
CREATE TYPE "public"."license_status" AS ENUM('provisioning', 'active', 'suspended', 'expired', 'revoked', 'manual_review');--> statement-breakpoint
CREATE TYPE "public"."reconciliation_status" AS ENUM('pending', 'running', 'succeeded', 'partial', 'failed', 'manual_review');--> statement-breakpoint
CREATE TYPE "public"."release_status" AS ENUM('draft', 'candidate', 'available', 'paused', 'recalled');--> statement-breakpoint
CREATE TYPE "public"."subscription_status" AS ENUM('trialing', 'active', 'past_due', 'paused', 'canceled');--> statement-breakpoint
CREATE TYPE "public"."support_request_status" AS ENUM('received', 'triaged', 'awaiting_customer', 'in_progress', 'resolved', 'closed', 'deletion_pending', 'deleted');--> statement-breakpoint
CREATE TYPE "public"."transaction_status" AS ENUM('draft', 'ready', 'billed', 'paid', 'completed', 'canceled', 'past_due', 'partially_refunded', 'refunded', 'chargeback');--> statement-breakpoint
CREATE TYPE "public"."trial_status" AS ENUM('eligible', 'pending_activation', 'active', 'expired', 'converted', 'revoked');--> statement-breakpoint
CREATE TYPE "public"."webhook_status" AS ENUM('received', 'verified', 'rejected', 'queued', 'processing', 'processed', 'ignored', 'failed', 'manual_review');--> statement-breakpoint
CREATE TABLE "account" (
	"id" text PRIMARY KEY NOT NULL,
	"issuer" text NOT NULL,
	"account_id" text NOT NULL,
	"provider_id" text NOT NULL,
	"user_id" text NOT NULL,
	"access_token" text,
	"refresh_token" text,
	"id_token" text,
	"access_token_expires_at" timestamp with time zone,
	"refresh_token_expires_at" timestamp with time zone,
	"scope" text,
	"password" text,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "invitation" (
	"id" text PRIMARY KEY NOT NULL,
	"organization_id" text NOT NULL,
	"email" text NOT NULL,
	"role" text,
	"status" text DEFAULT 'pending' NOT NULL,
	"expires_at" timestamp with time zone NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"inviter_id" text NOT NULL,
	CONSTRAINT "invitation_status_check" CHECK ("invitation"."status" in ('pending', 'accepted', 'rejected', 'canceled')),
	CONSTRAINT "invitation_role_check" CHECK ("invitation"."role" is null or "invitation"."role" in ('owner', 'admin', 'billing', 'member'))
);
--> statement-breakpoint
CREATE TABLE "member" (
	"id" text PRIMARY KEY NOT NULL,
	"organization_id" text NOT NULL,
	"user_id" text NOT NULL,
	"role" text DEFAULT 'member' NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "member_role_check" CHECK ("member"."role" in ('owner', 'admin', 'billing', 'member'))
);
--> statement-breakpoint
CREATE TABLE "oauth_access_token" (
	"id" text PRIMARY KEY NOT NULL,
	"token" text,
	"client_id" text NOT NULL,
	"session_id" text,
	"user_id" text,
	"reference_id" text,
	"authorization_code_id" text,
	"resources" text[],
	"requested_user_info_claims" text[],
	"refresh_id" text,
	"expires_at" timestamp with time zone,
	"created_at" timestamp with time zone,
	"revoked" timestamp with time zone,
	"confirmation" jsonb,
	"scopes" text[] NOT NULL,
	CONSTRAINT "oauth_access_token_token_unique" UNIQUE("token")
);
--> statement-breakpoint
CREATE TABLE "oauth_client" (
	"id" text PRIMARY KEY NOT NULL,
	"client_id" text NOT NULL,
	"client_secret" text,
	"client_discovery_id" text,
	"disabled" boolean DEFAULT false,
	"skip_consent" boolean,
	"enable_end_session" boolean,
	"subject_type" text,
	"scopes" text[],
	"client_credentials_scopes" text[] DEFAULT '{}'::text[],
	"user_id" text,
	"created_at" timestamp with time zone,
	"updated_at" timestamp with time zone,
	"name" text,
	"uri" text,
	"icon" text,
	"contacts" text[],
	"tos" text,
	"policy" text,
	"software_id" text,
	"software_version" text,
	"software_statement" text,
	"redirect_uris" text[] NOT NULL,
	"post_logout_redirect_uris" text[],
	"backchannel_logout_uri" text,
	"backchannel_logout_session_required" boolean,
	"token_endpoint_auth_method" text,
	"application_type" text,
	"jwks" text,
	"jwks_uri" text,
	"grant_types" text[],
	"response_types" text[],
	"require_pkce" boolean,
	"dpop_bound_access_tokens" boolean DEFAULT false,
	"reference_id" text,
	"metadata" jsonb,
	CONSTRAINT "oauth_client_client_id_unique" UNIQUE("client_id")
);
--> statement-breakpoint
CREATE TABLE "oauth_client_assertion" (
	"id" text PRIMARY KEY NOT NULL,
	"expires_at" timestamp with time zone NOT NULL
);
--> statement-breakpoint
CREATE TABLE "oauth_client_resource" (
	"id" text PRIMARY KEY NOT NULL,
	"client_id" text NOT NULL,
	"resource_id" text NOT NULL,
	"metadata" jsonb,
	"created_at" timestamp with time zone
);
--> statement-breakpoint
CREATE TABLE "oauth_consent" (
	"id" text PRIMARY KEY NOT NULL,
	"client_id" text NOT NULL,
	"user_id" text,
	"reference_id" text,
	"resources" text[],
	"requested_user_info_claims" text[],
	"scopes" text[] NOT NULL,
	"created_at" timestamp with time zone,
	"updated_at" timestamp with time zone
);
--> statement-breakpoint
CREATE TABLE "oauth_refresh_token" (
	"id" text PRIMARY KEY NOT NULL,
	"token" text NOT NULL,
	"client_id" text NOT NULL,
	"session_id" text,
	"user_id" text NOT NULL,
	"reference_id" text,
	"authorization_code_id" text,
	"resources" text[],
	"requested_user_info_claims" text[],
	"expires_at" timestamp with time zone,
	"created_at" timestamp with time zone,
	"revoked" timestamp with time zone,
	"rotated_at" timestamp with time zone,
	"rotation_replay_response" text,
	"rotation_replay_expires_at" timestamp with time zone,
	"auth_time" timestamp with time zone,
	"confirmation" jsonb,
	"scopes" text[] NOT NULL,
	CONSTRAINT "oauth_refresh_token_token_unique" UNIQUE("token")
);
--> statement-breakpoint
CREATE TABLE "oauth_resource" (
	"id" text PRIMARY KEY NOT NULL,
	"identifier" text NOT NULL,
	"name" text NOT NULL,
	"access_token_ttl" integer,
	"refresh_token_ttl" integer,
	"signing_algorithm" text,
	"signing_key_id" text,
	"allowed_scopes" text[],
	"custom_claims" jsonb,
	"dpop_bound_access_tokens_required" boolean DEFAULT false,
	"disabled" boolean DEFAULT false,
	"created_at" timestamp with time zone,
	"updated_at" timestamp with time zone,
	"policy_version" integer DEFAULT 1,
	"metadata" jsonb,
	CONSTRAINT "oauth_resource_identifier_unique" UNIQUE("identifier")
);
--> statement-breakpoint
CREATE TABLE "organization" (
	"id" text PRIMARY KEY NOT NULL,
	"name" text NOT NULL,
	"slug" text NOT NULL,
	"logo" text,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"metadata" text,
	"aggregate_version" bigint DEFAULT 0 NOT NULL,
	"consequence_revision" bigint DEFAULT 0 NOT NULL,
	"deletion_state" text DEFAULT 'active' NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "organization_versions_check" CHECK ("organization"."aggregate_version" >= 0 and "organization"."consequence_revision" >= 0),
	CONSTRAINT "organization_deletion_state_check" CHECK ("organization"."deletion_state" in ('active','deletion_blocked','deletion_pending','deleted'))
);
--> statement-breakpoint
CREATE TABLE "passkey" (
	"id" text PRIMARY KEY NOT NULL,
	"name" text,
	"public_key" text NOT NULL,
	"user_id" text NOT NULL,
	"credential_id" text NOT NULL,
	"counter" integer NOT NULL,
	"device_type" text NOT NULL,
	"backed_up" boolean NOT NULL,
	"transports" text,
	"created_at" timestamp with time zone,
	"aaguid" text,
	CONSTRAINT "passkey_counter_check" CHECK ("passkey"."counter" >= 0)
);
--> statement-breakpoint
CREATE TABLE "rate_limit" (
	"id" text PRIMARY KEY NOT NULL,
	"key" text NOT NULL,
	"count" integer NOT NULL,
	"last_request" bigint NOT NULL,
	CONSTRAINT "rate_limit_key_unique" UNIQUE("key"),
	CONSTRAINT "rate_limit_count_check" CHECK ("rate_limit"."count" >= 0),
	CONSTRAINT "rate_limit_last_request_check" CHECK ("rate_limit"."last_request" >= 0)
);
--> statement-breakpoint
CREATE TABLE "session" (
	"id" text PRIMARY KEY NOT NULL,
	"expires_at" timestamp with time zone NOT NULL,
	"token" text NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	"ip_address" text,
	"user_agent" text,
	"user_id" text NOT NULL,
	"active_organization_id" text,
	CONSTRAINT "session_token_unique" UNIQUE("token")
);
--> statement-breakpoint
CREATE TABLE "two_factor" (
	"id" text PRIMARY KEY NOT NULL,
	"secret" text NOT NULL,
	"backup_codes" text NOT NULL,
	"user_id" text NOT NULL,
	"verified" boolean DEFAULT true,
	"failed_verification_count" integer DEFAULT 0,
	"locked_until" timestamp with time zone,
	CONSTRAINT "two_factor_failed_count_check" CHECK ("two_factor"."failed_verification_count" is null or "two_factor"."failed_verification_count" >= 0)
);
--> statement-breakpoint
CREATE TABLE "user" (
	"id" text PRIMARY KEY NOT NULL,
	"name" text NOT NULL,
	"email" text NOT NULL,
	"email_verified" boolean DEFAULT false NOT NULL,
	"image" text,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	"two_factor_enabled" boolean DEFAULT false,
	CONSTRAINT "user_email_unique" UNIQUE("email")
);
--> statement-breakpoint
CREATE TABLE "verification" (
	"id" text PRIMARY KEY NOT NULL,
	"identifier" text NOT NULL,
	"value" text NOT NULL,
	"expires_at" timestamp with time zone NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "auth_ceremonies" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"purpose" "auth_ceremony_purpose" NOT NULL,
	"state" "auth_ceremony_state" DEFAULT 'pending' NOT NULL,
	"user_id" text NOT NULL,
	"session_id" text,
	"source_token_id" uuid,
	"secret_digest" varchar(64) NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"expires_at" timestamp with time zone NOT NULL,
	"consumed_at" timestamp with time zone,
	"consumed_request_id" uuid,
	"version" bigint DEFAULT 0 NOT NULL,
	CONSTRAINT "auth_ceremonies_digest_check" CHECK ("auth_ceremonies"."secret_digest" ~ '^[0-9a-f]{64}$'),
	CONSTRAINT "auth_ceremonies_state_time_check" CHECK (("auth_ceremonies"."state" = 'consumed' and "auth_ceremonies"."consumed_at" is not null) or ("auth_ceremonies"."state" <> 'consumed' and "auth_ceremonies"."consumed_at" is null)),
	CONSTRAINT "auth_ceremonies_expiry_check" CHECK ("auth_ceremonies"."expires_at" > "auth_ceremonies"."created_at"),
	CONSTRAINT "auth_ceremonies_version_check" CHECK ("auth_ceremonies"."version" >= 0)
);
--> statement-breakpoint
CREATE TABLE "auth_security_events" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"user_id" text,
	"session_id" text,
	"kind" "auth_security_event_kind" NOT NULL,
	"outcome" text NOT NULL,
	"reason_code" text,
	"request_id" uuid NOT NULL,
	"context" jsonb DEFAULT '{}'::jsonb NOT NULL,
	"occurred_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "auth_security_events_outcome_check" CHECK ("auth_security_events"."outcome" in ('succeeded', 'denied', 'failed', 'pending'))
);
--> statement-breakpoint
CREATE TABLE "auth_session_assurance" (
	"session_id" text PRIMARY KEY NOT NULL,
	"user_id" text NOT NULL,
	"level" "auth_assurance_level" NOT NULL,
	"methods" text[] NOT NULL,
	"authenticated_at" timestamp with time zone NOT NULL,
	"last_step_up_at" timestamp with time zone,
	"fresh_until" timestamp with time zone NOT NULL,
	"revoked_at" timestamp with time zone,
	"version" bigint DEFAULT 0 NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "auth_session_assurance_methods_check" CHECK (cardinality("auth_session_assurance"."methods") > 0 and "auth_session_assurance"."methods" <@ array['password','totp','passkey','recovery_code']::text[]),
	CONSTRAINT "auth_session_assurance_time_check" CHECK ("auth_session_assurance"."fresh_until" >= coalesce("auth_session_assurance"."last_step_up_at", "auth_session_assurance"."authenticated_at")),
	CONSTRAINT "auth_session_assurance_version_check" CHECK ("auth_session_assurance"."version" >= 0)
);
--> statement-breakpoint
CREATE TABLE "auth_single_use_tokens" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"purpose" "auth_single_use_purpose" NOT NULL,
	"user_id" text NOT NULL,
	"token_digest" varchar(64) NOT NULL,
	"binding_digest" varchar(64),
	"registered_at" timestamp with time zone DEFAULT now() NOT NULL,
	"expires_at" timestamp with time zone NOT NULL,
	"consumed_at" timestamp with time zone,
	"consumed_request_id" uuid,
	"version" bigint DEFAULT 0 NOT NULL,
	CONSTRAINT "auth_single_use_tokens_digest_check" CHECK ("auth_single_use_tokens"."token_digest" ~ '^[0-9a-f]{64}$' and ("auth_single_use_tokens"."binding_digest" is null or "auth_single_use_tokens"."binding_digest" ~ '^[0-9a-f]{64}$')),
	CONSTRAINT "auth_single_use_tokens_time_check" CHECK ("auth_single_use_tokens"."expires_at" > "auth_single_use_tokens"."registered_at" and ("auth_single_use_tokens"."consumed_at" is null or "auth_single_use_tokens"."consumed_at" >= "auth_single_use_tokens"."registered_at")),
	CONSTRAINT "auth_single_use_tokens_version_check" CHECK ("auth_single_use_tokens"."version" >= 0)
);
--> statement-breakpoint
CREATE TABLE "auth_totp_replay_guards" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"user_id" text NOT NULL,
	"session_id" text NOT NULL,
	"timestep" bigint NOT NULL,
	"accepted_at" timestamp with time zone DEFAULT now() NOT NULL,
	"expires_at" timestamp with time zone NOT NULL,
	"request_id" uuid NOT NULL,
	CONSTRAINT "auth_totp_replay_guards_step_check" CHECK ("auth_totp_replay_guards"."timestep" >= 0),
	CONSTRAINT "auth_totp_replay_guards_expiry_check" CHECK ("auth_totp_replay_guards"."expires_at" > "auth_totp_replay_guards"."accepted_at")
);
--> statement-breakpoint
CREATE TABLE "billing_customers" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"environment" "deployment_environment" NOT NULL,
	"owner_user_id" text,
	"owner_organization_id" text,
	"paddle_customer_id" text NOT NULL,
	"state" text DEFAULT 'active' NOT NULL,
	"provider_updated_at" timestamp with time zone,
	"last_event_occurred_at" timestamp with time zone,
	"projection_version" bigint DEFAULT 0 NOT NULL,
	"reconciled_at" timestamp with time zone,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "billing_customers_exactly_one_owner_check" CHECK (num_nonnulls("billing_customers"."owner_user_id", "billing_customers"."owner_organization_id") = 1),
	CONSTRAINT "billing_customers_state_check" CHECK ("billing_customers"."state" in ('active', 'archived', 'manual_review')),
	CONSTRAINT "billing_customers_projection_version_check" CHECK ("billing_customers"."projection_version" >= 0)
);
--> statement-breakpoint
CREATE TABLE "catalog_prices" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"product_id" uuid NOT NULL,
	"environment" "deployment_environment" NOT NULL,
	"paddle_price_id" text NOT NULL,
	"price_key" text NOT NULL,
	"cadence" text NOT NULL,
	"amount_minor" bigint NOT NULL,
	"currency" varchar(3) NOT NULL,
	"tax_presentation" text NOT NULL,
	"state" "catalogue_status" DEFAULT 'draft' NOT NULL,
	"effective_from" timestamp with time zone NOT NULL,
	"effective_until" timestamp with time zone,
	"catalogue_version" bigint DEFAULT 0 NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "catalog_prices_cadence_check" CHECK ("catalog_prices"."cadence" in ('none', 'month', 'year')),
	CONSTRAINT "catalog_prices_amount_check" CHECK ("catalog_prices"."amount_minor" >= 0),
	CONSTRAINT "catalog_prices_currency_check" CHECK ("catalog_prices"."currency" ~ '^[A-Z]{3}$'),
	CONSTRAINT "catalog_prices_tax_check" CHECK ("catalog_prices"."tax_presentation" in ('inclusive', 'exclusive', 'not_applicable')),
	CONSTRAINT "catalog_prices_effective_window_check" CHECK ("catalog_prices"."effective_until" is null or "catalog_prices"."effective_until" > "catalog_prices"."effective_from"),
	CONSTRAINT "catalog_prices_version_check" CHECK ("catalog_prices"."catalogue_version" >= 0)
);
--> statement-breakpoint
CREATE TABLE "catalog_products" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"product_key" text NOT NULL,
	"plan" text NOT NULL,
	"display_name" text NOT NULL,
	"audience" text NOT NULL,
	"included_members" integer DEFAULT 1 NOT NULL,
	"included_activations" integer NOT NULL,
	"state" "catalogue_status" DEFAULT 'draft' NOT NULL,
	"catalogue_version" bigint DEFAULT 0 NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "catalog_products_plan_check" CHECK ("catalog_products"."plan" in ('trial', 'personal', 'pro', 'business')),
	CONSTRAINT "catalog_products_audience_check" CHECK ("catalog_products"."audience" in ('individual', 'organization')),
	CONSTRAINT "catalog_products_limits_check" CHECK ("catalog_products"."included_members" >= 1 and "catalog_products"."included_activations" >= 0),
	CONSTRAINT "catalog_products_version_check" CHECK ("catalog_products"."catalogue_version" >= 0)
);
--> statement-breakpoint
CREATE TABLE "consent_records" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"user_id" text,
	"purpose" text NOT NULL,
	"policy_version" text NOT NULL,
	"granted" boolean NOT NULL,
	"source" text NOT NULL,
	"captured_at" timestamp with time zone DEFAULT now() NOT NULL,
	"withdrawn_at" timestamp with time zone,
	"request_id" uuid NOT NULL,
	CONSTRAINT "consent_records_withdrawal_check" CHECK ("consent_records"."withdrawn_at" is null or "consent_records"."withdrawn_at" >= "consent_records"."captured_at")
);
--> statement-breakpoint
CREATE TABLE "customer_profiles" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"user_id" text NOT NULL,
	"display_name" text NOT NULL,
	"locale" varchar(35) DEFAULT 'en-GB' NOT NULL,
	"marketing_preference" boolean DEFAULT false NOT NULL,
	"profile_version" bigint DEFAULT 0 NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "customer_profiles_display_name_check" CHECK (char_length("customer_profiles"."display_name") between 1 and 120),
	CONSTRAINT "customer_profiles_version_check" CHECK ("customer_profiles"."profile_version" >= 0)
);
--> statement-breakpoint
CREATE TABLE "entitlements" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"owner_user_id" text,
	"owner_organization_id" text,
	"product_id" uuid NOT NULL,
	"trial_id" uuid,
	"transaction_id" uuid,
	"subscription_id" uuid,
	"status" "entitlement_status" NOT NULL,
	"source_provider" text NOT NULL,
	"source_environment" text NOT NULL,
	"source_event_id" text NOT NULL,
	"source_occurred_at" timestamp with time zone NOT NULL,
	"source_resource_updated_at" timestamp with time zone,
	"catalogue_version" bigint NOT NULL,
	"billing_term" text,
	"offline_entitlement" text DEFAULT 'not_allowed' NOT NULL,
	"valid_from" timestamp with time zone NOT NULL,
	"valid_until" timestamp with time zone,
	"activation_limit" integer NOT NULL,
	"member_limit" integer DEFAULT 1 NOT NULL,
	"billing_version" bigint DEFAULT 0 NOT NULL,
	"licensing_version" bigint DEFAULT 0 NOT NULL,
	"projection_version" bigint DEFAULT 0 NOT NULL,
	"reconciliation_cursor" text NOT NULL,
	"reconciled_at" timestamp with time zone,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "entitlements_exactly_one_owner_check" CHECK (num_nonnulls("entitlements"."owner_user_id", "entitlements"."owner_organization_id") = 1),
	CONSTRAINT "entitlements_exactly_one_source_check" CHECK (num_nonnulls("entitlements"."trial_id", "entitlements"."transaction_id", "entitlements"."subscription_id") = 1),
	CONSTRAINT "entitlements_limits_check" CHECK ("entitlements"."activation_limit" >= 0 and "entitlements"."member_limit" >= 1),
	CONSTRAINT "entitlements_billing_term_check" CHECK ("entitlements"."billing_term" is null or "entitlements"."billing_term" in ('one_time','monthly','annual')),
	CONSTRAINT "entitlements_offline_check" CHECK ("entitlements"."offline_entitlement" in ('allowed','not_allowed')),
	CONSTRAINT "entitlements_source_check" CHECK (("entitlements"."source_provider" = 'internal' and "entitlements"."source_environment" = 'internal') or ("entitlements"."source_provider" = 'paddle' and "entitlements"."source_environment" in ('sandbox','live'))),
	CONSTRAINT "entitlements_window_check" CHECK ("entitlements"."valid_until" is null or "entitlements"."valid_until" > "entitlements"."valid_from"),
	CONSTRAINT "entitlements_versions_check" CHECK ("entitlements"."catalogue_version" >= 0 and "entitlements"."billing_version" >= 0 and "entitlements"."licensing_version" >= 0 and "entitlements"."projection_version" >= 0)
);
--> statement-breakpoint
CREATE TABLE "subscription_items" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"subscription_id" uuid NOT NULL,
	"catalog_price_id" uuid NOT NULL,
	"paddle_subscription_item_id" text NOT NULL,
	"quantity" integer NOT NULL,
	"provider_updated_at" timestamp with time zone,
	"projection_version" bigint DEFAULT 0 NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "subscription_items_quantity_check" CHECK ("subscription_items"."quantity" > 0),
	CONSTRAINT "subscription_items_version_check" CHECK ("subscription_items"."projection_version" >= 0)
);
--> statement-breakpoint
CREATE TABLE "subscriptions" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"environment" "deployment_environment" NOT NULL,
	"paddle_subscription_id" text NOT NULL,
	"billing_customer_id" uuid NOT NULL,
	"owner_user_id" text,
	"owner_organization_id" text,
	"status" "subscription_status" NOT NULL,
	"currency" varchar(3) NOT NULL,
	"current_period_starts_at" timestamp with time zone NOT NULL,
	"current_period_ends_at" timestamp with time zone NOT NULL,
	"scheduled_change_action" text,
	"scheduled_change_at" timestamp with time zone,
	"canceled_at" timestamp with time zone,
	"provider_updated_at" timestamp with time zone,
	"last_event_occurred_at" timestamp with time zone NOT NULL,
	"projection_version" bigint DEFAULT 0 NOT NULL,
	"reconciled_at" timestamp with time zone,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "subscriptions_exactly_one_owner_check" CHECK (num_nonnulls("subscriptions"."owner_user_id", "subscriptions"."owner_organization_id") = 1),
	CONSTRAINT "subscriptions_currency_check" CHECK ("subscriptions"."currency" ~ '^[A-Z]{3}$'),
	CONSTRAINT "subscriptions_period_check" CHECK ("subscriptions"."current_period_ends_at" > "subscriptions"."current_period_starts_at"),
	CONSTRAINT "subscriptions_scheduled_change_check" CHECK (("subscriptions"."scheduled_change_action" is null and "subscriptions"."scheduled_change_at" is null) or ("subscriptions"."scheduled_change_action" in ('cancel','pause','resume','change') and "subscriptions"."scheduled_change_at" is not null)),
	CONSTRAINT "subscriptions_version_check" CHECK ("subscriptions"."projection_version" >= 0)
);
--> statement-breakpoint
CREATE TABLE "support_requests" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"reference" text NOT NULL,
	"user_id" text,
	"contact_email" text NOT NULL,
	"display_name" text,
	"category" text NOT NULL,
	"subject" text NOT NULL,
	"message" text NOT NULL,
	"locale" varchar(35) NOT NULL,
	"idempotency_key_digest" varchar(64) NOT NULL,
	"status" "support_request_status" DEFAULT 'received' NOT NULL,
	"request_id" uuid NOT NULL,
	"retention_expires_at" timestamp with time zone NOT NULL,
	"deletion_requested_at" timestamp with time zone,
	"deleted_at" timestamp with time zone,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "support_requests_category_check" CHECK ("support_requests"."category" in ('pre_sales','account','billing','licensing','download','technical','security','privacy','other')),
	CONSTRAINT "support_requests_size_check" CHECK (char_length("support_requests"."contact_email") between 3 and 320 and char_length("support_requests"."subject") between 1 and 200 and char_length("support_requests"."message") between 1 and 10000),
	CONSTRAINT "support_requests_digest_check" CHECK ("support_requests"."idempotency_key_digest" ~ '^[0-9a-f]{64}$'),
	CONSTRAINT "support_requests_retention_check" CHECK ("support_requests"."retention_expires_at" > "support_requests"."created_at" and ("support_requests"."deleted_at" is null or "support_requests"."deleted_at" >= "support_requests"."created_at"))
);
--> statement-breakpoint
CREATE TABLE "transactions" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"environment" "deployment_environment" NOT NULL,
	"paddle_transaction_id" text NOT NULL,
	"billing_customer_id" uuid NOT NULL,
	"owner_user_id" text,
	"owner_organization_id" text,
	"status" "transaction_status" NOT NULL,
	"currency" varchar(3) NOT NULL,
	"subtotal_minor" bigint NOT NULL,
	"tax_minor" bigint NOT NULL,
	"total_minor" bigint NOT NULL,
	"catalogue_version" bigint NOT NULL,
	"provider_updated_at" timestamp with time zone,
	"last_event_occurred_at" timestamp with time zone NOT NULL,
	"projection_version" bigint DEFAULT 0 NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "transactions_exactly_one_owner_check" CHECK (num_nonnulls("transactions"."owner_user_id", "transactions"."owner_organization_id") = 1),
	CONSTRAINT "transactions_money_check" CHECK ("transactions"."subtotal_minor" >= 0 and "transactions"."tax_minor" >= 0 and "transactions"."total_minor" >= 0 and "transactions"."total_minor" = "transactions"."subtotal_minor" + "transactions"."tax_minor"),
	CONSTRAINT "transactions_currency_check" CHECK ("transactions"."currency" ~ '^[A-Z]{3}$'),
	CONSTRAINT "transactions_versions_check" CHECK ("transactions"."catalogue_version" >= 0 and "transactions"."projection_version" >= 0)
);
--> statement-breakpoint
CREATE TABLE "trials" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"owner_user_id" text,
	"owner_organization_id" text,
	"product_id" uuid NOT NULL,
	"status" "trial_status" DEFAULT 'eligible' NOT NULL,
	"first_activation_at" timestamp with time zone,
	"starts_at" timestamp with time zone,
	"ends_at" timestamp with time zone,
	"converted_at" timestamp with time zone,
	"version" bigint DEFAULT 0 NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "trials_exactly_one_owner_check" CHECK (num_nonnulls("trials"."owner_user_id", "trials"."owner_organization_id") = 1),
	CONSTRAINT "trials_activation_start_check" CHECK ("trials"."starts_at" is null or "trials"."first_activation_at" = "trials"."starts_at"),
	CONSTRAINT "trials_window_check" CHECK ("trials"."ends_at" is null or ("trials"."starts_at" is not null and "trials"."ends_at" > "trials"."starts_at")),
	CONSTRAINT "trials_version_check" CHECK ("trials"."version" >= 0)
);
--> statement-breakpoint
CREATE TABLE "device_labels" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"activation_id" uuid NOT NULL,
	"label" text NOT NULL,
	"updated_by_user_id" text,
	"version" bigint DEFAULT 0 NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "device_labels_label_check" CHECK (char_length("device_labels"."label") between 1 and 255),
	CONSTRAINT "device_labels_version_check" CHECK ("device_labels"."version" >= 0)
);
--> statement-breakpoint
CREATE TABLE "license_activations" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"license_id" uuid NOT NULL,
	"assignment_id" uuid,
	"environment" "deployment_environment" NOT NULL,
	"keygen_machine_id" text NOT NULL,
	"device_public_id" text,
	"device_binding_digest" varchar(64),
	"status" "activation_status" DEFAULT 'pending' NOT NULL,
	"platform" text DEFAULT 'macos' NOT NULL,
	"architecture" text DEFAULT 'unknown' NOT NULL,
	"activated_at" timestamp with time zone NOT NULL,
	"last_seen_at" timestamp with time zone,
	"deactivated_at" timestamp with time zone,
	"provider_updated_at" timestamp with time zone NOT NULL,
	"last_event_occurred_at" timestamp with time zone NOT NULL,
	"source_event_id" text NOT NULL,
	"projection_version" bigint DEFAULT 0 NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "license_activations_digest_check" CHECK ("license_activations"."device_binding_digest" is null or "license_activations"."device_binding_digest" ~ '^[0-9a-f]{64}$'),
	CONSTRAINT "license_activations_platform_check" CHECK ("license_activations"."platform" = 'macos'),
	CONSTRAINT "license_activations_architecture_check" CHECK ("license_activations"."architecture" in ('arm64','x86_64','universal','unknown')),
	CONSTRAINT "license_activations_deactivation_check" CHECK (("license_activations"."status" in ('deactivated','revoked') and "license_activations"."deactivated_at" is not null) or ("license_activations"."status" not in ('deactivated','revoked') and "license_activations"."deactivated_at" is null)),
	CONSTRAINT "license_activations_time_check" CHECK ("license_activations"."last_seen_at" is null or "license_activations"."last_seen_at" >= "license_activations"."activated_at"),
	CONSTRAINT "license_activations_version_check" CHECK ("license_activations"."projection_version" >= 0)
);
--> statement-breakpoint
CREATE TABLE "license_entitlements" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"license_id" uuid NOT NULL,
	"entitlement_id" uuid NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "license_reconciliation_runs" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"environment" "deployment_environment" NOT NULL,
	"license_id" uuid,
	"status" "reconciliation_status" DEFAULT 'pending' NOT NULL,
	"cursor_reference" text,
	"checked_count" integer DEFAULT 0 NOT NULL,
	"repaired_count" integer DEFAULT 0 NOT NULL,
	"drift_summary" jsonb DEFAULT '{}'::jsonb NOT NULL,
	"safe_error_code" text,
	"started_at" timestamp with time zone,
	"completed_at" timestamp with time zone,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "license_reconciliation_counts_check" CHECK ("license_reconciliation_runs"."checked_count" >= 0 and "license_reconciliation_runs"."repaired_count" >= 0 and "license_reconciliation_runs"."repaired_count" <= "license_reconciliation_runs"."checked_count"),
	CONSTRAINT "license_reconciliation_completion_check" CHECK ("license_reconciliation_runs"."completed_at" is null or ("license_reconciliation_runs"."started_at" is not null and "license_reconciliation_runs"."completed_at" >= "license_reconciliation_runs"."started_at"))
);
--> statement-breakpoint
CREATE TABLE "licenses" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"environment" "deployment_environment" NOT NULL,
	"keygen_license_id" text,
	"keygen_policy_id" text NOT NULL,
	"policy_key" text NOT NULL,
	"owner_user_id" text,
	"owner_organization_id" text,
	"status" "license_status" DEFAULT 'provisioning' NOT NULL,
	"plan" text NOT NULL,
	"use_scope" text NOT NULL,
	"version_scope" text NOT NULL,
	"current_major_version" integer,
	"update_coverage_ends_at" timestamp with time zone,
	"offline_mode" text NOT NULL,
	"max_offline_seconds" integer,
	"key_suffix" varchar(12),
	"provisioning_key" text NOT NULL,
	"activation_limit" integer NOT NULL,
	"active_activation_count" integer DEFAULT 0 NOT NULL,
	"issued_at" timestamp with time zone,
	"expires_at" timestamp with time zone,
	"last_validated_at" timestamp with time zone,
	"provider_updated_at" timestamp with time zone,
	"last_event_occurred_at" timestamp with time zone NOT NULL,
	"source_event_id" text NOT NULL,
	"source_provider" text NOT NULL,
	"source_projection_version" bigint NOT NULL,
	"source_occurred_at" timestamp with time zone NOT NULL,
	"projection_version" bigint DEFAULT 0 NOT NULL,
	"reconciliation_version" bigint DEFAULT 0 NOT NULL,
	"reconciled_at" timestamp with time zone,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "licenses_exactly_one_owner_check" CHECK (num_nonnulls("licenses"."owner_user_id", "licenses"."owner_organization_id") = 1),
	CONSTRAINT "licenses_activation_counts_check" CHECK ("licenses"."activation_limit" >= 0 and "licenses"."active_activation_count" >= 0),
	CONSTRAINT "licenses_provider_identity_check" CHECK (("licenses"."status" = 'provisioning' and "licenses"."keygen_license_id" is null) or ("licenses"."status" <> 'provisioning' and "licenses"."keygen_license_id" is not null)),
	CONSTRAINT "licenses_plan_owner_check" CHECK (("licenses"."plan" in ('trial','personal','pro') and "licenses"."owner_user_id" is not null and "licenses"."owner_organization_id" is null) or ("licenses"."plan" = 'business' and "licenses"."owner_user_id" is null and "licenses"."owner_organization_id" is not null)),
	CONSTRAINT "licenses_use_scope_check" CHECK (("licenses"."plan" = 'trial' and "licenses"."use_scope" = 'evaluation') or ("licenses"."plan" = 'personal' and "licenses"."use_scope" = 'personal_non_commercial') or ("licenses"."plan" = 'pro' and "licenses"."use_scope" = 'commercial') or ("licenses"."plan" = 'business' and "licenses"."use_scope" = 'organisation_commercial')),
	CONSTRAINT "licenses_version_scope_check" CHECK (("licenses"."version_scope" = 'current_major' and "licenses"."current_major_version" > 0) or ("licenses"."version_scope" = 'continuous' and "licenses"."current_major_version" is null)),
	CONSTRAINT "licenses_expiry_policy_check" CHECK (("licenses"."plan" = 'personal' and "licenses"."expires_at" is null and "licenses"."update_coverage_ends_at" is not null) or ("licenses"."plan" in ('trial','pro','business') and "licenses"."expires_at" is not null)),
	CONSTRAINT "licenses_offline_policy_check" CHECK (("licenses"."offline_mode" = 'none' and "licenses"."max_offline_seconds" is null) or ("licenses"."offline_mode" in ('bounded','signed_file_optional') and "licenses"."max_offline_seconds" > 0)),
	CONSTRAINT "licenses_source_check" CHECK ("licenses"."source_provider" in ('paddle','internal') and "licenses"."source_projection_version" >= 0),
	CONSTRAINT "licenses_key_suffix_check" CHECK ("licenses"."key_suffix" is null or char_length("licenses"."key_suffix") between 4 and 12),
	CONSTRAINT "licenses_versions_check" CHECK ("licenses"."projection_version" >= 0 and "licenses"."reconciliation_version" >= 0 and "licenses"."source_projection_version" >= 0)
);
--> statement-breakpoint
CREATE TABLE "licensing_operation_receipts" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"kind" text NOT NULL,
	"request_key_digest" varchar(64) NOT NULL,
	"status" text DEFAULT 'processing' NOT NULL,
	"outcome" text,
	"license_id" uuid,
	"activation_id" uuid,
	"provider_projection" jsonb DEFAULT '{}'::jsonb NOT NULL,
	"binding_pseudonym_digest" varchar(64),
	"lease_expires_at" timestamp with time zone,
	"completed_at" timestamp with time zone,
	"version" bigint DEFAULT 0 NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "licensing_operation_receipts_kind_check" CHECK ("licensing_operation_receipts"."kind" in ('provision_licence','rotate_licence','revoke_licence','activate_device','deactivate_device')),
	CONSTRAINT "licensing_operation_receipts_status_check" CHECK ("licensing_operation_receipts"."status" in ('processing','queued','succeeded','denied','manual_review')),
	CONSTRAINT "licensing_operation_receipts_digest_check" CHECK ("licensing_operation_receipts"."request_key_digest" ~ '^[0-9a-f]{64}$' and ("licensing_operation_receipts"."binding_pseudonym_digest" is null or "licensing_operation_receipts"."binding_pseudonym_digest" ~ '^[0-9a-f]{64}$')),
	CONSTRAINT "licensing_operation_receipts_lease_check" CHECK (("licensing_operation_receipts"."status" = 'processing' and "licensing_operation_receipts"."lease_expires_at" is not null and "licensing_operation_receipts"."completed_at" is null) or ("licensing_operation_receipts"."status" <> 'processing' and "licensing_operation_receipts"."lease_expires_at" is null)),
	CONSTRAINT "licensing_operation_receipts_completion_check" CHECK (("licensing_operation_receipts"."status" in ('succeeded','denied','manual_review') and "licensing_operation_receipts"."completed_at" is not null) or ("licensing_operation_receipts"."status" in ('processing','queued') and "licensing_operation_receipts"."completed_at" is null)),
	CONSTRAINT "licensing_operation_receipts_activation_outcome_check" CHECK ("licensing_operation_receipts"."kind" <> 'activate_device' or ("licensing_operation_receipts"."status" = 'processing' and "licensing_operation_receipts"."outcome" is null) or ("licensing_operation_receipts"."status" = 'queued' and "licensing_operation_receipts"."outcome" in ('vendor_unavailable','ambiguous_activation')) or ("licensing_operation_receipts"."status" = 'succeeded' and "licensing_operation_receipts"."outcome" = 'activated' and "licensing_operation_receipts"."activation_id" is not null) or ("licensing_operation_receipts"."status" = 'denied' and "licensing_operation_receipts"."outcome" in ('limit_reached','fingerprint_conflict')) or ("licensing_operation_receipts"."status" = 'manual_review' and "licensing_operation_receipts"."outcome" = 'ambiguous_machines')),
	CONSTRAINT "licensing_operation_receipts_version_check" CHECK ("licensing_operation_receipts"."version" >= 0 and jsonb_typeof("licensing_operation_receipts"."provider_projection") = 'object')
);
--> statement-breakpoint
CREATE TABLE "organisation_licence_assignments" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"organization_id" text NOT NULL,
	"member_id" text,
	"membership_reference" text NOT NULL,
	"license_id" uuid NOT NULL,
	"state" text DEFAULT 'active' NOT NULL,
	"assigned_at" timestamp with time zone DEFAULT now() NOT NULL,
	"released_at" timestamp with time zone,
	"released_by_request_id" uuid,
	"consequence_revision" bigint NOT NULL,
	"version" bigint DEFAULT 0 NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "organisation_licence_assignments_state_check" CHECK ("organisation_licence_assignments"."state" in ('active','released')),
	CONSTRAINT "organisation_licence_assignments_release_check" CHECK (("organisation_licence_assignments"."state" = 'active' and "organisation_licence_assignments"."member_id" is not null and "organisation_licence_assignments"."released_at" is null and "organisation_licence_assignments"."released_by_request_id" is null) or ("organisation_licence_assignments"."state" = 'released' and "organisation_licence_assignments"."released_at" is not null and "organisation_licence_assignments"."released_by_request_id" is not null)),
	CONSTRAINT "organisation_licence_assignments_versions_check" CHECK ("organisation_licence_assignments"."consequence_revision" >= 0 and "organisation_licence_assignments"."version" >= 0)
);
--> statement-breakpoint
CREATE TABLE "audit_events" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"source_event_id" text,
	"occurred_at" timestamp with time zone DEFAULT now() NOT NULL,
	"request_id" text NOT NULL,
	"actor_kind" text NOT NULL,
	"actor_user_id" text,
	"actor_session_id" text,
	"actor_organization_id" text,
	"actor_component" text,
	"action" text NOT NULL,
	"target_type" text NOT NULL,
	"target_opaque_id" text,
	"outcome" "audit_outcome" NOT NULL,
	"reason_code" text,
	"security_event_kind" text,
	"context" jsonb DEFAULT '{}'::jsonb NOT NULL,
	CONSTRAINT "audit_events_actor_kind_check" CHECK ("audit_events"."actor_kind" in ('user','system','provider')),
	CONSTRAINT "audit_events_actor_shape_check" CHECK (("audit_events"."actor_kind" = 'user' and "audit_events"."actor_user_id" is not null and "audit_events"."actor_component" is null) or ("audit_events"."actor_kind" in ('system','provider') and "audit_events"."actor_user_id" is null and "audit_events"."actor_component" is not null))
);
--> statement-breakpoint
CREATE TABLE "billing_reconciliation_runs" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"environment" "deployment_environment" NOT NULL,
	"status" "reconciliation_status" DEFAULT 'pending' NOT NULL,
	"cursor_reference" text,
	"checked_count" integer DEFAULT 0 NOT NULL,
	"repaired_count" integer DEFAULT 0 NOT NULL,
	"drift_summary" jsonb DEFAULT '{}'::jsonb NOT NULL,
	"safe_error_code" text,
	"started_at" timestamp with time zone,
	"completed_at" timestamp with time zone,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "billing_reconciliation_counts_check" CHECK ("billing_reconciliation_runs"."checked_count" >= 0 and "billing_reconciliation_runs"."repaired_count" >= 0 and "billing_reconciliation_runs"."repaired_count" <= "billing_reconciliation_runs"."checked_count"),
	CONSTRAINT "billing_reconciliation_completion_check" CHECK ("billing_reconciliation_runs"."completed_at" is null or ("billing_reconciliation_runs"."started_at" is not null and "billing_reconciliation_runs"."completed_at" >= "billing_reconciliation_runs"."started_at"))
);
--> statement-breakpoint
CREATE TABLE "email_intents" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"kind" text NOT NULL,
	"recipient_address" text NOT NULL,
	"recipient_display_name" text,
	"locale" varchar(35) NOT NULL,
	"occurred_at" timestamp with time zone NOT NULL,
	"expires_at" timestamp with time zone,
	"action_purpose" text,
	"action_reference_id" text,
	"action_expires_at" timestamp with time zone,
	"presentation" jsonb DEFAULT '{}'::jsonb NOT NULL,
	"dedupe_key_digest" varchar(64) NOT NULL,
	"status" "email_intent_status" DEFAULT 'pending' NOT NULL,
	"attempt" integer DEFAULT 0 NOT NULL,
	"max_attempts" integer DEFAULT 8 NOT NULL,
	"available_at" timestamp with time zone DEFAULT now() NOT NULL,
	"lease_owner" text,
	"lease_expires_at" timestamp with time zone,
	"provider_message_id" text,
	"sent_at" timestamp with time zone,
	"safe_error_code" text,
	"version" bigint DEFAULT 0 NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "email_intents_digest_check" CHECK ("email_intents"."dedupe_key_digest" ~ '^[0-9a-f]{64}$'),
	CONSTRAINT "email_intents_kind_check" CHECK ("email_intents"."kind" in ('verification_requested','password_reset_requested','password_reset_completed','password_changed','email_change_requested','email_change_completed','passkey_added','passkey_removed','mfa_enabled','mfa_disabled','recovery_codes_regenerated','recovery_code_used','suspicious_sign_in','sessions_revoked','organisation_invitation_created','organisation_invitation_accepted','organisation_invitation_revoked','organisation_member_role_changed','organisation_member_removed','organisation_ownership_transferred','purchase_confirmed','provisioning_delayed','provisioning_completed','renewal_upcoming','renewal_completed','past_due','cancellation_scheduled','cancellation_completed','refund','licence_rotated','licence_revoked','device_activated','device_deactivated','release_available','download_ready','release_recalled','support_acknowledgement','marketing_double_opt_in','marketing_preference_confirmation')),
	CONSTRAINT "email_intents_action_shape_check" CHECK (num_nonnulls("email_intents"."action_purpose", "email_intents"."action_reference_id", "email_intents"."action_expires_at") in (0,3)),
	CONSTRAINT "email_intents_attempts_check" CHECK ("email_intents"."attempt" >= 0 and "email_intents"."max_attempts" > 0 and "email_intents"."attempt" <= "email_intents"."max_attempts"),
	CONSTRAINT "email_intents_lease_check" CHECK (("email_intents"."status" = 'leased' and "email_intents"."lease_owner" is not null and "email_intents"."lease_expires_at" is not null) or ("email_intents"."status" <> 'leased' and "email_intents"."lease_owner" is null and "email_intents"."lease_expires_at" is null)),
	CONSTRAINT "email_intents_sent_check" CHECK ("email_intents"."status" <> 'sent' or ("email_intents"."sent_at" is not null and "email_intents"."provider_message_id" is not null))
);
--> statement-breakpoint
CREATE TABLE "idempotency_keys" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"scope" text NOT NULL,
	"key_digest" varchar(64) NOT NULL,
	"request_digest" varchar(64) NOT NULL,
	"response_status" integer,
	"response_reference" text,
	"response_digest" varchar(64),
	"state" text DEFAULT 'processing' NOT NULL,
	"locked_until" timestamp with time zone,
	"expires_at" timestamp with time zone NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "idempotency_keys_digests_check" CHECK ("idempotency_keys"."key_digest" ~ '^[0-9a-f]{64}$' and "idempotency_keys"."request_digest" ~ '^[0-9a-f]{64}$' and ("idempotency_keys"."response_digest" is null or "idempotency_keys"."response_digest" ~ '^[0-9a-f]{64}$')),
	CONSTRAINT "idempotency_keys_state_check" CHECK ("idempotency_keys"."state" in ('processing','completed','failed_retryable','failed_permanent')),
	CONSTRAINT "idempotency_keys_response_check" CHECK ("idempotency_keys"."state" <> 'completed' or ("idempotency_keys"."response_status" between 200 and 599 and "idempotency_keys"."response_reference" is not null))
);
--> statement-breakpoint
CREATE TABLE "outbox_jobs" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"kind" text NOT NULL,
	"dedupe_key_digest" varchar(64) NOT NULL,
	"aggregate_type" text NOT NULL,
	"aggregate_id" text NOT NULL,
	"payload_schema_version" integer NOT NULL,
	"payload" jsonb DEFAULT '{}'::jsonb NOT NULL,
	"status" "job_status" DEFAULT 'pending' NOT NULL,
	"attempt" integer DEFAULT 0 NOT NULL,
	"max_attempts" integer NOT NULL,
	"available_at" timestamp with time zone DEFAULT now() NOT NULL,
	"lease_owner" text,
	"lease_expires_at" timestamp with time zone,
	"heartbeat_at" timestamp with time zone,
	"completed_at" timestamp with time zone,
	"provider_result_id" text,
	"safe_error_code" text,
	"version" bigint DEFAULT 0 NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "outbox_jobs_kind_check" CHECK ("outbox_jobs"."kind" in ('project_paddle_event','project_keygen_event','provision_licence','rotate_licence','revoke_licence','activate_device','deactivate_device','apply_organisation_member_consequences','delete_organisation','reconcile_billing','reconcile_licensing','send_email','expire_trial','prune_auth_replay_guards','delete_expired_support_data')),
	CONSTRAINT "outbox_jobs_digest_check" CHECK ("outbox_jobs"."dedupe_key_digest" ~ '^[0-9a-f]{64}$'),
	CONSTRAINT "outbox_jobs_attempts_check" CHECK ("outbox_jobs"."attempt" >= 0 and "outbox_jobs"."max_attempts" > 0 and "outbox_jobs"."attempt" <= "outbox_jobs"."max_attempts"),
	CONSTRAINT "outbox_jobs_lease_check" CHECK (("outbox_jobs"."status" = 'leased' and "outbox_jobs"."lease_owner" is not null and "outbox_jobs"."lease_expires_at" is not null) or ("outbox_jobs"."status" <> 'leased' and "outbox_jobs"."lease_owner" is null and "outbox_jobs"."lease_expires_at" is null)),
	CONSTRAINT "outbox_jobs_completed_check" CHECK ("outbox_jobs"."status" <> 'succeeded' or "outbox_jobs"."completed_at" is not null),
	CONSTRAINT "outbox_jobs_version_check" CHECK ("outbox_jobs"."version" >= 0)
);
--> statement-breakpoint
CREATE TABLE "rate_limit_buckets" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"namespace" text NOT NULL,
	"key_digest" varchar(64) NOT NULL,
	"count" integer DEFAULT 0 NOT NULL,
	"window_starts_at" timestamp with time zone NOT NULL,
	"window_ends_at" timestamp with time zone NOT NULL,
	"blocked_until" timestamp with time zone,
	"version" bigint DEFAULT 0 NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "rate_limit_buckets_digest_check" CHECK ("rate_limit_buckets"."key_digest" ~ '^[0-9a-f]{64}$'),
	CONSTRAINT "rate_limit_buckets_window_check" CHECK ("rate_limit_buckets"."count" >= 0 and "rate_limit_buckets"."window_ends_at" > "rate_limit_buckets"."window_starts_at" and "rate_limit_buckets"."version" >= 0)
);
--> statement-breakpoint
CREATE TABLE "security_notifications" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"user_id" text NOT NULL,
	"event_type" text NOT NULL,
	"audit_event_id" uuid NOT NULL,
	"email_intent_id" uuid,
	"status" text DEFAULT 'pending' NOT NULL,
	"visible_at" timestamp with time zone DEFAULT now() NOT NULL,
	"acknowledged_at" timestamp with time zone,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "security_notifications_status_check" CHECK ("security_notifications"."status" in ('pending','sent','acknowledged','failed'))
);
--> statement-breakpoint
CREATE TABLE "webhook_events" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"provider" text NOT NULL,
	"environment" "deployment_environment" NOT NULL,
	"provider_event_id" text NOT NULL,
	"event_type" text NOT NULL,
	"occurred_at" timestamp with time zone NOT NULL,
	"resource_type" text NOT NULL,
	"resource_id" text NOT NULL,
	"resource_updated_at" timestamp with time zone,
	"payload_digest" varchar(64) NOT NULL,
	"idempotency_key_digest" varchar(64),
	"normalized_payload" jsonb DEFAULT '{}'::jsonb NOT NULL,
	"status" "webhook_status" DEFAULT 'received' NOT NULL,
	"attempts" integer DEFAULT 0 NOT NULL,
	"received_at" timestamp with time zone DEFAULT now() NOT NULL,
	"verified_at" timestamp with time zone,
	"processed_at" timestamp with time zone,
	"last_attempt_at" timestamp with time zone,
	"next_attempt_at" timestamp with time zone,
	"safe_error_code" text,
	"version" bigint DEFAULT 0 NOT NULL,
	CONSTRAINT "webhook_events_provider_check" CHECK ("webhook_events"."provider" in ('paddle','keygen')),
	CONSTRAINT "webhook_events_digest_check" CHECK ("webhook_events"."payload_digest" ~ '^[0-9a-f]{64}$' and ("webhook_events"."idempotency_key_digest" is null or "webhook_events"."idempotency_key_digest" ~ '^[0-9a-f]{64}$')),
	CONSTRAINT "webhook_events_attempts_check" CHECK ("webhook_events"."attempts" >= 0),
	CONSTRAINT "webhook_events_version_check" CHECK ("webhook_events"."version" >= 0),
	CONSTRAINT "webhook_events_processed_check" CHECK ("webhook_events"."status" <> 'processed' or "webhook_events"."processed_at" is not null)
);
--> statement-breakpoint
CREATE TABLE "download_grants" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"grant_reference_digest" varchar(64) NOT NULL,
	"artifact_id" uuid NOT NULL,
	"entitlement_id" uuid NOT NULL,
	"beneficiary_user_id" text NOT NULL,
	"active_organization_id" text,
	"session_id" text,
	"request_id" uuid NOT NULL,
	"audit_event_id" uuid NOT NULL,
	"issued_at" timestamp with time zone DEFAULT now() NOT NULL,
	"expires_at" timestamp with time zone NOT NULL,
	"max_requests" integer NOT NULL,
	"request_count" integer DEFAULT 0 NOT NULL,
	"max_bytes" bigint NOT NULL,
	"bytes_served" bigint DEFAULT 0 NOT NULL,
	"last_accessed_at" timestamp with time zone,
	"revoked_at" timestamp with time zone,
	"revocation_reason" text,
	CONSTRAINT "download_grants_digest_check" CHECK ("download_grants"."grant_reference_digest" ~ '^[0-9a-f]{64}$'),
	CONSTRAINT "download_grants_expiry_check" CHECK ("download_grants"."expires_at" > "download_grants"."issued_at"),
	CONSTRAINT "download_grants_budget_check" CHECK ("download_grants"."max_requests" > 0 and "download_grants"."request_count" >= 0 and "download_grants"."request_count" <= "download_grants"."max_requests" and "download_grants"."max_bytes" > 0 and "download_grants"."bytes_served" >= 0 and "download_grants"."bytes_served" <= "download_grants"."max_bytes"),
	CONSTRAINT "download_grants_revocation_check" CHECK ("download_grants"."revoked_at" is not null or "download_grants"."revocation_reason" is null)
);
--> statement-breakpoint
CREATE TABLE "release_approvals" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"release_id" uuid NOT NULL,
	"role" text NOT NULL,
	"reviewer_reference" text NOT NULL,
	"approved_manifest_digest" varchar(64) NOT NULL,
	"passed" boolean NOT NULL,
	"approved_at" timestamp with time zone NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "release_approvals_role_check" CHECK ("release_approvals"."role" in ('release_reviewer','security_reviewer')),
	CONSTRAINT "release_approvals_digest_check" CHECK ("release_approvals"."approved_manifest_digest" ~ '^[0-9a-f]{64}$')
);
--> statement-breakpoint
CREATE TABLE "release_artifact_architectures" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"artifact_id" uuid NOT NULL,
	"architecture" text NOT NULL,
	"slice_sha256" varchar(64) NOT NULL,
	CONSTRAINT "release_artifact_architectures_name_check" CHECK ("release_artifact_architectures"."architecture" in ('arm64','x86_64')),
	CONSTRAINT "release_artifact_architectures_digest_check" CHECK ("release_artifact_architectures"."slice_sha256" ~ '^[0-9a-f]{64}$')
);
--> statement-breakpoint
CREATE TABLE "release_artifacts" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"release_id" uuid NOT NULL,
	"immutable_object_key" text NOT NULL,
	"object_version_id" text NOT NULL,
	"artifact_kind" text NOT NULL,
	"file_name" text NOT NULL,
	"size_bytes" bigint NOT NULL,
	"content_type" text NOT NULL,
	"sha256" varchar(64) NOT NULL,
	"provenance_schema_version" integer NOT NULL,
	"provenance_manifest_digest" varchar(64) NOT NULL,
	"source_repository" text NOT NULL,
	"source_commit" text NOT NULL,
	"source_tree_digest" varchar(64) NOT NULL,
	"build_workflow" text NOT NULL,
	"build_run_id" text NOT NULL,
	"runner_image_digest" varchar(64) NOT NULL,
	"xcode_version" text NOT NULL,
	"macos_sdk_version" text NOT NULL,
	"swift_version" text NOT NULL,
	"provenance_produced_at" timestamp with time zone NOT NULL,
	"storage_state" text DEFAULT 'available' NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "release_artifacts_size_check" CHECK ("release_artifacts"."size_bytes" > 0),
	CONSTRAINT "release_artifacts_digests_check" CHECK ("release_artifacts"."sha256" ~ '^[0-9a-f]{64}$' and "release_artifacts"."provenance_manifest_digest" ~ '^[0-9a-f]{64}$' and "release_artifacts"."source_tree_digest" ~ '^[0-9a-f]{64}$' and "release_artifacts"."runner_image_digest" ~ '^[0-9a-f]{64}$'),
	CONSTRAINT "release_artifacts_source_commit_check" CHECK ("release_artifacts"."source_commit" ~ '^[0-9a-f]{40}([0-9a-f]{24})?$'),
	CONSTRAINT "release_artifacts_provenance_schema_check" CHECK ("release_artifacts"."provenance_schema_version" > 0),
	CONSTRAINT "release_artifacts_kind_content_type_check" CHECK (("release_artifacts"."artifact_kind" = 'zip' and "release_artifacts"."content_type" = 'application/zip') or ("release_artifacts"."artifact_kind" = 'dmg' and "release_artifacts"."content_type" = 'application/x-apple-diskimage') or ("release_artifacts"."artifact_kind" = 'pkg' and "release_artifacts"."content_type" = 'application/vnd.apple.installer+xml')),
	CONSTRAINT "release_artifacts_storage_state_check" CHECK ("release_artifacts"."storage_state" in ('available','quarantined','revoked'))
);
--> statement-breakpoint
CREATE TABLE "release_catalogue_heads" (
	"channel" text PRIMARY KEY NOT NULL,
	"revision" bigint NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "release_catalogue_heads_channel_check" CHECK ("release_catalogue_heads"."channel" = 'stable'),
	CONSTRAINT "release_catalogue_heads_revision_check" CHECK ("release_catalogue_heads"."revision" > 0)
);
--> statement-breakpoint
CREATE TABLE "release_catalogue_revisions" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"channel" text NOT NULL,
	"revision" bigint NOT NULL,
	"release_id" uuid NOT NULL,
	"manifest_digest" varchar(64) NOT NULL,
	"audit_event_id" uuid NOT NULL,
	"reason" text NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "release_catalogue_revisions_channel_check" CHECK ("release_catalogue_revisions"."channel" = 'stable'),
	CONSTRAINT "release_catalogue_revisions_revision_check" CHECK ("release_catalogue_revisions"."revision" > 0),
	CONSTRAINT "release_catalogue_revisions_digest_check" CHECK ("release_catalogue_revisions"."manifest_digest" ~ '^[0-9a-f]{64}$'),
	CONSTRAINT "release_catalogue_revisions_reason_check" CHECK ("release_catalogue_revisions"."reason" in ('publish','rollback','recall'))
);
--> statement-breakpoint
CREATE TABLE "release_eligibility" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"release_id" uuid NOT NULL,
	"entitlement_id" uuid NOT NULL,
	"eligible" boolean NOT NULL,
	"reason_code" text,
	"entitlement_projection_version" bigint NOT NULL,
	"release_version" bigint NOT NULL,
	"evaluated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "release_eligibility_versions_check" CHECK ("release_eligibility"."entitlement_projection_version" >= 0 and "release_eligibility"."release_version" >= 0)
);
--> statement-breakpoint
CREATE TABLE "release_evidence" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"artifact_id" uuid NOT NULL,
	"kind" text NOT NULL,
	"passed" boolean NOT NULL,
	"evidence_reference" text NOT NULL,
	"evidence_digest" varchar(64) NOT NULL,
	"target_os_version" text,
	"target_architecture" text,
	"details_schema_version" integer DEFAULT 1 NOT NULL,
	"details" jsonb NOT NULL,
	"verified_at" timestamp with time zone NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "release_evidence_kind_check" CHECK ("release_evidence"."kind" in ('artifact_digest_verified','build_provenance_verified','architecture_binding_verified','code_signature_verified','notarization_verified','gatekeeper_verified','sparkle_update_verified','clean_machine_install_launch_passed','malware_scan_passed')),
	CONSTRAINT "release_evidence_target_check" CHECK (("release_evidence"."kind" = 'clean_machine_install_launch_passed' and "release_evidence"."target_os_version" is not null and "release_evidence"."target_architecture" in ('arm64','x86_64') and "release_evidence"."details"->>'osVersion' = "release_evidence"."target_os_version" and "release_evidence"."details"->>'architecture' = "release_evidence"."target_architecture") or ("release_evidence"."kind" <> 'clean_machine_install_launch_passed' and "release_evidence"."target_os_version" is null and "release_evidence"."target_architecture" is null)),
	CONSTRAINT "release_evidence_digest_check" CHECK ("release_evidence"."evidence_digest" ~ '^[0-9a-f]{64}$'),
	CONSTRAINT "release_evidence_details_check" CHECK ("release_evidence"."details_schema_version" > 0 and jsonb_typeof("release_evidence"."details") = 'object'),
	CONSTRAINT "release_evidence_required_keys_check" CHECK (case "release_evidence"."kind" when 'artifact_digest_verified' then "release_evidence"."details" ? 'sha256' when 'build_provenance_verified' then "release_evidence"."details" ? 'provenanceManifestDigest' when 'architecture_binding_verified' then "release_evidence"."details" ? 'binarySlicesDigest' when 'code_signature_verified' then "release_evidence"."details" ?& array['developerIdApplication','teamId','designatedRequirement','hardenedRuntime','secureTimestamp','nestedCodeVerified'] when 'notarization_verified' then "release_evidence"."details" ?& array['submissionId','logDigest','ticketDigest','stapled'] when 'gatekeeper_verified' then "release_evidence"."details" ?& array['assessmentType','authority'] when 'sparkle_update_verified' then "release_evidence"."details" ?& array['sparkleVersion','appcastDigest','enclosureEd25519Signature'] when 'clean_machine_install_launch_passed' then "release_evidence"."details" ?& array['osVersion','architecture','evidenceDigest'] when 'malware_scan_passed' then "release_evidence"."details" ?& array['engine','engineVersion','definitionsVersion','scannedAt'] else false end),
	CONSTRAINT "release_evidence_required_true_values_check" CHECK ("release_evidence"."kind" <> 'code_signature_verified' or (("release_evidence"."details"->>'hardenedRuntime')::boolean and ("release_evidence"."details"->>'secureTimestamp')::boolean and ("release_evidence"."details"->>'nestedCodeVerified')::boolean)),
	CONSTRAINT "release_evidence_stapled_check" CHECK ("release_evidence"."kind" <> 'notarization_verified' or ("release_evidence"."details"->>'stapled')::boolean)
);
--> statement-breakpoint
CREATE TABLE "release_state_transitions" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"release_id" uuid NOT NULL,
	"from_state" "release_status" NOT NULL,
	"to_state" "release_status" NOT NULL,
	"expected_version" bigint NOT NULL,
	"resulting_version" bigint NOT NULL,
	"audit_event_id" uuid NOT NULL,
	"reason_code" text,
	"transitioned_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "release_state_transitions_versions_check" CHECK ("release_state_transitions"."expected_version" >= 0 and "release_state_transitions"."resulting_version" = "release_state_transitions"."expected_version" + 1),
	CONSTRAINT "release_state_transitions_change_check" CHECK ("release_state_transitions"."from_state" <> "release_state_transitions"."to_state")
);
--> statement-breakpoint
CREATE TABLE "releases" (
	"id" uuid PRIMARY KEY DEFAULT uuidv7() NOT NULL,
	"version_name" text NOT NULL,
	"build" text NOT NULL,
	"channel" text DEFAULT 'stable' NOT NULL,
	"status" "release_status" DEFAULT 'draft' NOT NULL,
	"manifest_canonicalization" text NOT NULL,
	"manifest_digest" varchar(64) NOT NULL,
	"release_date" date,
	"released_at" timestamp with time zone,
	"paused_at" timestamp with time zone,
	"recalled_at" timestamp with time zone,
	"predecessor_release_id" uuid,
	"minimum_macos" text NOT NULL,
	"maximum_macos" text,
	"release_notes_id" text NOT NULL,
	"known_limitations" jsonb DEFAULT '[]'::jsonb NOT NULL,
	"eligible_product_keys" text[] NOT NULL,
	"eligible_entitlement_states" text[] NOT NULL,
	"state_reason_code" text,
	"version" bigint DEFAULT 0 NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "releases_channel_check" CHECK ("releases"."channel" = 'stable'),
	CONSTRAINT "releases_manifest_canonicalization_check" CHECK ("releases"."manifest_canonicalization" = 'ipxease.release-manifest.v1+jcs'),
	CONSTRAINT "releases_manifest_digest_check" CHECK ("releases"."manifest_digest" ~ '^[0-9a-f]{64}$'),
	CONSTRAINT "releases_known_limitations_check" CHECK (jsonb_typeof("releases"."known_limitations") = 'array'),
	CONSTRAINT "releases_eligibility_check" CHECK (cardinality("releases"."eligible_product_keys") > 0 and cardinality("releases"."eligible_entitlement_states") > 0 and "releases"."eligible_entitlement_states" <@ array['active','past_due_grace','cancel_scheduled']::text[]),
	CONSTRAINT "releases_state_timestamps_check" CHECK (("releases"."status" = 'available' and "releases"."released_at" is not null and "releases"."paused_at" is null and "releases"."recalled_at" is null) or ("releases"."status" = 'paused' and "releases"."released_at" is not null and "releases"."paused_at" is not null and "releases"."recalled_at" is null) or ("releases"."status" = 'recalled' and "releases"."released_at" is not null and "releases"."recalled_at" is not null) or ("releases"."status" in ('draft','candidate') and "releases"."released_at" is null and "releases"."paused_at" is null and "releases"."recalled_at" is null)),
	CONSTRAINT "releases_version_check" CHECK ("releases"."version" >= 0)
);
--> statement-breakpoint
ALTER TABLE "account" ADD CONSTRAINT "account_user_id_user_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."user"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "invitation" ADD CONSTRAINT "invitation_organization_id_organization_id_fk" FOREIGN KEY ("organization_id") REFERENCES "public"."organization"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "invitation" ADD CONSTRAINT "invitation_inviter_id_user_id_fk" FOREIGN KEY ("inviter_id") REFERENCES "public"."user"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "member" ADD CONSTRAINT "member_organization_id_organization_id_fk" FOREIGN KEY ("organization_id") REFERENCES "public"."organization"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "member" ADD CONSTRAINT "member_user_id_user_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."user"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "oauth_access_token" ADD CONSTRAINT "oauth_access_token_client_id_oauth_client_client_id_fk" FOREIGN KEY ("client_id") REFERENCES "public"."oauth_client"("client_id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "oauth_access_token" ADD CONSTRAINT "oauth_access_token_session_id_session_id_fk" FOREIGN KEY ("session_id") REFERENCES "public"."session"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "oauth_access_token" ADD CONSTRAINT "oauth_access_token_user_id_user_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."user"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "oauth_access_token" ADD CONSTRAINT "oauth_access_token_refresh_id_oauth_refresh_token_id_fk" FOREIGN KEY ("refresh_id") REFERENCES "public"."oauth_refresh_token"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "oauth_client" ADD CONSTRAINT "oauth_client_user_id_user_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."user"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "oauth_client_resource" ADD CONSTRAINT "oauth_client_resource_client_id_oauth_client_client_id_fk" FOREIGN KEY ("client_id") REFERENCES "public"."oauth_client"("client_id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "oauth_client_resource" ADD CONSTRAINT "oauth_client_resource_resource_id_oauth_resource_identifier_fk" FOREIGN KEY ("resource_id") REFERENCES "public"."oauth_resource"("identifier") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "oauth_consent" ADD CONSTRAINT "oauth_consent_client_id_oauth_client_client_id_fk" FOREIGN KEY ("client_id") REFERENCES "public"."oauth_client"("client_id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "oauth_consent" ADD CONSTRAINT "oauth_consent_user_id_user_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."user"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "oauth_refresh_token" ADD CONSTRAINT "oauth_refresh_token_client_id_oauth_client_client_id_fk" FOREIGN KEY ("client_id") REFERENCES "public"."oauth_client"("client_id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "oauth_refresh_token" ADD CONSTRAINT "oauth_refresh_token_session_id_session_id_fk" FOREIGN KEY ("session_id") REFERENCES "public"."session"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "oauth_refresh_token" ADD CONSTRAINT "oauth_refresh_token_user_id_user_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."user"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "passkey" ADD CONSTRAINT "passkey_user_id_user_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."user"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "session" ADD CONSTRAINT "session_user_id_user_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."user"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "session" ADD CONSTRAINT "session_active_organization_id_organization_id_fk" FOREIGN KEY ("active_organization_id") REFERENCES "public"."organization"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "two_factor" ADD CONSTRAINT "two_factor_user_id_user_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."user"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "auth_ceremonies" ADD CONSTRAINT "auth_ceremonies_user_id_user_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."user"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "auth_ceremonies" ADD CONSTRAINT "auth_ceremonies_session_id_session_id_fk" FOREIGN KEY ("session_id") REFERENCES "public"."session"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "auth_ceremonies" ADD CONSTRAINT "auth_ceremonies_source_token_id_auth_single_use_tokens_id_fk" FOREIGN KEY ("source_token_id") REFERENCES "public"."auth_single_use_tokens"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "auth_security_events" ADD CONSTRAINT "auth_security_events_user_id_user_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."user"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "auth_security_events" ADD CONSTRAINT "auth_security_events_session_id_session_id_fk" FOREIGN KEY ("session_id") REFERENCES "public"."session"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "auth_session_assurance" ADD CONSTRAINT "auth_session_assurance_session_id_session_id_fk" FOREIGN KEY ("session_id") REFERENCES "public"."session"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "auth_session_assurance" ADD CONSTRAINT "auth_session_assurance_user_id_user_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."user"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "auth_single_use_tokens" ADD CONSTRAINT "auth_single_use_tokens_user_id_user_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."user"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "auth_totp_replay_guards" ADD CONSTRAINT "auth_totp_replay_guards_user_id_user_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."user"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "auth_totp_replay_guards" ADD CONSTRAINT "auth_totp_replay_guards_session_id_session_id_fk" FOREIGN KEY ("session_id") REFERENCES "public"."session"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "billing_customers" ADD CONSTRAINT "billing_customers_owner_user_id_user_id_fk" FOREIGN KEY ("owner_user_id") REFERENCES "public"."user"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "billing_customers" ADD CONSTRAINT "billing_customers_owner_organization_id_organization_id_fk" FOREIGN KEY ("owner_organization_id") REFERENCES "public"."organization"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "catalog_prices" ADD CONSTRAINT "catalog_prices_product_id_catalog_products_id_fk" FOREIGN KEY ("product_id") REFERENCES "public"."catalog_products"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "consent_records" ADD CONSTRAINT "consent_records_user_id_user_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."user"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "customer_profiles" ADD CONSTRAINT "customer_profiles_user_id_user_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."user"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "entitlements" ADD CONSTRAINT "entitlements_owner_user_id_user_id_fk" FOREIGN KEY ("owner_user_id") REFERENCES "public"."user"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "entitlements" ADD CONSTRAINT "entitlements_owner_organization_id_organization_id_fk" FOREIGN KEY ("owner_organization_id") REFERENCES "public"."organization"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "entitlements" ADD CONSTRAINT "entitlements_product_id_catalog_products_id_fk" FOREIGN KEY ("product_id") REFERENCES "public"."catalog_products"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "entitlements" ADD CONSTRAINT "entitlements_trial_id_trials_id_fk" FOREIGN KEY ("trial_id") REFERENCES "public"."trials"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "entitlements" ADD CONSTRAINT "entitlements_transaction_id_transactions_id_fk" FOREIGN KEY ("transaction_id") REFERENCES "public"."transactions"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "entitlements" ADD CONSTRAINT "entitlements_subscription_id_subscriptions_id_fk" FOREIGN KEY ("subscription_id") REFERENCES "public"."subscriptions"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "subscription_items" ADD CONSTRAINT "subscription_items_subscription_id_subscriptions_id_fk" FOREIGN KEY ("subscription_id") REFERENCES "public"."subscriptions"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "subscription_items" ADD CONSTRAINT "subscription_items_catalog_price_id_catalog_prices_id_fk" FOREIGN KEY ("catalog_price_id") REFERENCES "public"."catalog_prices"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "subscriptions" ADD CONSTRAINT "subscriptions_billing_customer_id_billing_customers_id_fk" FOREIGN KEY ("billing_customer_id") REFERENCES "public"."billing_customers"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "subscriptions" ADD CONSTRAINT "subscriptions_owner_user_id_user_id_fk" FOREIGN KEY ("owner_user_id") REFERENCES "public"."user"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "subscriptions" ADD CONSTRAINT "subscriptions_owner_organization_id_organization_id_fk" FOREIGN KEY ("owner_organization_id") REFERENCES "public"."organization"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "support_requests" ADD CONSTRAINT "support_requests_user_id_user_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."user"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "transactions" ADD CONSTRAINT "transactions_billing_customer_id_billing_customers_id_fk" FOREIGN KEY ("billing_customer_id") REFERENCES "public"."billing_customers"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "transactions" ADD CONSTRAINT "transactions_owner_user_id_user_id_fk" FOREIGN KEY ("owner_user_id") REFERENCES "public"."user"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "transactions" ADD CONSTRAINT "transactions_owner_organization_id_organization_id_fk" FOREIGN KEY ("owner_organization_id") REFERENCES "public"."organization"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "trials" ADD CONSTRAINT "trials_owner_user_id_user_id_fk" FOREIGN KEY ("owner_user_id") REFERENCES "public"."user"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "trials" ADD CONSTRAINT "trials_owner_organization_id_organization_id_fk" FOREIGN KEY ("owner_organization_id") REFERENCES "public"."organization"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "trials" ADD CONSTRAINT "trials_product_id_catalog_products_id_fk" FOREIGN KEY ("product_id") REFERENCES "public"."catalog_products"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "device_labels" ADD CONSTRAINT "device_labels_activation_id_license_activations_id_fk" FOREIGN KEY ("activation_id") REFERENCES "public"."license_activations"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "device_labels" ADD CONSTRAINT "device_labels_updated_by_user_id_user_id_fk" FOREIGN KEY ("updated_by_user_id") REFERENCES "public"."user"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "license_activations" ADD CONSTRAINT "license_activations_license_id_licenses_id_fk" FOREIGN KEY ("license_id") REFERENCES "public"."licenses"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "license_activations" ADD CONSTRAINT "license_activations_assignment_id_organisation_licence_assignments_id_fk" FOREIGN KEY ("assignment_id") REFERENCES "public"."organisation_licence_assignments"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "license_entitlements" ADD CONSTRAINT "license_entitlements_license_id_licenses_id_fk" FOREIGN KEY ("license_id") REFERENCES "public"."licenses"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "license_entitlements" ADD CONSTRAINT "license_entitlements_entitlement_id_entitlements_id_fk" FOREIGN KEY ("entitlement_id") REFERENCES "public"."entitlements"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "license_reconciliation_runs" ADD CONSTRAINT "license_reconciliation_runs_license_id_licenses_id_fk" FOREIGN KEY ("license_id") REFERENCES "public"."licenses"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "licenses" ADD CONSTRAINT "licenses_owner_user_id_user_id_fk" FOREIGN KEY ("owner_user_id") REFERENCES "public"."user"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "licenses" ADD CONSTRAINT "licenses_owner_organization_id_organization_id_fk" FOREIGN KEY ("owner_organization_id") REFERENCES "public"."organization"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "licensing_operation_receipts" ADD CONSTRAINT "licensing_operation_receipts_license_id_licenses_id_fk" FOREIGN KEY ("license_id") REFERENCES "public"."licenses"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "licensing_operation_receipts" ADD CONSTRAINT "licensing_operation_receipts_activation_id_license_activations_id_fk" FOREIGN KEY ("activation_id") REFERENCES "public"."license_activations"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "organisation_licence_assignments" ADD CONSTRAINT "organisation_licence_assignments_organization_id_organization_id_fk" FOREIGN KEY ("organization_id") REFERENCES "public"."organization"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "organisation_licence_assignments" ADD CONSTRAINT "organisation_licence_assignments_member_id_member_id_fk" FOREIGN KEY ("member_id") REFERENCES "public"."member"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "organisation_licence_assignments" ADD CONSTRAINT "organisation_licence_assignments_license_id_licenses_id_fk" FOREIGN KEY ("license_id") REFERENCES "public"."licenses"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "audit_events" ADD CONSTRAINT "audit_events_actor_user_id_user_id_fk" FOREIGN KEY ("actor_user_id") REFERENCES "public"."user"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "audit_events" ADD CONSTRAINT "audit_events_actor_session_id_session_id_fk" FOREIGN KEY ("actor_session_id") REFERENCES "public"."session"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "audit_events" ADD CONSTRAINT "audit_events_actor_organization_id_organization_id_fk" FOREIGN KEY ("actor_organization_id") REFERENCES "public"."organization"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "security_notifications" ADD CONSTRAINT "security_notifications_user_id_user_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."user"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "security_notifications" ADD CONSTRAINT "security_notifications_audit_event_id_audit_events_id_fk" FOREIGN KEY ("audit_event_id") REFERENCES "public"."audit_events"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "security_notifications" ADD CONSTRAINT "security_notifications_email_intent_id_email_intents_id_fk" FOREIGN KEY ("email_intent_id") REFERENCES "public"."email_intents"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "download_grants" ADD CONSTRAINT "download_grants_artifact_id_release_artifacts_id_fk" FOREIGN KEY ("artifact_id") REFERENCES "public"."release_artifacts"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "download_grants" ADD CONSTRAINT "download_grants_entitlement_id_entitlements_id_fk" FOREIGN KEY ("entitlement_id") REFERENCES "public"."entitlements"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "download_grants" ADD CONSTRAINT "download_grants_beneficiary_user_id_user_id_fk" FOREIGN KEY ("beneficiary_user_id") REFERENCES "public"."user"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "download_grants" ADD CONSTRAINT "download_grants_active_organization_id_organization_id_fk" FOREIGN KEY ("active_organization_id") REFERENCES "public"."organization"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "download_grants" ADD CONSTRAINT "download_grants_session_id_session_id_fk" FOREIGN KEY ("session_id") REFERENCES "public"."session"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "download_grants" ADD CONSTRAINT "download_grants_audit_event_id_audit_events_id_fk" FOREIGN KEY ("audit_event_id") REFERENCES "public"."audit_events"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "release_approvals" ADD CONSTRAINT "release_approvals_release_id_releases_id_fk" FOREIGN KEY ("release_id") REFERENCES "public"."releases"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "release_artifact_architectures" ADD CONSTRAINT "release_artifact_architectures_artifact_id_release_artifacts_id_fk" FOREIGN KEY ("artifact_id") REFERENCES "public"."release_artifacts"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "release_artifacts" ADD CONSTRAINT "release_artifacts_release_id_releases_id_fk" FOREIGN KEY ("release_id") REFERENCES "public"."releases"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "release_catalogue_heads" ADD CONSTRAINT "release_catalogue_heads_revision_fk" FOREIGN KEY ("channel","revision") REFERENCES "public"."release_catalogue_revisions"("channel","revision") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "release_catalogue_revisions" ADD CONSTRAINT "release_catalogue_revisions_release_id_releases_id_fk" FOREIGN KEY ("release_id") REFERENCES "public"."releases"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "release_catalogue_revisions" ADD CONSTRAINT "release_catalogue_revisions_audit_event_id_audit_events_id_fk" FOREIGN KEY ("audit_event_id") REFERENCES "public"."audit_events"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "release_eligibility" ADD CONSTRAINT "release_eligibility_release_id_releases_id_fk" FOREIGN KEY ("release_id") REFERENCES "public"."releases"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "release_eligibility" ADD CONSTRAINT "release_eligibility_entitlement_id_entitlements_id_fk" FOREIGN KEY ("entitlement_id") REFERENCES "public"."entitlements"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "release_evidence" ADD CONSTRAINT "release_evidence_artifact_id_release_artifacts_id_fk" FOREIGN KEY ("artifact_id") REFERENCES "public"."release_artifacts"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "release_state_transitions" ADD CONSTRAINT "release_state_transitions_release_id_releases_id_fk" FOREIGN KEY ("release_id") REFERENCES "public"."releases"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "release_state_transitions" ADD CONSTRAINT "release_state_transitions_audit_event_id_audit_events_id_fk" FOREIGN KEY ("audit_event_id") REFERENCES "public"."audit_events"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "releases" ADD CONSTRAINT "releases_predecessor_release_fk" FOREIGN KEY ("predecessor_release_id") REFERENCES "public"."releases"("id") ON DELETE restrict ON UPDATE no action;--> statement-breakpoint
CREATE UNIQUE INDEX "account_issuer_account_id_uidx" ON "account" USING btree ("issuer","account_id");--> statement-breakpoint
CREATE INDEX "account_user_id_idx" ON "account" USING btree ("user_id");--> statement-breakpoint
CREATE INDEX "account_provider_id_idx" ON "account" USING btree ("provider_id");--> statement-breakpoint
CREATE INDEX "invitation_organization_id_idx" ON "invitation" USING btree ("organization_id");--> statement-breakpoint
CREATE INDEX "invitation_email_idx" ON "invitation" USING btree ("email");--> statement-breakpoint
CREATE INDEX "invitation_inviter_id_idx" ON "invitation" USING btree ("inviter_id");--> statement-breakpoint
CREATE UNIQUE INDEX "invitation_pending_organization_email_uidx" ON "invitation" USING btree ("organization_id","email") WHERE "invitation"."status" = 'pending';--> statement-breakpoint
CREATE UNIQUE INDEX "member_organization_user_uidx" ON "member" USING btree ("organization_id","user_id");--> statement-breakpoint
CREATE UNIQUE INDEX "member_single_owner_per_organization_uidx" ON "member" USING btree ("organization_id") WHERE "member"."role" = 'owner';--> statement-breakpoint
CREATE INDEX "member_user_id_idx" ON "member" USING btree ("user_id");--> statement-breakpoint
CREATE INDEX "oauth_access_token_client_id_idx" ON "oauth_access_token" USING btree ("client_id");--> statement-breakpoint
CREATE INDEX "oauth_access_token_session_id_idx" ON "oauth_access_token" USING btree ("session_id");--> statement-breakpoint
CREATE INDEX "oauth_access_token_user_id_idx" ON "oauth_access_token" USING btree ("user_id");--> statement-breakpoint
CREATE INDEX "oauth_access_token_authorization_code_id_idx" ON "oauth_access_token" USING btree ("authorization_code_id");--> statement-breakpoint
CREATE INDEX "oauth_access_token_refresh_id_idx" ON "oauth_access_token" USING btree ("refresh_id");--> statement-breakpoint
CREATE INDEX "oauth_access_token_expires_at_idx" ON "oauth_access_token" USING btree ("expires_at");--> statement-breakpoint
CREATE INDEX "oauth_client_user_id_idx" ON "oauth_client" USING btree ("user_id");--> statement-breakpoint
CREATE INDEX "oauth_client_assertion_expires_at_idx" ON "oauth_client_assertion" USING btree ("expires_at");--> statement-breakpoint
CREATE UNIQUE INDEX "oauth_client_resource_client_resource_uidx" ON "oauth_client_resource" USING btree ("client_id","resource_id");--> statement-breakpoint
CREATE INDEX "oauth_client_resource_resource_id_idx" ON "oauth_client_resource" USING btree ("resource_id");--> statement-breakpoint
CREATE INDEX "oauth_consent_client_id_idx" ON "oauth_consent" USING btree ("client_id");--> statement-breakpoint
CREATE INDEX "oauth_consent_user_id_idx" ON "oauth_consent" USING btree ("user_id");--> statement-breakpoint
CREATE INDEX "oauth_refresh_token_client_id_idx" ON "oauth_refresh_token" USING btree ("client_id");--> statement-breakpoint
CREATE INDEX "oauth_refresh_token_session_id_idx" ON "oauth_refresh_token" USING btree ("session_id");--> statement-breakpoint
CREATE INDEX "oauth_refresh_token_user_id_idx" ON "oauth_refresh_token" USING btree ("user_id");--> statement-breakpoint
CREATE INDEX "oauth_refresh_token_authorization_code_id_idx" ON "oauth_refresh_token" USING btree ("authorization_code_id");--> statement-breakpoint
CREATE INDEX "oauth_refresh_token_expires_at_idx" ON "oauth_refresh_token" USING btree ("expires_at");--> statement-breakpoint
CREATE UNIQUE INDEX "organization_slug_uidx" ON "organization" USING btree ("slug");--> statement-breakpoint
CREATE INDEX "passkey_user_id_idx" ON "passkey" USING btree ("user_id");--> statement-breakpoint
CREATE UNIQUE INDEX "passkey_credential_id_uidx" ON "passkey" USING btree ("credential_id");--> statement-breakpoint
CREATE INDEX "session_user_id_idx" ON "session" USING btree ("user_id");--> statement-breakpoint
CREATE INDEX "session_active_organization_id_idx" ON "session" USING btree ("active_organization_id");--> statement-breakpoint
CREATE INDEX "session_expires_at_idx" ON "session" USING btree ("expires_at");--> statement-breakpoint
CREATE INDEX "two_factor_secret_idx" ON "two_factor" USING btree ("secret");--> statement-breakpoint
CREATE UNIQUE INDEX "two_factor_user_id_uidx" ON "two_factor" USING btree ("user_id");--> statement-breakpoint
CREATE INDEX "verification_identifier_idx" ON "verification" USING btree ("identifier");--> statement-breakpoint
CREATE INDEX "verification_expires_at_idx" ON "verification" USING btree ("expires_at");--> statement-breakpoint
CREATE UNIQUE INDEX "auth_ceremonies_secret_digest_uidx" ON "auth_ceremonies" USING btree ("secret_digest");--> statement-breakpoint
CREATE INDEX "auth_ceremonies_user_purpose_state_idx" ON "auth_ceremonies" USING btree ("user_id","purpose","state");--> statement-breakpoint
CREATE INDEX "auth_ceremonies_session_id_idx" ON "auth_ceremonies" USING btree ("session_id");--> statement-breakpoint
CREATE INDEX "auth_ceremonies_expires_at_idx" ON "auth_ceremonies" USING btree ("expires_at");--> statement-breakpoint
CREATE INDEX "auth_security_events_user_occurred_idx" ON "auth_security_events" USING btree ("user_id","occurred_at");--> statement-breakpoint
CREATE INDEX "auth_security_events_request_id_idx" ON "auth_security_events" USING btree ("request_id");--> statement-breakpoint
CREATE INDEX "auth_session_assurance_user_id_idx" ON "auth_session_assurance" USING btree ("user_id");--> statement-breakpoint
CREATE INDEX "auth_session_assurance_fresh_until_idx" ON "auth_session_assurance" USING btree ("fresh_until");--> statement-breakpoint
CREATE UNIQUE INDEX "auth_single_use_tokens_purpose_digest_uidx" ON "auth_single_use_tokens" USING btree ("purpose","token_digest");--> statement-breakpoint
CREATE INDEX "auth_single_use_tokens_user_id_idx" ON "auth_single_use_tokens" USING btree ("user_id");--> statement-breakpoint
CREATE INDEX "auth_single_use_tokens_expires_at_idx" ON "auth_single_use_tokens" USING btree ("expires_at");--> statement-breakpoint
CREATE UNIQUE INDEX "auth_totp_replay_guards_user_timestep_uidx" ON "auth_totp_replay_guards" USING btree ("user_id","timestep");--> statement-breakpoint
CREATE INDEX "auth_totp_replay_guards_expires_at_idx" ON "auth_totp_replay_guards" USING btree ("expires_at");--> statement-breakpoint
CREATE UNIQUE INDEX "billing_customers_provider_uidx" ON "billing_customers" USING btree ("environment","paddle_customer_id");--> statement-breakpoint
CREATE UNIQUE INDEX "billing_customers_user_environment_uidx" ON "billing_customers" USING btree ("owner_user_id","environment") WHERE "billing_customers"."owner_user_id" is not null;--> statement-breakpoint
CREATE UNIQUE INDEX "billing_customers_org_environment_uidx" ON "billing_customers" USING btree ("owner_organization_id","environment") WHERE "billing_customers"."owner_organization_id" is not null;--> statement-breakpoint
CREATE INDEX "billing_customers_owner_user_idx" ON "billing_customers" USING btree ("owner_user_id");--> statement-breakpoint
CREATE INDEX "billing_customers_owner_org_idx" ON "billing_customers" USING btree ("owner_organization_id");--> statement-breakpoint
CREATE UNIQUE INDEX "catalog_prices_provider_uidx" ON "catalog_prices" USING btree ("environment","paddle_price_id");--> statement-breakpoint
CREATE UNIQUE INDEX "catalog_prices_key_environment_uidx" ON "catalog_prices" USING btree ("price_key","environment");--> statement-breakpoint
CREATE INDEX "catalog_prices_product_id_idx" ON "catalog_prices" USING btree ("product_id");--> statement-breakpoint
CREATE UNIQUE INDEX "catalog_products_product_key_uidx" ON "catalog_products" USING btree ("product_key");--> statement-breakpoint
CREATE INDEX "consent_records_user_purpose_idx" ON "consent_records" USING btree ("user_id","purpose");--> statement-breakpoint
CREATE INDEX "consent_records_request_id_idx" ON "consent_records" USING btree ("request_id");--> statement-breakpoint
CREATE UNIQUE INDEX "customer_profiles_user_id_uidx" ON "customer_profiles" USING btree ("user_id");--> statement-breakpoint
CREATE UNIQUE INDEX "entitlements_source_event_product_uidx" ON "entitlements" USING btree ("source_provider","source_environment","source_event_id","product_id");--> statement-breakpoint
CREATE INDEX "entitlements_owner_user_status_idx" ON "entitlements" USING btree ("owner_user_id","status");--> statement-breakpoint
CREATE INDEX "entitlements_owner_org_status_idx" ON "entitlements" USING btree ("owner_organization_id","status");--> statement-breakpoint
CREATE INDEX "entitlements_product_id_idx" ON "entitlements" USING btree ("product_id");--> statement-breakpoint
CREATE INDEX "entitlements_trial_id_idx" ON "entitlements" USING btree ("trial_id");--> statement-breakpoint
CREATE INDEX "entitlements_transaction_id_idx" ON "entitlements" USING btree ("transaction_id");--> statement-breakpoint
CREATE INDEX "entitlements_subscription_id_idx" ON "entitlements" USING btree ("subscription_id");--> statement-breakpoint
CREATE UNIQUE INDEX "subscription_items_provider_uidx" ON "subscription_items" USING btree ("paddle_subscription_item_id");--> statement-breakpoint
CREATE INDEX "subscription_items_subscription_id_idx" ON "subscription_items" USING btree ("subscription_id");--> statement-breakpoint
CREATE INDEX "subscription_items_catalog_price_id_idx" ON "subscription_items" USING btree ("catalog_price_id");--> statement-breakpoint
CREATE UNIQUE INDEX "subscriptions_provider_uidx" ON "subscriptions" USING btree ("environment","paddle_subscription_id");--> statement-breakpoint
CREATE INDEX "subscriptions_billing_customer_id_idx" ON "subscriptions" USING btree ("billing_customer_id");--> statement-breakpoint
CREATE INDEX "subscriptions_owner_user_idx" ON "subscriptions" USING btree ("owner_user_id");--> statement-breakpoint
CREATE INDEX "subscriptions_owner_org_idx" ON "subscriptions" USING btree ("owner_organization_id");--> statement-breakpoint
CREATE INDEX "subscriptions_status_period_end_idx" ON "subscriptions" USING btree ("status","current_period_ends_at");--> statement-breakpoint
CREATE UNIQUE INDEX "support_requests_reference_uidx" ON "support_requests" USING btree ("reference");--> statement-breakpoint
CREATE UNIQUE INDEX "support_requests_idempotency_digest_uidx" ON "support_requests" USING btree ("idempotency_key_digest");--> statement-breakpoint
CREATE INDEX "support_requests_user_id_idx" ON "support_requests" USING btree ("user_id");--> statement-breakpoint
CREATE INDEX "support_requests_status_created_idx" ON "support_requests" USING btree ("status","created_at");--> statement-breakpoint
CREATE INDEX "support_requests_retention_expires_idx" ON "support_requests" USING btree ("retention_expires_at");--> statement-breakpoint
CREATE UNIQUE INDEX "transactions_provider_uidx" ON "transactions" USING btree ("environment","paddle_transaction_id");--> statement-breakpoint
CREATE INDEX "transactions_billing_customer_id_idx" ON "transactions" USING btree ("billing_customer_id");--> statement-breakpoint
CREATE INDEX "transactions_owner_user_idx" ON "transactions" USING btree ("owner_user_id");--> statement-breakpoint
CREATE INDEX "transactions_owner_org_idx" ON "transactions" USING btree ("owner_organization_id");--> statement-breakpoint
CREATE INDEX "transactions_status_updated_idx" ON "transactions" USING btree ("status","provider_updated_at");--> statement-breakpoint
CREATE UNIQUE INDEX "trials_owner_user_product_uidx" ON "trials" USING btree ("owner_user_id","product_id") WHERE "trials"."owner_user_id" is not null;--> statement-breakpoint
CREATE UNIQUE INDEX "trials_owner_org_product_uidx" ON "trials" USING btree ("owner_organization_id","product_id") WHERE "trials"."owner_organization_id" is not null;--> statement-breakpoint
CREATE INDEX "trials_product_id_idx" ON "trials" USING btree ("product_id");--> statement-breakpoint
CREATE UNIQUE INDEX "device_labels_activation_id_uidx" ON "device_labels" USING btree ("activation_id");--> statement-breakpoint
CREATE INDEX "device_labels_updated_by_user_idx" ON "device_labels" USING btree ("updated_by_user_id");--> statement-breakpoint
CREATE UNIQUE INDEX "license_activations_provider_uidx" ON "license_activations" USING btree ("environment","keygen_machine_id");--> statement-breakpoint
CREATE UNIQUE INDEX "license_activations_public_device_uidx" ON "license_activations" USING btree ("license_id","device_public_id") WHERE "license_activations"."device_public_id" is not null;--> statement-breakpoint
CREATE INDEX "license_activations_license_status_idx" ON "license_activations" USING btree ("license_id","status");--> statement-breakpoint
CREATE INDEX "license_activations_assignment_status_idx" ON "license_activations" USING btree ("assignment_id","status");--> statement-breakpoint
CREATE INDEX "license_activations_last_seen_idx" ON "license_activations" USING btree ("last_seen_at");--> statement-breakpoint
CREATE UNIQUE INDEX "license_entitlements_pair_uidx" ON "license_entitlements" USING btree ("license_id","entitlement_id");--> statement-breakpoint
CREATE INDEX "license_entitlements_entitlement_id_idx" ON "license_entitlements" USING btree ("entitlement_id");--> statement-breakpoint
CREATE INDEX "license_reconciliation_status_created_idx" ON "license_reconciliation_runs" USING btree ("status","created_at");--> statement-breakpoint
CREATE INDEX "license_reconciliation_license_id_idx" ON "license_reconciliation_runs" USING btree ("license_id");--> statement-breakpoint
CREATE UNIQUE INDEX "licenses_provider_uidx" ON "licenses" USING btree ("environment","keygen_license_id") WHERE "licenses"."keygen_license_id" is not null;--> statement-breakpoint
CREATE UNIQUE INDEX "licenses_provisioning_key_uidx" ON "licenses" USING btree ("environment","provisioning_key");--> statement-breakpoint
CREATE INDEX "licenses_owner_user_status_idx" ON "licenses" USING btree ("owner_user_id","status");--> statement-breakpoint
CREATE INDEX "licenses_owner_org_status_idx" ON "licenses" USING btree ("owner_organization_id","status");--> statement-breakpoint
CREATE INDEX "licenses_status_expiry_idx" ON "licenses" USING btree ("status","expires_at");--> statement-breakpoint
CREATE INDEX "licenses_environment_policy_key_idx" ON "licenses" USING btree ("environment","policy_key");--> statement-breakpoint
CREATE UNIQUE INDEX "licensing_operation_receipts_request_uidx" ON "licensing_operation_receipts" USING btree ("kind","request_key_digest");--> statement-breakpoint
CREATE INDEX "licensing_operation_receipts_status_lease_idx" ON "licensing_operation_receipts" USING btree ("status","lease_expires_at");--> statement-breakpoint
CREATE INDEX "licensing_operation_receipts_license_idx" ON "licensing_operation_receipts" USING btree ("license_id");--> statement-breakpoint
CREATE INDEX "licensing_operation_receipts_activation_idx" ON "licensing_operation_receipts" USING btree ("activation_id");--> statement-breakpoint
CREATE UNIQUE INDEX "organisation_licence_assignments_active_member_licence_uidx" ON "organisation_licence_assignments" USING btree ("member_id","license_id") WHERE "organisation_licence_assignments"."state" = 'active';--> statement-breakpoint
CREATE INDEX "organisation_licence_assignments_org_member_state_idx" ON "organisation_licence_assignments" USING btree ("organization_id","member_id","state");--> statement-breakpoint
CREATE INDEX "organisation_licence_assignments_membership_reference_idx" ON "organisation_licence_assignments" USING btree ("membership_reference");--> statement-breakpoint
CREATE INDEX "organisation_licence_assignments_licence_state_idx" ON "organisation_licence_assignments" USING btree ("license_id","state");--> statement-breakpoint
CREATE UNIQUE INDEX "audit_events_source_event_id_uidx" ON "audit_events" USING btree ("source_event_id");--> statement-breakpoint
CREATE INDEX "audit_events_actor_user_occurred_idx" ON "audit_events" USING btree ("actor_user_id","occurred_at");--> statement-breakpoint
CREATE INDEX "audit_events_actor_org_occurred_idx" ON "audit_events" USING btree ("actor_organization_id","occurred_at");--> statement-breakpoint
CREATE INDEX "audit_events_target_occurred_idx" ON "audit_events" USING btree ("target_type","target_opaque_id","occurred_at");--> statement-breakpoint
CREATE INDEX "audit_events_request_id_idx" ON "audit_events" USING btree ("request_id");--> statement-breakpoint
CREATE INDEX "billing_reconciliation_status_created_idx" ON "billing_reconciliation_runs" USING btree ("status","created_at");--> statement-breakpoint
CREATE UNIQUE INDEX "email_intents_kind_dedupe_uidx" ON "email_intents" USING btree ("kind","dedupe_key_digest");--> statement-breakpoint
CREATE UNIQUE INDEX "email_intents_provider_message_uidx" ON "email_intents" USING btree ("provider_message_id") WHERE "email_intents"."provider_message_id" is not null;--> statement-breakpoint
CREATE INDEX "email_intents_claim_idx" ON "email_intents" USING btree ("status","available_at");--> statement-breakpoint
CREATE INDEX "email_intents_expired_lease_idx" ON "email_intents" USING btree ("status","lease_expires_at");--> statement-breakpoint
CREATE UNIQUE INDEX "idempotency_keys_scope_digest_uidx" ON "idempotency_keys" USING btree ("scope","key_digest");--> statement-breakpoint
CREATE INDEX "idempotency_keys_expires_at_idx" ON "idempotency_keys" USING btree ("expires_at");--> statement-breakpoint
CREATE UNIQUE INDEX "outbox_jobs_dedupe_key_uidx" ON "outbox_jobs" USING btree ("kind","dedupe_key_digest");--> statement-breakpoint
CREATE INDEX "outbox_jobs_claim_idx" ON "outbox_jobs" USING btree ("status","available_at");--> statement-breakpoint
CREATE INDEX "outbox_jobs_expired_lease_idx" ON "outbox_jobs" USING btree ("status","lease_expires_at");--> statement-breakpoint
CREATE INDEX "outbox_jobs_aggregate_idx" ON "outbox_jobs" USING btree ("aggregate_type","aggregate_id");--> statement-breakpoint
CREATE UNIQUE INDEX "rate_limit_buckets_namespace_key_window_uidx" ON "rate_limit_buckets" USING btree ("namespace","key_digest","window_starts_at");--> statement-breakpoint
CREATE INDEX "rate_limit_buckets_window_end_idx" ON "rate_limit_buckets" USING btree ("window_ends_at");--> statement-breakpoint
CREATE INDEX "security_notifications_user_visible_idx" ON "security_notifications" USING btree ("user_id","visible_at");--> statement-breakpoint
CREATE INDEX "security_notifications_audit_event_idx" ON "security_notifications" USING btree ("audit_event_id");--> statement-breakpoint
CREATE UNIQUE INDEX "webhook_events_provider_event_uidx" ON "webhook_events" USING btree ("provider","environment","provider_event_id");--> statement-breakpoint
CREATE INDEX "webhook_events_status_next_attempt_idx" ON "webhook_events" USING btree ("status","next_attempt_at");--> statement-breakpoint
CREATE INDEX "webhook_events_resource_order_idx" ON "webhook_events" USING btree ("provider","environment","resource_type","resource_id","resource_updated_at");--> statement-breakpoint
CREATE INDEX "webhook_events_received_at_idx" ON "webhook_events" USING btree ("received_at");--> statement-breakpoint
CREATE UNIQUE INDEX "download_grants_reference_digest_uidx" ON "download_grants" USING btree ("grant_reference_digest");--> statement-breakpoint
CREATE UNIQUE INDEX "download_grants_audit_event_uidx" ON "download_grants" USING btree ("audit_event_id");--> statement-breakpoint
CREATE INDEX "download_grants_entitlement_idx" ON "download_grants" USING btree ("entitlement_id");--> statement-breakpoint
CREATE INDEX "download_grants_user_expires_idx" ON "download_grants" USING btree ("beneficiary_user_id","expires_at");--> statement-breakpoint
CREATE INDEX "download_grants_expires_idx" ON "download_grants" USING btree ("expires_at");--> statement-breakpoint
CREATE UNIQUE INDEX "release_approvals_release_role_uidx" ON "release_approvals" USING btree ("release_id","role");--> statement-breakpoint
CREATE UNIQUE INDEX "release_approvals_release_reviewer_uidx" ON "release_approvals" USING btree ("release_id","reviewer_reference");--> statement-breakpoint
CREATE INDEX "release_approvals_release_id_idx" ON "release_approvals" USING btree ("release_id");--> statement-breakpoint
CREATE UNIQUE INDEX "release_artifact_architectures_artifact_arch_uidx" ON "release_artifact_architectures" USING btree ("artifact_id","architecture");--> statement-breakpoint
CREATE INDEX "release_artifact_architectures_artifact_idx" ON "release_artifact_architectures" USING btree ("artifact_id");--> statement-breakpoint
CREATE UNIQUE INDEX "release_artifacts_object_version_uidx" ON "release_artifacts" USING btree ("immutable_object_key","object_version_id");--> statement-breakpoint
CREATE UNIQUE INDEX "release_artifacts_release_filename_uidx" ON "release_artifacts" USING btree ("release_id","file_name");--> statement-breakpoint
CREATE INDEX "release_artifacts_provenance_digest_idx" ON "release_artifacts" USING btree ("provenance_manifest_digest");--> statement-breakpoint
CREATE INDEX "release_artifacts_release_id_idx" ON "release_artifacts" USING btree ("release_id");--> statement-breakpoint
CREATE UNIQUE INDEX "release_catalogue_revisions_channel_revision_uidx" ON "release_catalogue_revisions" USING btree ("channel","revision");--> statement-breakpoint
CREATE UNIQUE INDEX "release_catalogue_revisions_audit_event_uidx" ON "release_catalogue_revisions" USING btree ("audit_event_id");--> statement-breakpoint
CREATE INDEX "release_catalogue_revisions_release_idx" ON "release_catalogue_revisions" USING btree ("release_id");--> statement-breakpoint
CREATE UNIQUE INDEX "release_eligibility_release_entitlement_uidx" ON "release_eligibility" USING btree ("release_id","entitlement_id");--> statement-breakpoint
CREATE INDEX "release_eligibility_entitlement_idx" ON "release_eligibility" USING btree ("entitlement_id");--> statement-breakpoint
CREATE UNIQUE INDEX "release_evidence_artifact_singleton_kind_uidx" ON "release_evidence" USING btree ("artifact_id","kind") WHERE "release_evidence"."kind" <> 'clean_machine_install_launch_passed';--> statement-breakpoint
CREATE UNIQUE INDEX "release_evidence_artifact_clean_target_uidx" ON "release_evidence" USING btree ("artifact_id","kind","target_os_version","target_architecture") WHERE "release_evidence"."kind" = 'clean_machine_install_launch_passed';--> statement-breakpoint
CREATE UNIQUE INDEX "release_state_transitions_release_version_uidx" ON "release_state_transitions" USING btree ("release_id","resulting_version");--> statement-breakpoint
CREATE UNIQUE INDEX "release_state_transitions_audit_event_uidx" ON "release_state_transitions" USING btree ("audit_event_id");--> statement-breakpoint
CREATE UNIQUE INDEX "releases_version_build_uidx" ON "releases" USING btree ("version_name","build");--> statement-breakpoint
CREATE UNIQUE INDEX "releases_manifest_digest_uidx" ON "releases" USING btree ("manifest_digest");--> statement-breakpoint
CREATE INDEX "releases_channel_status_released_idx" ON "releases" USING btree ("channel","status","released_at");
