import type { ReadinessProbe } from "./health";

/**
 * Phase A intentionally has no shallow substitutes. Phase B must replace this
 * empty set with real W02/W05 producer probes through the integration patch.
 */
export function getReadinessProbes(): readonly ReadinessProbe[] {
  return [];
}
