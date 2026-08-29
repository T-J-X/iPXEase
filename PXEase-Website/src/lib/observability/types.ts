export const OBSERVABILITY_COMPONENTS = [
  "artifact",
  "auth",
  "checkout",
  "database",
  "download",
  "email",
  "health",
  "licensing",
  "migration",
  "provisioning",
  "scheduler",
  "security",
  "storage",
  "support",
  "ui",
  "webhook",
] as const;

export type ObservabilityComponent = (typeof OBSERVABILITY_COMPONENTS)[number];

export const SAFE_ERROR_CODES = [
  "artifact_unavailable",
  "authentication_failed",
  "checkout_unavailable",
  "dependency_unavailable",
  "download_unavailable",
  "email_delivery_failed",
  "internal_failure",
  "licensing_unavailable",
  "migration_failed",
  "not_found",
  "provisioning_delayed",
  "rate_limited",
  "readiness_failed",
  "recalled_release",
  "scheduler_rejected",
  "storage_unavailable",
  "support_submission_failed",
  "validation_failed",
  "webhook_processing_failed",
] as const;

export type SafeErrorCode = (typeof SAFE_ERROR_CODES)[number];

export const SAFE_ROUTE_CLASSES = [
  "account",
  "api",
  "auth",
  "internal",
  "public",
  "support-sensitive",
  "unknown",
] as const;

export type SafeRouteClass = (typeof SAFE_ROUTE_CLASSES)[number];

export type SafeSeverity = "error" | "fatal" | "warning";

export type SafeOutcome =
  "accepted" | "degraded" | "failed" | "rejected" | "succeeded";

export const STRUCTURED_EVENTS = [
  "circuit_state_changed",
  "dependency_check_finished",
  "error_reported",
  "job_drain_finished",
  "job_drain_started",
  "job_lease_finish_failed",
  "readiness_checked",
  "request_rejected",
  "retry_scheduled",
] as const;

export type StructuredEvent = (typeof STRUCTURED_EVENTS)[number];
