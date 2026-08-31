export type ProvisioningOutcome =
  | { state: "not_entitled" }
  | { state: "provisioning"; retryAfterSeconds: number }
  | { state: "active" }
  | { state: "degraded"; retryable: boolean; supportReference: string }
  | { state: "manual_review"; supportReference: string };

export type BillingActionOutcome =
  | { state: "applied"; effectiveAt: string }
  | { state: "pending"; retryAfterSeconds: number; supportReference: string }
  | { state: "degraded"; retryable: boolean; supportReference: string }
  | { state: "manual_review"; supportReference: string };
