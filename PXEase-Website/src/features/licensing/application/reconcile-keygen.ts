import { enforceLicensingServerOnly } from "../server/only";
enforceLicensingServerOnly();

import type { KeygenLicenceProjection } from "../domain/licensing-types";
import { KeygenRequestError } from "../server/keygen/errors";
import type { KeygenMachineProjection } from "../server/keygen/gateway";

export interface KeygenReconciliationGateway {
  retrieveLicence(externalLicenceId: string): Promise<KeygenLicenceProjection>;
  listMachines(externalLicenceId: string): Promise<readonly KeygenMachineProjection[]>;
}

export interface KeygenReconciliationStore {
  /** Returns a monotonically newer per-licence fencing token. */
  acquireFence(externalLicenceId: string): Promise<string>;
  applyAuthoritativeSnapshot(input: {
    readonly fenceToken: string;
    readonly externalLicenceId: string;
    readonly licence: KeygenLicenceProjection;
    readonly machines: readonly KeygenMachineProjection[];
    readonly reconciledAt: string;
    readonly reason: "webhook" | "scheduled" | "ambiguous_write";
    /** Reject older fences and non-monotonic vendor updatedAt values. */
  }): Promise<"applied" | "stale_fence">;
  markVendorRevoked(input: {
    readonly fenceToken: string;
    readonly externalLicenceId: string;
    readonly reconciledAt: string;
    readonly reason: "webhook" | "scheduled" | "ambiguous_write";
  }): Promise<"applied" | "stale_fence">;
}

export async function reconcileKeygenLicence(
  dependencies: Readonly<{
    gateway: KeygenReconciliationGateway;
    store: KeygenReconciliationStore;
    now: () => Date;
  }>,
  input: Readonly<{
    externalLicenceId: string;
    reason: "webhook" | "scheduled" | "ambiguous_write";
  }>,
): Promise<"reconciled" | "revoked" | "stale_fence"> {
  const fenceToken = await dependencies.store.acquireFence(input.externalLicenceId);
  let licence: KeygenLicenceProjection;
  try {
    licence = await dependencies.gateway.retrieveLicence(input.externalLicenceId);
  } catch (error) {
    if (error instanceof KeygenRequestError && error.kind === "not_found") {
      const applied = await dependencies.store.markVendorRevoked({
        fenceToken,
        externalLicenceId: input.externalLicenceId,
        reconciledAt: dependencies.now().toISOString(),
        reason: input.reason,
      });
      return applied === "applied" ? "revoked" : "stale_fence";
    }
    throw error;
  }

  const machines = await dependencies.gateway.listMachines(input.externalLicenceId);
  const applied = await dependencies.store.applyAuthoritativeSnapshot({
    fenceToken,
    externalLicenceId: input.externalLicenceId,
    licence,
    machines,
    reconciledAt: dependencies.now().toISOString(),
    reason: input.reason,
  });
  return applied === "applied" ? "reconciled" : "stale_fence";
}
