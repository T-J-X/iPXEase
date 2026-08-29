"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import type { SafeProblem, SecurityActionResult } from "@/lib/security/safe-problem";

import type { OrganisationFormActionState, OrganisationMutationReceipt } from "../public/types";
import { INVITATION_GENERIC_ACTION_MESSAGE } from "../domain/policy";
import { getOrganisationRuntime } from "./runtime";

const opaqueId = z
  .string()
  .trim()
  .min(1)
  .max(128)
  .regex(/^[A-Za-z0-9_-]+$/);
const idempotencyKey = z.string().uuid();
const revision = z
  .string()
  .min(1)
  .max(64)
  .regex(/^(0|[1-9][0-9]*)$/);
const assignableRole = z.enum(["admin", "billing", "member"]);

const createSchema = z.strictObject({
  name: z.string().trim().min(2).max(120),
  slug: z
    .string()
    .trim()
    .toLowerCase()
    .min(3)
    .max(64)
    .regex(/^[a-z0-9]+(?:-[a-z0-9]+)*$/),
  idempotencyKey,
});
const selectSchema = z.strictObject({ organisationId: opaqueId });
const updateSchema = z.strictObject({
  name: z.string().trim().min(2).max(120),
  expectedAggregateVersion: revision,
  idempotencyKey,
});
const inviteSchema = z.strictObject({
  email: z
    .email()
    .max(320)
    .transform((email) => email.toLowerCase()),
  role: assignableRole,
  idempotencyKey,
});
const invitationAdminSchema = z.strictObject({
  invitationRef: opaqueId,
  idempotencyKey,
});
const invitationAcceptanceSchema = z.strictObject({
  invitationRef: z
    .string()
    .min(32)
    .max(200)
    .regex(/^[A-Za-z0-9._~-]+={0,2}$/u),
  idempotencyKey,
});
const invoiceHandoffSchema = z.strictObject({
  reference: z
    .string()
    .min(8)
    .max(160)
    .regex(/^[A-Za-z0-9_-]+$/),
});
const roleSchema = z.strictObject({
  memberId: opaqueId,
  role: assignableRole,
  expectedAggregateVersion: revision,
  expectedConsequenceRevision: revision,
});
const removalSchema = z
  .strictObject({
    memberId: opaqueId,
    expectedAggregateVersion: revision,
    expectedConsequenceRevision: revision,
    confirmation: z.literal("confirm"),
  })
  .transform(({ confirmation: _confirmation, ...input }) => input);
const transferSchema = z
  .strictObject({
    targetMemberId: opaqueId,
    expectedAggregateVersion: revision,
    expectedConsequenceRevision: revision,
    confirmation: z.literal("confirm"),
  })
  .transform(({ confirmation: _confirmation, ...input }) => input);

function formValues(formData: FormData): Record<string, FormDataEntryValue> {
  return Object.fromEntries(formData.entries());
}

function validationState(error: z.ZodError): OrganisationFormActionState {
  const flattened = z.flattenError(error);
  return {
    status: "error",
    message: "Check the highlighted fields and try again.",
    fieldErrors: flattened.fieldErrors,
  };
}

function problemState(problem: SafeProblem): OrganisationFormActionState {
  return {
    status: "error",
    message: problem.detail,
    requestId: problem.requestId,
  };
}

function resultState(
  result: SecurityActionResult<OrganisationMutationReceipt>,
): OrganisationFormActionState {
  if (result.state !== "success") return problemState(result.problem);
  revalidatePath("/account/organisation");
  revalidatePath("/account/organisation/billing");
  return { status: "success", message: result.data.message };
}

async function invoke<TInput>(
  schema: z.ZodType<TInput>,
  formData: FormData,
  operation: (input: TInput) => Promise<SecurityActionResult<OrganisationMutationReceipt>>,
): Promise<OrganisationFormActionState> {
  const parsed = schema.safeParse(formValues(formData));
  if (!parsed.success) return validationState(parsed.error);
  try {
    return resultState(await operation(parsed.data));
  } catch {
    return {
      status: "error",
      message: "The organisation action failed safely. No change was confirmed.",
    };
  }
}

async function invokeInvitation<TInput>(
  schema: z.ZodType<TInput>,
  formData: FormData,
  operation: (input: TInput) => Promise<SecurityActionResult<OrganisationMutationReceipt>>,
): Promise<OrganisationFormActionState> {
  const parsed = schema.safeParse(formValues(formData));
  if (!parsed.success) {
    return { status: "error", message: INVITATION_GENERIC_ACTION_MESSAGE };
  }
  try {
    return resultState(await operation(parsed.data));
  } catch {
    return { status: "error", message: INVITATION_GENERIC_ACTION_MESSAGE };
  }
}

export async function createOrganisationAction(
  _previous: OrganisationFormActionState,
  formData: FormData,
) {
  return invoke(createSchema, formData, getOrganisationRuntime().actions.create);
}

export async function selectOrganisationAction(
  _previous: OrganisationFormActionState,
  formData: FormData,
) {
  return invoke(selectSchema, formData, getOrganisationRuntime().actions.select);
}

export async function updateOrganisationAction(
  _previous: OrganisationFormActionState,
  formData: FormData,
) {
  return invoke(updateSchema, formData, getOrganisationRuntime().actions.update);
}

export async function inviteOrganisationMemberAction(
  _previous: OrganisationFormActionState,
  formData: FormData,
) {
  return invoke(inviteSchema, formData, getOrganisationRuntime().actions.invite);
}

export async function resendOrganisationInvitationAction(
  _previous: OrganisationFormActionState,
  formData: FormData,
) {
  return invokeInvitation(
    invitationAdminSchema,
    formData,
    getOrganisationRuntime().actions.resendInvitation,
  );
}

export async function revokeOrganisationInvitationAction(
  _previous: OrganisationFormActionState,
  formData: FormData,
) {
  return invokeInvitation(
    invitationAdminSchema,
    formData,
    getOrganisationRuntime().actions.revokeInvitation,
  );
}

export async function acceptOrganisationInvitationAction(
  _previous: OrganisationFormActionState,
  formData: FormData,
) {
  return invokeInvitation(
    invitationAcceptanceSchema,
    formData,
    getOrganisationRuntime().actions.acceptInvitation,
  );
}

export async function changeOrganisationMemberRoleAction(
  _previous: OrganisationFormActionState,
  formData: FormData,
) {
  return invoke(roleSchema, formData, getOrganisationRuntime().actions.changeMemberRole);
}

export async function removeOrganisationMemberAction(
  _previous: OrganisationFormActionState,
  formData: FormData,
) {
  return invoke(removalSchema, formData, getOrganisationRuntime().actions.removeMember);
}

export async function transferOrganisationOwnershipAction(
  _previous: OrganisationFormActionState,
  formData: FormData,
) {
  return invoke(transferSchema, formData, getOrganisationRuntime().actions.transferOwnership);
}

export async function requestOrganisationDeletionAction(
  _previous: OrganisationFormActionState,
  _formData: FormData,
): Promise<OrganisationFormActionState> {
  const result = await getOrganisationRuntime().actions.requestDeletion();
  return result.state === "success"
    ? { status: "success", message: "Deletion was requested." }
    : problemState(result.problem);
}

export async function openOrganisationInvoiceAction(
  _previous: OrganisationFormActionState,
  formData: FormData,
): Promise<OrganisationFormActionState> {
  const parsed = invoiceHandoffSchema.safeParse(formValues(formData));
  if (!parsed.success) return validationState(parsed.error);
  const result = await getOrganisationRuntime().actions.getInvoiceHandoff(parsed.data);
  if (result.state !== "success") return problemState(result.problem);
  return redirect(result.data.url);
}

export async function openOrganisationBillingPortalAction(
  _previous: OrganisationFormActionState,
  _formData: FormData,
): Promise<OrganisationFormActionState> {
  const result = await getOrganisationRuntime().actions.createCustomerPortalHandoff();
  if (result.state !== "success") return problemState(result.problem);
  return redirect(result.data.url);
}
