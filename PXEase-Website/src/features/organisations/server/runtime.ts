import "server-only";

import { randomUUID } from "node:crypto";
import type { AuditEvent } from "@/contracts/audit";
import type { OrganisationTransactionGateway } from "@/contracts/gateways/organisation-transaction";
import type { OrganisationRateLimitActorContext } from "@/contracts/organisations";
import type { AuditEventId, IsoDateTime } from "@/contracts/shared";
import {
  betterAuthOrganisationGateway,
  getOrganisationActorContext,
} from "@/features/auth/public/organisations";
import {
  resolveCurrentAuthenticatedPrincipal,
  resolveCurrentOrganisationFreshAuth,
  resolveCurrentTrustedRequestNetwork,
} from "@/features/auth/public/transaction-authority";
import { captureBillingInterruption } from "@/features/billing/public/billing-interruption";
import { createCustomerPortalHandoff } from "@/features/billing/public/create-customer-portal-handoff";
import { getInvoiceHandoff } from "@/features/billing/public/get-invoice-handoff";
import { getOrganisationBillingProjection } from "@/features/billing/public/get-organisation-billing-projection";
import { getOrganisationLicensingLinks } from "@/features/licensing/public/get-organisation-licensing-links";
import { createRequestId } from "@/lib/observability/request-id";
import { createAuditContext, type SecurityAuditSink } from "@/lib/security/audit";
import {
  authorizeMemberInvitation,
  authorizeMemberRemoval,
  authorizeObject,
  authorizePermission,
  authorizeRoleAssignment,
  createAuthorizationPrincipal,
  requireAuthorization,
  type AuthorizationPrincipal,
} from "@/lib/security/authorize";
import {
  evaluateOrganisationMfaEnrolment,
  evaluateStepUp,
  requireStepUp,
} from "@/lib/security/fresh-auth";
import { consumeRateLimit } from "@/lib/security/rate-limit";
import { mapSecurityFailure, type SecurityFailure } from "@/lib/security/safe-problem";
import { getOrganisationInfrastructure } from "@/server/composition/organisations";

import type {
  BetterAuthOrganisationGateway,
  OrganisationActorContext,
  OrganisationServiceDependencies,
} from "../application/ports";
import { createOrganisationService } from "../application/service";
import { createOrganisationActions } from "../public/actions";
import { createOrganisationQueries } from "../public/queries";

const identity: BetterAuthOrganisationGateway = betterAuthOrganisationGateway;
const transactions: OrganisationTransactionGateway = {
  changeMemberRole: (input) =>
    getOrganisationInfrastructure().transactionGateway.changeMemberRole(input),
  removeMember: (input) => getOrganisationInfrastructure().transactionGateway.removeMember(input),
  transferOwnership: (input) =>
    getOrganisationInfrastructure().transactionGateway.transferOwnership(input),
  requestDeletion: (input) =>
    getOrganisationInfrastructure().transactionGateway.requestDeletion(input),
  acceptInvitationWithMemberLimit: (input) =>
    getOrganisationInfrastructure().transactionGateway.acceptInvitationWithMemberLimit(input),
};
const auditSink: SecurityAuditSink = {
  emit: (event) => getOrganisationInfrastructure().securityAuditSink.emit(event),
};

function rateLimitActor(actor: OrganisationActorContext): OrganisationRateLimitActorContext {
  return {
    userId: actor.userId,
    email: actor.email,
    activeOrganisationId: actor.activeOrganisationId,
  };
}

async function liveAuthorizationPrincipal(
  actor: OrganisationActorContext,
  organisationId?: string,
): Promise<AuthorizationPrincipal | null> {
  if (organisationId === undefined) {
    return createAuthorizationPrincipal({
      kind: "browser_session",
      subjectId: actor.userId,
      sessionId: actor.sessionId,
    });
  }

  const snapshot = await identity.getForMember(actor, organisationId);
  if (!snapshot.ok) return null;
  const membership = snapshot.value.members.find((member) => member.userId === actor.userId);
  if (!membership) return null;
  return createAuthorizationPrincipal({
    kind: "browser_session",
    subjectId: actor.userId,
    sessionId: actor.sessionId,
    organisationId,
    role: membership.role,
  });
}

function securityFailure(input: { code: string; status: number }): SecurityFailure {
  if (input.code.includes("validation")) return "validation_failed";
  if (input.code.includes("invalid_request")) return "invalid_request";
  if (input.code.includes("session_expired")) return "session_expired";
  if (input.code.includes("unauthenticated")) return "unauthenticated";
  if (input.code.includes("fresh_auth")) return "fresh_auth_required";
  if (input.code.includes("mfa")) return "mfa_required";
  if (input.status === 429) return "rate_limited";
  if (input.status === 409) return "conflict";
  if (input.status >= 500) return "dependency_unavailable";
  if (input.code.includes("invitation") || input.code.includes("object")) {
    return "object_not_found_or_forbidden";
  }
  return "forbidden";
}

function isAuditEventId(value: string): value is AuditEventId {
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value);
}

function isIsoDateTime(value: string): value is IsoDateTime {
  return (
    /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/.test(value) &&
    Number.isFinite(new Date(value).getTime())
  );
}

function auditEventId(): AuditEventId {
  const value = randomUUID();
  if (!isAuditEventId(value)) throw new Error("Audit event ID generation failed.");
  return value;
}

function unsupportedAuthorityState(value: never): never {
  void value;
  throw new Error("Unsupported transaction authority state.");
}

function isoDateTime(value: Date): IsoDateTime {
  const encoded = value.toISOString();
  if (!isIsoDateTime(encoded)) throw new Error("Audit occurrence time is invalid.");
  return encoded;
}

function canonicalAuditEvent(
  input: Parameters<OrganisationServiceDependencies["transactionAuthority"]["createAuditEvent"]>[0],
): AuditEvent {
  return {
    id: auditEventId(),
    occurredAt: isoDateTime(input.audit.occurredAt),
    requestId: input.principal.requestId,
    actor: {
      kind: "user",
      userId: input.principal.userId,
      sessionId: input.principal.sessionId,
      ...(input.principal.activeOrganisation
        ? {
            activeOrganizationId: input.principal.activeOrganisation.id,
          }
        : {}),
    },
    action: input.audit.action,
    target: {
      type: input.audit.targetType,
      ...(input.audit.targetId ? { opaqueId: input.audit.targetId } : {}),
    },
    outcome: input.audit.result === "success" ? "succeeded" : "denied",
    reasonCode: input.audit.reasonCode,
  };
}

const dependencies: OrganisationServiceDependencies = {
  identity,
  transactions,
  transactionAuthority: {
    async resolvePrincipal() {
      const result = await resolveCurrentAuthenticatedPrincipal();
      switch (result.state) {
        case "authenticated":
          return { ok: true, value: result.principal };
        case "anonymous":
        case "expired":
          return { ok: false, reason: "authentication" };
        case "verification_required":
          return { ok: false, reason: "verification" };
        case "degraded":
          return { ok: false, reason: "unavailable" };
        default:
          return unsupportedAuthorityState(result);
      }
    },
    async resolveFreshAuth({ operation }) {
      const result = await resolveCurrentOrganisationFreshAuth(operation);
      switch (result.state) {
        case "verified":
          return {
            ok: true,
            value: {
              principal: result.principal,
              freshAuth: result.freshAuth,
            },
          };
        case "authentication_required":
        case "session_expired":
          return { ok: false, reason: "authentication" };
        case "verification_required":
          return { ok: false, reason: "verification" };
        case "fresh_auth_required":
          return { ok: false, reason: "fresh-auth" };
        case "mfa_required":
          return { ok: false, reason: "mfa" };
        case "degraded":
          return { ok: false, reason: "unavailable" };
        default:
          return unsupportedAuthorityState(result);
      }
    },
    createAuditEvent: canonicalAuditEvent,
  },
  authorizer: {
    async can({ actor, permission, organisationId, target }) {
      const principal = await liveAuthorizationPrincipal(actor, organisationId);
      if (!principal) return { allowed: false, reason: "object_denied" };
      const decision =
        target?.kind === "invitation"
          ? authorizeMemberInvitation(principal, {
              organisationId: target.organisationId,
              invitedRole: target.invitedRole,
            })
          : target?.kind === "member-removal"
            ? authorizeMemberRemoval(principal, {
                organisationId: target.organisationId,
                targetRole: target.targetRole,
                targetSubjectId: target.targetSubjectId,
              })
            : target?.kind === "role-assignment"
              ? authorizeRoleAssignment(principal, {
                  organisationId: target.organisationId,
                  targetRole: target.targetRole,
                  nextRole: target.nextRole,
                  targetSubjectId: target.targetSubjectId,
                })
              : organisationId === undefined
                ? authorizePermission(principal, permission)
                : authorizeObject(principal, permission, { organisationId });
      try {
        requireAuthorization(decision);
        return { allowed: true };
      } catch {
        return {
          allowed: false,
          reason:
            !decision.allowed && decision.reason === "permission_denied"
              ? "permission_denied"
              : "object_denied",
        };
      }
    },
  },
  stepUp: {
    async requireMfaEnrolment({ actor, permission }) {
      return evaluateOrganisationMfaEnrolment(permission, actor.mfaEnrolled).allowed;
    },
    async requireFreshMfa({ actor, operation }) {
      const decision = evaluateStepUp(operation, actor.assurance);
      try {
        requireStepUp(decision);
      } catch {
        if (!decision.allowed) {
          return { allowed: false, requirement: decision.requirement };
        }
        throw new Error("Step-up evaluation failed safely.");
      }
      return { allowed: true };
    },
  },
  securityAudit: {
    async emitDenied({ actor, event, reason, requestId }) {
      await auditSink.emit(
        createAuditContext({
          eventId: `w15:${randomUUID()}`,
          requestId,
          event,
          outcome: "denied",
          reason,
          actorId: actor.userId,
          authenticationMethod: "session",
          occurredAt: new Date(),
        }),
      );
    },
    async emitPolicyBlocked({ actor, event, requestId }) {
      await auditSink.emit(
        createAuditContext({
          eventId: `w15:${randomUUID()}`,
          requestId,
          event,
          outcome: "denied",
          reason: "conflict",
          actorId: actor.userId,
          ...(actor.activeOrganisationId ? { organisationId: actor.activeOrganisationId } : {}),
          targetType: "organisation",
          authenticationMethod: "session",
          occurredAt: new Date(),
        }),
      );
    },
  },
  rateLimiter: {
    async consume(input) {
      try {
        const infrastructure = getOrganisationInfrastructure();
        if (input.operation === "organisation.invitation.manage") {
          if (!input.organisationId || !input.resource) return false;
          const subjects = await infrastructure.rateLimitSubjectResolver.resolveSubjects({
            operation: input.operation,
            actor: rateLimitActor(input.actor),
            organisationId: input.organisationId,
            recipient:
              input.resource.kind === "recipient"
                ? { kind: "address", address: input.resource.email }
                : {
                    kind: "invitation",
                    invitationId: input.resource.reference,
                  },
          });
          return (await consumeRateLimit(infrastructure.rateLimitStore, input.operation, subjects))
            .allowed;
        }

        const network = await resolveCurrentTrustedRequestNetwork();
        if (network.state !== "resolved") return false;
        if (input.operation === "organisation.create") {
          const subjects = await infrastructure.rateLimitSubjectResolver.resolveSubjects({
            operation: input.operation,
            actor: rateLimitActor(input.actor),
            networkAddress: network.networkAddress,
          });
          return (await consumeRateLimit(infrastructure.rateLimitStore, input.operation, subjects))
            .allowed;
        }

        if (input.resource?.kind !== "invitation") return false;
        const subjects = await infrastructure.rateLimitSubjectResolver.resolveSubjects({
          operation: input.operation,
          actor: rateLimitActor(input.actor),
          networkAddress: network.networkAddress,
          invitationId: input.resource.reference,
        });
        return (await consumeRateLimit(infrastructure.rateLimitStore, input.operation, subjects))
          .allowed;
      } catch {
        return false;
      }
    },
  },
  billing: {
    getProjection: (input) =>
      captureBillingInterruption(() => getOrganisationBillingProjection(input)),
    getInvoiceHandoff: (input) => captureBillingInterruption(() => getInvoiceHandoff(input)),
    createCustomerPortalHandoff: () =>
      captureBillingInterruption(() => createCustomerPortalHandoff()),
  },
  licensingLinks: {
    async resolve() {
      const result = await getOrganisationLicensingLinks();
      return result.state === "success"
        ? {
            ok: true,
            value: {
              organisationId: result.data.organisationId,
              ...result.data.links,
            },
          }
        : {
            ok: false,
            reason: result.state === "access_denied" ? "forbidden" : "unavailable",
            retryable: result.state !== "access_denied",
          };
    },
  },
  problems: {
    create(input) {
      const problem = mapSecurityFailure(securityFailure(input), input.requestId);
      return {
        ...problem,
        ...(input.retryable === undefined ? {} : { retryable: input.retryable }),
        ...(input.fieldErrors === undefined ? {} : { fieldErrors: input.fieldErrors }),
      };
    },
  },
  clock: {
    now: () => new Date(),
  },
};

const service = createOrganisationService(dependencies);

const resolveActor: () => Promise<OrganisationActorContext | null> = getOrganisationActorContext;

export function getOrganisationRuntime() {
  return {
    actions: createOrganisationActions({
      service,
      resolveActor,
      createRequestId,
    }),
    queries: createOrganisationQueries({
      service,
      resolveActor,
      createRequestId,
    }),
  } as const;
}
