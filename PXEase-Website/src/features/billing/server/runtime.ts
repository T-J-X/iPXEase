import type { BillingApplication } from "../application/billing-application";

const runtimeKey = Symbol.for("ipxease.billing.application.v1");
const securityKey = Symbol.for("ipxease.billing.http-security.v1");

export interface BillingHttpSecurity {
  /** W07 composition: auth context, same-origin/CSRF, and route-scoped rate limits. */
  protect(
    request: Request,
    options: { scope: string; mutation: boolean },
  ): Promise<void>;
}

type BillingRuntimeGlobal = typeof globalThis & {
  [runtimeKey]?: BillingApplication;
  [securityKey]?: BillingHttpSecurity;
};

/**
 * Installed once by the W00/W01 server composition root. Tests install only an
 * in-memory application from the test-owned subtree.
 */
export function installBillingApplication(
  application: BillingApplication,
): void {
  const target = globalThis as BillingRuntimeGlobal;
  if (target[runtimeKey] !== undefined && target[runtimeKey] !== application) {
    throw new Error("Billing application is already installed");
  }
  target[runtimeKey] = application;
}

export function requireBillingApplication(): BillingApplication {
  const application = (globalThis as BillingRuntimeGlobal)[runtimeKey];
  if (application === undefined) {
    throw new Error(
      "Billing application has not been installed by the server composition root",
    );
  }
  return application;
}

export function installBillingHttpSecurity(
  security: BillingHttpSecurity,
): void {
  const target = globalThis as BillingRuntimeGlobal;
  if (target[securityKey] !== undefined && target[securityKey] !== security) {
    throw new Error("Billing HTTP security is already installed");
  }
  target[securityKey] = security;
}

export function requireBillingHttpSecurity(): BillingHttpSecurity {
  const security = (globalThis as BillingRuntimeGlobal)[securityKey];
  if (security === undefined) {
    throw new Error(
      "Billing HTTP security has not been installed by the server composition root",
    );
  }
  return security;
}

/** Test-only cleanup hook. Production code must never call this function. */
export function resetBillingApplicationForTests(): void {
  delete (globalThis as BillingRuntimeGlobal)[runtimeKey];
  delete (globalThis as BillingRuntimeGlobal)[securityKey];
}
