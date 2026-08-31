import { beforeEach, describe, expect, it, vi } from "vitest";

import {
  mapSecurityFailure,
  problemActionResult,
  successActionResult,
  type SecurityActionResult,
} from "@/lib/security/safe-problem";

import { INVITATION_GENERIC_ACTION_MESSAGE } from "../domain/policy";
import type { OrganisationActions } from "../public/actions";
import { INITIAL_ORGANISATION_FORM_STATE, type OrganisationMutationReceipt } from "../public/types";

const mocks = vi.hoisted(() => ({
  revalidatePath: vi.fn<(path: string) => void>(),
  redirect: vi.fn<(url: string) => never>((url) => {
    throw new Error(`redirect:${url}`);
  }),
  actions: {
    create: vi.fn<OrganisationActions["create"]>(),
    select: vi.fn<OrganisationActions["select"]>(),
    update: vi.fn<OrganisationActions["update"]>(),
    invite: vi.fn<OrganisationActions["invite"]>(),
    resendInvitation: vi.fn<OrganisationActions["resendInvitation"]>(),
    revokeInvitation: vi.fn<OrganisationActions["revokeInvitation"]>(),
    acceptInvitation: vi.fn<OrganisationActions["acceptInvitation"]>(),
    changeMemberRole: vi.fn<OrganisationActions["changeMemberRole"]>(),
    removeMember: vi.fn<OrganisationActions["removeMember"]>(),
    transferOwnership: vi.fn<OrganisationActions["transferOwnership"]>(),
    requestDeletion: vi.fn<() => Promise<SecurityActionResult<OrganisationMutationReceipt>>>(),
    getInvoiceHandoff: vi.fn<OrganisationActions["getInvoiceHandoff"]>(),
    createCustomerPortalHandoff: vi.fn<OrganisationActions["createCustomerPortalHandoff"]>(),
  },
}));

vi.mock("next/cache", () => ({ revalidatePath: mocks.revalidatePath }));
vi.mock("next/navigation", () => ({ redirect: mocks.redirect }));
vi.mock("../server/runtime", () => ({
  getOrganisationRuntime: () => ({ actions: mocks.actions }),
}));

import {
  acceptOrganisationInvitationAction,
  changeOrganisationMemberRoleAction,
  createOrganisationAction,
  inviteOrganisationMemberAction,
  openOrganisationBillingPortalAction,
  openOrganisationInvoiceAction,
  removeOrganisationMemberAction,
  requestOrganisationDeletionAction,
  resendOrganisationInvitationAction,
  revokeOrganisationInvitationAction,
  selectOrganisationAction,
  transferOrganisationOwnershipAction,
  updateOrganisationAction,
} from "../server/actions";

const REQUEST_ID = "request_w15_server_action";
const IDEMPOTENCY_KEY = "00000000-0000-4000-8000-000000000015";
const INVITATION_REFERENCE = "abcdefghijklmnopqrstuvwxyzABCDEF0123456789._~-";

function mutationSuccess(message = "Mutation completed.") {
  return successActionResult({ outcome: "updated" as const, message }, REQUEST_ID);
}

function mutationFailure() {
  return problemActionResult(mapSecurityFailure("object_not_found_or_forbidden", REQUEST_ID));
}

function form(values: Readonly<Record<string, string>>): FormData {
  const data = new FormData();
  for (const [name, value] of Object.entries(values)) data.set(name, value);
  return data;
}

beforeEach(() => {
  for (const action of Object.values(mocks.actions)) action.mockReset();
  mocks.revalidatePath.mockReset();
  mocks.redirect.mockClear();

  mocks.actions.create.mockResolvedValue(mutationSuccess("Created."));
  mocks.actions.select.mockResolvedValue(mutationSuccess("Selected."));
  mocks.actions.update.mockResolvedValue(mutationSuccess("Updated."));
  mocks.actions.invite.mockResolvedValue(mutationSuccess("Invited."));
  mocks.actions.resendInvitation.mockResolvedValue(mutationSuccess("Resent."));
  mocks.actions.revokeInvitation.mockResolvedValue(mutationSuccess("Revoked."));
  mocks.actions.acceptInvitation.mockResolvedValue(mutationSuccess("Accepted."));
  mocks.actions.changeMemberRole.mockResolvedValue(mutationSuccess("Role changed."));
  mocks.actions.removeMember.mockResolvedValue(mutationSuccess("Member removed."));
  mocks.actions.transferOwnership.mockResolvedValue(mutationSuccess("Ownership transferred."));
  mocks.actions.requestDeletion.mockResolvedValue(mutationFailure());
  mocks.actions.getInvoiceHandoff.mockResolvedValue(
    successActionResult(
      { url: "https://billing.ipxease.example/invoice", expiresAt: null },
      REQUEST_ID,
    ),
  );
  mocks.actions.createCustomerPortalHandoff.mockResolvedValue(
    successActionResult(
      { url: "https://billing.ipxease.example/portal", expiresAt: null },
      REQUEST_ID,
    ),
  );
});

describe("organisation form server actions", () => {
  it("validates and normalises every ordinary mutation before invoking runtime", async () => {
    await expect(
      createOrganisationAction(
        INITIAL_ORGANISATION_FORM_STATE,
        form({
          name: "  Gamma Engineering  ",
          slug: "  GAMMA-ENGINEERING  ",
          idempotencyKey: IDEMPOTENCY_KEY,
        }),
      ),
    ).resolves.toMatchObject({ status: "success", message: "Created." });
    expect(mocks.actions.create).toHaveBeenCalledWith({
      name: "Gamma Engineering",
      slug: "gamma-engineering",
      idempotencyKey: IDEMPOTENCY_KEY,
    });

    await selectOrganisationAction(
      INITIAL_ORGANISATION_FORM_STATE,
      form({ organisationId: "org_alpha" }),
    );
    await updateOrganisationAction(
      INITIAL_ORGANISATION_FORM_STATE,
      form({
        name: "Alpha Updated",
        expectedAggregateVersion: "7",
        idempotencyKey: IDEMPOTENCY_KEY,
      }),
    );
    await inviteOrganisationMemberAction(
      INITIAL_ORGANISATION_FORM_STATE,
      form({
        email: "NEW-MEMBER@EXAMPLE.COM",
        role: "admin",
        idempotencyKey: IDEMPOTENCY_KEY,
      }),
    );
    await changeOrganisationMemberRoleAction(
      INITIAL_ORGANISATION_FORM_STATE,
      form({
        memberId: "mem_alpha_member",
        role: "billing",
        expectedAggregateVersion: "7",
        expectedConsequenceRevision: "7",
      }),
    );
    await removeOrganisationMemberAction(
      INITIAL_ORGANISATION_FORM_STATE,
      form({
        memberId: "mem_alpha_member",
        expectedAggregateVersion: "7",
        expectedConsequenceRevision: "7",
        confirmation: "confirm",
      }),
    );
    await transferOrganisationOwnershipAction(
      INITIAL_ORGANISATION_FORM_STATE,
      form({
        targetMemberId: "mem_alpha_admin",
        expectedAggregateVersion: "7",
        expectedConsequenceRevision: "7",
        confirmation: "confirm",
      }),
    );

    expect(mocks.actions.select).toHaveBeenCalledWith({
      organisationId: "org_alpha",
    });
    expect(mocks.actions.update).toHaveBeenCalledOnce();
    expect(mocks.actions.invite).toHaveBeenCalledWith({
      email: "new-member@example.com",
      role: "admin",
      idempotencyKey: IDEMPOTENCY_KEY,
    });
    expect(mocks.actions.changeMemberRole).toHaveBeenCalledOnce();
    expect(mocks.actions.removeMember).toHaveBeenCalledWith({
      memberId: "mem_alpha_member",
      expectedAggregateVersion: "7",
      expectedConsequenceRevision: "7",
    });
    expect(mocks.actions.transferOwnership).toHaveBeenCalledOnce();
    expect(mocks.revalidatePath).toHaveBeenCalledWith("/account/organisation");
    expect(mocks.revalidatePath).toHaveBeenCalledWith("/account/organisation/billing");
  });

  it("returns field errors and fixed safe failures without calling invalid operations", async () => {
    const invalid = await createOrganisationAction(
      INITIAL_ORGANISATION_FORM_STATE,
      form({ name: "x", slug: "INVALID SLUG", idempotencyKey: "invalid" }),
    );
    expect(invalid).toMatchObject({
      status: "error",
      fieldErrors: expect.any(Object),
    });
    expect(mocks.actions.create).not.toHaveBeenCalled();

    mocks.actions.update.mockRejectedValueOnce(new Error("private database detail"));
    await expect(
      updateOrganisationAction(
        INITIAL_ORGANISATION_FORM_STATE,
        form({
          name: "Alpha",
          expectedAggregateVersion: "7",
          idempotencyKey: IDEMPOTENCY_KEY,
        }),
      ),
    ).resolves.toEqual({
      status: "error",
      message: "The organisation action failed safely. No change was confirmed.",
    });

    mocks.actions.select.mockResolvedValueOnce(mutationFailure());
    await expect(
      selectOrganisationAction(
        INITIAL_ORGANISATION_FORM_STATE,
        form({ organisationId: "org_unknown" }),
      ),
    ).resolves.toMatchObject({ status: "error", requestId: REQUEST_ID });
  });

  it("uses one generic invitation envelope for validation, rejection, and success", async () => {
    const invitationActions = [
      [resendOrganisationInvitationAction, mocks.actions.resendInvitation],
      [revokeOrganisationInvitationAction, mocks.actions.revokeInvitation],
      [acceptOrganisationInvitationAction, mocks.actions.acceptInvitation],
    ] as const;

    for (const [action, runtimeAction] of invitationActions) {
      // oxlint-disable-next-line no-await-in-loop -- Invitation envelopes are compared sequentially.
      const invalid = await action(
        INITIAL_ORGANISATION_FORM_STATE,
        form({ invitationRef: "invalid", idempotencyKey: "invalid" }),
      );
      expect(invalid).toEqual({
        status: "error",
        message: INVITATION_GENERIC_ACTION_MESSAGE,
      });
      expect(runtimeAction).not.toHaveBeenCalled();
    }

    await expect(
      resendOrganisationInvitationAction(
        INITIAL_ORGANISATION_FORM_STATE,
        form({
          invitationRef: "inv_ref_alpha_valid",
          idempotencyKey: IDEMPOTENCY_KEY,
        }),
      ),
    ).resolves.toMatchObject({ status: "success" });
    await expect(
      revokeOrganisationInvitationAction(
        INITIAL_ORGANISATION_FORM_STATE,
        form({
          invitationRef: "inv_ref_alpha_valid",
          idempotencyKey: IDEMPOTENCY_KEY,
        }),
      ),
    ).resolves.toMatchObject({ status: "success" });
    await expect(
      acceptOrganisationInvitationAction(
        INITIAL_ORGANISATION_FORM_STATE,
        form({
          invitationRef: INVITATION_REFERENCE,
          idempotencyKey: IDEMPOTENCY_KEY,
        }),
      ),
    ).resolves.toMatchObject({ status: "success" });

    mocks.actions.acceptInvitation.mockRejectedValueOnce(new Error("private invitation detail"));
    await expect(
      acceptOrganisationInvitationAction(
        INITIAL_ORGANISATION_FORM_STATE,
        form({
          invitationRef: INVITATION_REFERENCE,
          idempotencyKey: IDEMPOTENCY_KEY,
        }),
      ),
    ).resolves.toEqual({
      status: "error",
      message: INVITATION_GENERIC_ACTION_MESSAGE,
    });
  });

  it("keeps deletion blocked and maps both possible runtime result arms", async () => {
    await expect(
      requestOrganisationDeletionAction(INITIAL_ORGANISATION_FORM_STATE, new FormData()),
    ).resolves.toMatchObject({ status: "error", requestId: REQUEST_ID });

    mocks.actions.requestDeletion.mockResolvedValueOnce(mutationSuccess("Unexpected success"));
    await expect(
      requestOrganisationDeletionAction(INITIAL_ORGANISATION_FORM_STATE, new FormData()),
    ).resolves.toEqual({
      status: "success",
      message: "Deletion was requested.",
    });
  });
});

describe("organisation billing handoff server actions", () => {
  it("validates invoice references, maps denial, and redirects only a successful handoff", async () => {
    await expect(
      openOrganisationInvoiceAction(INITIAL_ORGANISATION_FORM_STATE, form({ reference: "bad" })),
    ).resolves.toMatchObject({
      status: "error",
      fieldErrors: expect.any(Object),
    });
    expect(mocks.actions.getInvoiceHandoff).not.toHaveBeenCalled();

    mocks.actions.getInvoiceHandoff.mockResolvedValueOnce(mutationFailure());
    await expect(
      openOrganisationInvoiceAction(
        INITIAL_ORGANISATION_FORM_STATE,
        form({ reference: "billing_ref_alpha_0001" }),
      ),
    ).resolves.toMatchObject({ status: "error", requestId: REQUEST_ID });

    await expect(
      openOrganisationInvoiceAction(
        INITIAL_ORGANISATION_FORM_STATE,
        form({ reference: "billing_ref_alpha_0001" }),
      ),
    ).rejects.toThrow("redirect:https://billing.ipxease.example/invoice");
  });

  it("maps portal denial and redirects only the authorised successful handoff", async () => {
    mocks.actions.createCustomerPortalHandoff.mockResolvedValueOnce(mutationFailure());
    await expect(
      openOrganisationBillingPortalAction(INITIAL_ORGANISATION_FORM_STATE, new FormData()),
    ).resolves.toMatchObject({ status: "error", requestId: REQUEST_ID });

    await expect(
      openOrganisationBillingPortalAction(INITIAL_ORGANISATION_FORM_STATE, new FormData()),
    ).rejects.toThrow("redirect:https://billing.ipxease.example/portal");
  });
});
