import type { EmailIntent, EmailSendResult } from "../../email";
import type { IsoDateTime } from "../../shared";
import type { EmailGateway } from "../email";

export class FakeEmailGateway implements EmailGateway {
  public readonly sent: EmailIntent[] = [];
  private readonly dedupe = new Set<string>();

  public constructor(private readonly acceptedAt: IsoDateTime) {}

  public async send(intent: EmailIntent): Promise<EmailSendResult> {
    const key = `${intent.kind}:${intent.dedupeKeyDigest}`;
    if (this.dedupe.has(key)) return { status: "deduplicated" };
    if (intent.expiresAt && intent.expiresAt <= this.acceptedAt) {
      return { status: "expired" };
    }

    this.dedupe.add(key);
    this.sent.push(intent);
    return {
      status: "accepted",
      providerMessageId: `fake-email-${this.sent.length}`,
      acceptedAt: this.acceptedAt,
    };
  }
}
