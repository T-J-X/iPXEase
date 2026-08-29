import { describe, expect, it, vi } from "vitest";

import { createSchedulerSignature } from "./scheduler-auth";
import {
  handleScheduledDrain,
  type DurableJobDrainer,
  type SchedulerDependencies,
  type SchedulerLeaseStore,
} from "./scheduler";

const SECRET = "0123456789abcdef0123456789abcdef";

function request(nonce: string): Request {
  const nowSeconds = Math.floor(Date.now() / 1_000);
  const signature = createSchedulerSignature({
    body: "",
    method: "POST",
    nonce,
    path: "/api/internal/jobs/drain",
    secret: SECRET,
    timestamp: nowSeconds,
  });
  return new Request("https://ipxease.test/api/internal/jobs/drain", {
    method: "POST",
    headers: {
      "x-ipxease-nonce": nonce,
      "x-ipxease-signature": signature,
      "x-ipxease-timestamp": String(nowSeconds),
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
      drain: vi.fn<DurableJobDrainer["drain"]>(async () => ({
        processed: 2,
        failed: 0,
        remaining: 0,
      })),
    },
    schedule: (work) => input.work.push(work),
    logWriter: vi.fn<NonNullable<SchedulerDependencies["logWriter"]>>(),
  };
}

describe("scheduled durable job drain", () => {
  it("returns accepted before work runs and records completion afterwards", async () => {
    const work: Array<() => Promise<void>> = [];
    const finish = vi.fn<SchedulerLeaseStore["finish"]>(async () => undefined);
    const drain = vi.fn<DurableJobDrainer["drain"]>(async () => ({
      processed: 2,
      failed: 0,
      remaining: 0,
    }));
    const leaseStore: SchedulerLeaseStore = {
      tryAcquire: vi.fn<SchedulerLeaseStore["tryAcquire"]>(async () => ({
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
    expect(finish).toHaveBeenCalledWith(expect.objectContaining({ outcome: "succeeded" }));
  });

  it("rejects durable nonce replay", async () => {
    const work: Array<() => Promise<void>> = [];
    const seen = new Set<string>();
    const leaseStore: SchedulerLeaseStore = {
      tryAcquire: vi.fn<SchedulerLeaseStore["tryAcquire"]>(async ({ nonceDigest }) => {
        if (seen.has(nonceDigest)) return { status: "replay" as const };
        seen.add(nonceDigest);
        return { status: "acquired" as const, leaseId: "lease-1" };
      }),
      finish: vi.fn<SchedulerLeaseStore["finish"]>(async () => undefined),
    };
    const deps = dependencies({ leaseStore, work });

    expect((await handleScheduledDrain(request("scheduler_nonce_replay_01"), deps)).status).toBe(
      202,
    );
    expect((await handleScheduledDrain(request("scheduler_nonce_replay_01"), deps)).status).toBe(
      409,
    );
    expect(work).toHaveLength(1);
  });

  it("coalesces concurrent triggers against the durable lease", async () => {
    const work: Array<() => Promise<void>> = [];
    let acquired = false;
    const leaseStore: SchedulerLeaseStore = {
      tryAcquire: vi.fn<SchedulerLeaseStore["tryAcquire"]>(async () => {
        if (acquired) return { status: "busy" as const };
        acquired = true;
        return { status: "acquired" as const, leaseId: "lease-1" };
      }),
      finish: vi.fn<SchedulerLeaseStore["finish"]>(async () => undefined),
    };
    const deps = dependencies({ leaseStore, work });

    const [first, second] = await Promise.all([
      handleScheduledDrain(request("scheduler_nonce_concurrent_1"), deps),
      handleScheduledDrain(request("scheduler_nonce_concurrent_2"), deps),
    ]);
    expect([first.status, second.status].toSorted((left, right) => left - right)).toEqual([
      202, 202,
    ]);
    const states = await Promise.all([first.json(), second.json()]);
    expect(
      states.map((state) => state.status).toSorted((left, right) => left.localeCompare(right)),
    ).toEqual(["accepted", "already_running"]);
    expect(work).toHaveLength(1);
  });

  it("rejects an unsigned trigger without touching durable state", async () => {
    const leaseStore: SchedulerLeaseStore = {
      tryAcquire: vi.fn<SchedulerLeaseStore["tryAcquire"]>(),
      finish: vi.fn<SchedulerLeaseStore["finish"]>(),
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

  it("rejects a non-empty body before authentication or durable state", async () => {
    const leaseStore: SchedulerLeaseStore = {
      tryAcquire: vi.fn<SchedulerLeaseStore["tryAcquire"]>(),
      finish: vi.fn<SchedulerLeaseStore["finish"]>(),
    };
    const response = await handleScheduledDrain(
      new Request("https://ipxease.test/api/internal/jobs/drain", {
        method: "POST",
        headers: { "content-length": "0" },
        body: "unexpected",
      }),
      dependencies({ leaseStore, work: [] }),
    );

    expect(response.status).toBe(400);
    expect(leaseStore.tryAcquire).not.toHaveBeenCalled();
  });

  it("fails closed when the durable lease store is unavailable", async () => {
    const leaseStore: SchedulerLeaseStore = {
      tryAcquire: vi.fn<SchedulerLeaseStore["tryAcquire"]>(async () => {
        throw new Error("database unavailable");
      }),
      finish: vi.fn<SchedulerLeaseStore["finish"]>(),
    };

    const response = await handleScheduledDrain(
      request("scheduler_nonce_lease_unavailable_1"),
      dependencies({ leaseStore, work: [] }),
    );
    expect(response.status).toBe(503);
  });

  it("records failed drain outcomes and tolerates lease-finalisation failure", async () => {
    const work: Array<() => Promise<void>> = [];
    const finish = vi.fn<SchedulerLeaseStore["finish"]>(async () => {
      throw new Error("finish unavailable");
    });
    const leaseStore: SchedulerLeaseStore = {
      tryAcquire: vi.fn<SchedulerLeaseStore["tryAcquire"]>(async () => ({
        status: "acquired" as const,
        leaseId: "lease-failed-drain",
      })),
      finish,
    };
    const drain = vi.fn<DurableJobDrainer["drain"]>(async () => ({
      processed: 2,
      failed: 1,
      remaining: 3,
    }));
    const deps = dependencies({ leaseStore, drainer: { drain }, work });

    expect(
      (await handleScheduledDrain(request("scheduler_nonce_failed_drain_1"), deps)).status,
    ).toBe(202);
    await work[0]?.();

    expect(finish).toHaveBeenCalledWith(expect.objectContaining({ outcome: "failed" }));
    expect(deps.logWriter).toHaveBeenCalledWith(
      expect.stringContaining('"event":"job_lease_finish_failed"'),
    );
    expect(deps.logWriter).toHaveBeenCalledWith(expect.stringContaining('"outcome":"failed"'));
  });

  it("releases the durable lease when local scheduling throws", async () => {
    const finish = vi.fn<SchedulerLeaseStore["finish"]>(async () => undefined);
    const leaseStore: SchedulerLeaseStore = {
      tryAcquire: vi.fn<SchedulerLeaseStore["tryAcquire"]>(async () => ({
        status: "acquired" as const,
        leaseId: "lease-schedule-failed",
      })),
      finish,
    };
    const deps: SchedulerDependencies = {
      ...dependencies({ leaseStore, work: [] }),
      schedule: () => {
        throw new Error("scheduler unavailable");
      },
    };

    const response = await handleScheduledDrain(request("scheduler_nonce_schedule_failed_1"), deps);
    expect(response.status).toBe(503);
    expect(finish).toHaveBeenCalledWith(expect.objectContaining({ outcome: "failed" }));
  });
});
