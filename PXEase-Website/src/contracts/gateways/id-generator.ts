import type { AuditEventId, JobId, OperationId, RequestId, UUID, WebhookEventId } from "../shared";

export interface IdGenerator {
  uuid(): UUID;
  requestId(): RequestId;
  operationId(): OperationId;
  auditEventId(): AuditEventId;
  webhookEventId(): WebhookEventId;
  jobId(): JobId;
}
