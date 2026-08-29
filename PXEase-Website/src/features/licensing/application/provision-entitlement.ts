// cspell:words ipxease

import { enforceLicensingServerOnly } from "../server/only";
enforceLicensingServerOnly();

import type {
  EntitlementProjection,
  KeygenLicenceProjection,
  LicencePlan,
} from "../domain/licensing-types";
import { KeygenAmbiguousWriteError, isKeygenRecoverableFailure } from "../server/keygen/errors";
import type { IsoDateTime } from "@/contracts/shared";
import {
  deriveKeygenRetryAt,
  type KeygenRetrySchedulingDependencies,
} from "./keygen-retry-schedule";

export type ProvisioningClaim =
  | Readonly<{
      status: "acquired";
      operationId: string;
      current: KeygenLicenceProjection | null;
    }>
  | Readonly<{ status: "duplicate"; current: KeygenLicenceProjection | null }>
  | Readonly<{ status: "busy" }>
  | Readonly<{ status: "out_of_order" }>
  | Readonly<{ status: "payload_mismatch" }>;

export interface LicenceProvisioningStore {
  claim(input: EntitlementProjection): Promise<ProvisioningClaim>;
  complete(input: {
    readonly operationId: string;
    readonly entitlement: EntitlementProjection;
    readonly licence: KeygenLicenceProjection | null;
    readonly disposition:
      "active" | "suspended" | "revoked" | "expired" | "expired_without_licence";
  }): Promise<void>;
  queueRetry(input: {
    readonly operationId: string;
    readonly entitlement: EntitlementProjection;
    readonly reason:
      "vendor_unavailable" | "ambiguous_create" | "ambiguous_terminal_action" | "operation_busy";
    readonly retryAt: IsoDateTime;
  }): Promise<void>;
  markManualReview(input: {
    readonly operationId: string;
    readonly entitlement: EntitlementProjection;
    readonly reason: "duplicate_vendor_licences" | "source_manual_review" | "policy_mismatch";
    readonly externalLicenceIds: readonly string[];
  }): Promise<void>;
}

export interface ProvisioningGateway {
  findLicenceByProvisioningKey(key: string): Promise<readonly KeygenLicenceProjection[]>;
  createLicence(input: {
    readonly plan: EntitlementProjection["plan"];
    readonly provisioningKey: string;
    readonly entitlementId: string;
    readonly owner: EntitlementProjection["owner"];
    readonly sourceVersion: string;
    readonly expiresAt: string | null;
    readonly maxDevices: number;
    readonly idempotencyKey: string;
  }): Promise<KeygenLicenceProjection>;
  updateLicence(input: {
    readonly externalLicenceId: string;
    readonly expiresAt: string | null;
    readonly maxDevices: number;
    readonly idempotencyKey: string;
  }): Promise<KeygenLicenceProjection>;
  suspendLicence(
    externalLicenceId: string,
    idempotencyKey: string,
  ): Promise<KeygenLicenceProjection>;
  reinstateLicence(
    externalLicenceId: string,
    idempotencyKey: string,
  ): Promise<KeygenLicenceProjection>;
  revokeLicence(externalLicenceId: string, idempotencyKey: string): Promise<void>;
}

export type ProvisionEntitlementResult =
  | Readonly<{
      status: "provisioned" | "updated" | "suspended";
      licence: KeygenLicenceProjection;
    }>
  | Readonly<{
      status: "revoked" | "expired_without_licence" | "duplicate";
      licence: KeygenLicenceProjection | null;
    }>
  | Readonly<{
      status: "queued";
      reason: "busy" | "vendor_unavailable" | "ambiguous_create" | "ambiguous_terminal_action";
    }>
  | Readonly<{ status: "ignored_out_of_order" }>
  | Readonly<{ status: "manual_review"; reason: string }>;

export interface ProvisionEntitlementDependencies extends KeygenRetrySchedulingDependencies {
  readonly store: LicenceProvisioningStore;
  readonly gateway: ProvisioningGateway;
  readonly environmentCode: string;
  readonly policyIds: Readonly<Record<LicencePlan, string>>;
}

export async function provisionEntitlement(
  dependencies: Readonly<ProvisionEntitlementDependencies>,
  entitlement: EntitlementProjection,
): Promise<ProvisionEntitlementResult> {
  assertEntitlement(entitlement);
  const claim = await dependencies.store.claim(entitlement);
  if (claim.status === "payload_mismatch") {
    return {
      status: "manual_review",
      reason: "idempotency_payload_mismatch",
    };
  }
  if (claim.status === "duplicate") {
    return { status: "duplicate", licence: claim.current };
  }
  if (claim.status === "busy") {
    return { status: "queued", reason: "busy" };
  }
  if (claim.status === "out_of_order") {
    return { status: "ignored_out_of_order" };
  }

  const policyViolation = validateLaunchEntitlementPolicy(entitlement);
  if (policyViolation !== null) {
    await dependencies.store.markManualReview({
      operationId: claim.operationId,
      entitlement,
      reason: "policy_mismatch",
      externalLicenceIds: claim.current === null ? [] : [claim.current.externalLicenceId],
    });
    return {
      status: "manual_review",
      reason: `policy_mismatch:${policyViolation}`,
    };
  }

  if (entitlement.state === "manual_review") {
    await dependencies.store.markManualReview({
      operationId: claim.operationId,
      entitlement,
      reason: "source_manual_review",
      externalLicenceIds: claim.current === null ? [] : [claim.current.externalLicenceId],
    });
    return { status: "manual_review", reason: "source_manual_review" };
  }

  try {
    if (entitlement.state === "revoked") {
      return await revokeCurrent(dependencies, claim, entitlement);
    }

    if (entitlement.state === "refunded" || entitlement.state === "chargeback_hold") {
      if (claim.current === null) {
        await dependencies.store.complete({
          operationId: claim.operationId,
          entitlement,
          licence: null,
          disposition: "expired_without_licence",
        });
        return { status: "expired_without_licence", licence: null };
      }
      const suspended = claim.current.suspended
        ? claim.current
        : await dependencies.gateway.suspendLicence(
            claim.current.externalLicenceId,
            providerOperationKey(claim.operationId, "suspend"),
          );
      await dependencies.store.complete({
        operationId: claim.operationId,
        entitlement,
        licence: suspended,
        disposition: "suspended",
      });
      return { status: "suspended", licence: suspended };
    }

    if (entitlement.state === "expired" && claim.current === null) {
      await dependencies.store.complete({
        operationId: claim.operationId,
        entitlement,
        licence: null,
        disposition: "expired_without_licence",
      });
      return { status: "expired_without_licence", licence: null };
    }

    return await ensureCurrentLicence(dependencies, claim, entitlement);
  } catch (error) {
    if (error instanceof KeygenAmbiguousWriteError) {
      await dependencies.store.queueRetry({
        operationId: claim.operationId,
        entitlement,
        reason: "ambiguous_terminal_action",
        retryAt: deriveKeygenRetryAt(error, dependencies),
      });
      return { status: "queued", reason: "ambiguous_terminal_action" };
    }

    if (isKeygenRecoverableFailure(error)) {
      await dependencies.store.queueRetry({
        operationId: claim.operationId,
        entitlement,
        reason: "vendor_unavailable",
        retryAt: deriveKeygenRetryAt(error, dependencies),
      });
      return { status: "queued", reason: "vendor_unavailable" };
    }
    throw error;
  }
}

async function ensureCurrentLicence(
  dependencies: Readonly<ProvisionEntitlementDependencies>,
  claim: Extract<ProvisioningClaim, { status: "acquired" }>,
  entitlement: EntitlementProjection,
): Promise<ProvisionEntitlementResult> {
  const provisioningKey = createProvisioningKey(
    dependencies.environmentCode,
    entitlement.entitlementId,
  );
  let licence = claim.current;
  let created = false;

  if (licence === null) {
    const recovered = await dependencies.gateway.findLicenceByProvisioningKey(provisioningKey);
    if (recovered.length > 1) {
      await dependencies.store.markManualReview({
        operationId: claim.operationId,
        entitlement,
        reason: "duplicate_vendor_licences",
        externalLicenceIds: recovered.map((item) => item.externalLicenceId),
      });
      return { status: "manual_review", reason: "duplicate_vendor_licences" };
    }

    if (recovered.length === 1) {
      licence = recovered[0]!;
    } else {
      try {
        licence = await dependencies.gateway.createLicence({
          plan: entitlement.plan,
          provisioningKey,
          entitlementId: entitlement.entitlementId,
          owner: entitlement.owner,
          sourceVersion: entitlement.sourceVersion,
          expiresAt: expiryForEntitlement(entitlement),
          maxDevices: entitlement.maxDevices,
          idempotencyKey: providerOperationKey(claim.operationId, "create"),
        });
        created = true;
      } catch (error) {
        if (!(error instanceof KeygenAmbiguousWriteError)) throw error;
        const afterAmbiguousTimeout =
          await dependencies.gateway.findLicenceByProvisioningKey(provisioningKey);
        if (afterAmbiguousTimeout.length === 1) {
          licence = afterAmbiguousTimeout[0]!;
        } else if (afterAmbiguousTimeout.length > 1) {
          await dependencies.store.markManualReview({
            operationId: claim.operationId,
            entitlement,
            reason: "duplicate_vendor_licences",
            externalLicenceIds: afterAmbiguousTimeout.map((item) => item.externalLicenceId),
          });
          return {
            status: "manual_review",
            reason: "duplicate_vendor_licences",
          };
        } else {
          await dependencies.store.queueRetry({
            operationId: claim.operationId,
            entitlement,
            reason: "ambiguous_create",
            retryAt: deriveKeygenRetryAt(error, dependencies),
          });
          return { status: "queued", reason: "ambiguous_create" };
        }
      }
    }
  }

  if (licence.externalPolicyId !== dependencies.policyIds[entitlement.plan]) {
    await dependencies.store.markManualReview({
      operationId: claim.operationId,
      entitlement,
      reason: "policy_mismatch",
      externalLicenceIds: [licence.externalLicenceId],
    });
    return {
      status: "manual_review",
      reason: "policy_mismatch:vendor_policy",
    };
  }

  if (
    licence.maxDevices !== entitlement.maxDevices ||
    licence.expiresAt !== expiryForEntitlement(entitlement)
  ) {
    const previousSuffix = licence.keySuffix;
    const updated = await dependencies.gateway.updateLicence({
      externalLicenceId: licence.externalLicenceId,
      expiresAt: expiryForEntitlement(entitlement),
      maxDevices: entitlement.maxDevices,
      idempotencyKey: providerOperationKey(claim.operationId, "update"),
    });
    licence = { ...updated, keySuffix: previousSuffix };
  }

  if (licence.suspended && permitsExistingAccess(entitlement.state)) {
    const previousSuffix = licence.keySuffix;
    const reinstated = await dependencies.gateway.reinstateLicence(
      licence.externalLicenceId,
      providerOperationKey(claim.operationId, "reinstate"),
    );
    licence = { ...reinstated, keySuffix: previousSuffix };
  }

  await dependencies.store.complete({
    operationId: claim.operationId,
    entitlement,
    licence,
    disposition: entitlement.state === "expired" ? "expired" : "active",
  });
  return { status: created ? "provisioned" : "updated", licence };
}

async function revokeCurrent(
  dependencies: Readonly<{
    store: LicenceProvisioningStore;
    gateway: ProvisioningGateway;
  }>,
  claim: Extract<ProvisioningClaim, { status: "acquired" }>,
  entitlement: EntitlementProjection,
): Promise<ProvisionEntitlementResult> {
  if (claim.current !== null) {
    await dependencies.gateway.revokeLicence(
      claim.current.externalLicenceId,
      providerOperationKey(claim.operationId, "revoke"),
    );
  }
  await dependencies.store.complete({
    operationId: claim.operationId,
    entitlement,
    licence: claim.current,
    disposition: "revoked",
  });
  return { status: "revoked", licence: claim.current };
}

export function createProvisioningKey(environmentCode: string, entitlementId: string): string {
  if (!/^[a-z0-9][a-z0-9_-]{0,63}$/u.test(environmentCode)) {
    throw new TypeError("Invalid licensing environment code");
  }
  if (!/^[A-Za-z0-9._:-]{1,160}$/u.test(entitlementId)) {
    throw new TypeError("Invalid entitlement ID");
  }
  return `ipxease:${environmentCode}:entitlement:${entitlementId}`;
}

function expiryForEntitlement(entitlement: EntitlementProjection): string | null {
  return entitlement.plan === "personal" || entitlement.plan === "trial"
    ? null
    : entitlement.validUntil;
}

function providerOperationKey(operationId: string, action: string): string {
  return `${operationId}:${action}`;
}

function permitsExistingAccess(state: EntitlementProjection["state"]): boolean {
  return (
    state === "paid_provisioning" ||
    state === "active" ||
    state === "past_due_grace" ||
    state === "cancel_scheduled"
  );
}

function assertEntitlement(entitlement: EntitlementProjection): void {
  if (
    !Number.isFinite(Date.parse(entitlement.sourceOccurredAt)) ||
    !Number.isFinite(Date.parse(entitlement.validFrom))
  ) {
    throw new TypeError("Entitlement contains an invalid timestamp");
  }
  if (entitlement.validUntil !== null && !Number.isFinite(Date.parse(entitlement.validUntil))) {
    throw new TypeError("Entitlement contains an invalid expiry");
  }
  if (
    !Number.isInteger(entitlement.maxDevices) ||
    entitlement.maxDevices < 1 ||
    entitlement.maxDevices > 10_000
  ) {
    throw new TypeError("Entitlement contains an invalid device limit");
  }
}

export type LaunchEntitlementPolicyViolation =
  "device_limit" | "owner_kind" | "offline_access" | "expiry" | "major_version";

/** Fail-closed launch policy; vendor or commerce inputs cannot enlarge rights. */
export function validateLaunchEntitlementPolicy(
  entitlement: EntitlementProjection,
): LaunchEntitlementPolicyViolation | null {
  const expectedDevices: Readonly<Record<EntitlementProjection["plan"], number>> = {
    trial: 1,
    personal: 2,
    pro: 5,
    business: 10,
  };
  if (entitlement.maxDevices !== expectedDevices[entitlement.plan]) return "device_limit";

  const expectedOwnerKind = entitlement.plan === "business" ? "organisation" : "user";
  if (entitlement.owner.kind !== expectedOwnerKind) return "owner_kind";

  if (entitlement.plan !== "business" && entitlement.offlineAccess) return "offline_access";

  const validFrom = Date.parse(entitlement.validFrom);
  const validUntil = entitlement.validUntil === null ? null : Date.parse(entitlement.validUntil);
  if (
    !Number.isFinite(validFrom) ||
    (validUntil !== null && (!Number.isFinite(validUntil) || validUntil <= validFrom))
  ) {
    return "expiry";
  }

  if (entitlement.plan === "personal") {
    if (entitlement.validUntil !== null) return "expiry";
    if (
      entitlement.currentMajorVersion === null ||
      !Number.isInteger(entitlement.currentMajorVersion) ||
      entitlement.currentMajorVersion < 1
    ) {
      return "major_version";
    }
  } else {
    if (entitlement.currentMajorVersion !== null) return "major_version";
    if (
      (entitlement.plan === "pro" || entitlement.plan === "business") &&
      entitlement.validUntil === null
    ) {
      return "expiry";
    }
  }

  return null;
}
