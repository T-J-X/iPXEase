import type { AuditEvent } from "../audit";
import type { EnqueueOutboxJobCommand } from "../jobs";
import type { ActionResult } from "../problem";
import type {
  OrganisationMemberLicensingConsequenceReceiptV1,
  OrganisationMemberLicensingImpact,
} from "@/features/licensing/public/organisation-licensing-consequences";
import type {
  AcceptOrganisationInvitationCommand,
  AcceptOrganisationInvitationResult,
  ChangeOrganisationRoleCommand,
  ChangeOrganisationRoleResult,
  RemoveOrganisationMemberCommand,
  RemoveOrganisationMemberResult,
  RequestOrganisationDeletionCommand,
  RequestOrganisationDeletionResult,
  TransferOrganisationOwnershipCommand,
  TransferOrganisationOwnershipResult,
} from "../organisations";

type SucceededData<Result> = Result extends {
  readonly status: "succeeded";
  readonly data: infer Data;
}
  ? Data
  : never;

export interface ChangeOrganisationRoleTransaction {
  readonly command: ChangeOrganisationRoleCommand;
  readonly auditEvent: AuditEvent;
}

export interface RemoveOrganisationMemberTransaction {
  readonly command: RemoveOrganisationMemberCommand;
  readonly auditEvent: AuditEvent;
  readonly licensingImpact: OrganisationMemberLicensingImpact;
}

export type RemoveOrganisationMemberTransactionResult = ActionResult<
  SucceededData<RemoveOrganisationMemberResult> &
    Readonly<{
      licensing: OrganisationMemberLicensingConsequenceReceiptV1;
    }>
>;

export interface TransferOrganisationOwnershipTransaction {
  readonly command: TransferOrganisationOwnershipCommand;
  readonly auditEvent: AuditEvent;
}

export interface RequestOrganisationDeletionTransaction {
  readonly command: RequestOrganisationDeletionCommand;
  /** Outcome is set to denied for a blocked deletion. */
  readonly auditEvent: AuditEvent;
  readonly consequences: readonly EnqueueOutboxJobCommand[];
}

export interface AcceptOrganisationInvitationTransaction {
  readonly command: AcceptOrganisationInvitationCommand;
  readonly auditEvent: AuditEvent;
}

/**
 * Implementations lock the organisation row, re-read live actor membership,
 * compare both revisions, derive notification recipients/presentation from
 * locked committed rows, and commit Better Auth rows plus all side effects in
 * the same short transaction. Callers never construct private email payloads.
 */
export interface OrganisationTransactionGateway {
  changeMemberRole(
    transaction: ChangeOrganisationRoleTransaction,
  ): Promise<ChangeOrganisationRoleResult>;
  removeMember(
    transaction: RemoveOrganisationMemberTransaction,
  ): Promise<RemoveOrganisationMemberTransactionResult>;
  transferOwnership(
    transaction: TransferOrganisationOwnershipTransaction,
  ): Promise<TransferOrganisationOwnershipResult>;
  requestDeletion(
    transaction: RequestOrganisationDeletionTransaction,
  ): Promise<RequestOrganisationDeletionResult>;
  acceptInvitationWithMemberLimit(
    transaction: AcceptOrganisationInvitationTransaction,
  ): Promise<AcceptOrganisationInvitationResult>;
}
