import "server-only";

import type { AuthProblemResult } from "../public/action-result";
import type { AllowedAuthEndpoint } from "./route-policy";

export type BetterAuthHttpAuthorization =
  Readonly<{ allowed: true }> | Readonly<{ allowed: false; result: AuthProblemResult }>;

export interface BetterAuthHttpRuntime {
  /** Applies W07 transport, rate-limit, principal and step-up policy. */
  authorize(request: Request, endpoint: AllowedAuthEndpoint): Promise<BetterAuthHttpAuthorization>;
  handle(request: Request): Promise<Response>;
}

/** Enabled only with the reviewed C1 auth-storage/composition adapter. */
async function loadIntegratedBetterAuthHttpRuntime(): Promise<BetterAuthHttpRuntime | null> {
  return null;
}

export async function getBetterAuthHttpRuntime(): Promise<BetterAuthHttpRuntime | null> {
  return loadIntegratedBetterAuthHttpRuntime();
}
