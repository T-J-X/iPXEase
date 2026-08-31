import type { EmailIntent } from "@/contracts/email";
import { describe, expect, it } from "vitest";

import { createEmailIntentEnqueuer } from "../public/enqueue-email-intent";
import { testOnlyCanonicalString } from "./canonical-email-contract";
import { createFakeEmailOutbox } from "./fake-email-outbox";

const occurredAt = testOnlyCanonicalString<EmailIntent["occurredAt"]>("2026-08-29T09:00:00.000Z");
const locale = testOnlyCanonicalString<EmailIntent["locale"]>("en-GB");
const dedupeKeyDigest = testOnlyCanonicalString<EmailIntent["dedupeKeyDigest"]>("c".repeat(64));

function intent(id: string): EmailIntent {
  return {
    id: testOnlyCanonicalString<EmailIntent["id"]>(id),
    kind: "password_changed",
    recipient: { address: "recipient@example.invalid" },
    locale,
    occurredAt,
    dedupeKeyDigest,
    presentation: {},
  };
}

describe("fake email outbox", () => {
  it("deduplicates distinct intent objects by the canonical digest", async () => {
    const outbox = createFakeEmailOutbox();
    const enqueue = createEmailIntentEnqueuer(outbox);

    await expect(enqueue(intent("0198f5ab-cc80-7000-8000-000000000020"))).resolves.toEqual({
      deduplicated: false,
      outboxJobId: "fake-email-job-1",
    });
    await expect(enqueue(intent("0198f5ab-cc80-7000-8000-000000000021"))).resolves.toEqual({
      deduplicated: true,
      outboxJobId: "fake-email-job-1",
    });
    expect(outbox.intents()).toHaveLength(1);
  });
});
