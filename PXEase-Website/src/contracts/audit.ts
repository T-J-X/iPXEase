import type { AuthSecurityEventKind } from "./auth";
import type {
  AuditEventId,
  IsoDateTime,
  JsonValue,
  OrganizationId,
  RequestId,
  SessionId,
  UserId,
} from "./shared";

export const AUDIT_OUTCOMES = ["succeeded", "denied", "failed", "pending"] as const;
export type AuditOutcome = (typeof AUDIT_OUTCOMES)[number];

export type AuditActor =
  | Readonly<{
      kind: "user";
      userId: UserId;
      sessionId?: SessionId;
      activeOrganizationId?: OrganizationId;
    }>
  | Readonly<{ kind: "system"; component: string }>
  | Readonly<{
      kind: "provider";
      provider: "paddle" | "keygen" | "better_auth";
    }>;

export interface AuditTarget {
  readonly type: string;
  readonly opaqueId?: string;
}

export interface AuditEvent {
  readonly id: AuditEventId;
  readonly occurredAt: IsoDateTime;
  readonly requestId: RequestId;
  readonly actor: AuditActor;
  readonly action: string;
  readonly target: AuditTarget;
  readonly outcome: AuditOutcome;
  readonly reasonCode?: string;
  readonly securityEventKind?: AuthSecurityEventKind;
  readonly context?: Readonly<Record<string, JsonValue>>;
}
