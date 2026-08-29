import "server-only";

import { createRequestId } from "@/lib/observability/request-id";
import { mapSecurityFailure, problemActionResult } from "@/lib/security/safe-problem";

import type { AuthApplication } from "./application";

/**
 * Production composition never installs mutable request dependencies in module
 * scope. C1 supplies the shared database pool, but not an adapter that can
 * satisfy W13's recoverable action-grant and TOTP/recovery ceremony contracts
 * without a schema change. The runtime therefore fails closed instead of
 * using an in-memory identity, a second pool, or a non-atomic store.
 */
async function loadIntegratedAuthApplication(): Promise<AuthApplication | null> {
  return null;
}

async function unavailable() {
  return problemActionResult(mapSecurityFailure("dependency_unavailable", createRequestId()));
}

export async function getAuthApplication(): Promise<AuthApplication> {
  const application = await loadIntegratedAuthApplication();
  if (application !== null) return application;

  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- the proxy deliberately supplies a closed unavailable implementation for every action until the reviewed C1 auth-storage adapter lands
  return new Proxy(Object.freeze({}), {
    get(_target, property) {
      if (property === "then") return undefined;
      if (property === "resolveCurrentPrincipal") {
        return async () =>
          Object.freeze({
            state: "degraded" as const,
            requestId: createRequestId(),
          });
      }
      if (
        property === "resolveCurrentAuthenticatedPrincipal" ||
        property === "resolveCurrentOrganisationFreshAuth" ||
        property === "resolveCurrentTrustedRequestNetwork"
      ) {
        return async () =>
          Object.freeze({
            state: "degraded" as const,
            requestId: createRequestId(),
          });
      }
      if (property === "resolveOrganisationActorContext") {
        return async () => null;
      }
      if (property === "consumeEmailVerificationReference") {
        return async () =>
          Object.freeze({
            state: "unavailable" as const,
            destination: "/verify-email" as const,
          });
      }
      if (property === "exchangePasswordResetReference") {
        return async () =>
          Object.freeze({
            state: "unavailable" as const,
            destination: "/reset-password" as const,
          });
      }
      return unavailable;
    },
  }) as AuthApplication;
}
