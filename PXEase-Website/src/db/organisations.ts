import { createHash } from "node:crypto";
import { and, count, eq, inArray, sql } from "drizzle-orm";
import {
  ORGANISATION_MEMBER_DEVICE_DEACTIVATION_JOB_CONTRACT,
  ORGANISATION_MEMBER_LICENSING_CONSEQUENCE_CONTRACT,
  type OrganisationMemberDeviceDeactivationJobV1,
} from "../contracts/licensing";
import type { AuditEvent } from "../contracts/audit";
import type { EmailIntentKind, EmailPresentationByKind } from "../contracts/email";
import type {
  AcceptOrganisationInvitationResult,
  ChangeOrganisationRoleResult,
  OrganisationAggregateVersion,
  OrganisationConsequenceRevision,
  OrganisationMemberDto,
  RequestOrganisationDeletionResult,
  TransferOrganisationOwnershipResult,
} from "../contracts/organisations";
import type { ActionResult, ProblemCode } from "../contracts/problem";
import type { IsoDateTime, LocaleCode, RequestId } from "../contracts/shared";
import type {
  AcceptOrganisationInvitationTransaction,
  ChangeOrganisationRoleTransaction,
  OrganisationTransactionGateway,
  RemoveOrganisationMemberTransaction,
  RemoveOrganisationMemberTransactionResult,
  RequestOrganisationDeletionTransaction,
  TransferOrganisationOwnershipTransaction,
} from "../contracts/gateways/organisation-transaction";
import type { Database } from "./client";
import { invitation, member, organization, user } from "./schema/auth";
import { customerProfiles, entitlements } from "./schema/commerce";
import { licenseActivations, licenses, organisationLicenceAssignments } from "./schema/licensing";
import { auditEvents, emailIntents, outboxJobs } from "./schema/operations";

type DatabaseTransaction = Parameters<Parameters<Database["transaction"]>[0]>[0];

interface LockedOrganisation {
  readonly id: string;
  readonly name: string;
  readonly aggregateVersion: bigint;
  readonly consequenceRevision: bigint;
  readonly deletionState: string;
}

function asIsoDateTime(value: Date): IsoDateTime {
  // Date#toISOString guarantees the validated wire representation.
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- checked ISO branding boundary
  return value.toISOString() as IsoDateTime;
}

export function encodeOrganisationAggregateVersion(value: bigint): OrganisationAggregateVersion {
  if (value < 0n) throw new RangeError("Aggregate version cannot be negative");
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- checked decimal revision branding
  return value.toString(10) as OrganisationAggregateVersion;
}

export function encodeOrganisationConsequenceRevision(
  value: bigint,
): OrganisationConsequenceRevision {
  if (value < 0n) throw new RangeError("Consequence revision cannot be negative");
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- checked decimal revision branding
  return value.toString(10) as OrganisationConsequenceRevision;
}

function parseRevision(value: string): bigint | undefined {
  if (!/^(0|[1-9][0-9]*)$/.test(value)) return undefined;
  try {
    return BigInt(value);
  } catch {
    return undefined;
  }
}

function problem<Value>(
  requestId: RequestId,
  code: ProblemCode,
  title: string,
  status: number,
): ActionResult<Value> {
  return {
    status: "failed",
    problem: {
      type: `urn:ipxease:problem:${code}`,
      title,
      status,
      code,
      requestId,
    },
  };
}

function maskedEmail(address: string): string {
  const separator = address.lastIndexOf("@");
  if (separator <= 0) return "***";
  return `${address.slice(0, 1)}***${address.slice(separator)}`;
}

function organisationRole(value: string): OrganisationMemberDto["role"] {
  switch (value) {
    case "owner":
    case "admin":
    case "billing":
    case "member":
      return value;
    default:
      throw new Error("Stored organisation role is invalid");
  }
}

function localeCode(value: string): LocaleCode {
  try {
    const locale = new Intl.Locale(value);
    if (!locale.baseName) throw new Error("Locale has no base name");
  } catch {
    throw new Error("Stored locale is invalid");
  }
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- validated BCP 47 locale branding
  return value as LocaleCode;
}

function memberDto(
  row: {
    id: string;
    name: string;
    email: string;
    role: string;
    createdAt: Date;
  },
  currentUserId: string,
  userId: string,
): OrganisationMemberDto {
  return {
    memberId: row.id,
    displayName: row.name,
    maskedEmail: maskedEmail(row.email),
    role: organisationRole(row.role),
    joinedAt: asIsoDateTime(row.createdAt),
    isCurrentPrincipal: currentUserId === userId,
  };
}

async function lockOrganisation(
  tx: DatabaseTransaction,
  id: string,
): Promise<LockedOrganisation | undefined> {
  const rows = await tx
    .select({
      id: organization.id,
      name: organization.name,
      aggregateVersion: organization.aggregateVersion,
      consequenceRevision: organization.consequenceRevision,
      deletionState: organization.deletionState,
    })
    .from(organization)
    .where(eq(organization.id, id))
    .for("update");
  return rows[0];
}

async function actorMembership(tx: DatabaseTransaction, organizationId: string, userId: string) {
  const rows = await tx
    .select({ id: member.id, role: member.role })
    .from(member)
    .where(and(eq(member.organizationId, organizationId), eq(member.userId, userId)));
  return rows[0];
}

function revisionsMatch(
  organizationRow: LockedOrganisation,
  aggregate: OrganisationAggregateVersion,
  consequence: OrganisationConsequenceRevision,
): boolean {
  return (
    parseRevision(aggregate) === organizationRow.aggregateVersion &&
    parseRevision(consequence) === organizationRow.consequenceRevision
  );
}

async function persistAudit(tx: DatabaseTransaction, event: AuditEvent): Promise<void> {
  await tx.insert(auditEvents).values({
    id: event.id,
    occurredAt: new Date(event.occurredAt),
    requestId: event.requestId,
    actorKind: event.actor.kind,
    actorUserId: event.actor.kind === "user" ? event.actor.userId : null,
    actorSessionId: event.actor.kind === "user" ? (event.actor.sessionId ?? null) : null,
    actorOrganizationId:
      event.actor.kind === "user" ? (event.actor.activeOrganizationId ?? null) : null,
    actorComponent:
      event.actor.kind === "system"
        ? event.actor.component
        : event.actor.kind === "provider"
          ? event.actor.provider
          : null,
    action: event.action,
    targetType: event.target.type,
    targetOpaqueId: event.target.opaqueId ?? null,
    outcome: event.outcome,
    reasonCode: event.reasonCode ?? null,
    securityEventKind: event.securityEventKind ?? null,
    context: event.context ?? {},
  });
}

interface OrganisationEmailRecipient {
  readonly userId: string;
  readonly name: string;
  readonly email: string;
  readonly locale: LocaleCode;
}

type OrganisationEmailKind = Extract<
  EmailIntentKind,
  | "organisation_invitation_accepted"
  | "organisation_member_role_changed"
  | "organisation_member_removed"
  | "organisation_ownership_transferred"
>;

async function loadOrganisationEmailRecipient(
  tx: DatabaseTransaction,
  userId: string,
): Promise<OrganisationEmailRecipient | undefined> {
  const rows = await tx
    .select({
      userId: user.id,
      name: user.name,
      email: user.email,
      locale: customerProfiles.locale,
    })
    .from(user)
    .leftJoin(customerProfiles, eq(customerProfiles.userId, user.id))
    .where(eq(user.id, userId))
    .limit(1);
  const row = rows[0];
  return row
    ? {
        userId: row.userId,
        name: row.name,
        email: row.email,
        locale: localeCode(row.locale ?? "en-GB"),
      }
    : undefined;
}

async function persistOrganisationEmail<Kind extends OrganisationEmailKind>(
  tx: DatabaseTransaction,
  input: Readonly<{
    kind: Kind;
    recipient: OrganisationEmailRecipient;
    organizationId: string;
    consequenceRevision: bigint;
    occurredAt: Date;
    presentation: EmailPresentationByKind[Kind];
    recipientRole?: "previous_owner" | "new_owner";
  }>,
): Promise<void> {
  const dedupeKeyDigest = createHash("sha256")
    .update(
      [
        input.kind,
        input.organizationId,
        input.recipient.userId,
        input.consequenceRevision.toString(10),
        input.recipientRole ?? "single",
      ].join(":"),
      "utf8",
    )
    .digest("hex");
  await tx
    .insert(emailIntents)
    .values({
      kind: input.kind,
      recipientAddress: input.recipient.email,
      recipientDisplayName: input.recipient.name,
      locale: input.recipient.locale,
      occurredAt: input.occurredAt,
      presentation: input.presentation,
      dedupeKeyDigest,
    })
    .onConflictDoNothing();
}

async function persistOutbox(
  tx: DatabaseTransaction,
  commands: RequestOrganisationDeletionTransaction["consequences"],
): Promise<void> {
  if (commands.length === 0) return;
  await tx.insert(outboxJobs).values(
    commands.map((command) => ({
      kind: command.kind,
      dedupeKeyDigest: command.dedupeKeyDigest,
      aggregateType: command.aggregateType,
      aggregateId: command.aggregateId,
      payloadSchemaVersion: command.payload.schemaVersion,
      payload: command.payload.data,
      availableAt: new Date(command.availableAt),
      maxAttempts: command.maxAttempts,
    })),
  );
}

async function loadMember(tx: DatabaseTransaction, organizationId: string, memberId: string) {
  const rows = await tx
    .select({
      id: member.id,
      organizationId: member.organizationId,
      userId: member.userId,
      role: member.role,
      createdAt: member.createdAt,
      name: user.name,
      email: user.email,
    })
    .from(member)
    .innerJoin(user, eq(user.id, member.userId))
    .where(and(eq(member.id, memberId), eq(member.organizationId, organizationId)))
    .for("update");
  return rows[0];
}

function activeOrganisationId(
  principal: ChangeOrganisationRoleTransaction["command"]["principal"],
): string | undefined {
  return principal.activeOrganisation?.id;
}

/**
 * Canonical organisation transaction composition. Better Auth invitation and
 * member writes are performed directly on the same Drizzle transaction because
 * Better Auth 1.7.2's stock invitation endpoint does not expose this lock scope.
 */
export function organisationTransactionGateway(database: Database): OrganisationTransactionGateway {
  return {
    async changeMemberRole(
      input: ChangeOrganisationRoleTransaction,
    ): Promise<ChangeOrganisationRoleResult> {
      const { command } = input;
      const organizationId = activeOrganisationId(command.principal);
      if (!organizationId) {
        return problem(command.requestId, "forbidden", "Organisation required", 403);
      }

      return database.transaction(async (tx) => {
        const org = await lockOrganisation(tx, organizationId);
        if (!org || org.deletionState !== "active") {
          return problem(command.requestId, "conflict", "Organisation unavailable", 409);
        }
        const actor = await actorMembership(tx, organizationId, command.principal.userId);
        if (!actor || !["owner", "admin"].includes(actor.role)) {
          return problem(command.requestId, "forbidden", "Permission denied", 403);
        }
        if (
          !revisionsMatch(
            org,
            command.expectedAggregateVersion,
            command.expectedConsequenceRevision,
          )
        ) {
          return problem(command.requestId, "conflict", "Organisation changed", 409);
        }
        const target = await loadMember(tx, organizationId, command.memberId);
        if (!target) {
          return problem(command.requestId, "not_found", "Member not found", 404);
        }
        if (target.role === "owner") {
          return problem(
            command.requestId,
            "state_transition_rejected",
            "Transfer ownership before changing this role",
            409,
          );
        }

        const aggregateVersion = org.aggregateVersion + 1n;
        const consequenceRevision = org.consequenceRevision + 1n;
        const changedAt = new Date(input.auditEvent.occurredAt);
        const recipient = await loadOrganisationEmailRecipient(tx, target.userId);
        if (!recipient) {
          return problem(command.requestId, "conflict", "Member unavailable", 409);
        }
        await tx.update(member).set({ role: command.role }).where(eq(member.id, target.id));
        await tx
          .update(organization)
          .set({ aggregateVersion, consequenceRevision, updatedAt: changedAt })
          .where(eq(organization.id, organizationId));
        await persistAudit(tx, input.auditEvent);
        await persistOrganisationEmail(tx, {
          kind: "organisation_member_role_changed",
          recipient,
          organizationId,
          consequenceRevision,
          occurredAt: changedAt,
          presentation: {
            organisationDisplayName: org.name,
            roleLabel: command.role,
          },
        });

        return {
          status: "succeeded",
          data: {
            member: memberDto(
              { ...target, role: command.role },
              command.principal.userId,
              target.userId,
            ),
            aggregateVersion: encodeOrganisationAggregateVersion(aggregateVersion),
            consequenceRevision: encodeOrganisationConsequenceRevision(consequenceRevision),
          },
        };
      });
    },

    async removeMember(
      input: RemoveOrganisationMemberTransaction,
    ): Promise<RemoveOrganisationMemberTransactionResult> {
      const { command } = input;
      const organizationId = activeOrganisationId(command.principal);
      if (!organizationId) {
        return problem(command.requestId, "forbidden", "Organisation required", 403);
      }

      return database.transaction(async (tx) => {
        const org = await lockOrganisation(tx, organizationId);
        if (!org || org.deletionState !== "active") {
          return problem(command.requestId, "conflict", "Organisation unavailable", 409);
        }
        const actor = await actorMembership(tx, organizationId, command.principal.userId);
        if (!actor || !["owner", "admin"].includes(actor.role)) {
          return problem(command.requestId, "forbidden", "Permission denied", 403);
        }
        if (
          !revisionsMatch(
            org,
            command.expectedAggregateVersion,
            command.expectedConsequenceRevision,
          )
        ) {
          return problem(command.requestId, "conflict", "Organisation changed", 409);
        }
        if (input.licensingImpact.revision !== command.expectedConsequenceRevision) {
          return problem(command.requestId, "conflict", "Licensing impact changed", 409);
        }
        const target = await loadMember(tx, organizationId, command.memberId);
        if (!target) {
          return problem(command.requestId, "not_found", "Member not found", 404);
        }
        if (target.role === "owner") {
          return problem(
            command.requestId,
            "state_transition_rejected",
            "Transfer ownership before removing this member",
            409,
          );
        }

        const assignments = await tx
          .select({
            id: organisationLicenceAssignments.id,
            licenseId: organisationLicenceAssignments.licenseId,
          })
          .from(organisationLicenceAssignments)
          .where(
            and(
              eq(organisationLicenceAssignments.organizationId, organizationId),
              eq(organisationLicenceAssignments.memberId, target.id),
              eq(organisationLicenceAssignments.state, "active"),
            ),
          )
          .for("update");
        const assignmentIds = assignments.map((assignment) => assignment.id);
        const activations =
          assignmentIds.length === 0
            ? []
            : await tx
                .select({
                  id: licenseActivations.id,
                  licenseId: licenseActivations.licenseId,
                })
                .from(licenseActivations)
                .where(
                  and(
                    inArray(licenseActivations.assignmentId, assignmentIds),
                    eq(licenseActivations.status, "active"),
                  ),
                )
                .for("update");
        if (
          assignments.length !== input.licensingImpact.assignedLicences ||
          activations.length !== input.licensingImpact.assignedDevices
        ) {
          return problem(command.requestId, "conflict", "Licensing impact changed", 409);
        }

        const removedAt = new Date(input.auditEvent.occurredAt);
        const aggregateVersion = org.aggregateVersion + 1n;
        const consequenceRevision = org.consequenceRevision + 1n;
        const recipient = await loadOrganisationEmailRecipient(tx, target.userId);
        if (!recipient) {
          return problem(command.requestId, "conflict", "Member unavailable", 409);
        }
        if (assignmentIds.length > 0) {
          await tx
            .update(organisationLicenceAssignments)
            .set({
              state: "released",
              releasedAt: removedAt,
              releasedByRequestId: command.requestId,
              consequenceRevision,
              version: sql`${organisationLicenceAssignments.version} + 1`,
              updatedAt: removedAt,
            })
            .where(inArray(organisationLicenceAssignments.id, assignmentIds));
        }
        if (activations.length > 0) {
          await tx
            .update(licenseActivations)
            .set({
              status: "deactivating",
              projectionVersion: sql`${licenseActivations.projectionVersion} + 1`,
              updatedAt: removedAt,
            })
            .where(
              inArray(
                licenseActivations.id,
                activations.map((activation) => activation.id),
              ),
            );
          const jobs = activations.map((activation) => {
            const payload: OrganisationMemberDeviceDeactivationJobV1 = {
              contract: ORGANISATION_MEMBER_DEVICE_DEACTIVATION_JOB_CONTRACT,
              kind: "deactivate_device",
              licenceId: activation.licenseId,
              activationId: activation.id,
              membershipId: target.id,
              consequenceRevision: consequenceRevision.toString(10),
              idempotencyKey: [
                ORGANISATION_MEMBER_DEVICE_DEACTIVATION_JOB_CONTRACT,
                target.id,
                activation.id,
                consequenceRevision.toString(10),
              ].join(":"),
              requestedAt: removedAt.toISOString(),
            };
            return {
              kind: "deactivate_device",
              dedupeKeyDigest: createHash("sha256")
                .update(payload.idempotencyKey, "utf8")
                .digest("hex"),
              aggregateType: "license_activation",
              aggregateId: payload.activationId,
              payloadSchemaVersion: 1,
              payload,
              availableAt: removedAt,
              maxAttempts: 12,
            };
          });
          await tx.insert(outboxJobs).values(jobs);
        }
        await tx.delete(member).where(eq(member.id, target.id));
        await tx
          .update(organization)
          .set({ aggregateVersion, consequenceRevision, updatedAt: removedAt })
          .where(eq(organization.id, organizationId));
        await persistAudit(tx, input.auditEvent);
        await persistOrganisationEmail(tx, {
          kind: "organisation_member_removed",
          recipient,
          organizationId,
          consequenceRevision,
          occurredAt: removedAt,
          presentation: { organisationDisplayName: org.name },
        });

        return {
          status: "succeeded",
          data: {
            removedMemberId: target.id,
            aggregateVersion: encodeOrganisationAggregateVersion(aggregateVersion),
            consequenceRevision: encodeOrganisationConsequenceRevision(consequenceRevision),
            removedAt: asIsoDateTime(removedAt),
            licensing: {
              contract: ORGANISATION_MEMBER_LICENSING_CONSEQUENCE_CONTRACT,
              previousRevision: org.consequenceRevision.toString(10),
              resultingRevision: consequenceRevision.toString(10),
              releasedAssignmentCount: assignments.length,
              queuedDeviceDeactivationCount: activations.length,
            },
          },
        };
      });
    },

    async transferOwnership(
      input: TransferOrganisationOwnershipTransaction,
    ): Promise<TransferOrganisationOwnershipResult> {
      const { command } = input;
      const organizationId = activeOrganisationId(command.principal);
      if (!organizationId) {
        return problem(command.requestId, "forbidden", "Organisation required", 403);
      }

      return database.transaction(async (tx) => {
        const org = await lockOrganisation(tx, organizationId);
        if (!org || org.deletionState !== "active") {
          return problem(command.requestId, "conflict", "Organisation unavailable", 409);
        }
        const actor = await actorMembership(tx, organizationId, command.principal.userId);
        if (!actor || actor.role !== "owner") {
          return problem(command.requestId, "forbidden", "Owner permission required", 403);
        }
        if (
          !revisionsMatch(
            org,
            command.expectedAggregateVersion,
            command.expectedConsequenceRevision,
          )
        ) {
          return problem(command.requestId, "conflict", "Organisation changed", 409);
        }
        const successor = await loadMember(tx, organizationId, command.successorMemberId);
        if (!successor || successor.role === "owner") {
          return problem(command.requestId, "not_found", "Successor not found", 404);
        }
        const previousOwner = await loadMember(tx, organizationId, actor.id);
        if (!previousOwner) {
          return problem(command.requestId, "conflict", "Owner unavailable", 409);
        }
        const previousOwnerRecipient = await loadOrganisationEmailRecipient(
          tx,
          previousOwner.userId,
        );
        const successorRecipient = await loadOrganisationEmailRecipient(tx, successor.userId);
        if (!previousOwnerRecipient || !successorRecipient) {
          return problem(command.requestId, "conflict", "Member unavailable", 409);
        }

        const transferredAt = new Date(input.auditEvent.occurredAt);
        const aggregateVersion = org.aggregateVersion + 1n;
        const consequenceRevision = org.consequenceRevision + 1n;
        await tx.update(member).set({ role: "admin" }).where(eq(member.id, actor.id));
        await tx.update(member).set({ role: "owner" }).where(eq(member.id, successor.id));
        await tx
          .update(organization)
          .set({
            aggregateVersion,
            consequenceRevision,
            updatedAt: transferredAt,
          })
          .where(eq(organization.id, organizationId));
        await persistAudit(tx, input.auditEvent);
        await persistOrganisationEmail(tx, {
          kind: "organisation_ownership_transferred",
          recipient: previousOwnerRecipient,
          organizationId,
          consequenceRevision,
          occurredAt: transferredAt,
          recipientRole: "previous_owner",
          presentation: {
            organisationDisplayName: org.name,
            recipientRole: "previous_owner",
          },
        });
        await persistOrganisationEmail(tx, {
          kind: "organisation_ownership_transferred",
          recipient: successorRecipient,
          organizationId,
          consequenceRevision,
          occurredAt: transferredAt,
          recipientRole: "new_owner",
          presentation: {
            organisationDisplayName: org.name,
            recipientRole: "new_owner",
          },
        });

        return {
          status: "succeeded",
          data: {
            transferredAt: asIsoDateTime(transferredAt),
            aggregateVersion: encodeOrganisationAggregateVersion(aggregateVersion),
            consequenceRevision: encodeOrganisationConsequenceRevision(consequenceRevision),
          },
        };
      });
    },

    async requestDeletion(
      input: RequestOrganisationDeletionTransaction,
    ): Promise<RequestOrganisationDeletionResult> {
      const { command } = input;
      const organizationId = activeOrganisationId(command.principal);
      if (!organizationId) {
        return problem(command.requestId, "forbidden", "Organisation required", 403);
      }

      return database.transaction(async (tx) => {
        const org = await lockOrganisation(tx, organizationId);
        if (!org) {
          return problem(command.requestId, "not_found", "Organisation not found", 404);
        }
        const actor = await actorMembership(tx, organizationId, command.principal.userId);
        if (!actor || actor.role !== "owner") {
          return problem(command.requestId, "forbidden", "Owner permission required", 403);
        }
        if (
          !revisionsMatch(
            org,
            command.expectedAggregateVersion,
            command.expectedConsequenceRevision,
          )
        ) {
          return problem(command.requestId, "conflict", "Organisation changed", 409);
        }

        const [entitlementCount, licenceCount] = await Promise.all([
          tx
            .select({ value: count() })
            .from(entitlements)
            .where(
              and(
                eq(entitlements.ownerOrganizationId, organizationId),
                inArray(entitlements.status, [
                  "pending_payment",
                  "paid_provisioning",
                  "active",
                  "past_due_grace",
                  "cancel_scheduled",
                ]),
              ),
            ),
          tx
            .select({ value: count() })
            .from(licenses)
            .where(
              and(
                eq(licenses.ownerOrganizationId, organizationId),
                inArray(licenses.status, ["provisioning", "active", "suspended"]),
              ),
            ),
        ]);
        const blocked = (entitlementCount[0]?.value ?? 0) > 0 || (licenceCount[0]?.value ?? 0) > 0;
        const aggregateVersion = org.aggregateVersion + 1n;
        const consequenceRevision = org.consequenceRevision + 1n;
        const changedAt = new Date(input.auditEvent.occurredAt);
        await tx
          .update(organization)
          .set({
            aggregateVersion,
            consequenceRevision,
            deletionState: blocked ? "deletion_blocked" : "deletion_pending",
            updatedAt: changedAt,
          })
          .where(eq(organization.id, organizationId));
        if (!blocked) {
          await persistOutbox(tx, input.consequences);
        }
        await persistAudit(tx, input.auditEvent);

        return {
          status: "succeeded",
          data: {
            disposition: blocked ? "blocked" : "scheduled",
            aggregateVersion: encodeOrganisationAggregateVersion(aggregateVersion),
            consequenceRevision: encodeOrganisationConsequenceRevision(consequenceRevision),
            ...(blocked ? { reasonCode: "active_entitlement_or_licence" } : {}),
          },
        };
      });
    },

    async acceptInvitationWithMemberLimit(
      input: AcceptOrganisationInvitationTransaction,
    ): Promise<AcceptOrganisationInvitationResult> {
      const { command } = input;
      return database.transaction(async (tx) => {
        const invitations = await tx
          .select()
          .from(invitation)
          .where(eq(invitation.id, command.invitationId))
          .for("update");
        const invitationRow = invitations[0];
        if (!invitationRow) {
          return problem(command.requestId, "not_found", "Invitation not found", 404);
        }
        const org = await lockOrganisation(tx, invitationRow.organizationId);
        if (!org || org.deletionState !== "active") {
          return problem(command.requestId, "conflict", "Organisation unavailable", 409);
        }
        const invitedUsers = await tx
          .select({ name: user.name, email: user.email })
          .from(user)
          .where(eq(user.id, command.principal.userId));
        const invitedUser = invitedUsers[0];
        if (
          !invitedUser ||
          invitedUser.email.toLocaleLowerCase("en-US") !==
            invitationRow.email.toLocaleLowerCase("en-US")
        ) {
          return problem(command.requestId, "forbidden", "Invitation does not match", 403);
        }
        const existing = await tx
          .select({
            id: member.id,
            userId: member.userId,
            role: member.role,
            createdAt: member.createdAt,
            name: user.name,
            email: user.email,
          })
          .from(member)
          .innerJoin(user, eq(user.id, member.userId))
          .where(
            and(eq(member.organizationId, org.id), eq(member.userId, command.principal.userId)),
          );
        if (invitationRow.status === "accepted" && existing[0]) {
          return {
            status: "succeeded",
            data: {
              disposition: "already_accepted",
              member: memberDto(existing[0], command.principal.userId, existing[0].userId),
              aggregateVersion: encodeOrganisationAggregateVersion(org.aggregateVersion),
              consequenceRevision: encodeOrganisationConsequenceRevision(org.consequenceRevision),
            },
          };
        }
        if (
          invitationRow.status !== "pending" ||
          invitationRow.expiresAt <= new Date(input.auditEvent.occurredAt) ||
          invitationRow.role === "owner"
        ) {
          return problem(command.requestId, "conflict", "Invitation is unavailable", 409);
        }

        const entitlementLimits = await tx
          .select({ memberLimit: entitlements.memberLimit })
          .from(entitlements)
          .where(
            and(
              eq(entitlements.ownerOrganizationId, org.id),
              inArray(entitlements.status, ["active", "past_due_grace", "cancel_scheduled"]),
            ),
          )
          .orderBy(sql`${entitlements.memberLimit} desc`)
          .limit(1);
        const memberLimit = entitlementLimits[0]?.memberLimit ?? 1;
        const memberCounts = await tx
          .select({ value: count() })
          .from(member)
          .where(eq(member.organizationId, org.id));
        if ((memberCounts[0]?.value ?? 0) >= memberLimit) {
          return problem(command.requestId, "conflict", "Member limit reached", 409);
        }

        const acceptedAt = new Date(input.auditEvent.occurredAt);
        const role = invitationRow.role ?? "member";
        const recipient = await loadOrganisationEmailRecipient(tx, command.principal.userId);
        if (!recipient) {
          return problem(command.requestId, "conflict", "Account unavailable", 409);
        }
        await tx.insert(member).values({
          id: command.memberId,
          organizationId: org.id,
          userId: command.principal.userId,
          role,
          createdAt: acceptedAt,
        });
        await tx
          .update(invitation)
          .set({ status: "accepted" })
          .where(and(eq(invitation.id, invitationRow.id), eq(invitation.status, "pending")));
        const aggregateVersion = org.aggregateVersion + 1n;
        const consequenceRevision = org.consequenceRevision + 1n;
        await tx
          .update(organization)
          .set({ aggregateVersion, consequenceRevision, updatedAt: acceptedAt })
          .where(eq(organization.id, org.id));
        await persistAudit(tx, input.auditEvent);
        await persistOrganisationEmail(tx, {
          kind: "organisation_invitation_accepted",
          recipient,
          organizationId: org.id,
          consequenceRevision,
          occurredAt: acceptedAt,
          presentation: {
            organisationDisplayName: org.name,
            memberDisplayName: invitedUser.name,
          },
        });

        return {
          status: "succeeded",
          data: {
            disposition: "accepted",
            member: {
              memberId: command.memberId,
              displayName: invitedUser.name,
              maskedEmail: maskedEmail(invitedUser.email),
              role: organisationRole(role),
              joinedAt: asIsoDateTime(acceptedAt),
              isCurrentPrincipal: true,
            },
            aggregateVersion: encodeOrganisationAggregateVersion(aggregateVersion),
            consequenceRevision: encodeOrganisationConsequenceRevision(consequenceRevision),
          },
        };
      });
    },
  };
}

export const createOrganisationTransactionGateway = organisationTransactionGateway;

export {
  createOrganisationAtomicRateLimitStore,
  createOrganisationRateLimitSubjectResolver,
  createOrganisationSecurityAuditSink,
} from "./organisation-security";
export type {
  OrganisationInvitationRecipientReference,
  OrganisationRateLimitSubjectResolver,
  OrganisationRateLimitSubjectResolverConfig,
  OrganisationRateLimitSubjectRequest,
} from "./organisation-security";
