import { getRuntimeDatabaseClient } from "@/server/composition/database";

import type { ReadinessProbe } from "./health";

async function checkRuntimeDatabase(signal: AbortSignal): Promise<"healthy" | "unhealthy"> {
  try {
    if (signal.aborted) return "unhealthy";

    const query = getRuntimeDatabaseClient().sql<{ readonly ready: number }[]>`
      select 1::integer as ready
    `;
    const cancel = () => query.cancel();
    signal.addEventListener("abort", cancel, { once: true });

    try {
      if (signal.aborted) {
        query.cancel();
        return "unhealthy";
      }
      const rows = await query;
      return !signal.aborted && rows[0]?.ready === 1 ? "healthy" : "unhealthy";
    } finally {
      signal.removeEventListener("abort", cancel);
    }
  } catch {
    return "unhealthy";
  }
}

const PROBES: readonly ReadinessProbe[] = Object.freeze([
  Object.freeze({
    name: "database",
    importance: "required",
    timeoutMs: 2_000,
    check: checkRuntimeDatabase,
  }),
]);

/** Returns only real bounded probes; missing configuration fails closed in the probe. */
export function getReadinessProbes(): readonly ReadinessProbe[] {
  return PROBES;
}
