import { describe, expect, it, vi } from "vitest";

import { createSchedulerSignature } from "./scheduler-auth";
import {
  handleScheduledDrain,
  type DurableJobDrainer,
  type SchedulerDependencies,
  type SchedulerLeaseStore,
} from "./scheduler";

const SECRET = "0123456789abcdef0123456789abcdef";
const NOW_SECONDS = Math.floor(Date.now() / 1_000);

function request(nonce: string): Request {
  const signature = createSchedulerSignature({
    body: "",
    method: "POST",
    nonce,
    path: "/api/internal/jobs/drain",
    secret: SECRET,
    timestamp: NOW_SECONDS,
  });
  return new Request("https://ipxease.test/api/internal/jobs/drain", {
    method: "POST",
    headers: {
      "x-ipxease-nonce": nonce,
      "x-ipxease-signature": signature,
      "x-ipxease-timestamp": String(NOW_SECONDS),
    },
  });
}

function dependencies(input: {
  leaseStore: SchedulerLeaseStore;
  drainer?: DurableJobDrainer;
  work: Array<() => Promise<void>>;
}): SchedulerDependencies {
  return {
    secret: SECRET,
    leaseStore: input.leaseStore,
    drainer: input.drainer ?? {
      drain: vi.fn(async () => ({ processed: 2, failed: 0, remaining: 0 })),
    },
    schedule: (work) => input.work.push(work),
    logWriter: vi.fn(),
  };
}

describe("scheduled durable job drain", () => {
  it("returns accepted before work runs and records completion afterwards", async () => {
    const work: Array<() => Promise<void>> = [];
    const finish = vi.fn(async () => undefined);
    const drain = vi.fn(async () => ({
      processed: 2,
      failed: 0,
      remaining: 0,
    }));
    const leaseStore: SchedulerLeaseStore = {
      tryAcquire: vi.fn(async () => ({
        status: "acquired" as const,
        leaseId: "lease-1",
      })),
      finish,
    };

    const response = await handleScheduledDrain(
      request("scheduler_nonce_accepted_1"),
      dependencies({ leaseStore, drainer: { drain }, work }),
    );

    expect(response.status).toBe(202);
    await expect(response.json()).resolves.toMatchObject({
      status: "accepted",
    });
    expect(drain).not.toHaveBeenCalled();
    expect(work).toHaveLength(1);

    await work[0]?.();
    expect(drain).toHaveBeenCalledOnce();
    expect(finish).toHaveBeenCalledWith(
      expect.objectContaining({ outcome: "succeeded" }),
    );
  });

  it("rejects durable nonce replay", async () => {
    const work: Array<() => Promise<void>> = [];
    const seen = new Set<string>();
    const leaseStore: SchedulerLeaseStore = {
      tryAcquire: vi.fn(async ({ nonceDigest }) => {
        if (seen.has(nonceDigest)) return { status: "replay" as const };
        seen.add(nonceDigest);
        return { status: "acquired" as const, leaseId: "lease-1" };
      }),
      finish: vi.fn(async () => undefined),
    };
    const deps = dependencies({ leaseStore, work });

    expect(
      (await handleScheduledDrain(request("scheduler_nonce_replay_01"), deps))
        .status,
    ).toBe(202);
    expect(
      (await handleScheduledDrain(request("scheduler_nonce_replay_01"), deps))
        .status,
    ).toBe(409);
    expect(work).toHaveLength(1);
  });

  it("coalesces concurrent triggers against the durable lease", async () => {
    const work: Array<() => Promise<void>> = [];
    let acquired = false;
    const leaseStore: SchedulerLeaseStore = {
      tryAcquire: vi.fn(async () => {
        if (acquired) return { status: "busy" as const };
        acquired = true;
        return { status: "acquired" as const, leaseId: "lease-1" };
      }),
      finish: vi.fn(async () => undefined),
    };
    const deps = dependencies({ leaseStore, work });

    const [first, second] = await Promise.all([
      handleScheduledDrain(request("scheduler_nonce_concurrent_1"), deps),
      handleScheduledDrain(request("scheduler_nonce_concurrent_2"), deps),
    ]);
    expect([first.status, second.status].sort()).toEqual([202, 202]);
    const states = await Promise.all([first.json(), second.json()]);
    expect(states.map((state) => state.status).sort()).toEqual([
      "accepted",
      "already_running",
    ]);
    expect(work).toHaveLength(1);
  });

  it("rejects an unsigned trigger without touching durable state", async () => {
    const leaseStore: SchedulerLeaseStore = {
      tryAcquire: vi.fn(),
      finish: vi.fn(),
    };
    const response = await handleScheduledDrain(
      new Request("https://ipxease.test/api/internal/jobs/drain", {
        method: "POST",
      }),
      dependencies({ leaseStore, work: [] }),
    );
    expect(response.status).toBe(401);
    expect(leaseStore.tryAcquire).not.toHaveBeenCalled();
  });
});
