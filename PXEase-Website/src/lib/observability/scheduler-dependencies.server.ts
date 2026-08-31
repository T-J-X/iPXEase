import type { SchedulerDependencies } from "./scheduler";

/** Phase B integration point for W05's durable outbox/reconciliation producers. */
export function getSchedulerDependencies(): SchedulerDependencies | null {
  return null;
}
