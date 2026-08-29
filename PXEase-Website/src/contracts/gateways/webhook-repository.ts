import type {
  PersistWebhookEventCommand,
  PersistWebhookEventResult,
  WebhookEventRecord,
} from "../jobs";
import type { WebhookEventId } from "../shared";

export interface WebhookRepository {
  persist(command: PersistWebhookEventCommand): Promise<PersistWebhookEventResult>;
  getById(id: WebhookEventId): Promise<WebhookEventRecord | undefined>;
}
