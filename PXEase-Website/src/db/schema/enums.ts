// cspell:words trialing

import { pgEnum } from "drizzle-orm/pg-core";

export const deploymentEnvironmentEnum = pgEnum("deployment_environment", [
  "test",
  "sandbox",
  "production",
  "live",
]);

export const catalogueStatusEnum = pgEnum("catalogue_status", ["draft", "active", "archived"]);

export const trialStatusEnum = pgEnum("trial_status", [
  "eligible",
  "pending_activation",
  "active",
  "expired",
  "converted",
  "revoked",
]);

export const transactionStatusEnum = pgEnum("transaction_status", [
  "draft",
  "ready",
  "billed",
  "paid",
  "completed",
  "canceled",
  "past_due",
  "partially_refunded",
  "refunded",
  "chargeback",
]);

export const subscriptionStatusEnum = pgEnum("subscription_status", [
  "trialing",
  "active",
  "past_due",
  "paused",
  "canceled",
]);

export const entitlementStatusEnum = pgEnum("entitlement_status", [
  "pending_payment",
  "paid_provisioning",
  "active",
  "past_due_grace",
  "cancel_scheduled",
  "expired",
  "refunded",
  "chargeback_hold",
  "revoked",
  "manual_review",
]);

export const licenseStatusEnum = pgEnum("license_status", [
  "provisioning",
  "active",
  "suspended",
  "expired",
  "revoked",
  "manual_review",
]);

export const activationStatusEnum = pgEnum("activation_status", [
  "pending",
  "active",
  "deactivating",
  "deactivated",
  "revoked",
  "manual_review",
]);

export const releaseStatusEnum = pgEnum("release_status", [
  "draft",
  "candidate",
  "available",
  "paused",
  "recalled",
]);

export const webhookStatusEnum = pgEnum("webhook_status", [
  "received",
  "verified",
  "rejected",
  "queued",
  "processing",
  "processed",
  "ignored",
  "failed",
  "manual_review",
]);

export const jobStatusEnum = pgEnum("job_status", [
  "pending",
  "leased",
  "retry_wait",
  "succeeded",
  "dead_letter",
  "manual_review",
  "canceled",
]);

export const reconciliationStatusEnum = pgEnum("reconciliation_status", [
  "pending",
  "running",
  "succeeded",
  "partial",
  "failed",
  "manual_review",
]);

export const supportRequestStatusEnum = pgEnum("support_request_status", [
  "received",
  "triaged",
  "awaiting_customer",
  "in_progress",
  "resolved",
  "closed",
  "deletion_pending",
  "deleted",
]);

export const emailIntentStatusEnum = pgEnum("email_intent_status", [
  "pending",
  "leased",
  "sent",
  "deduplicated",
  "retry_wait",
  "failed",
  "manual_review",
  "expired",
]);

export const auditOutcomeEnum = pgEnum("audit_outcome", [
  "succeeded",
  "denied",
  "failed",
  "pending",
]);
