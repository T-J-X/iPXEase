// integration-seam: local/test-only inbox. It rejects non-synthetic recipients.
import type {
  EmailDeliveryOutcome,
  EmailDeliveryRequest,
  EmailDeliveryTransport,
} from "../model/delivery";

export interface FakeInboxMessage extends EmailDeliveryRequest {
  readonly providerId: string;
}

export class FakeInbox implements EmailDeliveryTransport {
  readonly #messages: FakeInboxMessage[] = [];
  readonly #providerIdByDedupeKey = new Map<string, string>();
  readonly #suppressed = new Set<string>();
  #outageFailuresRemaining = 0;

  async send(request: EmailDeliveryRequest): Promise<EmailDeliveryOutcome> {
    if (!request.recipient.toLocaleLowerCase("en-GB").endsWith("@example.invalid")) {
      return {
        status: "rejected",
        code: "fake_inbox_requires_synthetic_recipient",
        providerStatusCode: null,
        retryable: false,
      };
    }

    if (this.#suppressed.has(request.recipient.toLocaleLowerCase("en-GB"))) {
      return {
        status: "rejected",
        code: "recipient_suppressed",
        providerStatusCode: 422,
        retryable: false,
      };
    }

    if (this.#outageFailuresRemaining > 0) {
      this.#outageFailuresRemaining -= 1;
      return {
        status: "rejected",
        code: "application_error",
        providerStatusCode: 503,
        retryable: true,
      };
    }

    const existingProviderId = this.#providerIdByDedupeKey.get(request.dedupeKey);
    if (existingProviderId !== undefined) {
      return { status: "sent", providerId: existingProviderId };
    }

    const providerId = `fake-email-${this.#messages.length + 1}`;
    this.#messages.push({ ...request, providerId });
    this.#providerIdByDedupeKey.set(request.dedupeKey, providerId);
    return { status: "sent", providerId };
  }

  messages(): readonly FakeInboxMessage[] {
    return this.#messages.map((message) => ({ ...message }));
  }

  failNextAttempts(count: number): void {
    if (!Number.isInteger(count) || count < 0) {
      throw new RangeError("Fake inbox failure count must be a non-negative integer.");
    }
    this.#outageFailuresRemaining = count;
  }

  suppress(recipient: string): void {
    this.#suppressed.add(recipient.toLocaleLowerCase("en-GB"));
  }

  clear(): void {
    this.#messages.length = 0;
    this.#providerIdByDedupeKey.clear();
    this.#suppressed.clear();
    this.#outageFailuresRemaining = 0;
  }
}

export function createFakeInbox(): FakeInbox {
  return new FakeInbox();
}
