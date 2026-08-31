import type {
  EmailDeliveryRequest,
  EmailDeliveryTransport,
  RenderedEmail,
} from "../model/delivery";
import { assertRecipientNotRepeated } from "../security/rendered-email-policy";
import { assertIdempotencyKey, assertRecipientAddress } from "../security/presentation-values";
import { canRetryEmail, EMAIL_MAX_DELIVERY_ATTEMPTS, emailRetryDelayMs } from "./retry-policy";

export interface EmailOutboxState<Job> {
  /**
   * Claim and commit a lease before returning. The claim must atomically
   * advance the canonical zero-based stored counter and return the 1-based
   * delivery attempt. Do not retain a transaction.
   */
  claimNext(now: Date): Promise<Job | null>;
  /** Current 1-based delivery attempt returned by `claimNext`. */
  attempt(job: Job): number;
  dedupeKey(job: Job): string;
  expiresAt(job: Job): Date | null;
  isSuppressed(recipient: string): Promise<boolean>;
  markExpired(job: Job, at: Date): Promise<void>;
  markFailed(job: Job, result: EmailFailureState): Promise<void>;
  markRetry(job: Job, result: EmailRetryState): Promise<void>;
  markSent(job: Job, result: EmailSentState): Promise<void>;
  markSuppressed(job: Job, at: Date): Promise<void>;
  recipient(job: Job): string;
}

export interface EmailSentState {
  readonly providerId: string;
  readonly sentAt: Date;
}

export interface EmailRetryState {
  readonly attempt: number;
  readonly code: string;
  readonly nextAttemptAt: Date;
  readonly providerStatusCode: number | null;
}

export interface EmailFailureState {
  readonly code: string;
  readonly failedAt: Date;
  readonly providerStatusCode: number | null;
}

export type EmailOutboxDrainResult =
  | { readonly status: "empty" }
  | { readonly status: "expired" }
  | { readonly status: "failed"; readonly code: string }
  | { readonly status: "retry_scheduled"; readonly nextAttemptAt: Date }
  | { readonly status: "sent"; readonly providerId: string }
  | { readonly status: "suppressed" };

export interface EmailOutboxProcessorDependencies<Job> {
  readonly clock: { now(): Date };
  readonly jitter: () => number;
  readonly render: (job: Job) => Promise<RenderedEmail>;
  readonly state: EmailOutboxState<Job>;
  readonly transport: EmailDeliveryTransport;
}

export async function drainOneEmailJob<Job>(
  dependencies: EmailOutboxProcessorDependencies<Job>,
): Promise<EmailOutboxDrainResult> {
  const claimedAt = dependencies.clock.now();
  const job = await dependencies.state.claimNext(claimedAt);
  if (job === null) return { status: "empty" };

  const expiresAt = dependencies.state.expiresAt(job);
  if (expiresAt !== null && !Number.isFinite(expiresAt.getTime())) {
    await dependencies.state.markFailed(job, {
      code: "invalid_job_expiry",
      failedAt: claimedAt,
      providerStatusCode: null,
    });
    return { status: "failed", code: "invalid_job_expiry" };
  }
  if (expiresAt !== null && expiresAt.getTime() <= claimedAt.getTime()) {
    await dependencies.state.markExpired(job, claimedAt);
    return { status: "expired" };
  }

  const recipient = dependencies.state.recipient(job);
  const dedupeKey = dependencies.state.dedupeKey(job);
  const attempt = dependencies.state.attempt(job);
  try {
    assertRecipientAddress(recipient);
    assertIdempotencyKey(dedupeKey);
    if (!Number.isInteger(attempt) || attempt < 1 || attempt > EMAIL_MAX_DELIVERY_ATTEMPTS) {
      throw new RangeError("Email delivery attempt is outside the permitted range.");
    }
  } catch {
    await dependencies.state.markFailed(job, {
      code: "invalid_job_payload",
      failedAt: claimedAt,
      providerStatusCode: null,
    });
    return { status: "failed", code: "invalid_job_payload" };
  }

  if (await dependencies.state.isSuppressed(recipient)) {
    await dependencies.state.markSuppressed(job, claimedAt);
    return { status: "suppressed" };
  }

  let rendered: RenderedEmail;
  try {
    rendered = await dependencies.render(job);
    assertRecipientNotRepeated(rendered, recipient);
  } catch {
    await dependencies.state.markFailed(job, {
      code: "render_policy_rejected",
      failedAt: dependencies.clock.now(),
      providerStatusCode: null,
    });
    return { status: "failed", code: "render_policy_rejected" };
  }

  const request: EmailDeliveryRequest = { ...rendered, dedupeKey, recipient };
  const outcome = await safelySend(dependencies.transport, request);
  const completedAt = dependencies.clock.now();

  if (outcome.status === "sent") {
    await dependencies.state.markSent(job, {
      providerId: outcome.providerId,
      sentAt: completedAt,
    });
    return { status: "sent", providerId: outcome.providerId };
  }

  if (outcome.retryable && canRetryEmail(attempt)) {
    if (expiresAt !== null && completedAt.getTime() >= expiresAt.getTime()) {
      await dependencies.state.markExpired(job, completedAt);
      return { status: "expired" };
    }

    const proposedRetryAt =
      completedAt.getTime() + emailRetryDelayMs(attempt, dependencies.jitter());
    const retryAt = new Date(
      expiresAt === null ? proposedRetryAt : Math.min(proposedRetryAt, expiresAt.getTime()),
    );
    await dependencies.state.markRetry(job, {
      attempt: attempt + 1,
      code: outcome.code,
      nextAttemptAt: retryAt,
      providerStatusCode: outcome.providerStatusCode,
    });
    return { status: "retry_scheduled", nextAttemptAt: retryAt };
  }

  await dependencies.state.markFailed(job, {
    code: outcome.code,
    failedAt: completedAt,
    providerStatusCode: outcome.providerStatusCode,
  });
  return { status: "failed", code: outcome.code };
}

async function safelySend(transport: EmailDeliveryTransport, request: EmailDeliveryRequest) {
  try {
    return await transport.send(request);
  } catch {
    return {
      status: "rejected" as const,
      code: "application_error",
      providerStatusCode: null,
      retryable: true,
    };
  }
}
