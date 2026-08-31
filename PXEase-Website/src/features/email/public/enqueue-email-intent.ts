import type { EmailIntent } from "@/contracts/email";

export interface EnqueueEmailIntentResult {
  readonly deduplicated: boolean;
  readonly outboxJobId: string;
}

/**
 * Narrow durable-write port. W05 supplies the PostgreSQL implementation and
 * commits it in the producer's local transaction.
 */
export interface EmailIntentOutbox {
  enqueue(intent: EmailIntent): Promise<EnqueueEmailIntentResult>;
}

export type EnqueueEmailIntent = (intent: EmailIntent) => Promise<EnqueueEmailIntentResult>;

export function createEmailIntentEnqueuer(outbox: EmailIntentOutbox): EnqueueEmailIntent {
  return (intent) => enqueueEmailIntent(outbox, intent);
}

export async function enqueueEmailIntent(
  outbox: EmailIntentOutbox,
  intent: EmailIntent,
): Promise<EnqueueEmailIntentResult> {
  return outbox.enqueue(intent);
}

export type { EmailIntent } from "@/contracts/email";
