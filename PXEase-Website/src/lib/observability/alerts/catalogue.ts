export type AlertSeverity = "critical" | "high" | "medium";

export interface AlertDefinition {
  readonly id: string;
  readonly title: string;
  readonly severity: AlertSeverity;
  readonly signal: string;
  readonly threshold: string;
  readonly labels: readonly string[];
  readonly runbook: string;
  readonly status: "proposal";
}

/**
 * Provider-neutral proposals only. Production routing, thresholds, residency,
 * and credentials require owner approval and an integration change.
 */
export const ALERT_DEFINITIONS = [
  {
    id: "auth-failure-anomaly",
    title: "Authentication failures exceed the bounded baseline",
    severity: "high",
    signal: "count(authentication_failed) / count(authentication_attempt)",
    threshold: "> 20% for 10 minutes with at least 50 attempts",
    labels: ["environment", "result", "reason_code"],
    runbook: "auth-incidents.md",
    status: "proposal",
  },
  {
    id: "webhook-backlog-stalled",
    title: "Durable webhook backlog is not draining",
    severity: "critical",
    signal: "oldest_pending_webhook_age_seconds and pending_webhook_count",
    threshold: "oldest age > 600 seconds and count > 0 for 10 minutes",
    labels: ["environment", "provider", "event_family"],
    runbook: "webhook-backlog.md",
    status: "proposal",
  },
  {
    id: "provisioning-reconciliation-stalled",
    title: "Paid entitlements remain in reconciliation",
    severity: "high",
    signal: "oldest_provisioning_reconciliation_age_seconds",
    threshold: "> 900 seconds for 10 minutes",
    labels: ["environment", "stage", "result"],
    runbook: "provisioning.md",
    status: "proposal",
  },
  {
    id: "migration-failed",
    title: "A database migration failed or drift was detected",
    severity: "critical",
    signal: "migration_failure_count or schema_drift_detected",
    threshold: "> 0 in a release window",
    labels: ["environment", "migration_id", "result"],
    runbook: "migrations.md",
    status: "proposal",
  },
  {
    id: "artifact-integrity-failed",
    title: "Release artifact verification failed",
    severity: "critical",
    signal: "artifact_verification_failure_count",
    threshold: "> 0",
    labels: ["environment", "release_channel", "verification_stage"],
    runbook: "artifacts.md",
    status: "proposal",
  },
  {
    id: "csp-violation-anomaly",
    title: "Actionable CSP violations increased",
    severity: "medium",
    signal:
      "count(csp_violation) grouped by directive and first-party source class",
    threshold: "> 25 matching violations in 10 minutes after noise filtering",
    labels: ["environment", "directive", "source_class"],
    runbook: "csp.md",
    status: "proposal",
  },
  {
    id: "secret-or-dependency-incident",
    title: "Secret exposure or exploitable dependency detected",
    severity: "critical",
    signal: "verified_secret_finding or exploited_dependency_finding",
    threshold: "> 0 verified findings",
    labels: ["environment", "finding_class", "repository"],
    runbook: "secrets-and-dependencies.md",
    status: "proposal",
  },
] as const satisfies readonly AlertDefinition[];
