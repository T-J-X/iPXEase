import { describe, expect, it, vi } from "vitest";

import { CircuitBreaker, CircuitOpenError, executeWithRetry } from "./resilience";

async function failDependency(): Promise<never> {
  throw new Error("vendor down");
}

describe("retry policy", () => {
  it("retries a classified read with bounded full jitter", async () => {
    const operation = vi
      .fn<({ attempt }: { attempt: number }) => Promise<string>>()
      .mockRejectedValueOnce(new Error("temporary"))
      .mockResolvedValue("ok");
    const delays: number[] = [];

    await expect(
      executeWithRetry(({ attempt }) => operation({ attempt }), {
        kind: "read",
        policy: {
          maxAttempts: 3,
          baseDelayMs: 100,
          maxDelayMs: 1_000,
          timeoutMs: 500,
        },
        random: () => 0.5,
        shouldRetry: () => true,
        sleep: async (delay) => {
          delays.push(delay);
        },
      }),
    ).resolves.toBe("ok");

    expect(operation).toHaveBeenCalledTimes(2);
    expect(delays).toEqual([50]);
  });

  it("never retries an idempotent write without an opaque key", async () => {
    const operation = vi.fn<() => Promise<string>>(async () => "unexpected");
    await expect(
      executeWithRetry(operation, {
        kind: "idempotent-write",
        policy: {
          maxAttempts: 2,
          baseDelayMs: 10,
          maxDelayMs: 20,
          timeoutMs: 100,
        },
        shouldRetry: () => true,
      }),
    ).rejects.toThrow(/idempotency key/);
    expect(operation).not.toHaveBeenCalled();
  });

  it("stops when a failure is not retryable", async () => {
    const operation = vi.fn<() => Promise<never>>(async () => {
      throw new Error("permanent");
    });
    await expect(
      executeWithRetry(operation, {
        kind: "read",
        policy: {
          maxAttempts: 5,
          baseDelayMs: 10,
          maxDelayMs: 50,
          timeoutMs: 100,
        },
        shouldRetry: () => false,
      }),
    ).rejects.toThrow("permanent");
    expect(operation).toHaveBeenCalledOnce();
  });
});

describe("circuit breaker", () => {
  it("opens, rejects, then permits one half-open proof", async () => {
    let now = 1_000;
    const states: string[] = [];
    const breaker = new CircuitBreaker({
      failureThreshold: 2,
      openForMs: 500,
      now: () => now,
      onStateChange: (state) => states.push(state),
    });
    await expect(breaker.execute(failDependency)).rejects.toThrow("vendor down");
    await expect(breaker.execute(failDependency)).rejects.toThrow("vendor down");
    expect(breaker.state).toBe("open");
    await expect(breaker.execute(async () => "no")).rejects.toBeInstanceOf(CircuitOpenError);

    now += 501;
    await expect(breaker.execute(async () => "recovered")).resolves.toBe("recovered");
    expect(breaker.state).toBe("closed");
    expect(states).toEqual(["open", "half-open", "closed"]);
  });

  it("does not let an observability callback replace the dependency failure", async () => {
    const breaker = new CircuitBreaker({
      failureThreshold: 1,
      openForMs: 500,
      onStateChange: () => {
        throw new Error("telemetry callback failed");
      },
    });
    await expect(
      breaker.execute(async () => {
        throw new Error("original dependency failure");
      }),
    ).rejects.toThrow("original dependency failure");
    expect(breaker.state).toBe("open");
  });
});
