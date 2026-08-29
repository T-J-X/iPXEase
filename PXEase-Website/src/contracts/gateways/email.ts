import type { EmailIntent, EmailSendResult } from "../email";

export interface EmailGateway {
  send(intent: EmailIntent): Promise<EmailSendResult>;
}
