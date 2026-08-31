// integration-seam: test-only fake for W13/W15-W18/W21 consumers.
import type { EmailIntent } from "@/contracts/email";

import type { EmailIntentOutbox, EnqueueEmailIntentResult } from "../public/enqueue-email-intent";

export class FakeEmailOutbox implements EmailIntentOutbox {
  readonly #intents: EmailIntent[] = [];
  readonly #dedupeKey: (intent: EmailIntent) => string;

  constructor(options: { readonly dedupeKey?: (intent: EmailIntent) => string } = {}) {
    this.#dedupeKey = options.dedupeKey ?? ((intent) => intent.dedupeKeyDigest);
  }

  async enqueue(intent: EmailIntent): Promise<EnqueueEmailIntentResult> {
    const existingIndex = this.#intents.findIndex(
      (existing) => this.#dedupeKey(existing) === this.#dedupeKey(intent),
    );
    if (existingIndex >= 0) {
      return { deduplicated: true, outboxJobId: `fake-email-job-${existingIndex + 1}` };
    }

    this.#intents.push(intent);
    return { deduplicated: false, outboxJobId: `fake-email-job-${this.#intents.length}` };
  }

  intents(): readonly EmailIntent[] {
    return [...this.#intents];
  }

  clear(): void {
    this.#intents.length = 0;
  }
}

export function createFakeEmailOutbox(
  options: { readonly dedupeKey?: (intent: EmailIntent) => string } = {},
): FakeEmailOutbox {
  return new FakeEmailOutbox(options);
}
