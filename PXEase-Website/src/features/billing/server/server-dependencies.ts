import type { BillingDependencies } from "../application/ports";

const dependenciesKey = Symbol.for("ipxease.billing.dependencies.v1");

type BillingDependenciesGlobal = typeof globalThis & {
  [dependenciesKey]?: BillingDependencies;
};

/** Installed by the server composition root after W03/W05/W07 producers exist. */
export function installBillingDependencies(
  dependencies: BillingDependencies,
): void {
  const target = globalThis as BillingDependenciesGlobal;
  if (
    target[dependenciesKey] !== undefined &&
    target[dependenciesKey] !== dependencies
  ) {
    throw new Error("Billing dependencies are already installed");
  }
  target[dependenciesKey] = dependencies;
}

export function requireBillingDependencies(): BillingDependencies {
  const dependencies = (globalThis as BillingDependenciesGlobal)[
    dependenciesKey
  ];
  if (dependencies === undefined) {
    throw new Error(
      "Billing dependencies have not been installed by the server composition root",
    );
  }
  return dependencies;
}

export function resetBillingDependenciesForTests(): void {
  delete (globalThis as BillingDependenciesGlobal)[dependenciesKey];
}
