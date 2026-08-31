// cspell:words dtos ipxease

import { enforceLicensingServerOnly } from "../server/only";
enforceLicensingServerOnly();

import { createHash } from "node:crypto";

import { getSensitiveResponsePolicy } from "@/lib/security/cache-policy";
import type { AtomicRateLimitStore } from "@/lib/security/rate-limit";
import { successActionResult } from "@/lib/security/safe-problem";
import type { SecurityAuditSink } from "@/lib/security/audit";

import type {
  EntitlementProjection,
  KeygenLicenceProjection,
  LicenceOwnerReference,
  LicencePlan,
} from "../domain/licensing-types";
import type {
  DeactivateLicenceDeviceResult,
  LicenceDeviceListResult,
  LicensingActionFailure,
  MaskedLicenceSummaryResult,
  OrganisationLicensingLinksResult,
  PrincipalLicenceCapabilities,
  PrincipalDownloadEntitlement,
  PrincipalDownloadEntitlementResult,
  RevokeLicenceResult,
  RotateLicenceKeyResult,
} from "../public/licensing-dtos";
import {
  KeygenAmbiguousWriteError,
  KeygenRequestError,
  isKeygenRecoverableFailure,
} from "../server/keygen/errors";
import {
  authorizeLicensingObject,
  authorizeLicensingPermission,
  beginActionBoundary,
  beginReadBoundary,
  createLicensingOperationAuditIntent,
  emitOperationAudit,
  isLicensingObjectAuthorized,
  requireLicensingStepUp,
  securityFailure,
  type LicensingOperationContext,
  type LicensingSecurityDependencies,
} from "./licensing-security";
import {
  deriveKeygenRetryAt,
  type KeygenRetrySchedulingDependencies,
} from "./keygen-retry-schedule";
import type {
  DeviceDeactivationStore,
  DownloadEntitlementProjection,
  LicenceRevocationStore,
  LicenceRotationStore,
  LicensingNotificationIntent,
  LicensingRequestSecurityProvider,
  PrincipalDownloadEntitlementStore,
  PrincipalKeygenGateway,
  PrincipalLicenceRecord,
  PrincipalLicensingReadStore,
} from "./principal-licensing-ports";

const REVEAL_WINDOW_MS = 60_000;

/** Private route-only result; raw key material is not a public callable seam. */
export type RevealLicenceKeyResult =
  | Readonly<{
      state: "revealed";
      requestId: string;
      licenceId: string;
      key: string;
      revealedAt: string;
      displayUntil: string;
      responsePolicy: ReturnType<typeof getSensitiveResponsePolicy>;
    }>
  | LicensingActionFailure;

export interface PrincipalLicensingApplication {
  getMaskedLicenceSummary(): Promise<MaskedLicenceSummaryResult>;
  listLicenceDevices(): Promise<LicenceDeviceListResult>;
  getOrganisationLicensingLinks(): Promise<OrganisationLicensingLinksResult>;
  revealLicenceKey(): Promise<RevealLicenceKeyResult>;
  rotateLicenceKey(input: Readonly<{ requestKey: string }>): Promise<RotateLicenceKeyResult>;
  revokeLicence(input: Readonly<{ requestKey: string }>): Promise<RevokeLicenceResult>;
  deactivateLicenceDevice(
    input: Readonly<{
      deviceId: string;
      requestKey: string;
    }>,
  ): Promise<DeactivateLicenceDeviceResult>;
  getDownloadEntitlement(): Promise<PrincipalDownloadEntitlementResult>;
}

export interface PrincipalLicensingDependencies
  extends LicensingSecurityDependencies, KeygenRetrySchedulingDependencies {
  readonly security: LicensingRequestSecurityProvider;
  readonly rateLimits: AtomicRateLimitStore;
  readonly audit: SecurityAuditSink;
  readonly readStore: PrincipalLicensingReadStore;
  readonly downloadStore: PrincipalDownloadEntitlementStore;
  readonly rotationStore: LicenceRotationStore;
  readonly revocationStore: LicenceRevocationStore;
  readonly deactivationStore: DeviceDeactivationStore;
  readonly gateway: PrincipalKeygenGateway;
  readonly environmentCode: string;
  readonly policyIds: Readonly<Record<LicencePlan, string>>;
}

export function createPrincipalLicensingApplication(
  dependencies: PrincipalLicensingDependencies,
): PrincipalLicensingApplication {
  return Object.freeze({
    getMaskedLicenceSummary: () => getMaskedLicenceSummary(dependencies),
    listLicenceDevices: () => listLicenceDevices(dependencies),
    getOrganisationLicensingLinks: () => getOrganisationLicensingLinks(dependencies),
    revealLicenceKey: () => revealLicenceKey(dependencies),
    rotateLicenceKey: (input: Readonly<{ requestKey: string }>) =>
      rotateLicenceKey(dependencies, input),
    revokeLicence: (input: Readonly<{ requestKey: string }>) => revokeLicence(dependencies, input),
    deactivateLicenceDevice: (input: Readonly<{ deviceId: string; requestKey: string }>) =>
      deactivateLicenceDevice(dependencies, input),
    getDownloadEntitlement: () => getDownloadEntitlement(dependencies),
  });
}

async function getMaskedLicenceSummary(
  dependencies: PrincipalLicensingDependencies,
): Promise<MaskedLicenceSummaryResult> {
  const boundary = await beginReadBoundary(dependencies, "account");
  if (!boundary.allowed) return boundary.result;
  const permissionDenied = authorizeLicensingPermission(boundary.context, "licence:read");
  if (permissionDenied !== null) return permissionDenied;
  const record = await dependencies.readStore.readCurrentLicenceForPrincipal(
    boundary.context.principal,
  );
  if (record === null) {
    return successActionResult(
      {
        summary: null,
        capabilities: NO_LICENCE_CAPABILITIES,
        responsePolicy: getSensitiveResponsePolicy("account"),
      },
      boundary.context.requestId,
    );
  }
  const denied = await authorizeLicensingObject(dependencies, boundary.context, {
    permission: "licence:read",
    object: record.authorization,
    targetType: "licence",
    targetId: record.licenceId,
  });
  if (denied !== null) return denied;

  return successActionResult(
    {
      summary: record.summary,
      capabilities: projectLicenceCapabilities(boundary.context, record),
      responsePolicy: getSensitiveResponsePolicy("account"),
    },
    boundary.context.requestId,
  );
}

async function listLicenceDevices(
  dependencies: PrincipalLicensingDependencies,
): Promise<LicenceDeviceListResult> {
  const boundary = await beginReadBoundary(dependencies, "account");
  if (!boundary.allowed) return boundary.result;
  const permissionDenied = authorizeLicensingPermission(boundary.context, "device:read");
  if (permissionDenied !== null) return permissionDenied;
  const record = await dependencies.readStore.listDevicesForPrincipal(boundary.context.principal);
  if (record === null) {
    return successActionResult(
      {
        licence: "absent",
        devices: [] as const,
        responsePolicy: getSensitiveResponsePolicy("account"),
      },
      boundary.context.requestId,
    );
  }
  const denied = await authorizeLicensingObject(dependencies, boundary.context, {
    permission: "device:read",
    object: record.authorization,
  });
  if (denied !== null) return denied;

  return successActionResult(
    {
      licence: "present",
      devices: Object.freeze([...record.devices]),
      responsePolicy: getSensitiveResponsePolicy("account"),
    },
    boundary.context.requestId,
  );
}

async function getOrganisationLicensingLinks(
  dependencies: PrincipalLicensingDependencies,
): Promise<OrganisationLicensingLinksResult> {
  const boundary = await beginReadBoundary(dependencies, "account");
  if (!boundary.allowed) return boundary.result;
  const organisationId = boundary.context.principal.organisationId;
  if (organisationId === undefined) {
    return unavailable(boundary.context.requestId);
  }

  const licence = await dependencies.readStore.readCurrentLicenceForPrincipal(
    boundary.context.principal,
  );
  const licenceDenied =
    licence === null
      ? unavailable(boundary.context.requestId)
      : await authorizeLicensingObject(dependencies, boundary.context, {
          permission: "licence:read",
          object: licence.authorization,
        });

  const devices = await dependencies.readStore.listDevicesForPrincipal(boundary.context.principal);
  const devicesDenied =
    devices === null
      ? unavailable(boundary.context.requestId)
      : await authorizeLicensingObject(dependencies, boundary.context, {
          permission: "device:read",
          object: devices.authorization,
        });

  return successActionResult(
    {
      organisationId,
      links: {
        ...(licence !== null && licenceDenied === null
          ? { licence: "/account/licence" as const }
          : {}),
        ...(devices !== null && devicesDenied === null
          ? { devices: "/account/devices" as const }
          : {}),
      },
      responsePolicy: getSensitiveResponsePolicy("account"),
    },
    boundary.context.requestId,
  );
}

async function revealLicenceKey(
  dependencies: PrincipalLicensingDependencies,
): Promise<RevealLicenceKeyResult> {
  const boundary = await beginActionBoundary(dependencies, {
    responseKind: "licence_secret",
    rateLimitOperation: "licence.reveal",
    auditEvent: "licence.reveal",
  });
  if (!boundary.allowed) return boundary.result;
  const record = await loadActionLicence(dependencies, boundary.context, "licence.reveal");
  if (isFailure(record)) return record;
  if (!canRevealForState(record.summary)) {
    return conflict(boundary.context.requestId);
  }
  const stepUp = await requireLicensingStepUp(dependencies, boundary.context, {
    operation: "licence.reveal",
    auditEvent: "licence.reveal",
    targetType: "licence",
    targetId: record.licenceId,
  });
  if (stepUp.denied) return stepUp.result;

  try {
    const sensitiveKey = await dependencies.gateway.retrieveSensitiveLicenceKey(
      record.externalLicenceId,
    );
    const revealedAt = validNow(dependencies.now);
    await emitOperationAudit(dependencies, boundary.context, {
      event: "licence.reveal",
      outcome: "succeeded",
      reason: "allowed",
      targetType: "licence",
      targetId: record.licenceId,
      mfaSatisfied: stepUp.mfaSatisfied,
      freshAuthAgeSeconds: stepUp.freshAgeSeconds,
    });

    return sensitiveKey.expose((key) => ({
      state: "revealed" as const,
      requestId: boundary.context.requestId,
      licenceId: record.licenceId,
      key,
      revealedAt: revealedAt.toISOString(),
      displayUntil: new Date(revealedAt.getTime() + REVEAL_WINDOW_MS).toISOString(),
      responsePolicy: getSensitiveResponsePolicy("licence_secret"),
    }));
  } catch (error) {
    return handleVendorFailure(
      dependencies,
      boundary.context,
      "licence.reveal",
      record.licenceId,
      error,
    );
  }
}

async function rotateLicenceKey(
  dependencies: PrincipalLicensingDependencies,
  input: Readonly<{ requestKey: string }>,
): Promise<RotateLicenceKeyResult> {
  const boundary = await beginActionBoundary(dependencies, {
    responseKind: "security_action",
    rateLimitOperation: "licence.rotate",
    auditEvent: "licence.rotate",
  });
  if (!boundary.allowed) return boundary.result;
  if (!isRequestKey(input.requestKey)) return invalidRequest(boundary.context.requestId);
  const record = await loadActionLicence(dependencies, boundary.context, "licence.rotate");
  if (isFailure(record)) return record;
  if (!canRotateForState(record.summary)) {
    return conflict(boundary.context.requestId);
  }
  const stepUp = await requireLicensingStepUp(dependencies, boundary.context, {
    operation: "licence.rotate_or_revoke",
    auditEvent: "licence.rotate",
    targetType: "licence",
    targetId: record.licenceId,
  });
  if (stepUp.denied) return stepUp.result;

  const claim = await dependencies.rotationStore.claim({
    principal: boundary.context.principal,
    licenceId: record.licenceId,
    requestKey: input.requestKey,
  });
  if (claim.status === "payload_mismatch") {
    await auditMutationConflict(
      dependencies,
      boundary.context,
      "licence.rotate",
      record.licenceId,
      "licence",
    );
    return conflict(boundary.context.requestId);
  }
  if (claim.status === "duplicate") {
    await auditMutationSuccess(
      dependencies,
      boundary.context,
      "licence.rotate",
      record.licenceId,
      "licence",
      stepUp,
    );
    return successActionResult(
      {
        outcome: "duplicate",
        summary: claim.summary,
        responsePolicy: getSensitiveResponsePolicy("security_action"),
      },
      boundary.context.requestId,
    );
  }
  if (claim.status === "busy") return conflict(boundary.context.requestId);

  const provisioningKey = createRotationProvisioningKey(
    dependencies.environmentCode,
    claim.operationId,
  );
  let successor: KeygenLicenceProjection | null = null;
  try {
    const recovered = await dependencies.gateway.findLicenceByProvisioningKey(provisioningKey);
    if (recovered.length > 1) {
      await markRotationManualReview(
        dependencies,
        boundary.context,
        claim.operationId,
        [claim.current.externalLicenceId, ...recovered.map((licence) => licence.externalLicenceId)],
        record.licenceId,
        "duplicate_successors",
      );
      return conflict(boundary.context.requestId);
    }
    successor = recovered[0] ?? null;

    if (successor === null) {
      try {
        successor = await dependencies.gateway.createLicence(
          rotationCreateInput(claim.entitlement, provisioningKey, claim.operationId),
        );
      } catch (error) {
        if (!(error instanceof KeygenAmbiguousWriteError)) throw error;
        const afterAmbiguousCreate =
          await dependencies.gateway.findLicenceByProvisioningKey(provisioningKey);
        if (afterAmbiguousCreate.length > 1) {
          await markRotationManualReview(
            dependencies,
            boundary.context,
            claim.operationId,
            [
              claim.current.externalLicenceId,
              ...afterAmbiguousCreate.map((licence) => licence.externalLicenceId),
            ],
            record.licenceId,
            "duplicate_successors",
          );
          return conflict(boundary.context.requestId);
        }
        if (afterAmbiguousCreate.length === 0) {
          await dependencies.rotationStore.queue({
            operationId: claim.operationId,
            reason: "ambiguous_create",
            retryAt: deriveKeygenRetryAt(error, dependencies),
          });
          await emitDependencyFailure(
            dependencies,
            boundary.context,
            "licence.rotate",
            record.licenceId,
          );
          return temporarilyUnavailable(boundary.context.requestId);
        }
        successor = afterAmbiguousCreate[0]!;
      }
    }

    const expectedSuccessor = rotationCreateInput(
      claim.entitlement,
      provisioningKey,
      claim.operationId,
    );
    if (
      successor.externalPolicyId !== dependencies.policyIds[claim.entitlement.plan] ||
      successor.maxDevices !== expectedSuccessor.maxDevices ||
      successor.expiresAt !== expectedSuccessor.expiresAt ||
      successor.suspended
    ) {
      await markRotationManualReview(
        dependencies,
        boundary.context,
        claim.operationId,
        [claim.current.externalLicenceId, successor.externalLicenceId],
        record.licenceId,
        "successor_policy_mismatch",
      );
      return conflict(boundary.context.requestId);
    }

    await dependencies.rotationStore.recordSuccessor({
      operationId: claim.operationId,
      successor,
    });

    try {
      await dependencies.gateway.revokeLicence(
        claim.current.externalLicenceId,
        `${claim.operationId}:revoke-predecessor`,
      );
    } catch (error) {
      if (!(error instanceof KeygenAmbiguousWriteError) && !isRetryableVendorFailure(error))
        throw error;
      await dependencies.rotationStore.queue({
        operationId: claim.operationId,
        reason: "predecessor_revoke_pending",
        retryAt: deriveKeygenRetryAt(error, dependencies),
      });
      await emitDependencyFailure(
        dependencies,
        boundary.context,
        "licence.rotate",
        record.licenceId,
      );
      return temporarilyUnavailable(
        boundary.context.requestId,
        error instanceof KeygenRequestError ? vendorRetryAfter(error) : undefined,
      );
    }

    const occurredAt = validNow(dependencies.now).toISOString();
    const audit = createLicensingOperationAuditIntent(dependencies, boundary.context, {
      event: "licence.rotate",
      outcome: "succeeded",
      reason: "allowed",
      targetType: "licence",
      targetId: record.licenceId,
      mfaSatisfied: stepUp.mfaSatisfied,
      freshAuthAgeSeconds: stepUp.freshAgeSeconds,
    });
    const summary = await dependencies.rotationStore.complete({
      operationId: claim.operationId,
      predecessorExternalLicenceId: claim.current.externalLicenceId,
      successor,
      notification: createNotificationIntent(
        boundary.context,
        claim.operationId,
        "licence_rotated",
        record.licenceId,
        occurredAt,
      ),
      audit,
    });
    return successActionResult(
      {
        outcome: "rotated",
        summary,
        responsePolicy: getSensitiveResponsePolicy("security_action"),
      },
      boundary.context.requestId,
    );
  } catch (error) {
    if (successor === null && isRetryableVendorFailure(error)) {
      await dependencies.rotationStore.queue({
        operationId: claim.operationId,
        reason: "vendor_unavailable",
        retryAt: deriveKeygenRetryAt(error, dependencies),
      });
      await emitDependencyFailure(
        dependencies,
        boundary.context,
        "licence.rotate",
        record.licenceId,
      );
      return temporarilyUnavailable(boundary.context.requestId, vendorRetryAfter(error));
    }
    throw error;
  }
}

async function revokeLicence(
  dependencies: PrincipalLicensingDependencies,
  input: Readonly<{ requestKey: string }>,
): Promise<RevokeLicenceResult> {
  const boundary = await beginActionBoundary(dependencies, {
    responseKind: "security_action",
    rateLimitOperation: "licence.rotate",
    auditEvent: "licence.revoke",
  });
  if (!boundary.allowed) return boundary.result;
  if (!isRequestKey(input.requestKey)) return invalidRequest(boundary.context.requestId);
  const record = await loadActionLicence(dependencies, boundary.context, "licence.revoke");
  if (isFailure(record)) return record;
  const stepUp = await requireLicensingStepUp(dependencies, boundary.context, {
    operation: "licence.rotate_or_revoke",
    auditEvent: "licence.revoke",
    targetType: "licence",
    targetId: record.licenceId,
  });
  if (stepUp.denied) return stepUp.result;

  const claim = await dependencies.revocationStore.claim({
    principal: boundary.context.principal,
    licenceId: record.licenceId,
    requestKey: input.requestKey,
  });
  if (claim.status === "payload_mismatch") {
    await auditMutationConflict(
      dependencies,
      boundary.context,
      "licence.revoke",
      record.licenceId,
      "licence",
    );
    return conflict(boundary.context.requestId);
  }
  if (claim.status === "duplicate") {
    await auditMutationSuccess(
      dependencies,
      boundary.context,
      "licence.revoke",
      record.licenceId,
      "licence",
      stepUp,
    );
    return successActionResult(
      {
        outcome: claim.disposition,
        responsePolicy: getSensitiveResponsePolicy("security_action"),
      },
      boundary.context.requestId,
    );
  }
  if (claim.status === "busy") return conflict(boundary.context.requestId);

  try {
    await dependencies.gateway.revokeLicence(
      claim.current.externalLicenceId,
      `${claim.operationId}:revoke`,
    );
    const disposition = claim.current.summary.state === "revoked" ? "already_revoked" : "revoked";
    const occurredAt = validNow(dependencies.now).toISOString();
    const audit = createLicensingOperationAuditIntent(dependencies, boundary.context, {
      event: "licence.revoke",
      outcome: "succeeded",
      reason: "allowed",
      targetType: "licence",
      targetId: record.licenceId,
      mfaSatisfied: stepUp.mfaSatisfied,
      freshAuthAgeSeconds: stepUp.freshAgeSeconds,
    });
    await dependencies.revocationStore.complete({
      operationId: claim.operationId,
      disposition,
      notification: createNotificationIntent(
        boundary.context,
        claim.operationId,
        "licence_revoked",
        record.licenceId,
        occurredAt,
      ),
      audit,
    });
    return successActionResult(
      {
        outcome: disposition,
        responsePolicy: getSensitiveResponsePolicy("security_action"),
      },
      boundary.context.requestId,
    );
  } catch (error) {
    if (error instanceof KeygenAmbiguousWriteError) {
      await dependencies.revocationStore.queue({
        operationId: claim.operationId,
        reason: "ambiguous_revoke",
        retryAt: deriveKeygenRetryAt(error, dependencies),
      });
      await emitDependencyFailure(
        dependencies,
        boundary.context,
        "licence.revoke",
        record.licenceId,
      );
      return temporarilyUnavailable(boundary.context.requestId);
    }
    if (isRetryableVendorFailure(error)) {
      await dependencies.revocationStore.queue({
        operationId: claim.operationId,
        reason: error.kind === "timeout" ? "ambiguous_revoke" : "vendor_unavailable",
        retryAt: deriveKeygenRetryAt(error, dependencies),
      });
      await emitDependencyFailure(
        dependencies,
        boundary.context,
        "licence.revoke",
        record.licenceId,
      );
      return temporarilyUnavailable(boundary.context.requestId, vendorRetryAfter(error));
    }
    throw error;
  }
}

async function deactivateLicenceDevice(
  dependencies: PrincipalLicensingDependencies,
  input: Readonly<{ deviceId: string; requestKey: string }>,
): Promise<DeactivateLicenceDeviceResult> {
  const boundary = await beginActionBoundary(dependencies, {
    responseKind: "security_action",
    rateLimitOperation: "device.deactivate",
    auditEvent: "device.deactivate",
  });
  if (!boundary.allowed) return boundary.result;
  if (!isLocalReference(input.deviceId) || !isRequestKey(input.requestKey)) {
    return invalidRequest(boundary.context.requestId);
  }
  const device = await dependencies.readStore.readDeviceForPrincipal(
    boundary.context.principal,
    input.deviceId,
  );
  if (device === null) return unavailable(boundary.context.requestId);
  const denied = await authorizeLicensingObject(dependencies, boundary.context, {
    permission: "device:deactivate",
    object: device.authorization,
    auditEvent: "device.deactivate",
    targetType: "device",
    targetId: device.device.deviceId,
  });
  if (denied !== null) return denied;
  const stepUp = await requireLicensingStepUp(dependencies, boundary.context, {
    operation: "device.deactivate",
    auditEvent: "device.deactivate",
    targetType: "device",
    targetId: device.device.deviceId,
  });
  if (stepUp.denied) return stepUp.result;

  const claim = await dependencies.deactivationStore.claim({
    principal: boundary.context.principal,
    deviceId: input.deviceId,
    requestKey: input.requestKey,
  });
  if (claim.status === "payload_mismatch") {
    await auditMutationConflict(
      dependencies,
      boundary.context,
      "device.deactivate",
      device.device.deviceId,
      "device",
    );
    return conflict(boundary.context.requestId);
  }
  if (claim.status === "duplicate") {
    await auditMutationSuccess(
      dependencies,
      boundary.context,
      "device.deactivate",
      device.device.deviceId,
      "device",
      stepUp,
    );
    return successActionResult(
      {
        outcome: claim.disposition,
        deviceId: input.deviceId,
        responsePolicy: getSensitiveResponsePolicy("security_action"),
      },
      boundary.context.requestId,
    );
  }
  if (claim.status === "busy") return conflict(boundary.context.requestId);

  try {
    await dependencies.gateway.deactivateMachine(
      claim.device.externalMachineId,
      `${claim.operationId}:deactivate`,
    );
    const disposition =
      claim.device.device.status === "deactivated" ? "already_deactivated" : "deactivated";
    const occurredAt = validNow(dependencies.now).toISOString();
    const audit = createLicensingOperationAuditIntent(dependencies, boundary.context, {
      event: "device.deactivate",
      outcome: "succeeded",
      reason: "allowed",
      targetType: "device",
      targetId: claim.device.device.deviceId,
      mfaSatisfied: stepUp.mfaSatisfied,
      freshAuthAgeSeconds: stepUp.freshAgeSeconds,
    });
    await dependencies.deactivationStore.complete({
      operationId: claim.operationId,
      disposition,
      notification: createNotificationIntent(
        boundary.context,
        claim.operationId,
        "device_deactivated",
        claim.device.licenceId,
        occurredAt,
      ),
      audit,
    });
    return successActionResult(
      {
        outcome: disposition,
        deviceId: input.deviceId,
        responsePolicy: getSensitiveResponsePolicy("security_action"),
      },
      boundary.context.requestId,
    );
  } catch (error) {
    if (error instanceof KeygenAmbiguousWriteError) {
      await dependencies.deactivationStore.queue({
        operationId: claim.operationId,
        reason: "ambiguous_deactivation",
        retryAt: deriveKeygenRetryAt(error, dependencies),
      });
      await emitDependencyFailure(
        dependencies,
        boundary.context,
        "device.deactivate",
        claim.device.device.deviceId,
        "device",
      );
      return temporarilyUnavailable(boundary.context.requestId);
    }
    if (isRetryableVendorFailure(error)) {
      await dependencies.deactivationStore.queue({
        operationId: claim.operationId,
        reason: error.kind === "timeout" ? "ambiguous_deactivation" : "vendor_unavailable",
        retryAt: deriveKeygenRetryAt(error, dependencies),
      });
      await emitDependencyFailure(
        dependencies,
        boundary.context,
        "device.deactivate",
        claim.device.device.deviceId,
        "device",
      );
      return temporarilyUnavailable(boundary.context.requestId, vendorRetryAfter(error));
    }
    throw error;
  }
}

async function getDownloadEntitlement(
  dependencies: PrincipalLicensingDependencies,
): Promise<PrincipalDownloadEntitlementResult> {
  const boundary = await beginReadBoundary(dependencies, "authorised_download");
  if (!boundary.allowed) return boundary.result;
  const projection = await dependencies.downloadStore.readForPrincipal(boundary.context.principal);
  if (projection === null) return unavailable(boundary.context.requestId);
  const entitlement = projectDownloadEntitlement(projection, validNow(dependencies.now));
  const denied = await authorizeLicensingObject(dependencies, boundary.context, {
    permission: entitlement.canDownload ? "downloads:read" : "licence:read",
    object: entitlement.canDownload
      ? { ...projection.authorization, entitlementAllowsDownload: true }
      : projection.authorization,
    targetType: "licence",
    targetId: projection.licenceId,
  });
  if (denied !== null) return denied;

  return successActionResult(
    {
      entitlement,
      responsePolicy: getSensitiveResponsePolicy("authorised_download"),
    },
    boundary.context.requestId,
  );
}

async function loadActionLicence(
  dependencies: PrincipalLicensingDependencies,
  context: LicensingOperationContext,
  auditEvent: "licence.reveal" | "licence.rotate" | "licence.revoke",
): Promise<PrincipalLicenceRecord | LicensingActionFailure> {
  const record = await dependencies.readStore.readCurrentLicenceForPrincipal(context.principal);
  if (record === null) return unavailable(context.requestId);
  const permission =
    auditEvent === "licence.rotate" || auditEvent === "licence.revoke"
      ? "licence:rotate"
      : "licence:reveal";
  const denied = await authorizeLicensingObject(dependencies, context, {
    permission,
    object: record.authorization,
    auditEvent,
    targetType: "licence",
    targetId: record.licenceId,
  });
  return denied ?? record;
}

function rotationCreateInput(
  entitlement: EntitlementProjection,
  provisioningKey: string,
  operationId: string,
) {
  if (entitlement.plan === "trial" && entitlement.validUntil === null) {
    throw new TypeError("Trial rotation requires the existing activation expiry");
  }
  return {
    plan: entitlement.plan,
    provisioningKey,
    entitlementId: entitlement.entitlementId,
    owner: entitlement.owner,
    sourceVersion: `rotation-v1:${stableOperationDigest(entitlement.sourceVersion, operationId)}`,
    expiresAt: entitlement.plan === "personal" ? null : entitlement.validUntil,
    maxDevices: entitlement.maxDevices,
    idempotencyKey: `${operationId}:create-successor`,
  } as const;
}

export function createRotationProvisioningKey(
  environmentCode: string,
  operationId: string,
): string {
  if (!/^[a-z0-9][a-z0-9_-]{0,63}$/u.test(environmentCode)) {
    throw new TypeError("Invalid licensing environment code");
  }
  if (!isLocalReference(operationId)) throw new TypeError("Invalid rotation operation ID");
  return `ipxease:${environmentCode}:rotation:${stableOperationDigest(operationId)}`;
}

function stableOperationDigest(...values: readonly string[]): string {
  const digest = createHash("sha256");
  for (const value of values) {
    digest.update(value, "utf8");
    digest.update("\0", "utf8");
  }
  return digest.digest("base64url");
}

function projectDownloadEntitlement(
  projection: DownloadEntitlementProjection,
  now: Date,
): PrincipalDownloadEntitlement {
  assertDownloadProjection(projection);
  const staleAfter = Date.parse(projection.freshness.staleAfter);
  const freshnessBlocked = projection.freshness.status !== "fresh" || now.getTime() > staleAfter;
  const state = projection.entitlement.state;
  let decision: PrincipalDownloadEntitlement["decision"];
  let reason: PrincipalDownloadEntitlement["reason"];
  let canDownload: boolean;

  if (freshnessBlocked) {
    decision = "degraded";
    reason = "stale_projection";
    canDownload = false;
  } else if (state === "active" || state === "cancel_scheduled") {
    decision = "eligible";
    reason = "active";
    canDownload = true;
  } else if (state === "past_due_grace") {
    decision = "eligible";
    reason = "past_due";
    canDownload = true;
  } else if (state === "revoked" || state === "refunded" || state === "chargeback_hold") {
    decision = "revoked";
    reason = state === "revoked" ? "revoked" : state === "refunded" ? "refunded" : "chargeback";
    canDownload = false;
  } else {
    decision = "ineligible";
    reason =
      state === "paid_provisioning"
        ? "provisioning"
        : state === "expired"
          ? "expired"
          : "manual_review";
    canDownload = false;
  }

  return Object.freeze({
    decision,
    canDownload,
    reason,
    licenceId: projection.licenceId,
    plan: projection.entitlement.plan,
    state,
    ownerRelationship: projectOwnerRelationship(projection.owner),
    compatibility: Object.freeze({
      ...projection.compatibility,
      productCodes: Object.freeze([...projection.compatibility.productCodes]),
      releaseChannels: Object.freeze([...projection.compatibility.releaseChannels]),
      architectures: Object.freeze([...projection.compatibility.architectures]),
    }),
    freshness: Object.freeze({ ...projection.freshness }),
  });
}

function projectOwnerRelationship(owner: LicenceOwnerReference) {
  if (owner.kind === "user") return { owner: "user", relationship: "self" } as const;
  return {
    owner: "organisation",
    relationship: "verified_member",
    organisationId: owner.id,
    membershipRequired: true,
  } as const;
}

const NO_LICENCE_CAPABILITIES: PrincipalLicenceCapabilities = Object.freeze({
  canReveal: false,
  canRotate: false,
  canRevoke: false,
});

function projectLicenceCapabilities(
  context: LicensingOperationContext,
  record: PrincipalLicenceRecord,
): PrincipalLicenceCapabilities {
  const canManage = isLicensingObjectAuthorized(context, "licence:rotate", record.authorization);
  return Object.freeze({
    canReveal:
      canRevealForState(record.summary) &&
      isLicensingObjectAuthorized(context, "licence:reveal", record.authorization),
    canRotate: canManage && canRotateForState(record.summary),
    canRevoke: canManage && record.summary.state !== "revoked",
  });
}

function canRevealForState(summary: PrincipalLicenceRecord["summary"]): boolean {
  return (
    summary.state === "active" ||
    summary.state === "past_due_grace" ||
    summary.state === "cancel_scheduled"
  );
}

function canRotateForState(summary: PrincipalLicenceRecord["summary"]): boolean {
  return (
    (summary.state === "active" || summary.state === "cancel_scheduled") &&
    (summary.plan !== "trial" || summary.expiresAt !== null)
  );
}

function assertDownloadProjection(projection: DownloadEntitlementProjection): void {
  if (
    !Number.isFinite(Date.parse(projection.freshness.observedAt)) ||
    !Number.isFinite(Date.parse(projection.freshness.staleAfter))
  ) {
    throw new TypeError("Download entitlement freshness is invalid");
  }
  if (
    projection.compatibility.productCodes.length === 0 ||
    projection.compatibility.releaseChannels.length === 0 ||
    projection.compatibility.architectures.length === 0
  ) {
    throw new TypeError("Download entitlement compatibility is incomplete");
  }
  if (
    (projection.owner.kind === "organisation" &&
      projection.authorization.organisationId !== projection.owner.id) ||
    (projection.owner.kind === "user" &&
      projection.authorization.assignedSubjectId !== projection.owner.id)
  ) {
    throw new TypeError("Download entitlement ownership is inconsistent");
  }
  if (
    (projection.compatibility.maximumMajorVersion !== null &&
      (!Number.isInteger(projection.compatibility.maximumMajorVersion) ||
        projection.compatibility.maximumMajorVersion < 1)) ||
    (projection.compatibility.updateCoverageEndsAt !== null &&
      !Number.isFinite(Date.parse(projection.compatibility.updateCoverageEndsAt)))
  ) {
    throw new TypeError("Download entitlement coverage is invalid");
  }
  const tokens = [
    ...projection.compatibility.productCodes,
    ...projection.compatibility.releaseChannels,
    ...projection.compatibility.architectures,
  ];
  if (tokens.some((value) => !/^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$/u.test(value))) {
    throw new TypeError("Download entitlement compatibility is invalid");
  }
}

async function markRotationManualReview(
  dependencies: PrincipalLicensingDependencies,
  context: LicensingOperationContext,
  operationId: string,
  externalLicenceIds: readonly string[],
  localLicenceId: string,
  reason: "duplicate_successors" | "predecessor_revoke_unconfirmed" | "successor_policy_mismatch",
): Promise<void> {
  await dependencies.rotationStore.markManualReview({
    operationId,
    externalLicenceIds,
    reason,
  });
  await emitOperationAudit(dependencies, context, {
    event: "licence.rotate",
    outcome: "failed",
    reason: "conflict",
    targetType: "licence",
    targetId: localLicenceId,
  });
}

async function emitDependencyFailure(
  dependencies: PrincipalLicensingDependencies,
  context: LicensingOperationContext,
  event: "licence.reveal" | "licence.rotate" | "licence.revoke" | "device.deactivate",
  targetId: string,
  targetType: "licence" | "device" = "licence",
): Promise<void> {
  await emitOperationAudit(dependencies, context, {
    event,
    outcome: "failed",
    reason: "dependency_failure",
    targetType,
    targetId,
  });
}

function createNotificationIntent(
  context: LicensingOperationContext,
  eventKey: string,
  event: LicensingNotificationIntent["event"],
  licenceId: string,
  occurredAt: string,
): LicensingNotificationIntent {
  return {
    eventKey,
    event,
    licenceId,
    actorSubjectId: context.principal.subjectId,
    ...(context.principal.organisationId === undefined
      ? {}
      : { organisationId: context.principal.organisationId }),
    occurredAt,
  };
}

async function auditMutationSuccess(
  dependencies: PrincipalLicensingDependencies,
  context: LicensingOperationContext,
  event: "licence.rotate" | "licence.revoke" | "device.deactivate",
  targetId: string,
  targetType: "licence" | "device",
  stepUp: Readonly<{
    mfaSatisfied: boolean;
    freshAgeSeconds: number;
  }>,
): Promise<void> {
  await emitOperationAudit(dependencies, context, {
    event,
    outcome: "succeeded",
    reason: "allowed",
    targetType,
    targetId,
    mfaSatisfied: stepUp.mfaSatisfied,
    freshAuthAgeSeconds: stepUp.freshAgeSeconds,
  });
}

async function auditMutationConflict(
  dependencies: PrincipalLicensingDependencies,
  context: LicensingOperationContext,
  event: "licence.rotate" | "licence.revoke" | "device.deactivate",
  targetId: string,
  targetType: "licence" | "device",
): Promise<void> {
  await emitOperationAudit(dependencies, context, {
    event,
    outcome: "failed",
    reason: "conflict",
    targetType,
    targetId,
  });
}

async function handleVendorFailure(
  dependencies: PrincipalLicensingDependencies,
  context: LicensingOperationContext,
  event: "licence.reveal",
  targetId: string,
  error: unknown,
): Promise<RevealLicenceKeyResult> {
  if (error instanceof KeygenRequestError) {
    await emitDependencyFailure(dependencies, context, event, targetId);
    if (error.kind === "rate_limited") {
      return securityFailure(
        "rate_limited",
        context.requestId,
        Math.max(1, error.retryAfterSeconds ?? 1),
      );
    }
    if (error.retryable) return temporarilyUnavailable(context.requestId, vendorRetryAfter(error));
    if (error.kind === "not_found" || error.kind === "forbidden")
      return unavailable(context.requestId);
  }
  throw error;
}

function vendorRetryAfter(error: KeygenRequestError): number | undefined {
  return error.retryAfterSeconds === null ? undefined : Math.max(1, error.retryAfterSeconds);
}

function isRetryableVendorFailure(error: unknown): error is KeygenRequestError {
  return isKeygenRecoverableFailure(error);
}

function isFailure(
  value: PrincipalLicenceRecord | LicensingActionFailure,
): value is LicensingActionFailure {
  return "state" in value;
}

function invalidRequest(requestId: string): LicensingActionFailure {
  return securityFailure("invalid_request", requestId);
}

function unavailable(requestId: string): LicensingActionFailure {
  return securityFailure("object_not_found_or_forbidden", requestId);
}

function conflict(requestId: string): LicensingActionFailure {
  return securityFailure("conflict", requestId);
}

function temporarilyUnavailable(
  requestId: string,
  retryAfterSeconds?: number,
): LicensingActionFailure {
  return securityFailure("dependency_unavailable", requestId, retryAfterSeconds);
}

function isRequestKey(value: string): boolean {
  return /^[A-Za-z0-9._:-]{16,200}$/u.test(value);
}

function isLocalReference(value: string): boolean {
  return /^[A-Za-z0-9._:-]{1,200}$/u.test(value);
}

function validNow(now: () => Date): Date {
  const value = now();
  if (!Number.isFinite(value.getTime()))
    throw new TypeError("Licensing clock returned an invalid time");
  return value;
}
