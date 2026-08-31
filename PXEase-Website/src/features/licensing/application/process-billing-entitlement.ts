import { enforceLicensingServerOnly } from "../server/only";
enforceLicensingServerOnly();

import {
  parseBillingEntitlementEventV1,
  type BillingEntitlementEventV1,
} from "@/features/billing/public/billing-entitlement-event";

import type { KeygenLicenceProjection } from "../domain/licensing-types";
import type { IsoDateTime } from "@/contracts/shared";
import { KeygenAmbiguousWriteError, isKeygenRecoverableFailure } from "../server/keygen/errors";
import {
  provisionEntitlement,
  type ProvisionEntitlementDependencies,
  type ProvisionEntitlementResult,
} from "./provision-entitlement";
import { deriveKeygenRetryAt } from "./keygen-retry-schedule";

export type TerminalBillingEntitlementClaim =
  | Readonly<{
      status: "acquired";
      operationId: string;
      current: KeygenLicenceProjection | null;
    }>
  | Readonly<{ status: "duplicate" }>
  | Readonly<{ status: "busy" }>
  | Readonly<{ status: "out_of_order" }>
  | Readonly<{ status: "payload_mismatch" }>;

export interface TerminalBillingEntitlementStore {
  /** Atomically binds event ID to the canonical parsed payload digest. */
  claimTerminal(event: BillingEntitlementEventV1): Promise<TerminalBillingEntitlementClaim>;
  completeTerminal(
    input: Readonly<{
      operationId: string;
      event: BillingEntitlementEventV1;
      licence: KeygenLicenceProjection | null;
      disposition: "revoked" | "manual_review";
    }>,
  ): Promise<void>;
  queueTerminal(
    input: Readonly<{
      operationId: string;
      event: BillingEntitlementEventV1;
      reason: "vendor_unavailable" | "ambiguous_terminal_action";
      retryAt: IsoDateTime;
    }>,
  ): Promise<void>;
}

export interface BillingEntitlementDependencies extends ProvisionEntitlementDependencies {
  readonly billingEnvironment: "sandbox" | "live";
  readonly terminalStore: TerminalBillingEntitlementStore;
}

export type ProcessBillingEntitlementResult =
  | ProvisionEntitlementResult
  | Readonly<{ status: "ignored_pending_payment" }>
  | Readonly<{
      status:
        "terminal_applied" | "terminal_duplicate" | "terminal_queued" | "ignored_out_of_order";
      disposition?: "revoked" | "manual_review";
      reason?: "busy" | "vendor_unavailable" | "ambiguous_terminal_action";
    }>
  | Readonly<{
      status: "manual_review";
      reason: "idempotency_payload_mismatch" | "unsupported_null_plan_state";
    }>;

/** W16 is the sole paid-event parser and launch-rights validator. */
export async function processBillingEntitlementEvent(
  dependencies: Readonly<BillingEntitlementDependencies>,
  input: unknown,
): Promise<ProcessBillingEntitlementResult> {
  const event = parseBillingEntitlementEventV1(input);
  if (event.source.environment !== dependencies.billingEnvironment) {
    throw new TypeError("Billing entitlement environment mismatch");
  }

  if (event.entitlement.status === "pending_payment") {
    return { status: "ignored_pending_payment" };
  }
  if (event.entitlement.plan === null) {
    return processTerminalWithoutPlan(dependencies, event);
  }

  return provisionEntitlement(dependencies, {
    entitlementId: event.entitlement.id,
    sourceEventId: event.eventId,
    sourceOccurredAt: event.ordering.sourceOccurredAt,
    sourceVersion: event.ordering.projectionVersion,
    owner:
      event.owner.kind === "account"
        ? { kind: "user", id: event.owner.id }
        : { kind: "organisation", id: event.owner.id },
    plan: event.entitlement.plan,
    state: event.entitlement.status,
    validFrom: event.entitlement.validFrom,
    validUntil: event.entitlement.accessExpiresAt,
    currentMajorVersion: event.entitlement.currentMajorVersion,
    maxDevices: event.entitlement.maxDevices,
    offlineAccess: event.entitlement.offlineEntitlement === "allowed",
  });
}

async function processTerminalWithoutPlan(
  dependencies: Readonly<BillingEntitlementDependencies>,
  event: BillingEntitlementEventV1,
): Promise<ProcessBillingEntitlementResult> {
  if (event.entitlement.status !== "revoked" && event.entitlement.status !== "manual_review") {
    return { status: "manual_review", reason: "unsupported_null_plan_state" };
  }
  const claim = await dependencies.terminalStore.claimTerminal(event);
  if (claim.status === "duplicate") return { status: "terminal_duplicate" };
  if (claim.status === "busy") {
    return { status: "terminal_queued", reason: "busy" };
  }
  if (claim.status === "out_of_order") {
    return { status: "ignored_out_of_order" };
  }
  if (claim.status === "payload_mismatch") {
    return { status: "manual_review", reason: "idempotency_payload_mismatch" };
  }

  const disposition = event.entitlement.status;
  if (claim.current === null) {
    await dependencies.terminalStore.completeTerminal({
      operationId: claim.operationId,
      event,
      licence: null,
      disposition,
    });
    return { status: "terminal_applied", disposition };
  }

  try {
    const licence =
      disposition === "revoked"
        ? await revokeAndRetainProjection(dependencies, claim.current, claim.operationId)
        : claim.current.suspended
          ? claim.current
          : await dependencies.gateway.suspendLicence(
              claim.current.externalLicenceId,
              `${claim.operationId}:suspend-terminal`,
            );
    await dependencies.terminalStore.completeTerminal({
      operationId: claim.operationId,
      event,
      licence,
      disposition,
    });
    return { status: "terminal_applied", disposition };
  } catch (error) {
    if (error instanceof KeygenAmbiguousWriteError) {
      await dependencies.terminalStore.queueTerminal({
        operationId: claim.operationId,
        event,
        reason: "ambiguous_terminal_action",
        retryAt: deriveKeygenRetryAt(error, dependencies),
      });
      return {
        status: "terminal_queued",
        reason: "ambiguous_terminal_action",
      };
    }
    if (isKeygenRecoverableFailure(error)) {
      await dependencies.terminalStore.queueTerminal({
        operationId: claim.operationId,
        event,
        reason: "vendor_unavailable",
        retryAt: deriveKeygenRetryAt(error, dependencies),
      });
      return { status: "terminal_queued", reason: "vendor_unavailable" };
    }
    throw error;
  }
}

async function revokeAndRetainProjection(
  dependencies: Readonly<BillingEntitlementDependencies>,
  current: KeygenLicenceProjection,
  operationId: string,
): Promise<KeygenLicenceProjection> {
  await dependencies.gateway.revokeLicence(
    current.externalLicenceId,
    `${operationId}:revoke-terminal`,
  );
  return current;
}
