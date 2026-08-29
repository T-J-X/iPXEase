import {
  BILLING_TERMS,
  PUBLIC_OFFER_KEYS,
  type BillingEnvironment,
  type BillingTerm,
  type EntitlementState,
  type PublicOfferKey,
} from "../domain/types";

export const BILLING_ENTITLEMENT_CHANGED_V1 =
  "billing.entitlement.changed.v1" as const;

export type BillingEntitlementTransitionReason =
  | "payment_completed"
  | "subscription_changed"
  | "subscription_past_due"
  | "subscription_canceled"
  | "refund"
  | "chargeback"
  | "reconciliation"
  | "manual_review";

/** Canonical W16 -> W17 durable outbox payload. */
export interface BillingEntitlementEventV1 {
  schemaVersion: 1;
  topic: typeof BILLING_ENTITLEMENT_CHANGED_V1;
  /** Stable event identity; consumers use this as their idempotency key. */
  eventId: string;
  idempotencyKey: string;
  occurredAt: string;
  owner: {
    kind: "account" | "organisation";
    id: string;
  };
  entitlement: {
    id: string;
    status: EntitlementState;
    plan: PublicOfferKey | null;
    billingTerm: BillingTerm | null;
    validFrom: string;
    accessExpiresAt: string | null;
    /** Purchased perpetual-major boundary; null for time-bound subscriptions. */
    currentMajorVersion: number | null;
    offlineEntitlement: "allowed" | "not_allowed";
    maxDevices: number;
  };
  transition: {
    reason: BillingEntitlementTransitionReason;
    previousStatus: EntitlementState | null;
  };
  ordering: {
    /** Monotonic application projection revision, assigned transactionally. */
    projectionVersion: string;
    sourceOccurredAt: string;
    sourceResourceUpdatedAt: string | null;
    sourceEventId: string;
  };
  source: {
    provider: "paddle";
    environment: BillingEnvironment;
  };
  reconciliation: {
    /** Opaque durable cursor for convergence/resume; not a browser token. */
    cursor: string;
    reconciledAt: string | null;
  };
}

export interface BillingEntitlementEventIdentity {
  environment: BillingEnvironment;
  sourceEventId: string;
  ownerKind: "account" | "organisation";
  ownerId: string;
  projectionVersion: string;
}

function safeIdentityPart(value: string): string {
  if (!/^[A-Za-z0-9_.:_-]{1,160}$/.test(value)) {
    throw new TypeError("Invalid entitlement event identity component");
  }
  return value;
}

export function makeBillingEntitlementEventId(
  identity: BillingEntitlementEventIdentity,
): string {
  return [
    "billing-entitlement-v1",
    identity.environment,
    safeIdentityPart(identity.sourceEventId),
    identity.ownerKind,
    safeIdentityPart(identity.ownerId),
    safeIdentityPart(identity.projectionVersion),
  ].join(":");
}

const ENTITLEMENT_STATES: readonly EntitlementState[] = [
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
];

const TRANSITION_REASONS: readonly BillingEntitlementTransitionReason[] = [
  "payment_completed",
  "subscription_changed",
  "subscription_past_due",
  "subscription_canceled",
  "refund",
  "chargeback",
  "reconciliation",
  "manual_review",
];

const EVENT_KEYS = [
  "schemaVersion",
  "topic",
  "eventId",
  "idempotencyKey",
  "occurredAt",
  "owner",
  "entitlement",
  "transition",
  "ordering",
  "source",
  "reconciliation",
] as const;

type UnknownRecord = Record<string, unknown>;

function fail(path: string): never {
  throw new TypeError(`Invalid billing entitlement event at ${path}`);
}

function recordAt(value: unknown, path: string): UnknownRecord {
  if (typeof value !== "object" || value === null || Array.isArray(value))
    fail(path);
  return value as UnknownRecord;
}

function exactKeys(
  record: UnknownRecord,
  expected: readonly string[],
  path: string,
): void {
  const actual = Object.keys(record);
  if (
    actual.length !== expected.length ||
    expected.some((key) => !Object.prototype.hasOwnProperty.call(record, key))
  ) {
    fail(path);
  }
}

function memberOf<T extends string>(
  value: unknown,
  allowed: readonly T[],
  path: string,
): T {
  if (
    typeof value !== "string" ||
    !allowed.some((candidate) => candidate === value)
  )
    fail(path);
  return value as T;
}

function identifier(value: unknown, path: string, maximumLength = 640): string {
  if (
    typeof value !== "string" ||
    value.length < 1 ||
    value.length > maximumLength ||
    !/^[\x21-\x7e]+$/.test(value)
  ) {
    fail(path);
  }
  return value;
}

function projectionVersion(value: unknown, path: string): string {
  const version = identifier(value, path, 40);
  if (!/^[1-9]\d{0,39}$/.test(version)) fail(path);
  return version;
}

function timestamp(value: unknown, path: string): string {
  if (
    typeof value !== "string" ||
    !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:\d{2})$/.test(
      value,
    ) ||
    !Number.isFinite(Date.parse(value))
  ) {
    fail(path);
  }
  return value;
}

function nullableTimestamp(value: unknown, path: string): string | null {
  return value === null ? null : timestamp(value, path);
}

function nullableMemberOf<T extends string>(
  value: unknown,
  allowed: readonly T[],
  path: string,
): T | null {
  return value === null ? null : memberOf(value, allowed, path);
}

function parseJson(value: string): unknown {
  try {
    return JSON.parse(value) as unknown;
  } catch {
    return fail("$");
  }
}

function assertLaunchRights(input: {
  ownerKind: "account" | "organisation";
  plan: PublicOfferKey | null;
  billingTerm: BillingTerm | null;
  accessExpiresAt: string | null;
  currentMajorVersion: number | null;
  offlineEntitlement: "allowed" | "not_allowed";
  maxDevices: number;
}): void {
  switch (input.plan) {
    case null:
      if (
        input.billingTerm !== null ||
        input.accessExpiresAt !== null ||
        input.currentMajorVersion !== null ||
        input.offlineEntitlement !== "not_allowed" ||
        input.maxDevices !== 0
      ) {
        fail("$.entitlement.policy");
      }
      return;
    case "personal":
      if (
        input.ownerKind !== "account" ||
        input.billingTerm !== "one_time" ||
        input.accessExpiresAt !== null ||
        input.currentMajorVersion === null ||
        input.offlineEntitlement !== "not_allowed" ||
        input.maxDevices !== 2
      ) {
        fail("$.entitlement.policy");
      }
      return;
    case "pro":
      if (
        input.ownerKind !== "account" ||
        (input.billingTerm !== "monthly" && input.billingTerm !== "annual") ||
        input.accessExpiresAt === null ||
        input.currentMajorVersion !== null ||
        input.offlineEntitlement !== "not_allowed" ||
        input.maxDevices !== 5
      ) {
        fail("$.entitlement.policy");
      }
      return;
    case "business":
      if (
        input.ownerKind !== "organisation" ||
        input.billingTerm !== "annual" ||
        input.accessExpiresAt === null ||
        input.currentMajorVersion !== null ||
        input.maxDevices !== 10
      ) {
        fail("$.entitlement.policy");
      }
  }
}

/**
 * Parses durable outbox JSON at the W16/W17 boundary. This is the sole runtime
 * schema and launch-rights validator; consumers must not duplicate it.
 */
export function parseBillingEntitlementEventV1(
  input: unknown,
): BillingEntitlementEventV1 {
  const root = recordAt(
    typeof input === "string" ? parseJson(input) : input,
    "$",
  );
  exactKeys(root, EVENT_KEYS, "$");
  if (root.schemaVersion !== 1) fail("$.schemaVersion");
  if (root.topic !== BILLING_ENTITLEMENT_CHANGED_V1) fail("$.topic");
  const eventId = identifier(root.eventId, "$.eventId");
  if (identifier(root.idempotencyKey, "$.idempotencyKey") !== eventId) {
    fail("$.idempotencyKey");
  }
  const occurredAt = timestamp(root.occurredAt, "$.occurredAt");

  const owner = recordAt(root.owner, "$.owner");
  exactKeys(owner, ["kind", "id"], "$.owner");
  const ownerKind = memberOf(
    owner.kind,
    ["account", "organisation"] as const,
    "$.owner.kind",
  );
  const ownerId = identifier(owner.id, "$.owner.id", 160);

  const entitlement = recordAt(root.entitlement, "$.entitlement");
  exactKeys(
    entitlement,
    [
      "id",
      "status",
      "plan",
      "billingTerm",
      "validFrom",
      "accessExpiresAt",
      "currentMajorVersion",
      "offlineEntitlement",
      "maxDevices",
    ],
    "$.entitlement",
  );
  const entitlementId = identifier(entitlement.id, "$.entitlement.id");
  if (entitlementId !== `entitlement:${ownerKind}:${ownerId}`)
    fail("$.entitlement.id");
  memberOf(entitlement.status, ENTITLEMENT_STATES, "$.entitlement.status");
  const plan = nullableMemberOf(
    entitlement.plan,
    PUBLIC_OFFER_KEYS,
    "$.entitlement.plan",
  );
  const billingTerm = nullableMemberOf(
    entitlement.billingTerm,
    BILLING_TERMS,
    "$.entitlement.billingTerm",
  );
  timestamp(entitlement.validFrom, "$.entitlement.validFrom");
  const accessExpiresAt = nullableTimestamp(
    entitlement.accessExpiresAt,
    "$.entitlement.accessExpiresAt",
  );
  if (
    entitlement.currentMajorVersion !== null &&
    (!Number.isSafeInteger(entitlement.currentMajorVersion) ||
      (entitlement.currentMajorVersion as number) < 1)
  ) {
    fail("$.entitlement.currentMajorVersion");
  }
  const offlineEntitlement = memberOf(
    entitlement.offlineEntitlement,
    ["allowed", "not_allowed"] as const,
    "$.entitlement.offlineEntitlement",
  );
  if (
    !Number.isSafeInteger(entitlement.maxDevices) ||
    (entitlement.maxDevices as number) < 0
  ) {
    fail("$.entitlement.maxDevices");
  }
  assertLaunchRights({
    ownerKind,
    plan,
    billingTerm,
    accessExpiresAt,
    currentMajorVersion: entitlement.currentMajorVersion as number | null,
    offlineEntitlement,
    maxDevices: entitlement.maxDevices as number,
  });

  const transition = recordAt(root.transition, "$.transition");
  exactKeys(transition, ["reason", "previousStatus"], "$.transition");
  memberOf(transition.reason, TRANSITION_REASONS, "$.transition.reason");
  nullableMemberOf(
    transition.previousStatus,
    ENTITLEMENT_STATES,
    "$.transition.previousStatus",
  );

  const ordering = recordAt(root.ordering, "$.ordering");
  exactKeys(
    ordering,
    [
      "projectionVersion",
      "sourceOccurredAt",
      "sourceResourceUpdatedAt",
      "sourceEventId",
    ],
    "$.ordering",
  );
  const projectionRevision = projectionVersion(
    ordering.projectionVersion,
    "$.ordering.projectionVersion",
  );
  if (
    timestamp(ordering.sourceOccurredAt, "$.ordering.sourceOccurredAt") !==
    occurredAt
  ) {
    fail("$.ordering.sourceOccurredAt");
  }
  nullableTimestamp(
    ordering.sourceResourceUpdatedAt,
    "$.ordering.sourceResourceUpdatedAt",
  );
  const sourceEventId = identifier(
    ordering.sourceEventId,
    "$.ordering.sourceEventId",
    160,
  );

  const source = recordAt(root.source, "$.source");
  exactKeys(source, ["provider", "environment"], "$.source");
  if (source.provider !== "paddle") fail("$.source.provider");
  const environment = memberOf(
    source.environment,
    ["sandbox", "live"] as const,
    "$.source.environment",
  );
  if (
    eventId !==
    makeBillingEntitlementEventId({
      environment,
      sourceEventId,
      ownerKind,
      ownerId,
      projectionVersion: projectionRevision,
    })
  ) {
    fail("$.eventId");
  }

  const reconciliation = recordAt(root.reconciliation, "$.reconciliation");
  exactKeys(reconciliation, ["cursor", "reconciledAt"], "$.reconciliation");
  identifier(reconciliation.cursor, "$.reconciliation.cursor");
  nullableTimestamp(
    reconciliation.reconciledAt,
    "$.reconciliation.reconciledAt",
  );

  return root as unknown as BillingEntitlementEventV1;
}

export function isBillingEntitlementEventV1(
  input: unknown,
): input is BillingEntitlementEventV1 {
  try {
    parseBillingEntitlementEventV1(input);
    return true;
  } catch {
    return false;
  }
}
