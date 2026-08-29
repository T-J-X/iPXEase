import type { DeploymentEnvironment, RequestId } from "../../shared";
import type {
  KeygenActivateMachineRequest,
  KeygenLicenceId,
  KeygenLicenceSnapshot,
  KeygenMachineId,
  KeygenMachineSnapshot,
  KeygenProvisionLicenceRequest,
  LicenceSecretLookupResult,
  LicensingGateway,
  OneTimeLicenceSecret,
  ProvisionLicenceResult,
  RotateLicenceResult,
} from "../licensing";

export class FakeOneTimeLicenceSecret implements OneTimeLicenceSecret {
  private consumed = false;

  public constructor(private readonly rawLicenceKey: string) {}

  public async consume<Result>(
    deliver: (rawLicenceKey: string) => Promise<Result>,
  ): Promise<Result> {
    if (this.consumed) throw new Error("fake_licence_secret_already_consumed");
    this.consumed = true;
    return deliver(this.rawLicenceKey);
  }
}

export interface FakeProvisionedLicence {
  readonly provisioningKey: string;
  readonly licence: KeygenLicenceSnapshot;
}

export class FakeLicensingGateway implements LicensingGateway {
  public readonly calls: string[] = [];
  private readonly licences = new Map<KeygenLicenceId, KeygenLicenceSnapshot>();
  private readonly byProvisioningKey = new Map<string, KeygenLicenceId>();
  private readonly machines = new Map<KeygenMachineId, KeygenMachineSnapshot>();

  public constructor(
    provisionedLicences: readonly FakeProvisionedLicence[],
    machines: readonly KeygenMachineSnapshot[],
    private readonly disclosure: LicenceSecretLookupResult,
  ) {
    for (const item of provisionedLicences) {
      this.licences.set(item.licence.licenceId, item.licence);
      this.byProvisioningKey.set(item.provisioningKey, item.licence.licenceId);
    }
    for (const machine of machines) this.machines.set(machine.machineId, machine);
  }

  public async provision(request: KeygenProvisionLicenceRequest): Promise<ProvisionLicenceResult> {
    this.calls.push("provision");
    const licence = await this.findByProvisioningKey(request.environment, request.provisioningKey);
    if (!licence) throw new Error("fake_licence_missing");
    return { disposition: "unchanged", licence };
  }

  public async findByProvisioningKey(
    environment: DeploymentEnvironment,
    provisioningKey: string,
  ): Promise<KeygenLicenceSnapshot | undefined> {
    this.calls.push("findByProvisioningKey");
    const licenceId = this.byProvisioningKey.get(provisioningKey);
    const licence = licenceId ? this.licences.get(licenceId) : undefined;
    return licence?.environment === environment ? licence : undefined;
  }

  public async getLicence(
    environment: DeploymentEnvironment,
    licenceId: KeygenLicenceId,
  ): Promise<KeygenLicenceSnapshot | undefined> {
    this.calls.push("getLicence");
    const licence = this.licences.get(licenceId);
    return licence?.environment === environment ? licence : undefined;
  }

  public async listMachines(
    environment: DeploymentEnvironment,
    licenceId: KeygenLicenceId,
  ): Promise<readonly KeygenMachineSnapshot[]> {
    this.calls.push("listMachines");
    return [...this.machines.values()].filter(
      (machine) => machine.environment === environment && machine.licenceId === licenceId,
    );
  }

  public async activateMachine(
    request: KeygenActivateMachineRequest,
  ): Promise<KeygenMachineSnapshot> {
    this.calls.push("activateMachine");
    const machine = [...this.machines.values()].find(
      (candidate) =>
        candidate.environment === request.environment && candidate.licenceId === request.licenceId,
    );
    if (!machine) throw new Error("fake_machine_missing");
    return machine;
  }

  public async deactivateMachine(
    environment: DeploymentEnvironment,
    machineId: KeygenMachineId,
    _requestId: RequestId,
  ): Promise<KeygenMachineSnapshot> {
    this.calls.push("deactivateMachine");
    const machine = this.machines.get(machineId);
    if (!machine || machine.environment !== environment) {
      throw new Error("fake_machine_missing");
    }
    const deactivated = { ...machine, status: "deactivated" as const };
    this.machines.set(machineId, deactivated);
    return deactivated;
  }

  public async rotateLicence(
    environment: DeploymentEnvironment,
    licenceId: KeygenLicenceId,
    _requestId: RequestId,
  ): Promise<RotateLicenceResult> {
    this.calls.push("rotateLicence");
    const licence = await this.getLicence(environment, licenceId);
    if (!licence || this.disclosure.outcome !== "available") {
      throw new Error("fake_licence_secret_unavailable");
    }
    return { licence, secret: this.disclosure.secret };
  }

  public async revokeLicence(
    environment: DeploymentEnvironment,
    licenceId: KeygenLicenceId,
    _requestId: RequestId,
  ): Promise<KeygenLicenceSnapshot> {
    this.calls.push("revokeLicence");
    const licence = await this.getLicence(environment, licenceId);
    if (!licence) throw new Error("fake_licence_missing");
    const revoked = { ...licence, status: "revoked" as const };
    this.licences.set(licenceId, revoked);
    return revoked;
  }

  public async retrieveOneTimeDisclosure(
    _environment: DeploymentEnvironment,
    _licenceId: KeygenLicenceId,
    _requestId: RequestId,
  ): Promise<LicenceSecretLookupResult> {
    this.calls.push("retrieveOneTimeDisclosure");
    return this.disclosure;
  }
}
