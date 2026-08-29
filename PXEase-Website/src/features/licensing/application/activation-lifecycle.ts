// cspell:words ipxease pseudonymize

import { enforceLicensingServerOnly } from "../server/only";
enforceLicensingServerOnly();

import { createHmac } from "node:crypto";

import {
  ACTIVATION_CLAIM_CANONICALIZATION,
  type ActivationClaimActor,
  type ActivationStore as CanonicalActivationStore,
} from "@/contracts/gateways/licensing-repository";
import type { KeygenLicenceId } from "@/contracts/gateways/licensing";
import type { DeploymentEnvironment } from "@/contracts/shared";
import type { LicenceId } from "@/contracts/licensing";

import {
  KeygenAmbiguousWriteError,
  KeygenRequestError,
  isKeygenRecoverableFailure,
} from "../server/keygen/errors";
import type { KeygenMachineProjection } from "../server/keygen/gateway";
import {
  deriveKeygenRetryAt,
  type KeygenRetrySchedulingDependencies,
} from "./keygen-retry-schedule";

export interface ActivationRequest {
  readonly requestKey: string;
  readonly localLicenceId: string;
  readonly externalLicenceId: string;
  readonly actor: ActivationClaimActor;
  readonly environment: DeploymentEnvironment;
  readonly fingerprint: string;
  readonly label: string;
  readonly platform: "macos";
  readonly architecture: string | null;
}

export type ActivationStore = CanonicalActivationStore;

export interface ActivationGateway {
  activateMachine(
    input: Readonly<{
      externalLicenceId: string;
      fingerprintPseudonym: string;
      label: string;
      platform: "macos";
      architecture: string | null;
      idempotencyKey: string;
    }>,
  ): Promise<KeygenMachineProjection>;
  findMachineByFingerprint(
    externalLicenceId: string,
    fingerprintPseudonym: string,
  ): Promise<readonly KeygenMachineProjection[]>;
}

export type ActivationResult =
  | Readonly<{
      status: "activated" | "duplicate";
      machine: KeygenMachineProjection;
    }>
  | Readonly<{ status: "limit_reached" | "fingerprint_conflict" }>
  | Readonly<{
      status: "queued";
      reason: "busy" | "vendor_unavailable" | "ambiguous_activation";
    }>
  | Readonly<{ status: "request_conflict" }>
  | Readonly<{ status: "manual_review" }>;

export async function activateDevice(
  dependencies: Readonly<
    KeygenRetrySchedulingDependencies & {
      store: ActivationStore;
      gateway: ActivationGateway;
      pseudonymSecret: string;
    }
  >,
  request: ActivationRequest,
): Promise<ActivationResult> {
  assertActivationRequest(request);
  const fingerprintPseudonym = pseudonymizeFingerprint(
    dependencies.pseudonymSecret,
    request.externalLicenceId,
    request.fingerprint,
  );
  const durableInput = {
    requestKey: request.requestKey,
    payload: {
      schemaVersion: 1,
      canonicalization: ACTIVATION_CLAIM_CANONICALIZATION,
      actor: request.actor,
      action: "activate_device",
      resource: {
        localLicenceId: asLicenceId(request.localLicenceId),
        externalLicenceId: asKeygenLicenceId(request.externalLicenceId),
      },
      environment: request.environment,
      device: {
        deviceBindingPseudonym: fingerprintPseudonym,
        label: request.label,
        platform: request.platform,
        architecture: request.architecture,
      },
    },
  } as const;
  const claim = await dependencies.store.claim(durableInput);
  if (claim.status === "payload_mismatch") {
    return { status: "request_conflict" };
  }
  if (claim.status === "duplicate") {
    return claim.outcome.status === "activated"
      ? { status: "duplicate", machine: claim.outcome.machine }
      : claim.outcome;
  }
  if (claim.status === "busy") return { status: "queued", reason: "busy" };

  try {
    let machine: KeygenMachineProjection;
    try {
      machine = await dependencies.gateway.activateMachine({
        externalLicenceId: request.externalLicenceId,
        fingerprintPseudonym,
        label: request.label,
        platform: request.platform,
        architecture: request.architecture,
        idempotencyKey: `${claim.operationId}:activate`,
      });
    } catch (error) {
      if (!(error instanceof KeygenAmbiguousWriteError)) throw error;
      const recovered = await dependencies.gateway.findMachineByFingerprint(
        request.externalLicenceId,
        fingerprintPseudonym,
      );
      if (recovered.length === 0) {
        await dependencies.store.queue({
          operationId: claim.operationId,
          reason: "ambiguous_activation",
          retryAt: deriveKeygenRetryAt(error, dependencies),
        });
        return { status: "queued", reason: "ambiguous_activation" };
      }
      if (recovered.length > 1) {
        await dependencies.store.markManualReview({
          operationId: claim.operationId,
          externalMachineIds: recovered.map((item) => item.externalMachineId),
        });
        return { status: "manual_review" };
      }
      machine = recovered[0]!;
    }

    await dependencies.store.complete({
      operationId: claim.operationId,
      machine,
    });
    return { status: "activated", machine };
  } catch (error) {
    if (error instanceof KeygenRequestError && error.kind === "activation_limit") {
      await dependencies.store.completeDenied({
        operationId: claim.operationId,
        outcome: "limit_reached",
      });
      return { status: "limit_reached" };
    }
    if (error instanceof KeygenRequestError && error.kind === "fingerprint_conflict") {
      await dependencies.store.completeDenied({
        operationId: claim.operationId,
        outcome: "fingerprint_conflict",
      });
      return { status: "fingerprint_conflict" };
    }
    if (isKeygenRecoverableFailure(error)) {
      await dependencies.store.queue({
        operationId: claim.operationId,
        reason: "vendor_unavailable",
        retryAt: deriveKeygenRetryAt(error, dependencies),
      });
      return { status: "queued", reason: "vendor_unavailable" };
    }
    throw error;
  }
}

export function pseudonymizeFingerprint(
  secret: string,
  licenceId: string,
  fingerprint: string,
): string {
  if (Buffer.byteLength(secret, "utf8") < 32) {
    throw new TypeError("Device pseudonym secret must contain at least 32 bytes");
  }
  return createHmac("sha256", secret)
    .update("ipxease-device-v1\0", "utf8")
    .update(licenceId, "utf8")
    .update("\0", "utf8")
    .update(fingerprint, "utf8")
    .digest("base64url");
}

function assertActivationRequest(request: ActivationRequest): void {
  if (!/^[A-Za-z0-9._:-]{16,255}$/u.test(request.requestKey)) {
    throw new TypeError("Invalid activation request key");
  }
  if (
    !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/iu.test(
      request.externalLicenceId,
    )
  ) {
    throw new TypeError("Invalid activation licence ID");
  }
  if (
    request.fingerprint.length < 1 ||
    request.fingerprint.length > 4_096 ||
    /[\r\n\0]/u.test(request.fingerprint)
  ) {
    throw new TypeError("Invalid activation fingerprint");
  }
  assertDeviceField(request.label, 255, "label");
  if (request.platform !== "macos") {
    throw new TypeError("Invalid activation device platform");
  }
  if (request.architecture !== null) {
    assertDeviceField(request.architecture, 64, "architecture");
  }
}

function asLicenceId(value: string): LicenceId {
  assertUuid(value, "local licence ID");
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- Validated W05 branded identifier boundary.
  return value as LicenceId;
}

function asKeygenLicenceId(value: string): KeygenLicenceId {
  assertUuid(value, "external licence ID");
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- Validated W05 branded identifier boundary.
  return value as KeygenLicenceId;
}

function assertUuid(value: string, label: string): void {
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/iu.test(value)) {
    throw new TypeError(`Invalid activation ${label}`);
  }
}

function assertDeviceField(value: string, maximumLength: number, label: string): void {
  if (value.length < 1 || value.length > maximumLength || /[\r\n\0]/u.test(value)) {
    throw new TypeError(`Invalid activation device ${label}`);
  }
}
