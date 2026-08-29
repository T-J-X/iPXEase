import { describe, expect, it } from "vitest";

import { createFakeInbox } from "../__fixtures__/fake-inbox";
import type { RenderedEmail } from "../model/delivery";
import {
  drainOneEmailJob,
  type EmailFailureState,
  type EmailOutboxState,
  type EmailRetryState,
  type EmailSentState,
} from "./email-outbox-processor";
import { EMAIL_MAX_DELIVERY_ATTEMPTS } from "./retry-policy";

interface Job {
  readonly attempt: number;
  readonly dedupeKey: string;
  readonly expiresAt: Date | null;
  readonly recipient: string;
}

class State implements EmailOutboxState<Job> {
  job: Job | null;
  suppressed = false;
  expiredAt?: Date;
  failed?: EmailFailureState;
  retry?: EmailRetryState;
  sent?: EmailSentState;
  markedSuppressed = false;

  constructor(initialJob: Job | null) {
    this.job = initialJob;
  }

  async claimNext(): Promise<Job | null> {
    const claimedJob = this.job;
    this.job = null;
    return claimedJob;
  }
  attempt(claimedJob: Job): number {
    return claimedJob.attempt;
  }
  dedupeKey(claimedJob: Job): string {
    return claimedJob.dedupeKey;
  }
  expiresAt(claimedJob: Job): Date | null {
    return claimedJob.expiresAt;
  }
  async isSuppressed(): Promise<boolean> {
    return this.suppressed;
  }
  async markExpired(_job: Job, at: Date): Promise<void> {
    this.expiredAt = at;
  }
  async markFailed(_job: Job, result: EmailFailureState): Promise<void> {
    this.failed = result;
  }
  async markRetry(_job: Job, result: EmailRetryState): Promise<void> {
    this.retry = result;
  }
  async markSent(_job: Job, result: EmailSentState): Promise<void> {
    this.sent = result;
  }
  async markSuppressed(): Promise<void> {
    this.markedSuppressed = true;
  }
  recipient(claimedJob: Job): string {
    return claimedJob.recipient;
  }
}

const now = new Date("2026-08-29T09:00:00.000Z");
const rendered: RenderedEmail = {
  category: "essential",
  templateId: "test",
  subject: "Safe subject",
  preheader: "Safe preheader",
  html: "<html><body><h1>Safe message</h1></body></html>",
  text: "Safe message",
};

function job(overrides: Partial<Job> = {}): Job {
  return {
    attempt: 1,
    dedupeKey: "email/security-event/opaque-1",
    expiresAt: new Date(now.getTime() + 60 * 60 * 1_000),
    recipient: "person@example.invalid",
    ...overrides,
  };
}

describe("email outbox processor", () => {
  it("returns empty without rendering or contacting a transport", async () => {
    const state = new State(null);
    const inbox = createFakeInbox();
    let renderCount = 0;

    await expect(
      drainOneEmailJob({
        clock: { now: () => now },
        jitter: () => 0.5,
        render: async () => {
          renderCount += 1;
          return rendered;
        },
        state,
        transport: inbox,
      }),
    ).resolves.toEqual({ status: "empty" });

    expect(renderCount).toBe(0);
    expect(inbox.messages()).toHaveLength(0);
  });

  it("fails a corrupt durable expiry before rendering or delivery", async () => {
    const state = new State(job({ expiresAt: new Date(Number.NaN) }));
    const inbox = createFakeInbox();

    await expect(
      drainOneEmailJob({
        clock: { now: () => now },
        jitter: () => 0.5,
        render: async () => rendered,
        state,
        transport: inbox,
      }),
    ).resolves.toEqual({ status: "failed", code: "invalid_job_expiry" });

    expect(state.failed).toEqual({
      code: "invalid_job_expiry",
      failedAt: now,
      providerStatusCode: null,
    });
    expect(inbox.messages()).toHaveLength(0);
  });

  it("records provider ID and deduplicates repeated provider calls", async () => {
    const inbox = createFakeInbox();
    const first = new State(job());
    const second = new State(job());
    const dependencies = (state: State) => ({
      clock: { now: () => now },
      jitter: () => 0.5,
      render: async () => rendered,
      state,
      transport: inbox,
    });

    await expect(drainOneEmailJob(dependencies(first))).resolves.toEqual({
      status: "sent",
      providerId: "fake-email-1",
    });
    await expect(drainOneEmailJob(dependencies(second))).resolves.toEqual({
      status: "sent",
      providerId: "fake-email-1",
    });
    expect(inbox.messages()).toHaveLength(1);
    expect(first.sent?.providerId).toBe("fake-email-1");
  });

  it("expires a job before rendering or delivery", async () => {
    const state = new State(job({ expiresAt: now }));
    const inbox = createFakeInbox();
    const result = await drainOneEmailJob({
      clock: { now: () => now },
      jitter: () => 0.5,
      render: async () => rendered,
      state,
      transport: inbox,
    });

    expect(result.status).toBe("expired");
    expect(state.expiredAt).toEqual(now);
    expect(inbox.messages()).toHaveLength(0);
  });

  it("honours suppression before delivery", async () => {
    const state = new State(job());
    state.suppressed = true;
    const inbox = createFakeInbox();
    const result = await drainOneEmailJob({
      clock: { now: () => now },
      jitter: () => 0.5,
      render: async () => rendered,
      state,
      transport: inbox,
    });

    expect(result.status).toBe("suppressed");
    expect(state.markedSuppressed).toBe(true);
    expect(inbox.messages()).toHaveLength(0);
  });

  it.each([
    { recipient: "not-an-address" },
    { dedupeKey: "recipient@example.invalid" },
    { attempt: 0 },
    { attempt: 7 },
  ] satisfies readonly Partial<Job>[])(
    "fails an invalid durable job payload before delivery: %j",
    async (overrides) => {
      const state = new State(job(overrides));
      const inbox = createFakeInbox();
      const result = await drainOneEmailJob({
        clock: { now: () => now },
        jitter: () => 0.5,
        render: async () => rendered,
        state,
        transport: inbox,
      });

      expect(result).toEqual({ status: "failed", code: "invalid_job_payload" });
      expect(state.failed?.code).toBe("invalid_job_payload");
      expect(inbox.messages()).toHaveLength(0);
    },
  );

  it("schedules a bounded retry for a transient outage", async () => {
    const state = new State(job());
    const inbox = createFakeInbox();
    inbox.failNextAttempts(1);
    const result = await drainOneEmailJob({
      clock: { now: () => now },
      jitter: () => 0.5,
      render: async () => rendered,
      state,
      transport: inbox,
    });

    expect(result).toEqual({
      status: "retry_scheduled",
      nextAttemptAt: new Date(now.getTime() + 30_000),
    });
    expect(state.retry).toMatchObject({
      attempt: 2,
      code: "application_error",
    });
  });

  it("retries a durable security notice without inventing an expiry", async () => {
    const state = new State(job({ expiresAt: null }));
    const inbox = createFakeInbox();
    inbox.failNextAttempts(1);

    await expect(
      drainOneEmailJob({
        clock: { now: () => now },
        jitter: () => 0.5,
        render: async () => rendered,
        state,
        transport: inbox,
      }),
    ).resolves.toEqual({
      status: "retry_scheduled",
      nextAttemptAt: new Date(now.getTime() + 30_000),
    });
  });

  it("fails closed when rendering repeats recipient PII", async () => {
    const state = new State(job());
    const result = await drainOneEmailJob({
      clock: { now: () => now },
      jitter: () => 0.5,
      render: async () => ({ ...rendered, text: "person@example.invalid" }),
      state,
      transport: createFakeInbox(),
    });

    expect(result).toEqual({
      status: "failed",
      code: "render_policy_rejected",
    });
    expect(state.failed?.code).toBe("render_policy_rejected");
  });

  it("converts a thrown transport outage into a bounded retry", async () => {
    const state = new State(job());

    await expect(
      drainOneEmailJob({
        clock: { now: () => now },
        jitter: () => 0.5,
        render: async () => rendered,
        state,
        transport: {
          async send() {
            throw new Error("synthetic transport outage");
          },
        },
      }),
    ).resolves.toEqual({
      status: "retry_scheduled",
      nextAttemptAt: new Date(now.getTime() + 30_000),
    });

    expect(state.retry).toMatchObject({
      attempt: 2,
      code: "application_error",
      providerStatusCode: null,
    });
  });

  it("fails a retryable provider response after the final durable attempt", async () => {
    const state = new State(job({ attempt: EMAIL_MAX_DELIVERY_ATTEMPTS }));

    await expect(
      drainOneEmailJob({
        clock: { now: () => now },
        jitter: () => 0.5,
        render: async () => rendered,
        state,
        transport: {
          async send() {
            return {
              status: "rejected" as const,
              code: "rate_limit_exceeded",
              providerStatusCode: 429,
              retryable: true,
            };
          },
        },
      }),
    ).resolves.toEqual({ status: "failed", code: "rate_limit_exceeded" });

    expect(state.retry).toBeUndefined();
    expect(state.failed).toEqual({
      code: "rate_limit_exceeded",
      failedAt: now,
      providerStatusCode: 429,
    });
  });

  it("expires a claimed job when its retry window closes during delivery", async () => {
    const completedAt = new Date(now.getTime() + 1_000);
    const state = new State(job({ expiresAt: completedAt }));
    let clockReads = 0;

    await expect(
      drainOneEmailJob({
        clock: {
          now: () => {
            clockReads += 1;
            return clockReads === 1 ? now : completedAt;
          },
        },
        jitter: () => 0.5,
        render: async () => rendered,
        state,
        transport: {
          async send() {
            return {
              status: "rejected" as const,
              code: "application_error",
              providerStatusCode: null,
              retryable: true,
            };
          },
        },
      }),
    ).resolves.toEqual({ status: "expired" });

    expect(state.expiredAt).toEqual(completedAt);
    expect(state.retry).toBeUndefined();
  });
});
