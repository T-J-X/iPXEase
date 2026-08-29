import type { AuditEvent } from "../audit";

export interface AuditSink {
  append(event: AuditEvent): Promise<void>;
}
