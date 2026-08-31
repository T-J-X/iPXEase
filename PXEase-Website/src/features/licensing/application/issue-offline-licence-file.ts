// cspell:words dtos

import { enforceLicensingServerOnly } from "../server/only";
enforceLicensingServerOnly();

import {
  getSensitiveResponsePolicy,
  type SensitiveResponsePolicy,
} from "@/lib/security/cache-policy";

import type { SignedLicenceMaterial } from "../domain/licensing-types";
import type { LicensingActionFailure } from "../public/licensing-dtos";
import { isKeygenRecoverableFailure } from "../server/keygen/errors";
import {
  authorizeLicensingObject,
  beginActionBoundary,
  emitOperationAudit,
  requireLicensingStepUp,
  securityFailure,
  type LicensingSecurityDependencies,
} from "./licensing-security";
import type {
  PrincipalKeygenGateway,
  PrincipalLicensingReadStore,
} from "./principal-licensing-ports";

export type IssueOfflineLicenceFileResult =
  | Readonly<{
      state: "issued";
      requestId: string;
      material: SignedLicenceMaterial;
      responsePolicy: SensitiveResponsePolicy;
    }>
  | LicensingActionFailure;

/**
 * Requests Keygen-signed material; W17 never receives or invents a signing
 * private key. This boundary is not exposed by the disabled native API.
 */
export async function issueOfflineLicenceFile(
  dependencies: LicensingSecurityDependencies &
    Readonly<{
      store: PrincipalLicensingReadStore;
      gateway: PrincipalKeygenGateway;
    }>,
  input: Readonly<{
    ttlSeconds: number;
    algorithm?:
      "base64+ed25519" | "base64+ecdsa-p256" | "base64+rsa-pss-sha256" | "base64+rsa-sha256";
  }>,
): Promise<IssueOfflineLicenceFileResult> {
  const boundary = await beginActionBoundary(dependencies, {
    responseKind: "licence_secret",
    rateLimitOperation: "licence.reveal",
    auditEvent: "licence.reveal",
  });
  if (!boundary.allowed) return boundary.result;
  if (
    !Number.isInteger(input.ttlSeconds) ||
    input.ttlSeconds < 3_600 ||
    input.ttlSeconds > 2_592_000
  ) {
    return securityFailure("invalid_request", boundary.context.requestId);
  }

  const licence = await dependencies.store.readCurrentLicenceForPrincipal(
    boundary.context.principal,
  );
  if (licence === null) {
    return securityFailure("object_not_found_or_forbidden", boundary.context.requestId);
  }
  const denied = await authorizeLicensingObject(dependencies, boundary.context, {
    permission: "licence:reveal",
    object: licence.authorization,
    auditEvent: "licence.reveal",
    targetType: "licence",
    targetId: licence.licenceId,
  });
  if (denied !== null) return denied;
  if (
    licence.summary.plan !== "business" ||
    licence.owner.kind !== "organisation" ||
    !licence.summary.offlineAccess ||
    (licence.summary.state !== "active" && licence.summary.state !== "cancel_scheduled")
  ) {
    return securityFailure("object_not_found_or_forbidden", boundary.context.requestId);
  }

  const stepUp = await requireLicensingStepUp(dependencies, boundary.context, {
    operation: "licence.reveal",
    auditEvent: "licence.reveal",
    targetType: "licence",
    targetId: licence.licenceId,
  });
  if (stepUp.denied) return stepUp.result;

  const now = dependencies.now();
  const entitlementEndsAt = Date.parse(licence.summary.expiresAt ?? "");
  const maximumTtlSeconds = Math.floor((entitlementEndsAt - now.getTime()) / 1_000);
  if (
    !Number.isFinite(now.getTime()) ||
    !Number.isFinite(entitlementEndsAt) ||
    maximumTtlSeconds < 3_600
  ) {
    return securityFailure("object_not_found_or_forbidden", boundary.context.requestId);
  }
  const boundedTtlSeconds = Math.min(input.ttlSeconds, maximumTtlSeconds);

  try {
    const material = await dependencies.gateway.checkOutLicenceFile({
      externalLicenceId: licence.externalLicenceId,
      ttlSeconds: boundedTtlSeconds,
      notAfter: new Date(entitlementEndsAt).toISOString(),
      idempotencyKey: `${boundary.context.requestId}:offline-checkout`,
      ...(input.algorithm === undefined ? {} : { algorithm: input.algorithm }),
    });
    await emitOperationAudit(dependencies, boundary.context, {
      event: "licence.reveal",
      outcome: "succeeded",
      reason: "allowed",
      targetType: "licence",
      targetId: licence.licenceId,
      mfaSatisfied: stepUp.mfaSatisfied,
      freshAuthAgeSeconds: stepUp.freshAgeSeconds,
    });
    return {
      state: "issued",
      requestId: boundary.context.requestId,
      material,
      responsePolicy: getSensitiveResponsePolicy("licence_secret"),
    };
  } catch (error) {
    if (isKeygenRecoverableFailure(error)) {
      await emitOperationAudit(dependencies, boundary.context, {
        event: "licence.reveal",
        outcome: "failed",
        reason: "dependency_failure",
        targetType: "licence",
        targetId: licence.licenceId,
      });
      return securityFailure(
        error.kind === "rate_limited" ? "rate_limited" : "dependency_unavailable",
        boundary.context.requestId,
        error.retryAfterSeconds ?? undefined,
      );
    }
    throw error;
  }
}
