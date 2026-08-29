import {
  mapSecurityFailure,
  problemActionResult,
  successActionResult,
  type SecurityActionResult,
} from "@/lib/security/safe-problem";

import type { OrganisationActorContext } from "../application/ports";
import type { OrganisationService } from "../application/service";
import type {
  AcceptOrganisationInvitationInput,
  ChangeOrganisationMemberRoleInput,
  CreateOrganisationInput,
  InvitationActionInput,
  InviteOrganisationMemberInput,
  OrganisationActionResult,
  OrganisationBillingHandoffReceipt,
  OrganisationInvoiceHandoffInput,
  OrganisationMutationReceipt,
  RemoveOrganisationMemberInput,
  SelectOrganisationInput,
  TransferOrganisationOwnershipInput,
  UpdateOrganisationInput,
} from "./types";

export interface OrganisationActionBindings {
  readonly service: OrganisationService;
  readonly resolveActor: () => Promise<OrganisationActorContext | null>;
  readonly createRequestId: () => string;
}

type ActionInputMap = {
  create: CreateOrganisationInput;
  select: SelectOrganisationInput;
  update: UpdateOrganisationInput;
  invite: InviteOrganisationMemberInput;
  resendInvitation: InvitationActionInput;
  revokeInvitation: InvitationActionInput;
  acceptInvitation: AcceptOrganisationInvitationInput;
  changeMemberRole: ChangeOrganisationMemberRoleInput;
  removeMember: RemoveOrganisationMemberInput;
  transferOwnership: TransferOrganisationOwnershipInput;
};

export type OrganisationActions = Readonly<{
  [K in keyof ActionInputMap]: (
    input: ActionInputMap[K],
  ) => Promise<SecurityActionResult<OrganisationMutationReceipt>>;
}> &
  Readonly<{
    getInvoiceHandoff(
      input: OrganisationInvoiceHandoffInput,
    ): Promise<SecurityActionResult<OrganisationBillingHandoffReceipt>>;
    createCustomerPortalHandoff(): Promise<SecurityActionResult<OrganisationBillingHandoffReceipt>>;
    requestDeletion(): Promise<SecurityActionResult<never>>;
  }>;

export function createOrganisationActions(
  bindings: OrganisationActionBindings,
): OrganisationActions {
  const invoke = async <T>(
    operation: (
      actor: OrganisationActorContext,
      requestId: string,
    ) => Promise<OrganisationActionResult<T>>,
  ): Promise<SecurityActionResult<T>> => {
    const requestId = bindings.createRequestId();
    try {
      const actor = await bindings.resolveActor();
      if (!actor) {
        return problemActionResult<T>(mapSecurityFailure("unauthenticated", requestId));
      }
      const result = await operation(actor, requestId);
      return result.ok
        ? successActionResult(result.data, requestId)
        : problemActionResult<T>(result.problem);
    } catch {
      // ASVS 16.5.1: no exception, SQL, vendor, or object detail crosses the seam.
      return problemActionResult<T>(mapSecurityFailure("internal", requestId));
    }
  };

  return {
    create: (input) =>
      invoke((actor, requestId) => bindings.service.createOrganisation(actor, input, requestId)),
    select: (input) =>
      invoke((actor, requestId) => bindings.service.selectOrganisation(actor, input, requestId)),
    update: (input) =>
      invoke((actor, requestId) => bindings.service.updateOrganisation(actor, input, requestId)),
    invite: (input) =>
      invoke((actor, requestId) => bindings.service.inviteMember(actor, input, requestId)),
    resendInvitation: (input) =>
      invoke((actor, requestId) => bindings.service.resendInvitation(actor, input, requestId)),
    revokeInvitation: (input) =>
      invoke((actor, requestId) => bindings.service.revokeInvitation(actor, input, requestId)),
    acceptInvitation: (input) =>
      invoke((actor, requestId) => bindings.service.acceptInvitation(actor, input, requestId)),
    changeMemberRole: (input) =>
      invoke((actor, requestId) => bindings.service.changeMemberRole(actor, input, requestId)),
    removeMember: (input) =>
      invoke((actor, requestId) => bindings.service.removeMember(actor, input, requestId)),
    transferOwnership: (input) =>
      invoke((actor, requestId) => bindings.service.transferOwnership(actor, input, requestId)),
    getInvoiceHandoff: (input) =>
      invoke((actor, requestId) => bindings.service.getInvoiceHandoff(actor, input, requestId)),
    createCustomerPortalHandoff: () =>
      invoke((actor, requestId) => bindings.service.createCustomerPortalHandoff(actor, requestId)),
    requestDeletion: () =>
      invoke((actor, requestId) => bindings.service.requestDeletion(actor, requestId)),
  };
}
