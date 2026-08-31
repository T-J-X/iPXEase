import { describe, expect, it } from "vitest";

import { runReadinessChecks, type ReadinessProbe } from "./health";

function probe(
  name: string,
  importance: ReadinessProbe["importance"],
  check: ReadinessProbe["check"],
  timeoutMs = 50,
): ReadinessProbe {
  return { name, importance, check, timeoutMs };
}

describe("readiness checks", () => {
  it("fails closed when no real producer probes are integrated", async () => {
    await expect(runReadinessChecks([])).resolves.toMatchObject({
      status: "not-ready",
      required: { healthy: 0, total: 0 },
    });
  });

  it("is degraded when required checks pass and an advisory check fails", async () => {
    const result = await runReadinessChecks([
      probe("database", "required", async () => "healthy"),
      probe("durable-jobs", "advisory", async () => {
        throw new Error("injected queue fault");
      }),
    ]);

    expect(result.status).toBe("degraded");
    expect(result.required).toEqual({ healthy: 1, total: 1 });
    expect(result.advisory).toEqual({ healthy: 0, total: 1 });
    expect(result.checks[1]).toMatchObject({
      outcome: "unhealthy",
      reason: "failed",
    });
  });

  it.each(["database", "storage", "email", "vendor"])(
    "reports not-ready for a required %s fault",
    async (name) => {
      const result = await runReadinessChecks([
        probe(name, "required", async () => {
          throw new Error("fault injection");
        }),
      ]);
      expect(result.status).toBe("not-ready");
      expect(result.checks[0]).toMatchObject({
        outcome: "unhealthy",
        reason: "failed",
      });
    },
  );

  it("aborts and fails a check that exceeds its bounded timeout", async () => {
    let aborted = false;
    const result = await runReadinessChecks([
      probe(
        "database",
        "required",
        (signal) =>
          new Promise(() => {
            signal.addEventListener("abort", () => {
              aborted = true;
            });
          }),
        1,
      ),
    ]);

    expect(result.status).toBe("not-ready");
    expect(result.checks[0]?.reason).toBe("timed-out");
    expect(aborted).toBe(true);
  });
});
