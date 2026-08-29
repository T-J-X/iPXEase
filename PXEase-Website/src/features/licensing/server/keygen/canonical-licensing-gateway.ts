import { enforceLicensingServerOnly } from "../only";
enforceLicensingServerOnly();

import { Buffer } from "node:buffer";

import type {
  KeygenActivateMachineRequest,
  KeygenLicenceId,
  KeygenLicenceSnapshot,
  KeygenMachineId,
  KeygenMachineSnapshot,
  KeygenPolicyId,
  KeygenProvisionLicenceRequest,
  LicenceSecretLookupResult,
  LicensingGateway,
} from "@/contracts/gateways/licensing";
import type { DeploymentEnvironment, IsoDateTime, RequestId } from "@/contracts/shared";

import type { KeygenLicenceProjection, LicencePlan } from "../../domain/licensing-types";
import type { KeygenConfig } from "./config";
import { KeygenRequestError } from "./errors";
import type { KeygenLicensingGateway, KeygenMachineProjection } from "./gateway";

type CanonicalKeygenPrimitive = Pick<
  KeygenLicensingGateway,
  | "activateMachine"
  | "createCanonicalProvision"
  | "deactivateMachine"
  | "findLicenceByProvisioningKey"
  | "listMachines"
  | "retrieveLicence"
  | "retrieveMachine"
  | "retrieveSensitiveLicenceKey"
  | "revokeLicence"
  | "updateLicence"
  | "validatedConfigurationVersion"
>;

const PLAN_DEVICE_LIMITS: Readonly<Record<LicencePlan, number>> = {
  trial: 1,
  personal: 2,
  pro: 5,
  business: 10,
};
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/iu;

function validOfflineSeconds(seconds: number): boolean {
  return Number.isInteger(seconds) && seconds >= 3_600 && seconds <= 2_592_000;
}

/** Adapts the validated native-fetch implementation to W05's frozen gateway. */
export function createCanonicalLicensingGateway(
  config: KeygenConfig,
  keygen: CanonicalKeygenPrimitive,
  now: () => Date = () => new Date(),
): LicensingGateway {
  if (keygen.validatedConfigurationVersion === null) {
    throw new TypeError("Canonical Keygen mutations require validation");
  }
  const environment = deploymentEnvironment(config);

  return Object.freeze({
    async provision(request: KeygenProvisionLicenceRequest): Promise<{
      disposition: "created" | "updated" | "unchanged";
      licence: KeygenLicenceSnapshot;
    }> {
      assertEnvironment(environment, request.environment);
      const plan = assertProvisionRequest(config, request);
      const expiresAt = providerExpiry(request);
      const existing = await findUniqueProvision(keygen, request.provisioningKey);
      let projection: KeygenLicenceProjection;
      let disposition: "created" | "updated" | "unchanged";

      if (existing === undefined) {
        projection = await keygen.createCanonicalProvision({
          plan,
          provisioningKey: request.provisioningKey,
          expiresAt,
          maxDevices: request.activationLimit,
          idempotencyKey: request.requestId,
        });
        disposition = "created";
      } else {
        assertProjectionPolicy(config, plan, existing);
        if (existing.expiresAt === expiresAt && existing.maxDevices === request.activationLimit) {
          projection = existing;
          disposition = "unchanged";
        } else {
          projection = await keygen.updateLicence({
            externalLicenceId: existing.externalLicenceId,
            expiresAt,
            maxDevices: request.activationLimit,
            idempotencyKey: request.requestId,
          });
          disposition = "updated";
        }
      }

      return {
        disposition,
        licence: await projectLicenceSnapshot(keygen, environment, projection, now),
      };
    },

    async findByProvisioningKey(
      requestedEnvironment: DeploymentEnvironment,
      provisioningKey: string,
    ): Promise<KeygenLicenceSnapshot | undefined> {
      assertEnvironment(environment, requestedEnvironment);
      const projection = await findUniqueProvision(keygen, provisioningKey);
      return projection === undefined
        ? undefined
        : projectLicenceSnapshot(keygen, environment, projection, now);
    },

    async getLicence(
      requestedEnvironment: DeploymentEnvironment,
      licenceId: KeygenLicenceId,
    ): Promise<KeygenLicenceSnapshot | undefined> {
      assertEnvironment(environment, requestedEnvironment);
      try {
        const projection = await keygen.retrieveLicence(licenceId);
        return projectLicenceSnapshot(keygen, environment, projection, now);
      } catch (error) {
        if (error instanceof KeygenRequestError && error.kind === "not_found") {
          return undefined;
        }
        throw error;
      }
    },

    async listMachines(
      requestedEnvironment: DeploymentEnvironment,
      licenceId: KeygenLicenceId,
    ): Promise<readonly KeygenMachineSnapshot[]> {
      assertEnvironment(environment, requestedEnvironment);
      const machines = await keygen.listMachines(licenceId);
      return Object.freeze(
        machines.map((machine) => projectMachineSnapshot(environment, machine, "active")),
      );
    },

    async activateMachine(request: KeygenActivateMachineRequest): Promise<KeygenMachineSnapshot> {
      assertEnvironment(environment, request.environment);
      const fingerprintPseudonym = normalizeBindingDigest(request.deviceBindingDigest);
      const machine = await keygen.activateMachine({
        externalLicenceId: request.licenceId,
        fingerprintPseudonym,
        label: request.devicePublicId ?? "IPXEase Mac",
        platform: "macos",
        architecture: request.architecture,
        idempotencyKey: request.requestId,
      });
      return projectMachineSnapshot(environment, machine, "active");
    },

    async deactivateMachine(
      requestedEnvironment: DeploymentEnvironment,
      machineId: KeygenMachineId,
      requestId: RequestId,
    ): Promise<KeygenMachineSnapshot> {
      assertEnvironment(environment, requestedEnvironment);
      assertRequestId(requestId);
      const current = await keygen.retrieveMachine(machineId);
      await keygen.deactivateMachine(machineId, requestId);
      return projectMachineSnapshot(environment, current, "deactivated", validNow(now));
    },

    async revokeLicence(
      requestedEnvironment: DeploymentEnvironment,
      licenceId: KeygenLicenceId,
      requestId: RequestId,
    ): Promise<KeygenLicenceSnapshot> {
      assertEnvironment(environment, requestedEnvironment);
      assertRequestId(requestId);
      const current = await keygen.retrieveLicence(licenceId);
      await keygen.revokeLicence(licenceId, requestId);
      return projectLicenceSnapshot(keygen, environment, current, now, "revoked", 0);
    },

    async retrieveOneTimeDisclosure(
      requestedEnvironment: DeploymentEnvironment,
      licenceId: KeygenLicenceId,
      requestId: RequestId,
    ): Promise<LicenceSecretLookupResult> {
      assertEnvironment(environment, requestedEnvironment);
      assertRequestId(requestId);
      try {
        const secret = await keygen.retrieveSensitiveLicenceKey(licenceId);
        return {
          outcome: "available",
          secret: {
            consume: async (deliver) => secret.expose(deliver),
          },
        };
      } catch (error) {
        if (error instanceof KeygenRequestError) {
          if (error.kind === "not_found") {
            return { outcome: "unavailable", reason: "not_found" };
          }
          if (error.kind === "authentication" || error.kind === "forbidden") {
            return { outcome: "unavailable", reason: "provider_denied" };
          }
          if (
            error.kind === "timeout" ||
            error.kind === "unavailable" ||
            error.kind === "rate_limited"
          ) {
            return {
              outcome: "unavailable",
              reason: "temporarily_unavailable",
            };
          }
        }
        throw error;
      }
    },
  });
}

async function findUniqueProvision(
  keygen: CanonicalKeygenPrimitive,
  provisioningKey: string,
): Promise<KeygenLicenceProjection | undefined> {
  const matches = await keygen.findLicenceByProvisioningKey(provisioningKey);
  if (matches.length > 1) {
    throw new KeygenRequestError({
      kind: "conflict",
      status: 409,
      vendorCodes: [],
      requestId: null,
      retryable: false,
      retryAfterSeconds: null,
    });
  }
  return matches[0];
}

function assertProvisionRequest(
  config: KeygenConfig,
  request: KeygenProvisionLicenceRequest,
): LicencePlan {
  const plan = request.policy.plan;
  if (
    request.policyId !== config.policyIds[plan] ||
    request.activationLimit !== PLAN_DEVICE_LIMITS[plan]
  ) {
    throw new TypeError("Canonical Keygen provisioning policy mismatch");
  }
  assertPolicySemantics(request.policy);
  assertRequestId(request.requestId);
  return plan;
}

function providerExpiry(request: KeygenProvisionLicenceRequest): string | null {
  if (request.policy.plan === "personal" || request.policy.plan === "trial") {
    return null;
  }
  const expiresAt = request.policy.expiresAt;
  if (!Number.isFinite(Date.parse(expiresAt))) {
    throw new TypeError("Canonical Keygen entitlement expiry is invalid");
  }
  return expiresAt;
}

function assertPolicySemantics(policy: KeygenProvisionLicenceRequest["policy"]): void {
  switch (policy.plan) {
    case "trial":
      if (
        policy.use !== "evaluation" ||
        policy.offline.mode !== "none" ||
        !Number.isFinite(Date.parse(policy.expiresAt)) ||
        !Number.isFinite(Date.parse(policy.updateCoverageEndsAt))
      ) {
        throw new TypeError("Invalid Trial licence policy semantics");
      }
      return;
    case "personal":
      if (
        policy.use !== "personal_non_commercial" ||
        policy.versionScope.kind !== "current_major" ||
        !Number.isInteger(policy.versionScope.majorVersion) ||
        policy.versionScope.majorVersion < 1 ||
        policy.offline.mode !== "none" ||
        !Number.isFinite(Date.parse(policy.updateCoverageEndsAt))
      ) {
        throw new TypeError("Invalid Personal licence policy semantics");
      }
      return;
    case "pro":
      if (
        policy.use !== "commercial" ||
        policy.versionScope.kind !== "continuous" ||
        policy.offline.mode !== "none" ||
        !Number.isFinite(Date.parse(policy.expiresAt))
      ) {
        throw new TypeError("Invalid Pro licence policy semantics");
      }
      return;
    case "business":
      if (
        policy.use !== "organisation_commercial" ||
        policy.versionScope.kind !== "continuous" ||
        !Number.isFinite(Date.parse(policy.expiresAt)) ||
        (policy.offline.mode !== "none" &&
          (policy.offline.mode !== "signed_file_optional" ||
            !validOfflineSeconds(policy.offline.maxOfflineSeconds)))
      ) {
        throw new TypeError("Invalid Business licence policy semantics");
      }
  }
}

function assertProjectionPolicy(
  config: KeygenConfig,
  plan: LicencePlan,
  projection: KeygenLicenceProjection,
): void {
  if (projection.externalPolicyId !== config.policyIds[plan]) {
    throw new KeygenRequestError({
      kind: "invalid_configuration",
      status: 200,
      vendorCodes: ["RESOURCE_POLICY_MISMATCH"],
      requestId: null,
      retryable: false,
      retryAfterSeconds: null,
    });
  }
}

async function projectLicenceSnapshot(
  keygen: CanonicalKeygenPrimitive,
  environment: DeploymentEnvironment,
  projection: KeygenLicenceProjection,
  now: () => Date,
  statusOverride?: KeygenLicenceSnapshot["status"],
  activeActivationCountOverride?: number,
): Promise<KeygenLicenceSnapshot> {
  const activeActivationCount =
    activeActivationCountOverride ??
    (await keygen.listMachines(projection.externalLicenceId)).length;
  return Object.freeze({
    environment,
    licenceId: asKeygenLicenceId(projection.externalLicenceId),
    policyId: asKeygenPolicyId(projection.externalPolicyId),
    status: statusOverride ?? projectLicenceStatus(projection),
    ...(projection.keySuffix === null ? {} : { keySuffix: projection.keySuffix }),
    activationLimit: projection.maxDevices,
    activeActivationCount,
    issuedAt: asIsoDateTime(projection.createdAt, "licence issuedAt"),
    ...(projection.expiresAt === null
      ? {}
      : {
          expiresAt: asIsoDateTime(projection.expiresAt, "licence expiresAt"),
        }),
    providerUpdatedAt: asIsoDateTime(projection.updatedAt, "licence providerUpdatedAt"),
    authoritativeAt: asIsoDateTime(validNow(now).toISOString(), "licence authoritativeAt"),
  });
}

function projectMachineSnapshot(
  environment: DeploymentEnvironment,
  projection: KeygenMachineProjection,
  status: KeygenMachineSnapshot["status"],
  deactivatedAt?: Date,
): KeygenMachineSnapshot {
  if (projection.platform !== "macos") {
    throw new KeygenRequestError({
      kind: "invalid_response",
      status: 200,
      vendorCodes: ["RESOURCE_ATTRIBUTE_MISMATCH"],
      requestId: null,
      retryable: false,
      retryAfterSeconds: null,
    });
  }
  const architecture =
    projection.architecture === "arm64" ||
    projection.architecture === "x86_64" ||
    projection.architecture === "universal"
      ? projection.architecture
      : "unknown";
  return Object.freeze({
    environment,
    machineId: asKeygenMachineId(projection.externalMachineId),
    licenceId: asKeygenLicenceId(projection.externalLicenceId),
    status,
    platform: "macos",
    architecture,
    activatedAt: asIsoDateTime(projection.activatedAt, "machine activatedAt"),
    ...(projection.lastSeenAt === null
      ? {}
      : {
          lastSeenAt: asIsoDateTime(projection.lastSeenAt, "machine lastSeenAt"),
        }),
    ...(deactivatedAt === undefined
      ? {}
      : {
          deactivatedAt: asIsoDateTime(deactivatedAt.toISOString(), "machine deactivatedAt"),
        }),
    providerUpdatedAt: asIsoDateTime(projection.updatedAt, "machine providerUpdatedAt"),
  });
}

function projectLicenceStatus(
  projection: KeygenLicenceProjection,
): KeygenLicenceSnapshot["status"] {
  if (projection.suspended) return "suspended";
  switch (projection.status.toUpperCase()) {
    case "ACTIVE":
      return "active";
    case "EXPIRED":
      return "expired";
    case "REVOKED":
      return "revoked";
    case "PENDING":
      return "provisioning";
    default:
      return "manual_review";
  }
}

function normalizeBindingDigest(value: string | undefined): string {
  if (value === undefined) {
    throw new TypeError("Device binding digest is required");
  }
  if (/^[A-Za-z0-9_-]{43}$/u.test(value)) return value;
  if (/^[0-9a-f]{64}$/u.test(value)) {
    return Buffer.from(value, "hex").toString("base64url");
  }
  throw new TypeError("Device binding digest is invalid");
}

function deploymentEnvironment(config: KeygenConfig): DeploymentEnvironment {
  return config.mode === "sandbox" ? "sandbox" : "production";
}

function assertEnvironment(expected: DeploymentEnvironment, actual: DeploymentEnvironment): void {
  if (actual !== expected) {
    throw new TypeError("Keygen deployment environment mismatch");
  }
}

function assertRequestId(value: RequestId): void {
  if (!UUID.test(value)) throw new TypeError("Keygen request ID is invalid");
}

function asKeygenLicenceId(value: string): KeygenLicenceId {
  if (!UUID.test(value)) throw new TypeError("Keygen licence ID is invalid");
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- Validated W05 branded identifier boundary.
  return value as KeygenLicenceId;
}

function asKeygenMachineId(value: string): KeygenMachineId {
  if (!UUID.test(value)) throw new TypeError("Keygen machine ID is invalid");
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- Validated W05 branded identifier boundary.
  return value as KeygenMachineId;
}

function asKeygenPolicyId(value: string): KeygenPolicyId {
  if (!UUID.test(value)) throw new TypeError("Keygen policy ID is invalid");
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- Validated W05 branded identifier boundary.
  return value as KeygenPolicyId;
}

function asIsoDateTime(value: string, label: string): IsoDateTime {
  if (!Number.isFinite(Date.parse(value))) {
    throw new TypeError(`${label} is invalid`);
  }
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- Validated W05 branded scalar boundary.
  return value as IsoDateTime;
}

function validNow(now: () => Date): Date {
  const value = now();
  if (!Number.isFinite(value.getTime())) {
    throw new TypeError("Canonical Keygen clock is invalid");
  }
  return value;
}
