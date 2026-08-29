import type {
  AuditEventId,
  JobId,
  OperationId,
  RequestId,
  UUID,
  WebhookEventId,
} from "../../shared";
import type { IdGenerator } from "../id-generator";

export class SequenceIdGenerator implements IdGenerator {
  private sequence = 0;

  public uuid(): UUID {
    this.sequence += 1;
    const suffix = this.sequence.toString(16).padStart(12, "0");
    // The template is a syntactically valid deterministic UUIDv7 fixture.
    // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- checked UUID fixture construction
    return `018f0000-0000-7000-8000-${suffix}` as UUID;
  }

  public requestId(): RequestId {
    // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- UUID subtype branding
    return this.uuid() as RequestId;
  }

  public operationId(): OperationId {
    // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- UUID subtype branding
    return this.uuid() as OperationId;
  }

  public auditEventId(): AuditEventId {
    // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- UUID subtype branding
    return this.uuid() as AuditEventId;
  }

  public webhookEventId(): WebhookEventId {
    // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- UUID subtype branding
    return this.uuid() as WebhookEventId;
  }

  public jobId(): JobId {
    // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- UUID subtype branding
    return this.uuid() as JobId;
  }
}
