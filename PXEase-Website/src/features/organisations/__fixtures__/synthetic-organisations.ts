// cspell:words ipxease

import type { AuditEvent } from "@/contracts/audit";
import type { AuthenticatedPrincipal, FreshAuthContext } from "@/contracts/auth";
import type { OrganisationTransactionGateway } from "@/contracts/gateways/organisation-transaction";
import type {
  OrganisationAggregateVersion,
  OrganisationConsequenceRevision,
} from "@/contracts/organisations";
import type {
  AuditEventId,
  IsoDateTime,
  OrganizationId,
  RequestId,
  SessionId,
  UserId,
} from "@/contracts/shared";
import type { OrganisationMemberLicensingImpact } from "@/contracts/licensing";
import type { CustomerPortalHandoffUrl } from "@/features/billing/public/create-customer-portal-handoff";

import { ORGANISATION_PERMISSIONS, type OrganisationPermission } from "../domain/policy";
import type {
  BetterAuthOrganisationGateway,
  OrganisationActorContext,
  OrganisationAuditIntent,
  OrganisationDeniedAuditEvent,
  OrganisationGatewayResult,
  OrganisationNotificationPolicy,
  OrganisationServiceDependencies,
  OrganisationSnapshotRecord,
} from "../application/ports";
import type { AssignableOrganisationRole, OrganisationProblem } from "../public/types";

type Role = "owner" | AssignableOrganisationRole;
type InvitationState = "accepted" | "pending" | "revoked";

interface MutableMember {
  id: string;
  userId: string;
  displayName: string;
  email: string;
  role: Role;
  joinedAt: Date;
  removalImpact?: OrganisationMemberLicensingImpact;
}

interface MutableInvitation {
  id: string;
  email: string;
  role: AssignableOrganisationRole;
  expiresAt: Date;
  state: InvitationState;
}

interface MutableOrganisation {
  id: string;
  name: string;
  slug: string;
  aggregateVersion: number;
  consequenceRevision: number;
  memberLimit: number;
  activeMacLimit: number;
  activeMacCount: number;
  members: MutableMember[];
  invitations: MutableInvitation[];
}

export const SYNTHETIC_NOW = new Date("2026-08-29T12:00:00.000Z");

export const TEST_IDEMPOTENCY_KEYS = {
  one: "00000000-0000-4000-8000-000000000001",
  two: "00000000-0000-4000-8000-000000000002",
  three: "00000000-0000-4000-8000-000000000003",
} as const;

const INVITATION_ACTION_REFERENCE_PREFIX = "invitation_action_";
const INVITATION_ACTION_REFERENCE_SUFFIX = "_0123456789abcdef0123456789abcdef";

export function syntheticInvitationActionReference(invitationId: string): string {
  return `${INVITATION_ACTION_REFERENCE_PREFIX}${invitationId}${INVITATION_ACTION_REFERENCE_SUFFIX}`;
}

function invitationIdFromActionReference(reference: string): string | null {
  if (
    !reference.startsWith(INVITATION_ACTION_REFERENCE_PREFIX) ||
    !reference.endsWith(INVITATION_ACTION_REFERENCE_SUFFIX)
  ) {
    return null;
  }
  const invitationId = reference.slice(
    INVITATION_ACTION_REFERENCE_PREFIX.length,
    -INVITATION_ACTION_REFERENCE_SUFFIX.length,
  );
  return /^[A-Za-z0-9_-]{1,128}$/.test(invitationId) ? invitationId : null;
}

function isAggregateVersion(value: string): value is OrganisationAggregateVersion {
  return /^(?:0|[1-9]\d*)$/.test(value);
}

function isConsequenceRevision(value: string): value is OrganisationConsequenceRevision {
  return /^(?:0|[1-9]\d*)$/.test(value);
}

function isIsoDateTime(value: string): value is IsoDateTime {
  return (
    /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/.test(value) &&
    Number.isFinite(new Date(value).getTime())
  );
}

function isUuid(value: string): boolean {
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value);
}

function isRequestId(value: string): value is RequestId {
  return isUuid(value);
}

function isAuditEventId(value: string): value is AuditEventId {
  return isUuid(value);
}

function isUserId(value: string): value is UserId {
  return /^usr_[a-z0-9_]+$/.test(value);
}

function isSessionId(value: string): value is SessionId {
  return /^session_usr_[a-z0-9_]+$/.test(value);
}

function isOrganizationId(value: string): value is OrganizationId {
  return /^org_[a-z0-9_]+$/.test(value);
}

function isoDateTime(value: Date): IsoDateTime {
  const encoded = value.toISOString();
  if (!isIsoDateTime(encoded)) throw new Error("Synthetic date is invalid.");
  return encoded;
}

function requestId(value: string): RequestId {
  if (!isRequestId(value)) throw new Error("Synthetic request ID is invalid.");
  return value;
}

function auditEventId(value: string): AuditEventId {
  if (!isAuditEventId(value)) {
    throw new Error("Synthetic audit event ID is invalid.");
  }
  return value;
}

function brandedUserId(value: string): UserId {
  if (!isUserId(value)) throw new Error("Synthetic user ID is invalid.");
  return value;
}

function brandedSessionId(value: string): SessionId {
  if (!isSessionId(value)) throw new Error("Synthetic session ID is invalid.");
  return value;
}

function brandedOrganizationId(value: string): OrganizationId {
  if (!isOrganizationId(value)) {
    throw new Error("Synthetic organisation ID is invalid.");
  }
  return value;
}

function aggregateVersion(value: number): OrganisationAggregateVersion {
  const encoded = value.toString(10);
  if (!isAggregateVersion(encoded)) {
    throw new Error("Synthetic aggregate version is invalid.");
  }
  return encoded;
}

function consequenceRevision(value: number): OrganisationConsequenceRevision {
  const encoded = value.toString(10);
  if (!isConsequenceRevision(encoded)) {
    throw new Error("Synthetic consequence revision is invalid.");
  }
  return encoded;
}

function recordedNotificationName(notification: OrganisationNotificationPolicy): string {
  return notification.kind;
}

function actor(input: {
  userId: string;
  email: string;
  activeOrganisationId: string | null;
  mfaEnrolled?: boolean;
}): OrganisationActorContext {
  return {
    principal: {
      kind: "browser_session",
      subjectId: input.userId,
      sessionId: `session_${input.userId}`,
      ...(input.activeOrganisationId === null
        ? {}
        : { organisationId: input.activeOrganisationId }),
    },
    userId: input.userId,
    email: input.email,
    emailVerified: true,
    mfaEnrolled: input.mfaEnrolled ?? true,
    sessionId: `session_${input.userId}`,
    activeOrganisationId: input.activeOrganisationId,
    assurance: {
      primaryAuthenticatedAt: SYNTHETIC_NOW.getTime(),
      mfaAuthenticatedAt: SYNTHETIC_NOW.getTime(),
      mfaEnrolled: input.mfaEnrolled ?? true,
      risk: "normal",
    },
  };
}

export const SYNTHETIC_ACTORS = {
  alphaOwner: actor({
    userId: "usr_alpha_owner",
    email: "owner@alpha.example",
    activeOrganisationId: "org_alpha",
  }),
  alphaAdmin: actor({
    userId: "usr_alpha_admin",
    email: "admin@alpha.example",
    activeOrganisationId: "org_alpha",
  }),
  alphaBilling: actor({
    userId: "usr_alpha_billing",
    email: "billing@alpha.example",
    activeOrganisationId: "org_alpha",
  }),
  alphaMember: actor({
    userId: "usr_alpha_member",
    email: "member@alpha.example",
    activeOrganisationId: "org_alpha",
  }),
  betaOwner: actor({
    userId: "usr_beta_owner",
    email: "owner@beta.example",
    activeOrganisationId: "org_beta",
  }),
  invitee: actor({
    userId: "usr_invitee",
    email: "invitee@example.com",
    activeOrganisationId: null,
  }),
  wrongInvitee: actor({
    userId: "usr_wrong_invitee",
    email: "different@example.com",
    activeOrganisationId: null,
  }),
} as const;

function initialOrganisations(): MutableOrganisation[] {
  return [
    {
      id: "org_alpha",
      name: "Alpha Research Collective With A Deliberately Long Name",
      slug: "alpha-research",
      aggregateVersion: 7,
      consequenceRevision: 7,
      memberLimit: 5,
      activeMacLimit: 10,
      activeMacCount: 4,
      members: [
        {
          id: "mem_alpha_owner",
          userId: "usr_alpha_owner",
          displayName: "Alpha Owner",
          email: "owner@alpha.example",
          role: "owner",
          joinedAt: new Date("2026-01-01T12:00:00.000Z"),
        },
        {
          id: "mem_alpha_admin",
          userId: "usr_alpha_admin",
          displayName: "Alpha Administrator",
          email: "admin@alpha.example",
          role: "admin",
          joinedAt: new Date("2026-01-02T12:00:00.000Z"),
          removalImpact: {
            revision: "7",
            assignedLicences: 1,
            assignedDevices: 2,
            consequence: "release_assignments_and_queue_device_deactivations",
          },
        },
        {
          id: "mem_alpha_billing",
          userId: "usr_alpha_billing",
          displayName: "Alpha Billing",
          email: "billing@alpha.example",
          role: "billing",
          joinedAt: new Date("2026-01-03T12:00:00.000Z"),
          removalImpact: {
            revision: "7",
            assignedLicences: 0,
            assignedDevices: 0,
            consequence: "release_assignments_and_queue_device_deactivations",
          },
        },
        {
          id: "mem_alpha_member",
          userId: "usr_alpha_member",
          displayName: "A Member Whose Name Is Long Enough To Exercise Narrow Responsive Layouts",
          email: "member-with-a-long-address@alpha.example",
          role: "member",
          joinedAt: new Date("2026-01-04T12:00:00.000Z"),
          removalImpact: {
            revision: "7",
            assignedLicences: 1,
            assignedDevices: 1,
            consequence: "release_assignments_and_queue_device_deactivations",
          },
        },
      ],
      invitations: [
        {
          id: "inv_alpha_valid",
          email: "invitee@example.com",
          role: "member",
          expiresAt: new Date("2026-08-30T12:00:00.000Z"),
          state: "pending",
        },
        {
          id: "inv_alpha_expired",
          email: "invitee@example.com",
          role: "member",
          expiresAt: new Date("2026-08-28T12:00:00.000Z"),
          state: "pending",
        },
        {
          id: "inv_alpha_replayed",
          email: "invitee@example.com",
          role: "member",
          expiresAt: new Date("2026-08-30T12:00:00.000Z"),
          state: "accepted",
        },
      ],
    },
    {
      id: "org_beta",
      name: "Beta Studios",
      slug: "beta-studios",
      aggregateVersion: 3,
      consequenceRevision: 3,
      memberLimit: 5,
      activeMacLimit: 10,
      activeMacCount: 1,
      members: [
        {
          id: "mem_beta_owner",
          userId: "usr_beta_owner",
          displayName: "Beta Owner",
          email: "owner@beta.example",
          role: "owner",
          joinedAt: new Date("2026-02-01T12:00:00.000Z"),
        },
        {
          id: "mem_beta_switcher",
          userId: "usr_alpha_member",
          displayName: "Shared Member",
          email: "member@alpha.example",
          role: "member",
          joinedAt: new Date("2026-02-02T12:00:00.000Z"),
          removalImpact: {
            revision: "3",
            assignedLicences: 0,
            assignedDevices: 0,
            consequence: "release_assignments_and_queue_device_deactivations",
          },
        },
      ],
      invitations: [
        {
          id: "inv_beta_valid",
          email: "beta-invitee@example.com",
          role: "admin",
          expiresAt: new Date("2026-08-30T12:00:00.000Z"),
          state: "pending",
        },
      ],
    },
  ];
}

function serialExecutor() {
  let tail: Promise<void> = Promise.resolve();
  return async function serial<T>(operation: () => T | Promise<T>): Promise<T> {
    let release: (() => void) | undefined;
    const previous = tail;
    tail = new Promise<void>((resolve) => {
      release = resolve;
    });
    await previous;
    try {
      return await operation();
    } finally {
      release?.();
    }
  };
}

function snapshot(organisation: MutableOrganisation): OrganisationSnapshotRecord {
  return {
    id: organisation.id,
    name: organisation.name,
    slug: organisation.slug,
    aggregateVersion: aggregateVersion(organisation.aggregateVersion),
    consequenceRevision: consequenceRevision(organisation.consequenceRevision),
    members: organisation.members,
    invitations: organisation.invitations.filter((invitation) => invitation.state === "pending"),
    limits: {
      memberLimit: organisation.memberLimit,
      activeMacLimit: organisation.activeMacLimit,
    },
    activeMacCount: organisation.activeMacCount,
  };
}

function success<T>(value: T): OrganisationGatewayResult<T> {
  return { ok: true, value };
}

function failure<T>(
  reason:
    | "conflict"
    | "expired"
    | "forbidden"
    | "invalid-state"
    | "limit-reached"
    | "not-found"
    | "recipient-mismatch"
    | "replayed"
    | "stale"
    | "unavailable",
): OrganisationGatewayResult<T> {
  return { ok: false, reason };
}

function canonicalFailure(code: "conflict" | "forbidden" | "not_found") {
  const status = code === "not_found" ? 404 : code === "conflict" ? 409 : 403;
  return {
    status: "failed",
    problem: {
      type: `https://ipxease.example/problems/${code}`,
      title: "Action unavailable",
      status,
      code,
      detail: "The transaction was rejected safely.",
      requestId: requestId("00000000-0000-4000-8000-000000000015"),
    },
  } as const;
}

type SyntheticSafeProblemCode =
  | "access_denied"
  | "authentication_required"
  | "conflict"
  | "fresh_auth_required"
  | "internal_error"
  | "invalid_request"
  | "mfa_required"
  | "rate_limited"
  | "resource_unavailable"
  | "session_expired"
  | "temporarily_unavailable"
  | "validation_failed";

function syntheticSafeProblemCode(input: {
  code: string;
  status: number;
}): SyntheticSafeProblemCode {
  if (input.code.includes("validation")) return "validation_failed";
  if (input.code.includes("invalid_request")) return "invalid_request";
  if (input.code.includes("session_expired")) return "session_expired";
  if (input.code.includes("unauthenticated")) return "authentication_required";
  if (input.code.includes("fresh_auth")) return "fresh_auth_required";
  if (input.code.includes("mfa")) return "mfa_required";
  if (input.status === 429) return "rate_limited";
  if (input.status === 409) return "conflict";
  if (input.status >= 500) return "temporarily_unavailable";
  if (input.code.includes("invitation") || input.code.includes("object")) {
    return "resource_unavailable";
  }
  return "access_denied";
}

function syntheticSafeProblemType(code: SyntheticSafeProblemCode): OrganisationProblem["type"] {
  // Approved frozen W07 infrastructure namespace; this fixture is never shipped.
  return `https://pxease.com/problems/${code}`;
}

function customerPortalHandoffUrl(value: string): CustomerPortalHandoffUrl {
  if (!value.startsWith("https://billing.ipxease.example/")) {
    throw new Error("Synthetic billing handoff must use its allowlisted HTTPS origin.");
  }
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- Test-only stand-in for W16's server-minted branded URL.
  return value as CustomerPortalHandoffUrl;
}

export interface SyntheticOrganisationHarness {
  readonly dependencies: OrganisationServiceDependencies;
  readonly organisations: MutableOrganisation[];
  readonly audits: OrganisationAuditIntent[];
  readonly notifications: string[];
  readonly deviceOutbox: string[];
  readonly setActiveCalls: string[];
  readonly freshMfaUsers: Set<string>;
  readonly transactionCalls: string[];
  readonly deniedAudits: OrganisationDeniedAuditEvent[];
  readonly rateLimitCalls: string[];
  readonly billingCalls: string[];
  setBillingProjectionOrganisationId(organisationId: string): void;
  setLicensingLinksOrganisationId(organisationId: string): void;
  findOrganisation(id: string): MutableOrganisation;
  memberRole(organisationId: string, memberId: string): Role | undefined;
}

export function createSyntheticOrganisationHarness(): SyntheticOrganisationHarness {
  const organisations = initialOrganisations();
  const audits: OrganisationAuditIntent[] = [];
  const notifications: string[] = [];
  const deviceOutbox: string[] = [];
  const setActiveCalls: string[] = [];
  const transactionCalls: string[] = [];
  const deniedAudits: OrganisationDeniedAuditEvent[] = [];
  const rateLimitCalls: string[] = [];
  const billingCalls: string[] = [];
  const freshMfaUsers = new Set<string>();
  const canonicalAudits = new Map<string, OrganisationAuditIntent>();
  let currentAuthorityActor: OrganisationActorContext | null = null;
  let billingProjectionOrganisationId = "org_alpha";
  let licensingLinksOrganisationId: string | null = null;
  const serial = serialExecutor();

  const findOrganisation = (id: string) => {
    const organisation = organisations.find((candidate) => candidate.id === id);
    if (!organisation) throw new Error(`Synthetic organisation missing: ${id}`);
    return organisation;
  };

  const findMembership = (organisationId: string, userId: string): MutableMember | undefined =>
    organisations
      .find((organisation) => organisation.id === organisationId)
      ?.members.find((member) => member.userId === userId);

  const isAllowed = (
    currentActor: OrganisationActorContext,
    permission: OrganisationPermission,
    organisationId?: string,
  ): boolean => {
    if (permission === ORGANISATION_PERMISSIONS.create) {
      return true;
    }
    if (!organisationId) return false;
    const membership = findMembership(organisationId, currentActor.userId);
    if (!membership) return false;

    const role = membership.role;
    switch (permission) {
      case ORGANISATION_PERMISSIONS.view:
        return true;
      case ORGANISATION_PERMISSIONS.update:
      case ORGANISATION_PERMISSIONS.invite:
      case ORGANISATION_PERMISSIONS.removeMember:
      case ORGANISATION_PERMISSIONS.changeRole:
      case ORGANISATION_PERMISSIONS.readPrivateMemberFields:
        return role === "owner" || role === "admin";
      case ORGANISATION_PERMISSIONS.readInvitation:
        return role === "owner" || role === "admin";
      case ORGANISATION_PERMISSIONS.acceptInvitation:
        return false;
      case ORGANISATION_PERMISSIONS.viewBilling:
      case ORGANISATION_PERMISSIONS.manageBilling:
        return role === "owner" || role === "billing";
      case ORGANISATION_PERMISSIONS.viewLicence:
      case ORGANISATION_PERMISSIONS.manageDevices:
        return role === "owner" || role === "admin";
      case ORGANISATION_PERMISSIONS.transferOwnership:
      case ORGANISATION_PERMISSIONS.deleteOrganisation:
        return role === "owner";
      default:
        return false;
    }
  };

  const identity: BetterAuthOrganisationGateway = {
    async listForCurrentUser(currentActor) {
      return success(
        organisations
          .filter((organisation) =>
            organisation.members.some((member) => member.userId === currentActor.userId),
          )
          .map(({ id, name, slug }) => ({ id, name, slug })),
      );
    },
    async getForMember(currentActor, organisationId) {
      currentAuthorityActor = currentActor;
      const organisation = organisations.find((candidate) => candidate.id === organisationId);
      if (!organisation || !findMembership(organisation.id, currentActor.userId)) {
        return failure("not-found");
      }
      return success(snapshot(organisation));
    },
    async canCreate(currentActor) {
      return success({ allowed: currentActor.userId === "usr_alpha_owner" });
    },
    async createForCurrentUser(input) {
      if (!isAllowed(input.actor, ORGANISATION_PERMISSIONS.create)) {
        return failure("forbidden");
      }
      if (organisations.some((organisation) => organisation.slug === input.slug)) {
        return failure("conflict");
      }
      const id = `org_created_${organisations.length}`;
      organisations.push({
        id,
        name: input.name,
        slug: input.slug,
        aggregateVersion: 0,
        consequenceRevision: 0,
        memberLimit: 5,
        activeMacLimit: 10,
        activeMacCount: 0,
        members: [
          {
            id: `mem_${id}_owner`,
            userId: input.actor.userId,
            displayName: input.actor.email,
            email: input.actor.email,
            role: "owner",
            joinedAt: new Date(SYNTHETIC_NOW),
          },
        ],
        invitations: [],
      });
      audits.push(input.audit);
      return success({ id, name: input.name, slug: input.slug });
    },
    async setActive(input) {
      const organisation = organisations.find((candidate) => candidate.id === input.organisationId);
      if (!organisation || !findMembership(organisation.id, input.actor.userId)) {
        return failure("not-found");
      }
      setActiveCalls.push(organisation.id);
      audits.push(input.audit);
      return success({
        id: organisation.id,
        name: organisation.name,
        slug: organisation.slug,
      });
    },
    async update(input) {
      return serial(() => {
        const organisation = organisations.find(
          (candidate) => candidate.id === input.organisationId,
        );
        if (
          !organisation ||
          !isAllowed(input.actor, ORGANISATION_PERMISSIONS.update, input.organisationId)
        ) {
          return failure("forbidden");
        }
        if (aggregateVersion(organisation.aggregateVersion) !== input.expectedAggregateVersion) {
          return failure("stale");
        }
        organisation.name = input.name;
        organisation.aggregateVersion += 1;
        audits.push(input.audit);
        return success(snapshot(organisation));
      });
    },
    async invite(input) {
      return serial(() => {
        const organisation = organisations.find(
          (candidate) => candidate.id === input.organisationId,
        );
        if (
          !organisation ||
          !isAllowed(input.actor, ORGANISATION_PERMISSIONS.invite, input.organisationId)
        ) {
          return failure("forbidden");
        }
        const existing = organisation.invitations.find(
          (invitation) => invitation.email === input.email && invitation.state === "pending",
        );
        if (existing) return failure("conflict");
        if (
          organisation.invitations.filter((invitation) => invitation.state === "pending").length >=
          5
        ) {
          return failure("limit-reached");
        }
        const invitationId = `inv_${organisation.id}_${organisation.invitations.length + 1}`;
        organisation.invitations.push({
          id: invitationId,
          email: input.email,
          role: input.role,
          expiresAt: new Date(SYNTHETIC_NOW.getTime() + 48 * 60 * 60 * 1_000),
          state: "pending",
        });
        audits.push(input.audit);
        notifications.push(recordedNotificationName(input.notification));
        return success({ invitationId });
      });
    },
    async resendInvitation(input) {
      return serial(() => {
        const organisation = organisations.find(
          (candidate) => candidate.id === input.organisationId,
        );
        const invitation = organisation?.invitations.find(
          (candidate) => candidate.id === input.invitationId,
        );
        if (
          !organisation ||
          !invitation ||
          invitation.state !== "pending" ||
          !isAllowed(input.actor, ORGANISATION_PERMISSIONS.invite, input.organisationId)
        ) {
          return failure("not-found");
        }
        invitation.expiresAt = new Date(SYNTHETIC_NOW.getTime() + 48 * 60 * 60 * 1_000);
        audits.push(input.audit);
        notifications.push(recordedNotificationName(input.notification));
        return success({ invitationId: invitation.id });
      });
    },
    async revokeInvitation(input) {
      return serial(() => {
        const organisation = organisations.find(
          (candidate) => candidate.id === input.organisationId,
        );
        const invitation = organisation?.invitations.find(
          (candidate) => candidate.id === input.invitationId,
        );
        if (
          !organisation ||
          !invitation ||
          invitation.state !== "pending" ||
          !isAllowed(input.actor, ORGANISATION_PERMISSIONS.invite, input.organisationId)
        ) {
          return failure("not-found");
        }
        invitation.state = "revoked";
        audits.push(input.audit);
        notifications.push(recordedNotificationName(input.notification));
        return success(undefined);
      });
    },
    async acceptInvitation(input) {
      return serial(() => {
        const invitationId = invitationIdFromActionReference(input.invitationReference);
        if (!invitationId) return failure("not-found");
        const organisation = organisations.find((candidate) =>
          candidate.invitations.some((invitation) => invitation.id === invitationId),
        );
        const invitation = organisation?.invitations.find(
          (candidate) => candidate.id === invitationId,
        );
        if (!organisation || !invitation) return failure("not-found");
        if (invitation.state !== "pending") return failure("replayed");
        if (invitation.expiresAt <= SYNTHETIC_NOW) return failure("expired");
        if (invitation.email.toLowerCase() !== input.actor.email.toLowerCase()) {
          return failure("recipient-mismatch");
        }
        if (organisation.members.length >= organisation.memberLimit) {
          return failure("limit-reached");
        }
        invitation.state = "accepted";
        organisation.members.push({
          id: `mem_${organisation.id}_${input.actor.userId}`,
          userId: input.actor.userId,
          displayName: input.actor.email,
          email: input.actor.email,
          role: invitation.role,
          joinedAt: new Date(SYNTHETIC_NOW),
        });
        organisation.aggregateVersion += 1;
        organisation.consequenceRevision += 1;
        audits.push({ ...input.audit, organisationId: organisation.id });
        notifications.push(recordedNotificationName(input.notification));
        return success({
          organisationId: organisation.id,
          organisationName: organisation.name,
        });
      });
    },
  };

  const commitCanonicalAudit = (event: AuditEvent): void => {
    const localAudit = canonicalAudits.get(event.id);
    if (localAudit) audits.push(localAudit);
  };

  const transactions: OrganisationTransactionGateway = {
    async changeMemberRole(input) {
      return serial(() => {
        transactionCalls.push("change-role");
        const { command } = input;
        const organisationId = command.principal.activeOrganisation?.id;
        const organisation = organisations.find((candidate) => candidate.id === organisationId);
        const actorMember = organisation
          ? findMembership(organisation.id, command.principal.userId)
          : undefined;
        if (
          !organisation ||
          !actorMember ||
          (actorMember.role !== "owner" && actorMember.role !== "admin")
        ) {
          return canonicalFailure("forbidden");
        }
        if (
          aggregateVersion(organisation.aggregateVersion) !== command.expectedAggregateVersion ||
          consequenceRevision(organisation.consequenceRevision) !==
            command.expectedConsequenceRevision
        ) {
          return canonicalFailure("conflict");
        }
        const member = organisation.members.find((candidate) => candidate.id === command.memberId);
        if (!member || member.role === "owner") {
          return canonicalFailure("forbidden");
        }
        member.role = command.role;
        organisation.aggregateVersion += 1;
        organisation.consequenceRevision += 1;
        commitCanonicalAudit(input.auditEvent);
        notifications.push("organisation_member_role_changed");
        return {
          status: "succeeded",
          data: {
            member: {
              memberId: member.id,
              displayName: member.displayName,
              maskedEmail: "m***@example.test",
              role: member.role,
              joinedAt: isoDateTime(member.joinedAt),
              isCurrentPrincipal: member.userId === command.principal.userId,
            },
            aggregateVersion: aggregateVersion(organisation.aggregateVersion),
            consequenceRevision: consequenceRevision(organisation.consequenceRevision),
          },
        } as const;
      });
    },
    async removeMember(input) {
      return serial(() => {
        transactionCalls.push("remove-member");
        const { command } = input;
        const organisationId = command.principal.activeOrganisation?.id;
        const organisation = organisations.find((candidate) => candidate.id === organisationId);
        const actorMember = organisation
          ? findMembership(organisation.id, command.principal.userId)
          : undefined;
        if (
          !organisation ||
          !actorMember ||
          (actorMember.role !== "owner" && actorMember.role !== "admin")
        ) {
          return canonicalFailure("forbidden");
        }
        if (
          aggregateVersion(organisation.aggregateVersion) !== command.expectedAggregateVersion ||
          consequenceRevision(organisation.consequenceRevision) !==
            command.expectedConsequenceRevision ||
          input.licensingImpact.revision !== command.expectedConsequenceRevision
        ) {
          return canonicalFailure("conflict");
        }
        const memberIndex = organisation.members.findIndex(
          (candidate) => candidate.id === command.memberId,
        );
        const member = organisation.members[memberIndex];
        if (memberIndex < 0 || !member || member.role === "owner") {
          return canonicalFailure("forbidden");
        }
        const removalImpact = member.removalImpact;
        if (
          !removalImpact ||
          removalImpact.assignedLicences !== input.licensingImpact.assignedLicences ||
          removalImpact.assignedDevices !== input.licensingImpact.assignedDevices
        ) {
          return canonicalFailure("conflict");
        }
        const previousRevision = organisation.consequenceRevision;
        organisation.members.splice(memberIndex, 1);
        organisation.aggregateVersion += 1;
        organisation.consequenceRevision += 1;
        commitCanonicalAudit(input.auditEvent);
        notifications.push("organisation_member_removed");
        for (let index = 0; index < input.licensingImpact.assignedDevices; index += 1) {
          deviceOutbox.push(`${organisation.id}:${member.userId}:${index}`);
        }
        return {
          status: "succeeded",
          data: {
            removedMemberId: member.id,
            aggregateVersion: aggregateVersion(organisation.aggregateVersion),
            consequenceRevision: consequenceRevision(organisation.consequenceRevision),
            removedAt: isoDateTime(SYNTHETIC_NOW),
            licensing: {
              contract: "ipxease.organisation-member-licensing-consequence.v1",
              previousRevision: previousRevision.toString(10),
              resultingRevision: organisation.consequenceRevision.toString(10),
              releasedAssignmentCount: input.licensingImpact.assignedLicences,
              queuedDeviceDeactivationCount: input.licensingImpact.assignedDevices,
            },
          },
        } as const;
      });
    },
    async transferOwnership(input) {
      return serial(() => {
        transactionCalls.push("transfer-ownership");
        const { command } = input;
        const organisationId = command.principal.activeOrganisation?.id;
        const organisation = organisations.find((candidate) => candidate.id === organisationId);
        const currentOwner = organisation?.members.find(
          (member) => member.userId === command.principal.userId && member.role === "owner",
        );
        if (!organisation || !currentOwner) {
          return canonicalFailure("forbidden");
        }
        if (
          aggregateVersion(organisation.aggregateVersion) !== command.expectedAggregateVersion ||
          consequenceRevision(organisation.consequenceRevision) !==
            command.expectedConsequenceRevision
        ) {
          return canonicalFailure("conflict");
        }
        const target = organisation.members.find(
          (member) => member.id === command.successorMemberId,
        );
        if (!target || target.role === "owner") {
          return canonicalFailure("not_found");
        }
        currentOwner.role = "admin";
        target.role = "owner";
        organisation.aggregateVersion += 1;
        organisation.consequenceRevision += 1;
        commitCanonicalAudit(input.auditEvent);
        notifications.push(
          "organisation_ownership_transferred",
          "organisation_ownership_transferred",
        );
        return {
          status: "succeeded",
          data: {
            transferredAt: isoDateTime(SYNTHETIC_NOW),
            aggregateVersion: aggregateVersion(organisation.aggregateVersion),
            consequenceRevision: consequenceRevision(organisation.consequenceRevision),
          },
        } as const;
      });
    },
    async requestDeletion() {
      return canonicalFailure("forbidden");
    },
    async acceptInvitationWithMemberLimit() {
      return canonicalFailure("forbidden");
    },
  };

  let auditSequence = 0;
  const authenticatedPrincipal = (): AuthenticatedPrincipal | null => {
    const currentActor = currentAuthorityActor;
    const organisationId = currentActor?.activeOrganisationId;
    const membership =
      currentActor && organisationId
        ? findMembership(organisationId, currentActor.userId)
        : undefined;
    if (!currentActor || !organisationId || !membership) return null;
    const authenticatedAt = isoDateTime(new Date(currentActor.assurance.primaryAuthenticatedAt));
    const lastStepUpAt = currentActor.assurance.mfaAuthenticatedAt
      ? isoDateTime(new Date(currentActor.assurance.mfaAuthenticatedAt))
      : undefined;
    return {
      kind: "authenticated",
      requestId: requestId("00000000-0000-4000-8000-000000000015"),
      userId: brandedUserId(currentActor.userId),
      sessionId: brandedSessionId(currentActor.sessionId),
      emailVerified: currentActor.emailVerified,
      activeOrganisation: {
        id: brandedOrganizationId(organisationId),
        role: membership.role,
      },
      assurance: {
        level: lastStepUpAt ? "aal2" : "aal1",
        methods: lastStepUpAt ? ["password", "totp"] : ["password"],
        authenticatedAt,
        ...(lastStepUpAt ? { lastStepUpAt } : {}),
        freshUntil: isoDateTime(
          new Date(currentActor.assurance.primaryAuthenticatedAt + 15 * 60 * 1_000),
        ),
      },
    };
  };

  const dependencies: OrganisationServiceDependencies = {
    identity,
    transactions,
    transactionAuthority: {
      async resolvePrincipal() {
        const principal = authenticatedPrincipal();
        return principal ? { ok: true, value: principal } : { ok: false, reason: "authentication" };
      },
      async resolveFreshAuth() {
        const principal = authenticatedPrincipal();
        if (!principal) return { ok: false, reason: "authentication" };
        if (!freshMfaUsers.has(principal.userId)) {
          return { ok: false, reason: "mfa" };
        }
        const verifiedAt = isoDateTime(SYNTHETIC_NOW);
        const freshAuth: FreshAuthContext = {
          verificationId: "fresh_auth_proof_15",
          verifiedAt,
          validUntil: isoDateTime(new Date(SYNTHETIC_NOW.getTime() + 15 * 60 * 1_000)),
          assurance: "aal2",
          methods: ["password", "totp"],
        };
        return { ok: true, value: { principal, freshAuth } };
      },
      createAuditEvent({ principal, audit }) {
        auditSequence += 1;
        const id = auditEventId(
          `00000000-0000-4000-8000-${auditSequence.toString(10).padStart(12, "0")}`,
        );
        canonicalAudits.set(id, audit);
        return {
          id,
          occurredAt: isoDateTime(audit.occurredAt),
          requestId: principal.requestId,
          actor: {
            kind: "user",
            userId: principal.userId,
            sessionId: principal.sessionId,
            ...(principal.activeOrganisation
              ? {
                  activeOrganizationId: principal.activeOrganisation.id,
                }
              : {}),
          },
          action: audit.action,
          target: {
            type: audit.targetType,
            ...(audit.targetId ? { opaqueId: audit.targetId } : {}),
          },
          outcome: audit.result === "success" ? "succeeded" : "denied",
          reasonCode: audit.reasonCode,
        };
      },
    },
    authorizer: {
      async can({ actor: currentActor, permission, organisationId, target }) {
        currentAuthorityActor = currentActor;
        if (!isAllowed(currentActor, permission, organisationId)) {
          return {
            allowed: false,
            reason:
              organisationId !== undefined && !findMembership(organisationId, currentActor.userId)
                ? "object_denied"
                : "permission_denied",
          };
        }
        if (!target) return { allowed: true };
        if (target.organisationId !== organisationId) {
          return { allowed: false, reason: "object_denied" };
        }
        if (target.kind === "invitation") return { allowed: true };
        if (target.targetRole === "owner" || target.targetSubjectId === currentActor.userId) {
          return { allowed: false, reason: "object_denied" };
        }
        return { allowed: true };
      },
    },
    stepUp: {
      async requireMfaEnrolment({ actor: currentActor }) {
        return currentActor.mfaEnrolled;
      },
      async requireFreshMfa({ actor: currentActor }) {
        return freshMfaUsers.has(currentActor.userId)
          ? { allowed: true }
          : { allowed: false, requirement: "mfa" };
      },
    },
    securityAudit: {
      async emitDenied(input) {
        deniedAudits.push(input.event);
      },
      async emitPolicyBlocked(input) {
        audits.push({
          action: "organisation.deletion.blocked",
          actorUserId: input.actor.userId,
          targetType: "organisation",
          result: "blocked",
          reasonCode: "destructive_policy_unresolved",
          requestId: input.requestId,
          occurredAt: new Date(SYNTHETIC_NOW),
          ...(input.actor.activeOrganisationId
            ? { organisationId: input.actor.activeOrganisationId }
            : {}),
        });
      },
    },
    rateLimiter: {
      async consume(input) {
        rateLimitCalls.push(input.operation);
        return true;
      },
    },
    billing: {
      async getProjection() {
        billingCalls.push("projection");
        return {
          state: "ready",
          organisationId: billingProjectionOrganisationId,
          summary: {
            plan: {
              offerKey: "business",
              billingTerm: "annual",
              displayName: "Business",
            },
            subscriptionStatus: "active",
            recurringTotal: {
              formattedTotal: "£749.00",
              cadence: "year",
              taxDisclosure: "Taxes calculated at checkout.",
            },
            nextBilledAt: "2027-08-29T12:00:00.000Z",
            currentPeriodEndsAt: "2027-08-29T12:00:00.000Z",
            cancellationEffectiveAt: null,
            lastReconciledAt: "2026-08-29T11:55:00.000Z",
            capabilities: {
              canOpenCustomerPortal: true,
              canPreviewPlanChange: true,
              allowedPlanChangeOfferCodes: [],
              canPreviewCancellation: true,
            },
          },
          history: {
            state: "ready",
            source: "projection",
            items: [
              {
                reference: "billing_ref_alpha_0001",
                occurredAt: "2026-08-29T11:00:00.000Z",
                description: "Business annual renewal",
                status: "paid",
                formattedTotal: "£749.00",
                invoiceAvailable: true,
              },
            ],
            nextCursor: null,
          },
        };
      },
      async getInvoiceHandoff(input) {
        billingCalls.push("invoice");
        return input.reference === "billing_ref_alpha_0001"
          ? {
              state: "ready",
              url: "https://billing.ipxease.example/invoices/temporary",
              expiresAt: "2026-08-29T12:05:00.000Z",
            }
          : { state: "not_found" };
      },
      async createCustomerPortalHandoff() {
        billingCalls.push("portal");
        return {
          state: "ready",
          url: customerPortalHandoffUrl("https://billing.ipxease.example/portal/temporary"),
          expiresAt: "2026-08-29T12:05:00.000Z",
        };
      },
    },
    licensingLinks: {
      async resolve(currentActor) {
        const organisationId = licensingLinksOrganisationId ?? currentActor.activeOrganisationId;
        if (licensingLinksOrganisationId) {
          return success({
            organisationId: licensingLinksOrganisationId,
            licence: "/account/licence",
            devices: "/account/devices",
          });
        }
        if (!organisationId) return failure("forbidden");
        const membership = findMembership(organisationId, currentActor.userId);
        if (!membership) return failure("forbidden");
        if (membership.role === "billing") {
          return success({ organisationId });
        }
        if (
          membership.role === "owner" ||
          membership.role === "admin" ||
          currentActor.userId === "usr_alpha_member"
        ) {
          return success({
            organisationId,
            licence: "/account/licence",
            devices: "/account/devices",
          });
        }
        return success({ organisationId });
      },
    },
    problems: {
      create(input) {
        const code = syntheticSafeProblemCode(input);
        return {
          type: syntheticSafeProblemType(code),
          title: input.title,
          status: input.status,
          code,
          detail: input.detail,
          requestId: input.requestId,
          ...(input.retryable === undefined ? {} : { retryable: input.retryable }),
          ...(input.fieldErrors === undefined ? {} : { fieldErrors: input.fieldErrors }),
        } satisfies OrganisationProblem;
      },
    },
    clock: { now: () => new Date(SYNTHETIC_NOW) },
  };

  return {
    dependencies,
    organisations,
    audits,
    notifications,
    deviceOutbox,
    setActiveCalls,
    freshMfaUsers,
    transactionCalls,
    deniedAudits,
    rateLimitCalls,
    billingCalls,
    setBillingProjectionOrganisationId(organisationId) {
      billingProjectionOrganisationId = organisationId;
    },
    setLicensingLinksOrganisationId(organisationId) {
      licensingLinksOrganisationId = organisationId;
    },
    findOrganisation,
    memberRole: (organisationId, memberId) =>
      findOrganisation(organisationId).members.find((member) => member.id === memberId)?.role,
  };
}
