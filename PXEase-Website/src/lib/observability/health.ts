export type ReadinessImportance = "advisory" | "required";
export type ReadinessProbeOutcome = "healthy" | "unhealthy";

export interface ReadinessProbe {
  /** Internal-only stable name. It must never be returned by a public endpoint. */
  readonly name: string;
  readonly importance: ReadinessImportance;
  readonly timeoutMs: number;
  readonly check: (signal: AbortSignal) => Promise<ReadinessProbeOutcome>;
}

export interface ReadinessCheckResult {
  readonly name: string;
  readonly importance: ReadinessImportance;
  readonly outcome: ReadinessProbeOutcome;
  readonly reason: "completed" | "failed" | "timed-out";
  readonly durationMs: number;
}

export interface ReadinessResult {
  readonly status: "degraded" | "not-ready" | "ready";
  readonly checks: readonly ReadinessCheckResult[];
  readonly required: { readonly healthy: number; readonly total: number };
  readonly advisory: { readonly healthy: number; readonly total: number };
}

function normalizedTimeout(value: number): number {
  if (!Number.isFinite(value)) return 1_000;
  return Math.min(10_000, Math.max(1, Math.floor(value)));
}

async function runProbe(
  probe: ReadinessProbe,
  now: () => number,
): Promise<ReadinessCheckResult> {
  const startedAt = now();
  const controller = new AbortController();
  const timeoutMs = normalizedTimeout(probe.timeoutMs);
  let timer: ReturnType<typeof setTimeout> | undefined;

  try {
    const timeout = new Promise<"timed-out">((resolve) => {
      timer = setTimeout(() => {
        controller.abort("readiness-timeout");
        resolve("timed-out");
      }, timeoutMs);
    });

    const result = await Promise.race([
      Promise.resolve()
        .then(() => probe.check(controller.signal))
        .then((outcome): "healthy" | "unhealthy" =>
          outcome === "healthy" ? "healthy" : "unhealthy",
        )
        .catch(() => "failed" as const),
      timeout,
    ]);

    return {
      name: probe.name,
      importance: probe.importance,
      outcome: result === "healthy" ? "healthy" : "unhealthy",
      reason:
        result === "timed-out"
          ? "timed-out"
          : result === "failed"
            ? "failed"
            : "completed",
      durationMs: Math.max(0, Math.round(now() - startedAt)),
    };
  } finally {
    if (timer) clearTimeout(timer);
  }
}

function count(
  checks: readonly ReadinessCheckResult[],
  importance: ReadinessImportance,
): { healthy: number; total: number } {
  const selected = checks.filter((check) => check.importance === importance);
  return {
    healthy: selected.filter((check) => check.outcome === "healthy").length,
    total: selected.length,
  };
}

export async function runReadinessChecks(
  probes: readonly ReadinessProbe[],
  now: () => number = () => performance.now(),
): Promise<ReadinessResult> {
  const checks = await Promise.all(probes.map((probe) => runProbe(probe, now)));
  const required = count(checks, "required");
  const advisory = count(checks, "advisory");

  // An empty registry is an incomplete integration, never evidence of readiness.
  const status =
    required.total === 0 || required.healthy !== required.total
      ? "not-ready"
      : advisory.healthy !== advisory.total
        ? "degraded"
        : "ready";

  return { status, checks, required, advisory };
}
