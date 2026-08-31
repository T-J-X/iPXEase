import type { BillingInterruptionFailure } from "@/features/billing/public/billing-interruption";
import type { ActionResult } from "@/contracts/problem";
import type { AuthenticatedPrincipal } from "@/contracts/auth";

import {
  INVITATION_GENERIC_ACTION_MESSAGE,
  ORGANISATION_DELETION_UNAVAILABLE_REASON,
  ORGANISATION_GENERIC_ACTION_MESSAGE,
  ORGANISATION_PERMISSIONS,
  isAssignableOrganisationRole,
  type OrganisationPermission,
} from "../domain/policy";
import {
  collectValidation,
  validateAggregateVersion,
  validateAssignableRole,
  validateBillingHistoryReference,
  validateConsequenceRevision,
  validateEmailAddress,
  validateIdempotencyKey,
  validateInvitationActionReference,
  validateOpaqueId,
  validateOrganisationName,
  validateOrganisationSlug,
  validatePlanLimits,
  type ValidationIssue,
} from "../domain/validation";
import type {
  AcceptOrganisationInvitationInput,
  ChangeOrganisationMemberRoleInput,
  CreateOrganisationInput,
  InvitationActionInput,
  InviteOrganisationMemberInput,
  OrganisationAccountPageModel,
  OrganisationActionResult,
  OrganisationBillingHandoffReceipt,
  OrganisationBillingPageModel,
  OrganisationCapabilities,
  OrganisationMutationReceipt,
  OrganisationInvoiceHandoffInput,
  OrganisationReadyView,
  RemoveOrganisationMemberInput,
  SelectOrganisationInput,
  TransferOrganisationOwnershipInput,
  UpdateOrganisationInput,
} from "../public/types";
import type {
  CanonicalOrganisationEmailKind,
  OrganisationActorContext,
  OrganisationAuthorizationTarget,
  OrganisationAuditIntent,
  OrganisationDeniedAuditEvent,
  OrganisationGatewayFailureReason,
  OrganisationNotificationPolicy,
  OrganisationServiceDependencies,
} from "./ports";

type MutationResult = OrganisationActionResult<OrganisationMutationReceipt>;

function mutationReceipt(
  outcome: OrganisationMutationReceipt["outcome"],
  message: string,
): MutationResult {
  return { ok: true, data: { outcome, message } };
}

function unavailablePage(): OrganisationAccountPageModel {
  return {
    state: "degraded",
    message:
      "Live organisation data is temporarily unavailable. No account or access state has changed.",
    retryable: true,
  };
}

function fieldErrors(
  issues: readonly ValidationIssue[],
): Readonly<Record<string, readonly string[]>> {
  const errors: Record<string, string[]> = {};
  for (const issue of issues) {
    (errors[issue.field] ??= []).push(issue.message);
  }
  return errors;
}

function unsupportedBillingInterruption(value: never): never {
  void value;
  throw new Error("Unsupported billing interruption.");
}

function principalMatches(
  principal: AuthenticatedPrincipal,
  actor: OrganisationActorContext,
  organisationId: string,
): boolean {
  return (
    principal.userId === actor.userId &&
    principal.sessionId === actor.sessionId &&
    principal.activeOrganisation?.id === organisationId
  );
}

export function createOrganisationService(dependencies: OrganisationServiceDependencies) {
  const fail = (
    requestId: string,
    code: string,
    status: number,
    detail: string,
    options: {
      retryable?: boolean;
      fieldErrors?: Readonly<Record<string, readonly string[]>>;
    } = {},
  ): OrganisationActionResult<never> => ({
    ok: false,
    problem: dependencies.problems.create({
      requestId,
      code,
      title: status >= 500 ? "Organisation service unavailable" : "Action unavailable",
      status,
      detail,
      ...(options.retryable === undefined ? {} : { retryable: options.retryable }),
      ...(options.fieldErrors === undefined ? {} : { fieldErrors: options.fieldErrors }),
    }),
  });

  const validationFailure = (
    requestId: string,
    issues: readonly ValidationIssue[],
  ): OrganisationActionResult<never> =>
    fail(
      requestId,
      "organisation_validation_failed",
      400,
      "Check the highlighted fields and try again.",
      { fieldErrors: fieldErrors(issues) },
    );

  const gatewayFailure = (
    requestId: string,
    reason: OrganisationGatewayFailureReason,
    retryable = false,
  ): OrganisationActionResult<never> => {
    if (reason === "unavailable") {
      return fail(
        requestId,
        "organisation_temporarily_unavailable",
        503,
        "Organisation data is temporarily unavailable. No changes were made.",
        { retryable: true },
      );
    }
    if (reason === "stale" || reason === "conflict") {
      return fail(
        requestId,
        "organisation_state_changed",
        409,
        "The organisation changed while this page was open. Refresh it and try again.",
        { retryable: true },
      );
    }
    if (reason === "limit-reached") {
      return fail(
        requestId,
        "organisation_plan_limit_reached",
        409,
        "The organisation has reached its current plan limit.",
      );
    }
    return fail(
      requestId,
      "organisation_action_unavailable",
      403,
      ORGANISATION_GENERIC_ACTION_MESSAGE,
      { retryable },
    );
  };

  const invitationFailure = (requestId: string): OrganisationActionResult<never> =>
    fail(requestId, "invitation_unavailable", 400, INVITATION_GENERIC_ACTION_MESSAGE);

  const objectFailure = (requestId: string): OrganisationActionResult<never> =>
    fail(requestId, "organisation_object_unavailable", 404, ORGANISATION_GENERIC_ACTION_MESSAGE);

  const tenantGatewayFailure = (
    requestId: string,
    reason: OrganisationGatewayFailureReason,
    retryable = false,
  ): OrganisationActionResult<never> =>
    reason === "forbidden" || reason === "not-found"
      ? objectFailure(requestId)
      : gatewayFailure(requestId, reason, retryable);

  const transactionFailure = (
    requestId: string,
    result: Exclude<ActionResult<unknown>, { readonly status: "succeeded" }>,
  ): OrganisationActionResult<never> => {
    if (result.status === "step_up_required") {
      return fail(
        requestId,
        "organisation_fresh_auth_required",
        401,
        "Authenticate again to continue.",
      );
    }
    if (result.status === "accepted") {
      return gatewayFailure(requestId, "unavailable", true);
    }
    switch (result.problem.code) {
      case "forbidden":
      case "not_found":
        return objectFailure(requestId);
      case "conflict":
      case "state_transition_rejected":
        return gatewayFailure(requestId, "conflict", true);
      case "rate_limited":
        return fail(
          requestId,
          "organisation_rate_limited",
          429,
          "Wait before trying this organisation action again.",
          { retryable: true },
        );
      case "provider_unavailable":
      case "temporarily_unavailable":
      case "internal_error":
        return gatewayFailure(requestId, "unavailable", true);
      default:
        return gatewayFailure(requestId, "invalid-state");
    }
  };

  const authorityFailure = (
    requestId: string,
    reason: "authentication" | "fresh-auth" | "mfa" | "unavailable" | "verification",
  ): OrganisationActionResult<never> => {
    if (reason === "fresh-auth") {
      return fail(
        requestId,
        "organisation_fresh_auth_required",
        401,
        "Authenticate again to continue.",
      );
    }
    if (reason === "mfa") {
      return fail(
        requestId,
        "organisation_mfa_required",
        401,
        "Complete multi-factor verification to continue.",
      );
    }
    if (reason === "unavailable") {
      return gatewayFailure(requestId, "unavailable", true);
    }
    if (reason === "verification") {
      return fail(
        requestId,
        "verified_email_required",
        403,
        "Verify your email address before administering an organisation.",
      );
    }
    return fail(requestId, "organisation_session_expired", 401, "Sign in again to continue.");
  };

  const can = (
    actor: OrganisationActorContext,
    permission: OrganisationPermission,
    organisationId?: string,
    target?: OrganisationAuthorizationTarget,
  ) =>
    dependencies.authorizer
      .can({
        actor,
        permission,
        ...(organisationId === undefined ? {} : { organisationId }),
        ...(target === undefined ? {} : { target }),
      })
      .then((decision) => decision.allowed);

  const requirePermission = async (
    actor: OrganisationActorContext,
    permission: OrganisationPermission,
    requestId: string,
    deniedAuditEvent: OrganisationDeniedAuditEvent,
    organisationId?: string,
    target?: OrganisationAuthorizationTarget,
  ): Promise<OrganisationActionResult<never> | null> => {
    const decision = await dependencies.authorizer.can({
      actor,
      permission,
      ...(organisationId === undefined ? {} : { organisationId }),
      ...(target === undefined ? {} : { target }),
    });
    if (decision.allowed) return null;
    await dependencies.securityAudit.emitDenied({
      actor,
      event: deniedAuditEvent,
      reason: decision.reason,
      requestId,
    });
    return organisationId === undefined
      ? fail(requestId, "organisation_action_unavailable", 403, ORGANISATION_GENERIC_ACTION_MESSAGE)
      : objectFailure(requestId);
  };

  const requireMfaEnrolment = async (
    actor: OrganisationActorContext,
    permission: OrganisationPermission,
    requestId: string,
  ): Promise<OrganisationActionResult<never> | null> =>
    (await dependencies.stepUp.requireMfaEnrolment({ actor, permission }))
      ? null
      : fail(
          requestId,
          "organisation_mfa_enrolment_required",
          403,
          "Enrol multi-factor authentication before administering an organisation.",
        );

  const requireFreshMfa = async (
    actor: OrganisationActorContext,
    operation:
      "billing.change_subscription" | "organisation.delete" | "organisation.transfer_ownership",
    requestId: string,
  ): Promise<OrganisationActionResult<never> | null> => {
    const decision = await dependencies.stepUp.requireFreshMfa({
      actor,
      operation,
    });
    if (decision.allowed) return null;
    return decision.requirement === "fresh_auth"
      ? fail(requestId, "organisation_fresh_auth_required", 401, "Authenticate again to continue.")
      : fail(
          requestId,
          "organisation_mfa_required",
          401,
          "Complete multi-factor verification to continue.",
        );
  };

  const billingInterruptionFailure = (
    requestId: string,
    interruption: BillingInterruptionFailure,
  ): OrganisationActionResult<never> => {
    switch (interruption) {
      case "unauthenticated":
        return fail(requestId, "billing_unauthenticated", 401, "Sign in to continue.");
      case "session_expired":
        return fail(requestId, "billing_session_expired", 401, "Sign in again to continue.");
      case "fresh_auth_required":
        return fail(
          requestId,
          "billing_fresh_auth_required",
          401,
          "Authenticate again to continue.",
        );
      case "mfa_required":
        return fail(
          requestId,
          "billing_mfa_required",
          401,
          "Complete multi-factor verification to continue.",
        );
      case "object_not_found_or_forbidden":
        return objectFailure(requestId);
      case "invalid_request":
        return fail(
          requestId,
          "billing_invalid_request",
          400,
          "The billing request could not be processed.",
        );
      case "forbidden":
        return fail(
          requestId,
          "billing_action_unavailable",
          403,
          ORGANISATION_GENERIC_ACTION_MESSAGE,
        );
      default:
        return unsupportedBillingInterruption(interruption);
    }
  };

  const billingPageInterruption = async (
    actor: OrganisationActorContext,
    requestId: string,
    interruption: BillingInterruptionFailure,
  ): Promise<OrganisationBillingPageModel> => {
    switch (interruption) {
      case "unauthenticated":
      case "session_expired":
        return {
          state: "unauthenticated",
          message: "Sign in again to view organisation billing.",
        };
      case "forbidden":
      case "object_not_found_or_forbidden":
        await dependencies.securityAudit.emitDenied({
          actor,
          event: "organisation.private_read",
          reason: "object_denied",
          requestId,
        });
        return {
          state: "forbidden",
          message: "You do not have permission to view organisation billing.",
        };
      case "fresh_auth_required":
      case "mfa_required":
      case "invalid_request":
        return {
          state: "degraded",
          message:
            "The billing projection is temporarily unavailable. No subscription state has changed.",
          retryable: true,
        };
      default:
        return unsupportedBillingInterruption(interruption);
    }
  };

  const audit = (input: {
    action: OrganisationAuditIntent["action"];
    actor: OrganisationActorContext;
    requestId: string;
    targetType: OrganisationAuditIntent["targetType"];
    organisationId?: string;
    targetId?: string;
    result?: OrganisationAuditIntent["result"];
    reasonCode?: string;
  }): OrganisationAuditIntent => ({
    action: input.action,
    actorUserId: input.actor.userId,
    targetType: input.targetType,
    result: input.result ?? "success",
    reasonCode: input.reasonCode ?? "completed",
    requestId: input.requestId,
    occurredAt: dependencies.clock.now(),
    ...(input.organisationId === undefined ? {} : { organisationId: input.organisationId }),
    ...(input.targetId === undefined ? {} : { targetId: input.targetId }),
  });

  const notificationPolicy = (input: {
    kind: CanonicalOrganisationEmailKind;
    recipientPolicy: OrganisationNotificationPolicy["recipientPolicy"];
    requestId: string;
    organisationId?: string;
  }): OrganisationNotificationPolicy => ({
    contractState: "resolve-live-recipient-and-enqueue-canonical-intent",
    kind: input.kind,
    recipientPolicy: input.recipientPolicy,
    requestId: input.requestId,
    occurredAt: dependencies.clock.now(),
    ...(input.organisationId === undefined ? {} : { organisationId: input.organisationId }),
  });

  async function getAccountPage(
    actor: OrganisationActorContext | null,
    requestId: string,
  ): Promise<OrganisationAccountPageModel> {
    if (!actor) {
      return {
        state: "unauthenticated",
        message: "Sign in to manage an organisation.",
      };
    }

    const organisationsResult = await dependencies.identity.listForCurrentUser(actor);
    if (!organisationsResult.ok) return unavailablePage();

    const organisationOptions = organisationsResult.value.map((organisation) => ({
      id: organisation.id,
      name: organisation.name,
      slug: organisation.slug,
      active: organisation.id === actor.activeOrganisationId,
    }));

    if (organisationOptions.length === 0) {
      const [allowedByPolicy, allowance] = await Promise.all([
        can(actor, ORGANISATION_PERMISSIONS.create),
        dependencies.identity.canCreate(actor),
      ]);
      return {
        state: "no-organisations",
        message: "Create an organisation when a Business entitlement is ready.",
        canCreate: allowedByPolicy && allowance.ok && allowance.value.allowed,
      };
    }

    if (!actor.activeOrganisationId) {
      return {
        state: "selection-required",
        message: "Choose the organisation you want to manage.",
        organisations: organisationOptions,
      };
    }

    const activeOrganisationIsListed = organisationOptions.some(
      (organisation) => organisation.id === actor.activeOrganisationId,
    );
    const canReadActiveOrganisation =
      activeOrganisationIsListed &&
      (await can(actor, ORGANISATION_PERMISSIONS.view, actor.activeOrganisationId));
    if (!canReadActiveOrganisation) {
      await dependencies.securityAudit.emitDenied({
        actor,
        event: "organisation.private_read",
        reason: "object_denied",
        requestId,
      });
      return {
        state: "forbidden",
        message: "You do not have permission for this organisation.",
        organisations: organisationOptions.map((organisation) => ({
          ...organisation,
          active: false,
        })),
      };
    }

    const snapshotResult = await dependencies.identity.getForMember(
      actor,
      actor.activeOrganisationId,
    );
    if (!snapshotResult.ok) {
      if (snapshotResult.reason === "unavailable") return unavailablePage();
      await dependencies.securityAudit.emitDenied({
        actor,
        event: "organisation.private_read",
        reason: "permission_denied",
        requestId,
      });
      return {
        state: "forbidden",
        message: "You do not have permission for this organisation.",
        organisations: organisationOptions,
      };
    }

    const snapshot = snapshotResult.value;
    const limits = validatePlanLimits(snapshot.limits);
    if (!limits.ok) return unavailablePage();

    const [
      canUpdateOrganisation,
      inviteMembers,
      removeMembers,
      changeMemberRoles,
      readPrivateMemberFields,
      viewInvitations,
      viewBilling,
      manageBilling,
      canTransferOwnership,
      licensingLinks,
    ] = await Promise.all([
      can(actor, ORGANISATION_PERMISSIONS.update, snapshot.id),
      can(actor, ORGANISATION_PERMISSIONS.invite, snapshot.id),
      can(actor, ORGANISATION_PERMISSIONS.removeMember, snapshot.id),
      can(actor, ORGANISATION_PERMISSIONS.changeRole, snapshot.id),
      can(actor, ORGANISATION_PERMISSIONS.readPrivateMemberFields, snapshot.id),
      can(actor, ORGANISATION_PERMISSIONS.viewInvitations, snapshot.id),
      can(actor, ORGANISATION_PERMISSIONS.viewBilling, snapshot.id),
      can(actor, ORGANISATION_PERMISSIONS.manageBilling, snapshot.id),
      can(actor, ORGANISATION_PERMISSIONS.transferOwnership, snapshot.id),
      dependencies.licensingLinks.resolve(actor),
    ]);

    if (licensingLinks.ok && licensingLinks.value.organisationId !== snapshot.id) {
      await dependencies.securityAudit.emitDenied({
        actor,
        event: "organisation.private_read",
        reason: "object_denied",
        requestId,
      });
    }
    const authorisedLicensingLinks =
      licensingLinks.ok && licensingLinks.value.organisationId === snapshot.id
        ? {
            ...(licensingLinks.value.licence ? { licence: licensingLinks.value.licence } : {}),
            ...(licensingLinks.value.devices ? { devices: licensingLinks.value.devices } : {}),
          }
        : {};

    const capabilities: OrganisationCapabilities = {
      updateOrganisation: canUpdateOrganisation,
      inviteMembers,
      viewInvitations,
      removeMembers,
      changeMemberRoles,
      viewBilling,
      manageBilling,
      viewOrganisationLicence: authorisedLicensingLinks.licence === "/account/licence",
      manageOrganisationDevices: authorisedLicensingLinks.devices === "/account/devices",
      transferOwnership: canTransferOwnership,
      deleteOrganisation: false,
    };

    const eligibleMembers = canTransferOwnership
      ? snapshot.members.flatMap((member) =>
          member.userId !== actor.userId && isAssignableOrganisationRole(member.role)
            ? [
                {
                  memberId: member.id,
                  displayName: member.displayName,
                  role: member.role,
                },
              ]
            : [],
        )
      : [];

    const model: OrganisationReadyView = {
      state: "ready",
      organisation: {
        name: snapshot.name,
        slug: snapshot.slug,
        aggregateVersion: snapshot.aggregateVersion,
        consequenceRevision: snapshot.consequenceRevision,
      },
      organisations: organisationOptions,
      capabilities,
      limits: {
        memberLimit: limits.value.memberLimit,
        memberCount: snapshot.members.length,
        activeMacLimit: limits.value.activeMacLimit,
        activeMacCount: snapshot.activeMacCount,
        ...(viewInvitations ? { pendingInvitationCount: snapshot.invitations.length } : {}),
      },
      members: snapshot.members.map((member) => ({
        displayName: member.displayName,
        role: member.role,
        joinedAt: member.joinedAt.toISOString(),
        isCurrentUser: member.userId === actor.userId,
        ...(changeMemberRoles || removeMembers ? { memberRef: member.id } : {}),
        ...(readPrivateMemberFields ? { email: member.email } : {}),
        ...(removeMembers && member.role !== "owner" && member.removalImpact
          ? { removalImpact: member.removalImpact }
          : {}),
      })),
      invitations: viewInvitations
        ? snapshot.invitations.map((invitation) => ({
            email: invitation.email,
            role: invitation.role,
            expiresAt: invitation.expiresAt.toISOString(),
            ...(inviteMembers ? { actionRef: invitation.id } : {}),
          }))
        : [],
      ownershipTransfer: {
        enabled: canTransferOwnership && eligibleMembers.length > 0,
        eligibleMembers,
      },
      deletion: {
        enabled: false,
        reason: ORGANISATION_DELETION_UNAVAILABLE_REASON,
      },
      links: {
        ...(viewBilling ? { billing: "/account/organisation/billing" as const } : {}),
        ...authorisedLicensingLinks,
      },
    };
    return model;
  }

  async function getBillingPage(
    actor: OrganisationActorContext | null,
    requestId: string,
  ): Promise<OrganisationBillingPageModel> {
    if (!actor) {
      return { state: "unauthenticated", message: "Sign in to view billing." };
    }
    if (
      !actor.activeOrganisationId ||
      !(await can(actor, ORGANISATION_PERMISSIONS.viewBilling, actor.activeOrganisationId))
    ) {
      await dependencies.securityAudit.emitDenied({
        actor,
        event: "organisation.private_read",
        reason: "permission_denied",
        requestId,
      });
      return {
        state: "forbidden",
        message: "You do not have permission to view organisation billing.",
      };
    }
    const snapshot = await dependencies.identity.getForMember(actor, actor.activeOrganisationId);
    if (!snapshot.ok) {
      if (snapshot.reason === "unavailable") {
        return {
          state: "degraded",
          message:
            "The billing projection is temporarily unavailable. No subscription state has changed.",
          retryable: true,
        };
      }
      return {
        state: "forbidden",
        message: "You do not have permission to view organisation billing.",
      };
    }
    const projection = await dependencies.billing.getProjection();
    if (projection.state === "interrupted") {
      return billingPageInterruption(actor, requestId, projection.failure);
    }
    if (projection.state === "degraded") {
      return {
        state: "degraded",
        message:
          "The billing projection is temporarily unavailable. No subscription state has changed.",
        retryable: projection.retryable,
      };
    }

    if (projection.organisationId !== snapshot.value.id) {
      await dependencies.securityAudit.emitDenied({
        actor,
        event: "organisation.private_read",
        reason: "object_denied",
        requestId,
      });
      return {
        state: "degraded",
        message:
          "The billing projection is temporarily unavailable. No subscription state has changed.",
        retryable: true,
      };
    }

    const history =
      projection.history.state === "ready"
        ? {
            state: "ready" as const,
            items: projection.history.items,
            nextCursor: projection.history.nextCursor,
          }
        : {
            state: "degraded" as const,
            supportReference: projection.history.supportReference,
          };
    if (projection.state === "manual_review") {
      return {
        state: "manual-review",
        organisationName: snapshot.value.name,
        message: "Billing needs a manual review. Your current projection remains visible.",
        summary: projection.summary,
        supportReference: projection.supportReference,
        history,
      };
    }
    return {
      state: "ready",
      organisationName: snapshot.value.name,
      message: "Review the organisation plan, renewal details, and billing history.",
      summary: projection.summary,
      history,
    };
  }

  async function getInvoiceHandoff(
    actor: OrganisationActorContext,
    input: OrganisationInvoiceHandoffInput,
    requestId: string,
  ): Promise<OrganisationActionResult<OrganisationBillingHandoffReceipt>> {
    if (!actor.activeOrganisationId) return objectFailure(requestId);
    const reference = validateBillingHistoryReference(input.reference);
    if (!reference.ok) return validationFailure(requestId, reference.issues);
    const denied = await requirePermission(
      actor,
      ORGANISATION_PERMISSIONS.viewBilling,
      requestId,
      "organisation.private_read",
      actor.activeOrganisationId,
    );
    if (denied) return denied;

    const result = await dependencies.billing.getInvoiceHandoff({
      reference: reference.value,
    });
    if (result.state === "interrupted") {
      return billingInterruptionFailure(requestId, result.failure);
    }
    if (result.state === "ready") {
      return {
        ok: true,
        data: { url: result.url, expiresAt: result.expiresAt },
      };
    }
    if (result.state === "not_found") return objectFailure(requestId);
    return fail(
      requestId,
      "billing_invoice_temporarily_unavailable",
      503,
      "The invoice is temporarily unavailable. Try again later.",
      { retryable: result.retryable },
    );
  }

  async function createCustomerPortalHandoff(
    actor: OrganisationActorContext,
    requestId: string,
  ): Promise<OrganisationActionResult<OrganisationBillingHandoffReceipt>> {
    if (!actor.activeOrganisationId) return objectFailure(requestId);
    const denied = await requirePermission(
      actor,
      ORGANISATION_PERMISSIONS.manageBilling,
      requestId,
      "organisation.private_read",
      actor.activeOrganisationId,
    );
    if (denied) return denied;
    const stepUp = await requireFreshMfa(actor, "billing.change_subscription", requestId);
    if (stepUp) return stepUp;

    const result = await dependencies.billing.createCustomerPortalHandoff();
    if (result.state === "interrupted") {
      return billingInterruptionFailure(requestId, result.failure);
    }
    if (result.state === "ready") {
      return {
        ok: true,
        data: { url: result.url, expiresAt: result.expiresAt },
      };
    }
    if (result.state === "not_available") {
      return fail(
        requestId,
        "billing_portal_not_available",
        409,
        "Billing management is not available for this organisation.",
      );
    }
    return fail(
      requestId,
      result.state === "manual_review"
        ? "billing_manual_review_required"
        : "billing_portal_temporarily_unavailable",
      result.state === "manual_review" ? 409 : 503,
      result.state === "manual_review"
        ? "Billing changes require a manual review. Contact support."
        : "Billing management is temporarily unavailable. Try again later.",
      { retryable: result.state === "degraded" && result.retryable },
    );
  }

  async function createOrganisation(
    actor: OrganisationActorContext,
    input: CreateOrganisationInput,
    requestId: string,
  ): Promise<MutationResult> {
    const validated = collectValidation([
      validateOrganisationName(input.name),
      validateOrganisationSlug(input.slug),
      validateIdempotencyKey(input.idempotencyKey),
    ] as const);
    if (!validated.ok) return validationFailure(requestId, validated.issues);
    const [name, slug, idempotencyKey] = validated.value;
    if (!actor.emailVerified) {
      return fail(
        requestId,
        "verified_email_required",
        403,
        "Verify your email address before creating an organisation.",
      );
    }
    const denied = await requirePermission(
      actor,
      ORGANISATION_PERMISSIONS.create,
      requestId,
      "organisation.create",
    );
    if (denied) return denied;
    if (
      !(await dependencies.rateLimiter.consume({
        actor,
        operation: "organisation.create",
      }))
    ) {
      return fail(
        requestId,
        "organisation_create_rate_limited",
        429,
        "Wait before creating another organisation.",
        { retryable: true },
      );
    }
    const allowance = await dependencies.identity.canCreate(actor);
    if (!allowance.ok) return gatewayFailure(requestId, allowance.reason);
    if (!allowance.value.allowed) {
      return gatewayFailure(requestId, "limit-reached");
    }

    const result = await dependencies.identity.createForCurrentUser({
      actor,
      name,
      slug,
      idempotencyKey,
      audit: audit({
        action: "organisation.created",
        actor,
        requestId,
        targetType: "organisation",
      }),
    });
    return result.ok
      ? mutationReceipt("created", `${result.value.name} was created.`)
      : gatewayFailure(requestId, result.reason, result.retryable);
  }

  async function selectOrganisation(
    actor: OrganisationActorContext,
    input: SelectOrganisationInput,
    requestId: string,
  ): Promise<MutationResult> {
    const organisationId = validateOpaqueId("organisationId", input.organisationId);
    if (!organisationId.ok) return validationFailure(requestId, organisationId.issues);
    const denied = await requirePermission(
      actor,
      ORGANISATION_PERMISSIONS.select,
      requestId,
      "organisation.select",
      organisationId.value,
    );
    if (denied) return denied;
    const result = await dependencies.identity.setActive({
      actor,
      organisationId: organisationId.value,
      audit: audit({
        action: "organisation.selected",
        actor,
        requestId,
        targetType: "organisation",
        organisationId: organisationId.value,
        targetId: organisationId.value,
      }),
    });
    return result.ok
      ? mutationReceipt("selected", `${result.value.name} is now active.`)
      : tenantGatewayFailure(requestId, result.reason, result.retryable);
  }

  async function updateOrganisation(
    actor: OrganisationActorContext,
    input: UpdateOrganisationInput,
    requestId: string,
  ): Promise<MutationResult> {
    if (!actor.activeOrganisationId) return objectFailure(requestId);
    const validated = collectValidation([
      validateOrganisationName(input.name),
      validateAggregateVersion(input.expectedAggregateVersion),
      validateIdempotencyKey(input.idempotencyKey),
    ] as const);
    if (!validated.ok) return validationFailure(requestId, validated.issues);
    const [name, expectedAggregateVersion, idempotencyKey] = validated.value;
    const denied = await requirePermission(
      actor,
      ORGANISATION_PERMISSIONS.update,
      requestId,
      "organisation.update",
      actor.activeOrganisationId,
    );
    if (denied) return denied;
    const mfa = await requireMfaEnrolment(actor, ORGANISATION_PERMISSIONS.update, requestId);
    if (mfa) return mfa;
    const result = await dependencies.identity.update({
      actor,
      organisationId: actor.activeOrganisationId,
      name,
      expectedAggregateVersion,
      idempotencyKey,
      audit: audit({
        action: "organisation.updated",
        actor,
        requestId,
        targetType: "organisation",
        organisationId: actor.activeOrganisationId,
        targetId: actor.activeOrganisationId,
      }),
    });
    return result.ok
      ? mutationReceipt("updated", "Organisation details were updated.")
      : tenantGatewayFailure(requestId, result.reason, result.retryable);
  }

  async function inviteMember(
    actor: OrganisationActorContext,
    input: InviteOrganisationMemberInput,
    requestId: string,
  ): Promise<MutationResult> {
    if (!actor.activeOrganisationId) return objectFailure(requestId);
    const validated = collectValidation([
      validateEmailAddress(input.email),
      validateAssignableRole(input.role),
      validateIdempotencyKey(input.idempotencyKey),
    ] as const);
    if (!validated.ok) return validationFailure(requestId, validated.issues);
    const [email, role, idempotencyKey] = validated.value;
    const denied = await requirePermission(
      actor,
      ORGANISATION_PERMISSIONS.invite,
      requestId,
      "organisation.member_change",
      actor.activeOrganisationId,
      {
        kind: "invitation",
        organisationId: actor.activeOrganisationId,
        invitedRole: role,
      },
    );
    if (denied) return denied;
    const mfa = await requireMfaEnrolment(actor, ORGANISATION_PERMISSIONS.invite, requestId);
    if (mfa) return mfa;
    if (
      !(await dependencies.rateLimiter.consume({
        actor,
        operation: "organisation.invitation.manage",
        organisationId: actor.activeOrganisationId,
        resource: { kind: "recipient", email },
      }))
    ) {
      return fail(
        requestId,
        "organisation_invitation_rate_limited",
        429,
        "Wait before managing another invitation.",
        { retryable: true },
      );
    }
    const result = await dependencies.identity.invite({
      actor,
      organisationId: actor.activeOrganisationId,
      email,
      role,
      idempotencyKey,
      audit: audit({
        action: "organisation.invitation.sent",
        actor,
        requestId,
        targetType: "invitation",
        organisationId: actor.activeOrganisationId,
      }),
      notification: notificationPolicy({
        kind: "organisation_invitation_created",
        recipientPolicy: "invitation-recipient",
        requestId,
        organisationId: actor.activeOrganisationId,
      }),
    });
    return result.ok
      ? mutationReceipt("invited", "The invitation was queued for delivery.")
      : invitationFailure(requestId);
  }

  async function invitationAdminAction(
    actor: OrganisationActorContext,
    input: InvitationActionInput,
    requestId: string,
    kind: "resend" | "revoke",
  ): Promise<MutationResult> {
    if (!actor.activeOrganisationId) return invitationFailure(requestId);
    const validated = collectValidation([
      validateOpaqueId("invitationRef", input.invitationRef),
      validateIdempotencyKey(input.idempotencyKey),
    ] as const);
    if (!validated.ok) return invitationFailure(requestId);
    const [invitationRef, idempotencyKey] = validated.value;
    const unreadable = await requirePermission(
      actor,
      ORGANISATION_PERMISSIONS.readInvitation,
      requestId,
      "organisation.invitation_read",
      actor.activeOrganisationId,
    );
    if (unreadable) return invitationFailure(requestId);
    const snapshot = await dependencies.identity.getForMember(actor, actor.activeOrganisationId);
    const invitation = snapshot.ok
      ? snapshot.value.invitations.find((candidate) => candidate.id === invitationRef)
      : undefined;
    if (!invitation) {
      await dependencies.securityAudit.emitDenied({
        actor,
        event: "organisation.invitation_read",
        reason: "object_denied",
        requestId,
      });
      return invitationFailure(requestId);
    }
    const denied = await requirePermission(
      actor,
      ORGANISATION_PERMISSIONS.invite,
      requestId,
      "organisation.invitation_read",
      actor.activeOrganisationId,
      {
        kind: "invitation",
        organisationId: actor.activeOrganisationId,
        invitedRole: invitation.role,
      },
    );
    if (denied) return invitationFailure(requestId);
    const mfa = await requireMfaEnrolment(actor, ORGANISATION_PERMISSIONS.invite, requestId);
    if (mfa) return mfa;
    if (
      !(await dependencies.rateLimiter.consume({
        actor,
        operation: "organisation.invitation.manage",
        organisationId: actor.activeOrganisationId,
        resource: { kind: "recipient", email: invitation.email },
      }))
    ) {
      return invitationFailure(requestId);
    }
    const common = {
      actor,
      organisationId: actor.activeOrganisationId,
      invitationId: invitationRef,
      idempotencyKey,
    };
    const result =
      kind === "resend"
        ? await dependencies.identity.resendInvitation({
            ...common,
            audit: audit({
              action: "organisation.invitation.resent",
              actor,
              requestId,
              targetType: "invitation",
              organisationId: actor.activeOrganisationId,
              targetId: invitationRef,
            }),
            notification: notificationPolicy({
              kind: "organisation_invitation_created",
              recipientPolicy: "invitation-recipient",
              requestId,
              organisationId: actor.activeOrganisationId,
            }),
          })
        : await dependencies.identity.revokeInvitation({
            ...common,
            audit: audit({
              action: "organisation.invitation.revoked",
              actor,
              requestId,
              targetType: "invitation",
              organisationId: actor.activeOrganisationId,
              targetId: invitationRef,
            }),
            notification: notificationPolicy({
              kind: "organisation_invitation_revoked",
              recipientPolicy: "invitation-recipient",
              requestId,
              organisationId: actor.activeOrganisationId,
            }),
          });
    if (!result.ok) return invitationFailure(requestId);
    return kind === "resend"
      ? mutationReceipt("resent", "The invitation was queued again.")
      : mutationReceipt("revoked", "The invitation was revoked.");
  }

  async function acceptInvitation(
    actor: OrganisationActorContext,
    input: AcceptOrganisationInvitationInput,
    requestId: string,
  ): Promise<MutationResult> {
    const validated = collectValidation([
      validateInvitationActionReference("invitationRef", input.invitationRef),
      validateIdempotencyKey(input.idempotencyKey),
    ] as const);
    if (!validated.ok || !actor.emailVerified) {
      await dependencies.securityAudit.emitDenied({
        actor,
        event: "organisation.invitation_read",
        reason: "object_denied",
        requestId,
      });
      return invitationFailure(requestId);
    }
    const [invitationRef, idempotencyKey] = validated.value;
    if (
      !(await dependencies.rateLimiter.consume({
        actor,
        operation: "organisation.invitation.accept",
        resource: {
          kind: "invitation",
          reference: invitationRef,
        },
      }))
    ) {
      return invitationFailure(requestId);
    }
    const result = await dependencies.identity.acceptInvitation({
      actor,
      invitationReference: invitationRef,
      idempotencyKey,
      audit: audit({
        action: "organisation.invitation.accepted",
        actor,
        requestId,
        targetType: "invitation",
      }),
      notification: notificationPolicy({
        kind: "organisation_invitation_accepted",
        recipientPolicy: "new-member",
        requestId,
      }),
    });
    if (!result.ok) {
      await dependencies.securityAudit.emitDenied({
        actor,
        event: "organisation.invitation_read",
        reason: "object_denied",
        requestId,
      });
      return invitationFailure(requestId);
    }
    return mutationReceipt("accepted", `You joined ${result.value.organisationName}.`);
  }

  async function changeMemberRole(
    actor: OrganisationActorContext,
    input: ChangeOrganisationMemberRoleInput,
    requestId: string,
  ): Promise<MutationResult> {
    if (!actor.activeOrganisationId) return objectFailure(requestId);
    const validated = collectValidation([
      validateOpaqueId("memberId", input.memberId),
      validateAssignableRole(input.role),
      validateAggregateVersion(input.expectedAggregateVersion),
      validateConsequenceRevision(input.expectedConsequenceRevision),
    ] as const);
    if (!validated.ok) return validationFailure(requestId, validated.issues);
    const [memberId, role, expectedAggregateVersion, expectedConsequenceRevision] = validated.value;
    const snapshot = await dependencies.identity.getForMember(actor, actor.activeOrganisationId);
    const targetMember = snapshot.ok
      ? snapshot.value.members.find((member) => member.id === memberId)
      : undefined;
    if (!targetMember) {
      await dependencies.securityAudit.emitDenied({
        actor,
        event: "organisation.role_change",
        reason: "object_denied",
        requestId,
      });
      return objectFailure(requestId);
    }
    const denied = await requirePermission(
      actor,
      ORGANISATION_PERMISSIONS.changeRole,
      requestId,
      "organisation.role_change",
      actor.activeOrganisationId,
      {
        kind: "role-assignment",
        organisationId: actor.activeOrganisationId,
        targetRole: targetMember.role,
        nextRole: role,
        targetSubjectId: targetMember.userId,
      },
    );
    if (denied) return denied;
    const mfa = await requireMfaEnrolment(actor, ORGANISATION_PERMISSIONS.changeRole, requestId);
    if (mfa) return mfa;

    const authority = await dependencies.transactionAuthority.resolvePrincipal();
    if (!authority.ok) return authorityFailure(requestId, authority.reason);
    if (!principalMatches(authority.value, actor, actor.activeOrganisationId)) {
      await dependencies.securityAudit.emitDenied({
        actor,
        event: "organisation.role_change",
        reason: "object_denied",
        requestId,
      });
      return objectFailure(requestId);
    }

    const result = await dependencies.transactions.changeMemberRole({
      command: {
        principal: authority.value,
        memberId,
        role,
        expectedAggregateVersion,
        expectedConsequenceRevision,
        requestId: authority.value.requestId,
      },
      auditEvent: dependencies.transactionAuthority.createAuditEvent({
        principal: authority.value,
        audit: audit({
          action: "organisation.member.role_changed",
          actor,
          requestId,
          targetType: "member",
          targetId: memberId,
          organisationId: actor.activeOrganisationId,
        }),
      }),
    });
    return result.status === "succeeded"
      ? mutationReceipt("role-changed", "The member role was updated.")
      : transactionFailure(requestId, result);
  }

  async function removeMember(
    actor: OrganisationActorContext,
    input: RemoveOrganisationMemberInput,
    requestId: string,
  ): Promise<MutationResult> {
    if (!actor.activeOrganisationId) return objectFailure(requestId);
    const validated = collectValidation([
      validateOpaqueId("memberId", input.memberId),
      validateAggregateVersion(input.expectedAggregateVersion),
      validateConsequenceRevision(input.expectedConsequenceRevision),
    ] as const);
    if (!validated.ok) return validationFailure(requestId, validated.issues);
    const [memberId, expectedAggregateVersion, expectedConsequenceRevision] = validated.value;
    const snapshot = await dependencies.identity.getForMember(actor, actor.activeOrganisationId);
    const targetMember = snapshot.ok
      ? snapshot.value.members.find((member) => member.id === memberId)
      : undefined;
    if (!targetMember?.removalImpact) {
      await dependencies.securityAudit.emitDenied({
        actor,
        event: "organisation.member_change",
        reason: "object_denied",
        requestId,
      });
      return objectFailure(requestId);
    }
    const denied = await requirePermission(
      actor,
      ORGANISATION_PERMISSIONS.removeMember,
      requestId,
      "organisation.member_change",
      actor.activeOrganisationId,
      {
        kind: "member-removal",
        organisationId: actor.activeOrganisationId,
        targetRole: targetMember.role,
        targetSubjectId: targetMember.userId,
      },
    );
    if (denied) return denied;
    const mfa = await requireMfaEnrolment(actor, ORGANISATION_PERMISSIONS.removeMember, requestId);
    if (mfa) return mfa;

    const authority = await dependencies.transactionAuthority.resolvePrincipal();
    if (!authority.ok) return authorityFailure(requestId, authority.reason);
    if (!principalMatches(authority.value, actor, actor.activeOrganisationId)) {
      await dependencies.securityAudit.emitDenied({
        actor,
        event: "organisation.member_change",
        reason: "object_denied",
        requestId,
      });
      return objectFailure(requestId);
    }

    const result = await dependencies.transactions.removeMember({
      command: {
        principal: authority.value,
        memberId,
        expectedAggregateVersion,
        expectedConsequenceRevision,
        requestId: authority.value.requestId,
      },
      auditEvent: dependencies.transactionAuthority.createAuditEvent({
        principal: authority.value,
        audit: audit({
          action: "organisation.member.removed",
          actor,
          requestId,
          targetType: "member",
          targetId: memberId,
          organisationId: actor.activeOrganisationId,
        }),
      }),
      licensingImpact: targetMember.removalImpact,
    });
    return result.status === "succeeded"
      ? mutationReceipt(
          "member-removed",
          `The member was removed. ${result.data.licensing.releasedAssignmentCount} licence assignments were released and ${result.data.licensing.queuedDeviceDeactivationCount} device deactivations were queued.`,
        )
      : transactionFailure(requestId, result);
  }

  async function transferOwnership(
    actor: OrganisationActorContext,
    input: TransferOrganisationOwnershipInput,
    requestId: string,
  ): Promise<MutationResult> {
    if (!actor.activeOrganisationId) return objectFailure(requestId);
    const validated = collectValidation([
      validateOpaqueId("targetMemberId", input.targetMemberId),
      validateAggregateVersion(input.expectedAggregateVersion),
      validateConsequenceRevision(input.expectedConsequenceRevision),
    ] as const);
    if (!validated.ok) return validationFailure(requestId, validated.issues);
    const [targetMemberId, expectedAggregateVersion, expectedConsequenceRevision] = validated.value;
    const denied = await requirePermission(
      actor,
      ORGANISATION_PERMISSIONS.transferOwnership,
      requestId,
      "organisation.ownership_transfer",
      actor.activeOrganisationId,
    );
    if (denied) return denied;
    const snapshot = await dependencies.identity.getForMember(actor, actor.activeOrganisationId);
    const targetMember = snapshot.ok
      ? snapshot.value.members.find((member) => member.id === targetMemberId)
      : undefined;
    if (!targetMember || targetMember.userId === actor.userId || targetMember.role === "owner") {
      await dependencies.securityAudit.emitDenied({
        actor,
        event: "organisation.ownership_transfer",
        reason: "object_denied",
        requestId,
      });
      return objectFailure(requestId);
    }
    const freshMfa = await requireFreshMfa(actor, "organisation.transfer_ownership", requestId);
    if (freshMfa) return freshMfa;
    const authority = await dependencies.transactionAuthority.resolveFreshAuth({
      operation: "organisation.transfer_ownership",
    });
    if (!authority.ok) return authorityFailure(requestId, authority.reason);
    if (!principalMatches(authority.value.principal, actor, actor.activeOrganisationId)) {
      await dependencies.securityAudit.emitDenied({
        actor,
        event: "organisation.ownership_transfer",
        reason: "object_denied",
        requestId,
      });
      return objectFailure(requestId);
    }

    const result = await dependencies.transactions.transferOwnership({
      command: {
        principal: authority.value.principal,
        successorMemberId: targetMemberId,
        freshAuth: authority.value.freshAuth,
        expectedAggregateVersion,
        expectedConsequenceRevision,
        requestId: authority.value.principal.requestId,
      },
      auditEvent: dependencies.transactionAuthority.createAuditEvent({
        principal: authority.value.principal,
        audit: audit({
          action: "organisation.ownership.transferred",
          actor,
          requestId,
          targetType: "member",
          targetId: targetMemberId,
          organisationId: actor.activeOrganisationId,
        }),
      }),
    });
    return result.status === "succeeded"
      ? mutationReceipt(
          "ownership-transferred",
          "Ownership was transferred and both parties were notified.",
        )
      : transactionFailure(requestId, result);
  }

  async function requestDeletion(
    actor: OrganisationActorContext,
    requestId: string,
  ): Promise<OrganisationActionResult<never>> {
    if (!actor.activeOrganisationId) return objectFailure(requestId);
    const denied = await requirePermission(
      actor,
      ORGANISATION_PERMISSIONS.deleteOrganisation,
      requestId,
      "organisation.delete",
      actor.activeOrganisationId,
    );
    if (denied) return denied;
    const freshMfa = await requireFreshMfa(actor, "organisation.delete", requestId);
    if (freshMfa) return freshMfa;
    const authority = await dependencies.transactionAuthority.resolveFreshAuth({
      operation: "organisation.delete",
    });
    if (!authority.ok) return authorityFailure(requestId, authority.reason);
    if (!principalMatches(authority.value.principal, actor, actor.activeOrganisationId)) {
      await dependencies.securityAudit.emitDenied({
        actor,
        event: "organisation.delete",
        reason: "object_denied",
        requestId,
      });
      return objectFailure(requestId);
    }
    await dependencies.securityAudit.emitPolicyBlocked({
      actor,
      event: "organisation.delete",
      requestId,
    });
    return fail(
      requestId,
      "organisation_deletion_policy_unresolved",
      409,
      ORGANISATION_DELETION_UNAVAILABLE_REASON,
    );
  }

  return {
    getAccountPage,
    getBillingPage,
    getInvoiceHandoff,
    createCustomerPortalHandoff,
    createOrganisation,
    selectOrganisation,
    updateOrganisation,
    inviteMember,
    resendInvitation: (
      actor: OrganisationActorContext,
      input: InvitationActionInput,
      requestId: string,
    ) => invitationAdminAction(actor, input, requestId, "resend"),
    revokeInvitation: (
      actor: OrganisationActorContext,
      input: InvitationActionInput,
      requestId: string,
    ) => invitationAdminAction(actor, input, requestId, "revoke"),
    acceptInvitation,
    changeMemberRole,
    removeMember,
    transferOwnership,
    requestDeletion,
  } as const;
}

export type OrganisationService = ReturnType<typeof createOrganisationService>;
