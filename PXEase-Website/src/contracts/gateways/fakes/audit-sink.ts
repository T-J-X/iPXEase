import type { AuditEvent } from "../../audit";
import type { AuditSink } from "../audit-sink";

export class FakeAuditSink implements AuditSink {
  public readonly events: AuditEvent[] = [];

  public async append(event: AuditEvent): Promise<void> {
    this.events.push(event);
  }
}
