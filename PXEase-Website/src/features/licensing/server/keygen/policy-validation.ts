import { enforceLicensingServerOnly } from "../only";
enforceLicensingServerOnly();

import { LICENCE_PLANS, type LicencePlan } from "../../domain/licensing-types";
import type { KeygenConfigurationSnapshot } from "./gateway";
import type { KeygenConfig } from "./config";
import type { KeygenPolicyResource } from "./schemas";

export interface KeygenConfigurationDrift {
  readonly severity: "blocking" | "advisory";
  readonly plan: LicencePlan | null;
  readonly field: string;
  readonly expected: string;
  readonly actual: string;
}

export interface KeygenConfigurationValidation {
  readonly valid: boolean;
  readonly drifts: readonly KeygenConfigurationDrift[];
  readonly checkedAt: string;
}

const EXPECTATIONS: Readonly<
  Record<
    LicencePlan,
    Readonly<{
      maxMachines: number;
      duration: "none" | "positive" | number;
      requireVersionScope: boolean;
      expirationBasis: string;
      machineUniquenessStrategy: string;
    }>
  >
> = {
  trial: {
    maxMachines: 1,
    duration: 1_209_600,
    requireVersionScope: false,
    expirationBasis: "FROM_FIRST_ACTIVATION",
    machineUniquenessStrategy: "UNIQUE_PER_POLICY",
  },
  personal: {
    maxMachines: 2,
    duration: "none",
    requireVersionScope: true,
    expirationBasis: "FROM_CREATION",
    machineUniquenessStrategy: "UNIQUE_PER_POLICY",
  },
  pro: {
    maxMachines: 5,
    duration: "positive",
    requireVersionScope: false,
    expirationBasis: "FROM_CREATION",
    machineUniquenessStrategy: "UNIQUE_PER_POLICY",
  },
  business: {
    maxMachines: 10,
    duration: "positive",
    requireVersionScope: false,
    expirationBasis: "FROM_CREATION",
    machineUniquenessStrategy: "UNIQUE_PER_POLICY",
  },
};

export function validateKeygenConfiguration(
  config: KeygenConfig,
  snapshot: KeygenConfigurationSnapshot,
  now: Date = new Date(),
): KeygenConfigurationValidation {
  const drifts: KeygenConfigurationDrift[] = [];

  compare(drifts, null, "environment.id", config.environmentId, snapshot.environment.id);
  compare(
    drifts,
    null,
    "environment.code",
    config.environmentCode,
    snapshot.environment.attributes.code,
  );
  compare(
    drifts,
    null,
    "environment.isolationStrategy",
    "ISOLATED",
    snapshot.environment.attributes.isolationStrategy,
  );
  compare(drifts, null, "product.id", config.productId, snapshot.productId);
  compare(drifts, null, "product.name", "IPXEase", snapshot.productName);

  for (const plan of LICENCE_PLANS) {
    validatePolicy(drifts, plan, snapshot.policies[plan], config);
  }

  return Object.freeze({
    valid: !drifts.some((drift) => drift.severity === "blocking"),
    drifts: Object.freeze(drifts),
    checkedAt: now.toISOString(),
  });
}

function validatePolicy(
  drifts: KeygenConfigurationDrift[],
  plan: LicencePlan,
  policy: KeygenPolicyResource,
  config: KeygenConfig,
): void {
  const expected = EXPECTATIONS[plan];
  compare(drifts, plan, "id", config.policyIds[plan], policy.id);
  compare(
    drifts,
    plan,
    "product.type",
    "products",
    policy.relationships.product.data?.type ?? "null",
  );
  compare(
    drifts,
    plan,
    "product.id",
    config.productId,
    policy.relationships.product.data?.id ?? "null",
  );
  compare(
    drifts,
    plan,
    "maxMachines",
    String(expected.maxMachines),
    String(policy.attributes.maxMachines),
  );
  compare(drifts, plan, "strict", "true", String(policy.attributes.strict));
  compare(drifts, plan, "protected", "true", String(policy.attributes.protected));
  compare(drifts, plan, "floating", "false", String(policy.attributes.floating));
  compare(drifts, plan, "requireCheckIn", "false", String(policy.attributes.requireCheckIn));
  compare(drifts, plan, "overageStrategy", "NO_OVERAGE", policy.attributes.overageStrategy);
  compare(
    drifts,
    plan,
    "expirationStrategy",
    "REVOKE_ACCESS",
    policy.attributes.expirationStrategy,
  );
  compare(
    drifts,
    plan,
    "requireVersionScope",
    String(expected.requireVersionScope),
    String(policy.attributes.requireVersionScope),
  );

  if (expected.duration === "none") {
    compare(drifts, plan, "duration", "null", String(policy.attributes.duration));
  } else if (expected.duration === "positive") {
    if (policy.attributes.duration === null || policy.attributes.duration <= 0) {
      compare(drifts, plan, "duration", "positive seconds", String(policy.attributes.duration));
    }
  } else {
    compare(
      drifts,
      plan,
      "duration",
      String(expected.duration),
      String(policy.attributes.duration),
    );
  }

  compare(
    drifts,
    plan,
    "expirationBasis",
    expected.expirationBasis,
    policy.attributes.expirationBasis,
  );
  compare(
    drifts,
    plan,
    "machineUniquenessStrategy",
    expected.machineUniquenessStrategy,
    policy.attributes.machineUniquenessStrategy,
  );
  compare(
    drifts,
    plan,
    "authenticationStrategy",
    "TOKEN",
    policy.attributes.authenticationStrategy,
  );
  if (plan === "business" && policy.attributes.scheme === null) {
    drifts.push({
      severity: "advisory",
      plan,
      field: "scheme",
      expected: "reviewed signing scheme for optional offline material",
      actual: "null (checkout must explicitly select an algorithm)",
    });
  }
}

function compare(
  drifts: KeygenConfigurationDrift[],
  plan: LicencePlan | null,
  field: string,
  expected: string,
  actual: string,
): void {
  if (expected !== actual) {
    drifts.push({ severity: "blocking", plan, field, expected, actual });
  }
}
