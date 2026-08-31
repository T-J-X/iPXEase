// cspell:words ipxease

import { enforceLicensingServerOnly } from "../only";
enforceLicensingServerOnly();

import { createHash } from "node:crypto";

import type {
  KeygenLicenceProjection,
  LicenceOwnerReference,
  LicencePlan,
  SignedLicenceMaterial,
} from "../../domain/licensing-types";
import { LICENCE_PLANS } from "../../domain/licensing-types";
import { assertKeygenMutationAllowed, keygenPolicyIdForPlan, type KeygenConfig } from "./config";
import { KeygenAmbiguousWriteError, KeygenRequestError } from "./errors";
import { KeygenHttpClient } from "./http-client";
import {
  keygenEnvironmentDocumentSchema,
  keygenLicenceDocumentSchema,
  keygenLicenceFileDocumentSchema,
  keygenLicenceListDocumentSchema,
  keygenMachineDocumentSchema,
  keygenMachineListDocumentSchema,
  keygenPolicyDocumentSchema,
  keygenProductDocumentSchema,
  keygenSensitiveLicenceDocumentSchema,
  type KeygenEnvironmentResource,
  type KeygenLicenceResource,
  type KeygenMachineResource,
  type KeygenPolicyResource,
} from "./schemas";
import { createSensitiveLicenceKey, type SensitiveLicenceKey } from "./sensitive-licence-key";
import { validateKeygenConfiguration } from "./policy-validation";

export interface CreateKeygenLicenceInput {
  readonly plan: LicencePlan;
  readonly provisioningKey: string;
  readonly entitlementId: string;
  readonly owner: LicenceOwnerReference;
  readonly sourceVersion: string;
  readonly expiresAt: string | null;
  readonly maxDevices: number;
  readonly idempotencyKey: string;
}

export interface UpdateKeygenLicenceInput {
  readonly externalLicenceId: string;
  readonly expiresAt: string | null;
  readonly maxDevices: number;
  readonly idempotencyKey: string;
}

export interface CreateCanonicalKeygenLicenceInput {
  readonly plan: LicencePlan;
  readonly provisioningKey: string;
  readonly expiresAt: string | null;
  readonly maxDevices: number;
  readonly idempotencyKey: string;
}

export interface ActivateKeygenMachineInput {
  readonly externalLicenceId: string;
  readonly fingerprintPseudonym: string;
  readonly label: string;
  readonly platform: string;
  readonly architecture: string | null;
  readonly idempotencyKey: string;
}

export interface KeygenMachineProjection {
  readonly externalMachineId: string;
  readonly externalLicenceId: string;
  readonly label: string;
  readonly platform: string | null;
  readonly architecture: string | null;
  readonly activatedAt: string;
  readonly lastSeenAt: string | null;
  readonly updatedAt: string;
}

export interface KeygenConfigurationSnapshot {
  readonly environment: KeygenEnvironmentResource;
  readonly productId: string;
  readonly productName: string;
  readonly productUpdatedAt: string;
  readonly policies: Readonly<Record<LicencePlan, KeygenPolicyResource>>;
}

const LICENCE_FILE_ALGORITHMS = [
  "base64+ed25519",
  "base64+ecdsa-p256",
  "base64+rsa-pss-sha256",
  "base64+rsa-sha256",
] as const;

type UnencryptedLicenceFileAlgorithm = (typeof LICENCE_FILE_ALGORITHMS)[number];

const LICENCE_PROJECTION_FIELDSET = [
  "name",
  "expiry",
  "status",
  "protected",
  "suspended",
  "scheme",
  "strict",
  "floating",
  "maxMachines",
  "metadata",
  "created",
  "updated",
  "account",
  "product",
  "policy",
  "owner",
  "group",
].join(",");
const LICENCE_SENSITIVE_FIELDSET = `${LICENCE_PROJECTION_FIELDSET},key`;

const MUTATION_ATTESTATION_TTL_MS = 5 * 60 * 1_000;

interface KeygenMutationAttestation {
  readonly validatedAt: number;
  readonly expiresAt: number;
  readonly configurationVersion: string;
}

export class KeygenConfigurationNotValidatedError extends Error {
  readonly code = "KEYGEN_CONFIGURATION_NOT_VALIDATED";

  constructor() {
    super("Keygen mutation configuration is absent, stale, or invalid");
    this.name = "KeygenConfigurationNotValidatedError";
  }
}

export class KeygenLicensingGateway {
  readonly #config: KeygenConfig;
  readonly #http: KeygenHttpClient;
  readonly #now: () => Date;
  readonly #mutationAttestation: KeygenMutationAttestation | null;

  constructor(
    config: KeygenConfig,
    http: KeygenHttpClient,
    now: () => Date = () => new Date(),
    mutationAttestation: KeygenMutationAttestation | null = null,
  ) {
    this.#config = config;
    this.#http = http;
    this.#now = now;
    this.#mutationAttestation = mutationAttestation;
  }

  /** The only production path to a mutation-capable gateway. */
  static async createValidated(
    config: KeygenConfig,
    http: KeygenHttpClient,
    now: () => Date = () => new Date(),
  ): Promise<KeygenLicensingGateway> {
    const reader = new KeygenLicensingGateway(config, http, now);
    const snapshot = await reader.readConfiguration();
    const checkedAt = validGatewayNow(now);
    const validation = validateKeygenConfiguration(config, snapshot, checkedAt);
    if (!validation.valid) {
      throw new KeygenConfigurationNotValidatedError();
    }
    const validatedAt = checkedAt.getTime();
    return new KeygenLicensingGateway(config, http, now, {
      validatedAt,
      expiresAt: validatedAt + MUTATION_ATTESTATION_TTL_MS,
      configurationVersion: configurationVersion(snapshot),
    });
  }

  get validatedConfigurationVersion(): string | null {
    return this.#mutationAttestation?.configurationVersion ?? null;
  }

  async readConfiguration(): Promise<KeygenConfigurationSnapshot> {
    const [environmentDocument, productDocument, trial, personal, pro, business] =
      await Promise.all([
        this.#http.request({
          method: "GET",
          path: `/environments/${this.#config.environmentId}`,
          schema: keygenEnvironmentDocumentSchema,
        }),
        this.#http.request({
          method: "GET",
          path: `/products/${this.#config.productId}`,
          schema: keygenProductDocumentSchema,
        }),
        this.#readPolicy("trial"),
        this.#readPolicy("personal"),
        this.#readPolicy("pro"),
        this.#readPolicy("business"),
      ]);

    return {
      environment: environmentDocument.data,
      productId: productDocument.data.id,
      productName: productDocument.data.attributes.name,
      productUpdatedAt: productDocument.data.attributes.updated,
      policies: { trial, personal, pro, business },
    };
  }

  async findLicenceByProvisioningKey(
    provisioningKey: string,
  ): Promise<readonly KeygenLicenceProjection[]> {
    assertOpaqueReference(provisioningKey, "provisioning key");
    const document = await this.#http.request({
      method: "GET",
      path: "/licenses",
      query: {
        "metadata[ipxeaseProvisioningKey]": provisioningKey,
        "page[size]": 2,
        "fields[licenses]": LICENCE_PROJECTION_FIELDSET,
      },
      schema: keygenLicenceListDocumentSchema,
    });
    return Object.freeze(
      document.data.map((licence) => {
        this.#assertLicenceMetadata(licence, {
          ipxeaseProvisioningKey: provisioningKey,
        });
        return this.#projectLicence(licence);
      }),
    );
  }

  async retrieveLicence(externalLicenceId: string): Promise<KeygenLicenceProjection> {
    assertUuid(externalLicenceId, "licence ID");
    const document = await this.#http.request({
      method: "GET",
      path: `/licenses/${externalLicenceId}`,
      query: { "fields[licenses]": LICENCE_PROJECTION_FIELDSET },
      schema: keygenLicenceDocumentSchema,
    });
    this.#assertLicenceId(document.data, externalLicenceId);
    return this.#projectLicence(document.data);
  }

  async retrieveSensitiveLicenceKey(externalLicenceId: string): Promise<SensitiveLicenceKey> {
    assertUuid(externalLicenceId, "licence ID");
    const document = await this.#http.request({
      method: "GET",
      path: `/licenses/${externalLicenceId}`,
      query: { "fields[licenses]": LICENCE_SENSITIVE_FIELDSET },
      schema: keygenSensitiveLicenceDocumentSchema,
    });
    this.#assertLicenceId(document.data, externalLicenceId);
    this.#assertLicenceRelationships(document.data);
    return createSensitiveLicenceKey(document.data.attributes.key);
  }

  async createLicence(input: CreateKeygenLicenceInput): Promise<KeygenLicenceProjection> {
    this.#assertMutationReady();
    assertCreateInput(input);

    return this.#createLicenceResource(input, {
      ipxeaseProvisioningKey: input.provisioningKey,
      ipxeaseEntitlementId: input.entitlementId,
      ipxeaseOwnerKind: input.owner.kind,
      ipxeaseOwnerReference: input.owner.id,
      ipxeaseSourceVersion: input.sourceVersion,
    });
  }

  async createCanonicalProvision(
    input: CreateCanonicalKeygenLicenceInput,
  ): Promise<KeygenLicenceProjection> {
    this.#assertMutationReady();
    assertOpaqueReference(input.provisioningKey, "provisioning key");
    assertOptionalTimestamp(input.expiresAt);
    assertDeviceLimit(input.maxDevices);
    return this.#createLicenceResource(input, {
      ipxeaseProvisioningKey: input.provisioningKey,
    });
  }

  async #createLicenceResource(
    input: CreateCanonicalKeygenLicenceInput,
    metadata: Readonly<Record<string, string>>,
  ): Promise<KeygenLicenceProjection> {
    try {
      const document = await this.#http.request({
        method: "POST",
        path: "/licenses",
        idempotencyKey: input.idempotencyKey,
        query: { "fields[licenses]": LICENCE_PROJECTION_FIELDSET },
        retry: "never",
        body: {
          data: {
            type: "licenses",
            attributes: {
              expiry: input.expiresAt,
              maxMachines: input.maxDevices,
              protected: true,
              metadata,
            },
            relationships: {
              policy: {
                data: {
                  type: "policies",
                  id: keygenPolicyIdForPlan(this.#config, input.plan),
                },
              },
            },
          },
        },
        schema: keygenLicenceDocumentSchema,
      });
      this.#assertLicenceMutationResult(document.data, {
        policyId: keygenPolicyIdForPlan(this.#config, input.plan),
        expiresAt: input.expiresAt,
        maxDevices: input.maxDevices,
        metadata,
      });
      const licence = this.#projectLicence(document.data);
      if (licence.externalPolicyId !== keygenPolicyIdForPlan(this.#config, input.plan)) {
        throw new KeygenRequestError({
          kind: "invalid_configuration",
          status: 200,
          vendorCodes: ["RESOURCE_POLICY_MISMATCH"],
          requestId: null,
          retryable: false,
          retryAfterSeconds: null,
        });
      }
      return licence;
    } catch (error) {
      if (isAmbiguousTransportFailure(error)) {
        throw new KeygenAmbiguousWriteError(error.requestId);
      }
      throw error;
    }
  }

  async updateLicence(input: UpdateKeygenLicenceInput): Promise<KeygenLicenceProjection> {
    this.#assertMutationReady();
    assertUuid(input.externalLicenceId, "licence ID");
    assertDeviceLimit(input.maxDevices);
    assertOptionalTimestamp(input.expiresAt);

    const document = await this.#http.request({
      method: "PATCH",
      path: `/licenses/${input.externalLicenceId}`,
      idempotencyKey: input.idempotencyKey,
      query: { "fields[licenses]": LICENCE_PROJECTION_FIELDSET },
      retry: "safe",
      body: {
        data: {
          type: "licenses",
          id: input.externalLicenceId,
          attributes: {
            expiry: input.expiresAt,
            maxMachines: input.maxDevices,
          },
        },
      },
      schema: keygenLicenceDocumentSchema,
    });
    this.#assertLicenceMutationResult(document.data, {
      externalLicenceId: input.externalLicenceId,
      expiresAt: input.expiresAt,
      maxDevices: input.maxDevices,
    });
    return this.#projectLicence(document.data);
  }

  async suspendLicence(
    externalLicenceId: string,
    idempotencyKey: string,
  ): Promise<KeygenLicenceProjection> {
    return this.#licenceAction(externalLicenceId, "suspend", idempotencyKey);
  }

  async reinstateLicence(
    externalLicenceId: string,
    idempotencyKey: string,
  ): Promise<KeygenLicenceProjection> {
    return this.#licenceAction(externalLicenceId, "reinstate", idempotencyKey);
  }

  async revokeLicence(externalLicenceId: string, idempotencyKey: string): Promise<void> {
    this.#assertMutationReady();
    assertUuid(externalLicenceId, "licence ID");
    try {
      await this.#http.request({
        method: "DELETE",
        path: `/licenses/${externalLicenceId}/actions/revoke`,
        idempotencyKey,
        retry: "safe",
        expectedStatuses: [204, 404],
      });
    } catch (error) {
      if (isAmbiguousTransportFailure(error)) {
        throw new KeygenAmbiguousWriteError(error.requestId);
      }
      throw error;
    }
  }

  async listMachines(externalLicenceId: string): Promise<readonly KeygenMachineProjection[]> {
    assertUuid(externalLicenceId, "licence ID");
    const machines = await this.#listMachineResources(externalLicenceId);
    return Object.freeze(machines.map((machine) => projectMachine(machine, { externalLicenceId })));
  }

  async retrieveMachine(externalMachineId: string): Promise<KeygenMachineProjection> {
    assertUuid(externalMachineId, "machine ID");
    const document = await this.#http.request({
      method: "GET",
      path: `/machines/${externalMachineId}`,
      schema: keygenMachineDocumentSchema,
    });
    if (document.data.id !== externalMachineId) {
      throw resourceMismatch("RESOURCE_ID_MISMATCH");
    }
    const licence = document.data.relationships.license.data;
    if (licence === null || licence.type !== "licenses") {
      throw resourceMismatch("RESOURCE_RELATIONSHIP_MISMATCH");
    }
    return projectMachine(document.data, { externalLicenceId: licence.id });
  }

  async findMachineByFingerprint(
    externalLicenceId: string,
    fingerprint: string,
  ): Promise<readonly KeygenMachineProjection[]> {
    assertUuid(externalLicenceId, "licence ID");
    assertDeviceText(fingerprint, 4_096, "fingerprint");
    const machines = await this.#listMachineResources(externalLicenceId);
    return Object.freeze(
      machines
        .filter((machine) => machine.attributes.fingerprint === fingerprint)
        .map((machine) => projectMachine(machine, { externalLicenceId })),
    );
  }

  async #listMachineResources(
    externalLicenceId: string,
  ): Promise<readonly KeygenMachineResource[]> {
    const document = await this.#http.request({
      method: "GET",
      path: `/licenses/${externalLicenceId}/machines`,
      query: { "page[size]": 100 },
      schema: keygenMachineListDocumentSchema,
    });
    if (document.data.length === 100) {
      throw new KeygenRequestError({
        kind: "invalid_response",
        status: 200,
        vendorCodes: ["PAGINATION_REQUIRED"],
        requestId: null,
        retryable: false,
        retryAfterSeconds: null,
      });
    }
    for (const machine of document.data) {
      assertMachineLicenceRelationship(machine, externalLicenceId);
    }
    return document.data;
  }

  async activateMachine(input: ActivateKeygenMachineInput): Promise<KeygenMachineProjection> {
    this.#assertMutationReady();
    assertUuid(input.externalLicenceId, "licence ID");
    assertFingerprintPseudonym(input.fingerprintPseudonym);
    assertDeviceText(input.label, 255, "label");
    assertDeviceText(input.platform, 255, "platform");
    if (input.architecture !== null) assertDeviceText(input.architecture, 64, "architecture");

    try {
      const document = await this.#http.request({
        method: "POST",
        path: "/machines",
        idempotencyKey: input.idempotencyKey,
        retry: "never",
        body: {
          data: {
            type: "machines",
            attributes: {
              fingerprint: input.fingerprintPseudonym,
              name: input.label,
              platform: input.platform,
              metadata: input.architecture === null ? {} : { architecture: input.architecture },
            },
            relationships: {
              license: {
                data: { type: "licenses", id: input.externalLicenceId },
              },
            },
          },
        },
        schema: keygenMachineDocumentSchema,
      });
      return projectMachine(document.data, {
        externalLicenceId: input.externalLicenceId,
        fingerprint: input.fingerprintPseudonym,
        label: input.label,
        platform: input.platform,
        architecture: input.architecture,
      });
    } catch (error) {
      if (isAmbiguousTransportFailure(error)) {
        throw new KeygenAmbiguousWriteError(error.requestId);
      }
      throw error;
    }
  }

  async deactivateMachine(externalMachineId: string, idempotencyKey: string): Promise<void> {
    this.#assertMutationReady();
    assertUuid(externalMachineId, "machine ID");
    try {
      await this.#http.request({
        method: "DELETE",
        path: `/machines/${externalMachineId}`,
        idempotencyKey,
        retry: "safe",
        expectedStatuses: [204, 404],
      });
    } catch (error) {
      if (isAmbiguousTransportFailure(error)) {
        throw new KeygenAmbiguousWriteError(error.requestId);
      }
      throw error;
    }
  }

  async checkOutLicenceFile(input: {
    readonly externalLicenceId: string;
    readonly ttlSeconds: number;
    readonly notAfter: string;
    readonly idempotencyKey: string;
    readonly algorithm?: UnencryptedLicenceFileAlgorithm;
  }): Promise<SignedLicenceMaterial> {
    this.#assertMutationReady();
    assertUuid(input.externalLicenceId, "licence ID");
    if (
      !Number.isInteger(input.ttlSeconds) ||
      input.ttlSeconds < 3_600 ||
      input.ttlSeconds > 2_592_000
    ) {
      throw new TypeError("Offline licence-file TTL must be between one hour and 30 days");
    }
    const algorithm = input.algorithm ?? "base64+ed25519";
    if (!LICENCE_FILE_ALGORITHMS.includes(algorithm)) {
      throw new TypeError("Unsupported offline licence-file algorithm");
    }
    const now = validGatewayNow(this.#now).getTime();
    const notAfter = Date.parse(input.notAfter);
    const maximumTtlSeconds = Math.floor((notAfter - now) / 1_000);
    if (!Number.isFinite(notAfter) || maximumTtlSeconds < 3_600) {
      throw new TypeError("Offline licence-file entitlement bound is invalid");
    }
    const boundedTtlSeconds = Math.min(input.ttlSeconds, maximumTtlSeconds);

    const document = await this.#http.request({
      method: "POST",
      path: `/licenses/${input.externalLicenceId}/actions/check-out`,
      idempotencyKey: input.idempotencyKey,
      query: {
        ttl: boundedTtlSeconds,
        include: "entitlements,product,policy",
        algorithm,
      },
      retry: "never",
      schema: keygenLicenceFileDocumentSchema,
    });

    const material = document.data.attributes;
    const issuedAt = Date.parse(material.issued);
    const expiresAt = Date.parse(material.expiry);
    if (
      material.algorithm !== algorithm ||
      material.ttl > boundedTtlSeconds ||
      !["entitlements", "product", "policy"].every((relationship) =>
        material.includes.includes(relationship),
      ) ||
      issuedAt > now + 5 * 60 * 1_000 ||
      expiresAt <= now ||
      expiresAt > notAfter ||
      expiresAt > issuedAt + material.ttl * 1_000 + 5 * 60 * 1_000
    ) {
      throw new KeygenRequestError({
        kind: "invalid_response",
        status: 200,
        vendorCodes: ["OFFLINE_MATERIAL_INVALID"],
        requestId: null,
        retryable: false,
        retryAfterSeconds: null,
      });
    }

    return {
      certificate: material.certificate,
      algorithm: material.algorithm,
      includedRelationships: Object.freeze([...material.includes]),
      issuedAt: material.issued,
      expiresAt: material.expiry,
      entitlementEndsAt: new Date(notAfter).toISOString(),
      ttlSeconds: material.ttl,
    };
  }

  async #readPolicy(plan: LicencePlan): Promise<KeygenPolicyResource> {
    const document = await this.#http.request({
      method: "GET",
      path: `/policies/${keygenPolicyIdForPlan(this.#config, plan)}`,
      schema: keygenPolicyDocumentSchema,
    });
    return document.data;
  }

  async #licenceAction(
    externalLicenceId: string,
    action: "suspend" | "reinstate",
    idempotencyKey: string,
  ): Promise<KeygenLicenceProjection> {
    this.#assertMutationReady();
    assertUuid(externalLicenceId, "licence ID");
    try {
      const document = await this.#http.request({
        method: "POST",
        path: `/licenses/${externalLicenceId}/actions/${action}`,
        idempotencyKey,
        query: { "fields[licenses]": LICENCE_PROJECTION_FIELDSET },
        retry: "never",
        schema: keygenLicenceDocumentSchema,
      });
      this.#assertLicenceId(document.data, externalLicenceId);
      const licence = this.#projectLicence(document.data);
      if (licence.suspended !== (action === "suspend")) {
        throw resourceMismatch("RESOURCE_ATTRIBUTE_MISMATCH");
      }
      return licence;
    } catch (error) {
      if (isAmbiguousTransportFailure(error)) {
        throw new KeygenAmbiguousWriteError(error.requestId);
      }
      throw error;
    }
  }

  #projectLicence(resource: KeygenLicenceResource): KeygenLicenceProjection {
    this.#assertLicenceRelationships(resource);
    return {
      externalLicenceId: resource.id,
      externalPolicyId: resource.relationships.policy.data!.id,
      keySuffix: null,
      status: resource.attributes.status,
      suspended: resource.attributes.suspended,
      expiresAt: resource.attributes.expiry,
      maxDevices: resource.attributes.maxMachines ?? 0,
      createdAt: resource.attributes.created,
      updatedAt: resource.attributes.updated,
    };
  }

  #assertLicenceRelationships(resource: KeygenLicenceResource): void {
    if (
      resource.relationships.account.data?.type !== "accounts" ||
      resource.relationships.account.data.id !== this.#config.accountId ||
      resource.relationships.product.data?.type !== "products" ||
      resource.relationships.product.data.id !== this.#config.productId ||
      resource.relationships.policy.data === null ||
      resource.relationships.policy.data.type !== "policies" ||
      !Object.values(this.#config.policyIds).includes(resource.relationships.policy.data.id)
    ) {
      throw new KeygenRequestError({
        kind: "invalid_configuration",
        status: 200,
        vendorCodes: ["RESOURCE_RELATIONSHIP_MISMATCH"],
        requestId: null,
        retryable: false,
        retryAfterSeconds: null,
      });
    }
  }

  #assertMutationReady(): void {
    assertKeygenMutationAllowed(this.#config);
    const attestation = this.#mutationAttestation;
    const now = validGatewayNow(this.#now).getTime();
    if (
      attestation === null ||
      now < attestation.validatedAt - 60_000 ||
      now > attestation.expiresAt
    ) {
      throw new KeygenConfigurationNotValidatedError();
    }
  }

  #assertLicenceId(resource: KeygenLicenceResource, expectedId: string): void {
    if (resource.id !== expectedId) {
      throw resourceMismatch("RESOURCE_ID_MISMATCH");
    }
  }

  #assertLicenceMetadata(
    resource: KeygenLicenceResource,
    expected: Readonly<Record<string, string>>,
  ): void {
    if (
      Object.entries(expected).some(([name, value]) => resource.attributes.metadata[name] !== value)
    ) {
      throw resourceMismatch("RESOURCE_METADATA_MISMATCH");
    }
  }

  #assertLicenceMutationResult(
    resource: KeygenLicenceResource,
    expected: Readonly<{
      externalLicenceId?: string;
      policyId?: string;
      expiresAt: string | null;
      maxDevices: number;
      metadata?: Readonly<Record<string, string>>;
    }>,
  ): void {
    if (expected.externalLicenceId !== undefined) {
      this.#assertLicenceId(resource, expected.externalLicenceId);
    }
    this.#assertLicenceRelationships(resource);
    if (
      (expected.policyId !== undefined &&
        resource.relationships.policy.data?.id !== expected.policyId) ||
      resource.attributes.expiry !== expected.expiresAt ||
      resource.attributes.maxMachines !== expected.maxDevices
    ) {
      throw resourceMismatch("RESOURCE_ATTRIBUTE_MISMATCH");
    }
    if (expected.metadata !== undefined) {
      this.#assertLicenceMetadata(resource, expected.metadata);
    }
  }
}

function projectMachine(
  resource: KeygenMachineResource,
  expected: Readonly<{
    externalLicenceId: string;
    fingerprint?: string;
    label?: string;
    platform?: string;
    architecture?: string | null;
  }>,
): KeygenMachineProjection {
  assertMachineLicenceRelationship(resource, expected.externalLicenceId);
  const licence = resource.relationships.license.data!;
  const architecture = resource.attributes.metadata.architecture;
  const projectedArchitecture =
    typeof architecture === "string" && architecture.length <= 64 ? architecture : null;
  if (
    (expected.fingerprint !== undefined &&
      resource.attributes.fingerprint !== expected.fingerprint) ||
    (expected.label !== undefined && resource.attributes.name !== expected.label) ||
    (expected.platform !== undefined && resource.attributes.platform !== expected.platform) ||
    (expected.architecture !== undefined && projectedArchitecture !== expected.architecture)
  ) {
    throw resourceMismatch("RESOURCE_ATTRIBUTE_MISMATCH");
  }
  return {
    externalMachineId: resource.id,
    externalLicenceId: licence.id,
    label: resource.attributes.name ?? "Device",
    platform: resource.attributes.platform,
    architecture: projectedArchitecture,
    activatedAt: resource.attributes.created,
    lastSeenAt: resource.attributes.lastHeartbeat ?? null,
    updatedAt: resource.attributes.updated,
  };
}

function assertMachineLicenceRelationship(
  resource: KeygenMachineResource,
  expectedLicenceId: string,
): void {
  const licence = resource.relationships.license.data;
  if (licence === null || licence.type !== "licenses" || licence.id !== expectedLicenceId) {
    throw resourceMismatch("RESOURCE_RELATIONSHIP_MISMATCH");
  }
}

function resourceMismatch(
  code:
    | "RESOURCE_ATTRIBUTE_MISMATCH"
    | "RESOURCE_ID_MISMATCH"
    | "RESOURCE_METADATA_MISMATCH"
    | "RESOURCE_RELATIONSHIP_MISMATCH",
): KeygenRequestError {
  return new KeygenRequestError({
    kind: "invalid_response",
    status: 200,
    vendorCodes: [code],
    requestId: null,
    retryable: false,
    retryAfterSeconds: null,
  });
}

function configurationVersion(snapshot: KeygenConfigurationSnapshot): string {
  const versionInput = [
    snapshot.environment.id,
    snapshot.environment.attributes.updated,
    snapshot.productId,
    snapshot.productName,
    snapshot.productUpdatedAt,
    ...LICENCE_PLANS.flatMap((plan) => [
      plan,
      snapshot.policies[plan].id,
      snapshot.policies[plan].attributes.updated,
    ]),
  ].join("\0");
  return `sha256:${createHash("sha256").update(versionInput).digest("hex")}`;
}

function validGatewayNow(now: () => Date): Date {
  const value = now();
  if (!Number.isFinite(value.getTime())) {
    throw new KeygenConfigurationNotValidatedError();
  }
  return value;
}

function assertCreateInput(input: CreateKeygenLicenceInput): void {
  assertOpaqueReference(input.provisioningKey, "provisioning key");
  assertOpaqueReference(input.entitlementId, "entitlement ID");
  assertOpaqueReference(input.owner.id, "owner reference");
  assertOpaqueReference(input.sourceVersion, "source version");
  assertOptionalTimestamp(input.expiresAt);
  assertDeviceLimit(input.maxDevices);
}

function assertUuid(value: string, label: string): void {
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/iu.test(value)) {
    throw new TypeError(`Invalid ${label}`);
  }
}

function assertOpaqueReference(value: string, label: string): void {
  if (!/^[A-Za-z0-9:._-]{1,255}$/u.test(value)) {
    throw new TypeError(`Invalid ${label}`);
  }
}

function assertDeviceLimit(value: number): void {
  if (!Number.isInteger(value) || value < 1 || value > 10_000) {
    throw new TypeError("Invalid device limit");
  }
}

function assertOptionalTimestamp(value: string | null): void {
  if (value !== null && !Number.isFinite(Date.parse(value))) {
    throw new TypeError("Invalid licence expiry");
  }
}

function assertDeviceText(value: string, maximum: number, label: string): void {
  if (value.length < 1 || value.length > maximum || /[\r\n\0]/u.test(value)) {
    throw new TypeError(`Invalid device ${label}`);
  }
}

function assertFingerprintPseudonym(value: string): void {
  if (!/^[A-Za-z0-9_-]{43}$/u.test(value)) {
    throw new TypeError("Invalid device fingerprint pseudonym");
  }
}

function isAmbiguousTransportFailure(error: unknown): error is KeygenRequestError {
  return (
    error instanceof KeygenRequestError &&
    (error.kind === "timeout" || error.kind === "unavailable")
  );
}
