import type { LicencePolicySemantics, LicenceState } from "../licensing";
import type { DeploymentEnvironment, IsoDateTime, RequestId } from "../shared";

declare const keygenIdentifierBrand: unique symbol;
export type KeygenLicenceId = string & {
  readonly [keygenIdentifierBrand]: "licence";
};
export type KeygenMachineId = string & {
  readonly [keygenIdentifierBrand]: "machine";
};
export type KeygenPolicyId = string & {
  readonly [keygenIdentifierBrand]: "policy";
};

export interface KeygenLicenceSnapshot {
  readonly environment: DeploymentEnvironment;
  readonly licenceId: KeygenLicenceId;
  readonly policyId: KeygenPolicyId;
  readonly status: LicenceState;
  readonly keySuffix?: string;
  readonly activationLimit: number;
  readonly activeActivationCount: number;
  readonly issuedAt?: IsoDateTime;
  readonly expiresAt?: IsoDateTime;
  readonly providerUpdatedAt?: IsoDateTime;
  readonly authoritativeAt: IsoDateTime;
}

export interface KeygenMachineSnapshot {
  readonly environment: DeploymentEnvironment;
  readonly machineId: KeygenMachineId;
  readonly licenceId: KeygenLicenceId;
  readonly status: "active" | "deactivated" | "revoked";
  readonly platform: "macos";
  readonly architecture: "arm64" | "x86_64" | "universal" | "unknown";
  readonly activatedAt: IsoDateTime;
  readonly lastSeenAt?: IsoDateTime;
  readonly deactivatedAt?: IsoDateTime;
  readonly providerUpdatedAt?: IsoDateTime;
}

export interface KeygenProvisionLicenceRequest {
  readonly environment: DeploymentEnvironment;
  readonly policyId: KeygenPolicyId;
  readonly provisioningKey: string;
  readonly activationLimit: number;
  readonly policy: LicencePolicySemantics;
  readonly requestId: RequestId;
}

export interface KeygenActivateMachineRequest {
  readonly environment: DeploymentEnvironment;
  readonly licenceId: KeygenLicenceId;
  readonly devicePublicId?: string;
  /** Digest only. Raw hardware fingerprints never cross this boundary. */
  readonly deviceBindingDigest?: string;
  readonly architecture: "arm64" | "x86_64" | "universal" | "unknown";
  readonly requestId: RequestId;
}

export interface ProvisionLicenceResult {
  readonly disposition: "created" | "updated" | "unchanged";
  readonly licence: KeygenLicenceSnapshot;
}

export interface RotateLicenceResult {
  readonly licence: KeygenLicenceSnapshot;
  readonly secret: OneTimeLicenceSecret;
}

/**
 * In-memory, single-consumption secret handle. Implementations must zero/drop
 * their reference after `consume` and must never log, serialize, or persist it.
 */
export interface OneTimeLicenceSecret {
  consume<Result>(deliver: (rawLicenceKey: string) => Promise<Result>): Promise<Result>;
}

export type LicenceSecretLookupResult =
  | Readonly<{ outcome: "available"; secret: OneTimeLicenceSecret }>
  | Readonly<{
      outcome: "unavailable";
      reason: "not_found" | "provider_denied" | "temporarily_unavailable";
    }>;

/** Server-only Keygen boundary. Every ordinary response is key-redacted. */
export interface LicensingGateway {
  provision(request: KeygenProvisionLicenceRequest): Promise<ProvisionLicenceResult>;
  findByProvisioningKey(
    environment: DeploymentEnvironment,
    provisioningKey: string,
  ): Promise<KeygenLicenceSnapshot | undefined>;
  getLicence(
    environment: DeploymentEnvironment,
    licenceId: KeygenLicenceId,
  ): Promise<KeygenLicenceSnapshot | undefined>;
  listMachines(
    environment: DeploymentEnvironment,
    licenceId: KeygenLicenceId,
  ): Promise<readonly KeygenMachineSnapshot[]>;
  activateMachine(request: KeygenActivateMachineRequest): Promise<KeygenMachineSnapshot>;
  deactivateMachine(
    environment: DeploymentEnvironment,
    machineId: KeygenMachineId,
    requestId: RequestId,
  ): Promise<KeygenMachineSnapshot>;
  rotateLicence(
    environment: DeploymentEnvironment,
    licenceId: KeygenLicenceId,
    requestId: RequestId,
  ): Promise<RotateLicenceResult>;
  revokeLicence(
    environment: DeploymentEnvironment,
    licenceId: KeygenLicenceId,
    requestId: RequestId,
  ): Promise<KeygenLicenceSnapshot>;
  retrieveOneTimeDisclosure(
    environment: DeploymentEnvironment,
    licenceId: KeygenLicenceId,
    requestId: RequestId,
  ): Promise<LicenceSecretLookupResult>;
}
