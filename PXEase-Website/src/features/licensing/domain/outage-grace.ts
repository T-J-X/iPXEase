export interface SignedLeaseState {
  readonly issuedAt: string;
  readonly expiresAt: string;
  readonly signedGraceEndsAt: string | null;
  readonly lastTrustedWallClockAt: string;
  readonly entitlementState:
    "active" | "past_due_grace" | "cancel_scheduled" | "expired" | "revoked";
}

export type ExistingAccessDecision =
  | Readonly<{
      status: "online" | "bounded_offline" | "signed_grace";
      allowExistingCapabilities: true;
      allowNewActivation: boolean;
      allowPrivilegeElevation: boolean;
      recheckAt: string | null;
    }>
  | Readonly<{
      status:
        | "clock_invalid"
        | "clock_rollback"
        | "lease_expired"
        | "entitlement_terminal"
        | "online_validation_failed"
        | "no_lease";
      allowExistingCapabilities: false;
      allowNewActivation: false;
      allowPrivilegeElevation: false;
      recheckAt: null;
    }>;

export function decideExistingAccess(
  input: Readonly<{
    now: Date;
    vendorReachable: boolean;
    onlineValidationSucceeded: boolean;
    lease: SignedLeaseState | null;
  }>,
): ExistingAccessDecision {
  const now = input.now.getTime();
  if (!Number.isFinite(now)) return denied("clock_invalid");
  if (input.vendorReachable) {
    if (!input.onlineValidationSucceeded) {
      return denied("online_validation_failed");
    }
    return {
      status: "online",
      allowExistingCapabilities: true,
      allowNewActivation: true,
      allowPrivilegeElevation: true,
      recheckAt: null,
    };
  }
  if (input.lease === null) {
    return denied("no_lease");
  }
  if (input.lease.entitlementState === "expired" || input.lease.entitlementState === "revoked") {
    return denied("entitlement_terminal");
  }

  const issuedAt = Date.parse(input.lease.issuedAt);
  const lastTrusted = Date.parse(input.lease.lastTrustedWallClockAt);
  const expiresAt = Date.parse(input.lease.expiresAt);
  const graceEndsAt =
    input.lease.signedGraceEndsAt === null ? null : Date.parse(input.lease.signedGraceEndsAt);
  if (
    ![issuedAt, lastTrusted, expiresAt, graceEndsAt ?? now].every(Number.isFinite) ||
    issuedAt > now + 5 * 60 * 1_000 ||
    expiresAt < issuedAt ||
    (graceEndsAt !== null && graceEndsAt < expiresAt)
  ) {
    return denied("lease_expired");
  }
  if (now + 60_000 < lastTrusted) {
    return denied("clock_rollback");
  }
  if (now <= expiresAt) {
    return {
      status: "bounded_offline",
      allowExistingCapabilities: true,
      allowNewActivation: false,
      allowPrivilegeElevation: false,
      recheckAt: new Date(expiresAt).toISOString(),
    };
  }
  if (graceEndsAt !== null && now <= graceEndsAt) {
    return {
      status: "signed_grace",
      allowExistingCapabilities: true,
      allowNewActivation: false,
      allowPrivilegeElevation: false,
      recheckAt: new Date(graceEndsAt).toISOString(),
    };
  }
  return denied("lease_expired");
}

function denied(
  status: Extract<ExistingAccessDecision, { allowExistingCapabilities: false }>["status"],
): ExistingAccessDecision {
  return {
    status,
    allowExistingCapabilities: false,
    allowNewActivation: false,
    allowPrivilegeElevation: false,
    recheckAt: null,
  };
}
