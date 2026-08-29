// integration-seam: Phase A test-only doubles for W05 gateway interfaces.
import type { EmailIntent, EmailSendResult, IsoDateTime } from "./canonical-email-contract";

export interface EmailGateway {
  send(intent: EmailIntent): Promise<EmailSendResult>;
}

export interface Clock {
  now(): IsoDateTime;
}
