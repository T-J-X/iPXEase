import "server-only";

import type {
  OrganisationAggregateVersion,
  OrganisationConsequenceRevision,
  OrganisationRole,
} from "@/contracts/organisations";
import type { OrganisationMemberLicensingImpact } from "@/contracts/licensing";

import { getOrganisationActorContext } from "./organisation-context";
import type { OrganisationActorContext } from "./models";

export type AssignableOrganisationRole = Exclude<OrganisationRole, "owner">;

export interface OrganisationSummaryRecord {
  readonly id: string;
  readonly name: string;
  readonly slug: string;
}

export interface OrganisationMemberRecord {
  readonly id: string;
  readonly userId: string;
  readonly displayName: string;
  readonly email: string;
  readonly role: OrganisationRole;
  readonly joinedAt: Date;
  /** Present only on an authorised, live tenant snapshot used for member-removal review. */
  readonly removalImpact?: OrganisationMemberLicensingImpact;
}

export interface OrganisationInvitationRecord {
  readonly id: string;
  readonly email: string;
  readonly role: AssignableOrganisationRole;
  readonly expiresAt: Date;
}

export interface OrganisationSnapshotRecord {
  readonly id: string;
  readonly name: string;
  readonly slug: string;
  readonly aggregateVersion: OrganisationAggregateVersion;
  readonly consequenceRevision: OrganisationConsequenceRevision;
  readonly members: readonly OrganisationMemberRecord[];
  readonly invitations: readonly OrganisationInvitationRecord[];
  readonly limits: Readonly<{ memberLimit: number; activeMacLimit: number }>;
  readonly activeMacCount: number;
}

export type OrganisationGatewayFailureReason =
  | "conflict"
  | "expired"
  | "forbidden"
  | "invalid-state"
  | "limit-reached"
  | "not-found"
  | "recipient-mismatch"
  | "replayed"
  | "stale"
  | "unavailable";

export type OrganisationGatewayResult<Value> =
  | Readonly<{ ok: true; value: Value }>
  | Readonly<{
      ok: false;
      reason: OrganisationGatewayFailureReason;
      retryable?: boolean;
    }>;

export interface OrganisationAuditIntent {
  readonly action: string;
  readonly actorUserId: string;
  readonly organisationId?: string;
  readonly targetType: "organisation" | "invitation" | "member";
  readonly targetId?: string;
  readonly result: "success" | "blocked";
  readonly reasonCode: string;
  readonly requestId: string;
  readonly occurredAt: Date;
}

export interface OrganisationSecurityNotificationIntent {
  readonly recipientPolicy: string;
  readonly organisationId?: string;
  readonly requestId: string;
  readonly occurredAt: Date;
  readonly [key: string]: unknown;
}

export interface BetterAuthOrganisationGateway {
  listForCurrentUser(
    actor: OrganisationActorContext,
  ): Promise<OrganisationGatewayResult<readonly OrganisationSummaryRecord[]>>;
  getForMember(
    actor: OrganisationActorContext,
    organisationId: string,
  ): Promise<OrganisationGatewayResult<OrganisationSnapshotRecord>>;
  canCreate(
    actor: OrganisationActorContext,
  ): Promise<OrganisationGatewayResult<{ allowed: boolean }>>;
  createForCurrentUser(input: {
    readonly actor: OrganisationActorContext;
    readonly name: string;
    readonly slug: string;
    readonly idempotencyKey: string;
    readonly audit: OrganisationAuditIntent;
  }): Promise<OrganisationGatewayResult<OrganisationSummaryRecord>>;
  setActive(input: {
    readonly actor: OrganisationActorContext;
    readonly organisationId: string;
    readonly audit: OrganisationAuditIntent;
  }): Promise<OrganisationGatewayResult<OrganisationSummaryRecord>>;
  update(input: {
    readonly actor: OrganisationActorContext;
    readonly organisationId: string;
    readonly name: string;
    readonly expectedAggregateVersion: OrganisationAggregateVersion;
    readonly idempotencyKey: string;
    readonly audit: OrganisationAuditIntent;
  }): Promise<OrganisationGatewayResult<OrganisationSnapshotRecord>>;
  invite(input: {
    readonly actor: OrganisationActorContext;
    readonly organisationId: string;
    readonly email: string;
    readonly role: AssignableOrganisationRole;
    readonly idempotencyKey: string;
    readonly audit: OrganisationAuditIntent;
    readonly notification: OrganisationSecurityNotificationIntent;
  }): Promise<OrganisationGatewayResult<{ invitationId: string }>>;
  resendInvitation(input: {
    readonly actor: OrganisationActorContext;
    readonly organisationId: string;
    readonly invitationId: string;
    readonly idempotencyKey: string;
    readonly audit: OrganisationAuditIntent;
    readonly notification: OrganisationSecurityNotificationIntent;
  }): Promise<OrganisationGatewayResult<{ invitationId: string }>>;
  revokeInvitation(input: {
    readonly actor: OrganisationActorContext;
    readonly organisationId: string;
    readonly invitationId: string;
    readonly idempotencyKey: string;
    readonly audit: OrganisationAuditIntent;
    readonly notification: OrganisationSecurityNotificationIntent;
  }): Promise<OrganisationGatewayResult<void>>;
  acceptInvitation(input: {
    readonly actor: OrganisationActorContext;
    /**
     * Untrusted purpose-bound browser reference. The integrated adapter must
     * atomically consume it before using the resolved persisted invitation ID.
     */
    readonly invitationReference: string;
    readonly idempotencyKey: string;
    readonly audit: Omit<OrganisationAuditIntent, "organisationId">;
    readonly notification: Omit<OrganisationSecurityNotificationIntent, "organisationId">;
  }): Promise<
    OrganisationGatewayResult<{
      organisationId: string;
      organisationName: string;
    }>
  >;
}

async function loadIntegratedOrganisationGateway(): Promise<BetterAuthOrganisationGateway | null> {
  return null;
}

function unavailable<Value>(): OrganisationGatewayResult<Value> {
  return Object.freeze({ ok: false, reason: "unavailable", retryable: true });
}

const unavailableGatewayValue: BetterAuthOrganisationGateway = {
  async listForCurrentUser() {
    return unavailable();
  },
  async getForMember() {
    return unavailable();
  },
  async canCreate() {
    return unavailable();
  },
  async createForCurrentUser() {
    return unavailable();
  },
  async setActive() {
    return unavailable();
  },
  async update() {
    return unavailable();
  },
  async invite() {
    return unavailable();
  },
  async resendInvitation() {
    return unavailable();
  },
  async revokeInvitation() {
    return unavailable();
  },
  async acceptInvitation() {
    return unavailable();
  },
};
const unavailableGateway = Object.freeze(unavailableGatewayValue);

const configuredGateway: BetterAuthOrganisationGateway = {
  async listForCurrentUser(actor) {
    return ((await loadIntegratedOrganisationGateway()) ?? unavailableGateway).listForCurrentUser(
      actor,
    );
  },
  async getForMember(actor, organisationId) {
    return ((await loadIntegratedOrganisationGateway()) ?? unavailableGateway).getForMember(
      actor,
      organisationId,
    );
  },
  async canCreate(actor) {
    return ((await loadIntegratedOrganisationGateway()) ?? unavailableGateway).canCreate(actor);
  },
  async createForCurrentUser(input) {
    return ((await loadIntegratedOrganisationGateway()) ?? unavailableGateway).createForCurrentUser(
      input,
    );
  },
  async setActive(input) {
    return ((await loadIntegratedOrganisationGateway()) ?? unavailableGateway).setActive(input);
  },
  async update(input) {
    return ((await loadIntegratedOrganisationGateway()) ?? unavailableGateway).update(input);
  },
  async invite(input) {
    return ((await loadIntegratedOrganisationGateway()) ?? unavailableGateway).invite(input);
  },
  async resendInvitation(input) {
    return ((await loadIntegratedOrganisationGateway()) ?? unavailableGateway).resendInvitation(
      input,
    );
  },
  async revokeInvitation(input) {
    return ((await loadIntegratedOrganisationGateway()) ?? unavailableGateway).revokeInvitation(
      input,
    );
  },
  async acceptInvitation(input) {
    const result = await (
      (await loadIntegratedOrganisationGateway()) ?? unavailableGateway
    ).acceptInvitation(input);
    if (
      !result.ok &&
      (result.reason === "expired" ||
        result.reason === "not-found" ||
        result.reason === "recipient-mismatch" ||
        result.reason === "replayed" ||
        result.reason === "invalid-state")
    ) {
      return Object.freeze({ ok: false, reason: "not-found" });
    }
    return result;
  },
};

export const betterAuthOrganisationGateway = Object.freeze(configuredGateway);

export { getOrganisationActorContext };
export type { OrganisationActorContext };
export {
  resolveCurrentAuthenticatedPrincipal,
  resolveCurrentOrganisationFreshAuth,
  resolveCurrentTrustedRequestNetwork,
} from "./transaction-authority";
export type {
  AuthenticatedPrincipal,
  CurrentAuthenticatedPrincipalResult,
  CurrentOrganisationFreshAuthResult,
  CurrentTrustedRequestNetworkResult,
  FreshAuthContext,
  OrganisationFreshAuthOperation,
  TrustedRequestNetworkAddress,
} from "./transaction-authority";
