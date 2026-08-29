import { describe, expect, it } from "vitest";

import {
  INVITATION_GENERIC_ACTION_MESSAGE,
  ORGANISATION_PERMISSIONS,
  type OrganisationPermission,
} from "../domain/policy";
import type { OrganisationActorContext } from "../application/ports";
import { createOrganisationService } from "../application/service";
import type {
  OrganisationAccountPageModel,
  OrganisationActionResult,
  OrganisationBillingPageModel,
  OrganisationReadyView,
} from "../public/types";
import {
  createSyntheticOrganisationHarness,
  syntheticInvitationActionReference,
  SYNTHETIC_ACTORS,
  TEST_IDEMPOTENCY_KEYS,
} from "../__fixtures__/synthetic-organisations";

const REQUEST_ID = "request_w15_test";

function ready(model: OrganisationAccountPageModel): OrganisationReadyView {
  if (model.state !== "ready") {
    throw new Error(`Expected ready model, received ${model.state}`);
  }
  return model;
}

function readyBilling(
  model: OrganisationBillingPageModel,
): Extract<OrganisationBillingPageModel, { state: "ready" }> {
  if (model.state !== "ready") {
    throw new Error(`Expected ready billing model, received ${model.state}`);
  }
  return model;
}

function failed<T>(result: OrganisationActionResult<T>) {
  if (result.ok) throw new Error("Expected action failure");
  return result.problem;
}

describe("organisation role and action matrix", () => {
  it("enforces the complete live role/permission matrix", async () => {
    const harness = createSyntheticOrganisationHarness();
    const allPermissions = Object.values(ORGANISATION_PERMISSIONS) as OrganisationPermission[];
    const common: readonly OrganisationPermission[] = [
      ORGANISATION_PERMISSIONS.select,
      ORGANISATION_PERMISSIONS.view,
    ];
    const expected: readonly Readonly<{
      actor: OrganisationActorContext;
      allowed: ReadonlySet<OrganisationPermission>;
    }>[] = [
      {
        actor: SYNTHETIC_ACTORS.alphaOwner,
        allowed: new Set(
          allPermissions.filter(
            (permission) => permission !== ORGANISATION_PERMISSIONS.acceptInvitation,
          ),
        ),
      },
      {
        actor: SYNTHETIC_ACTORS.alphaAdmin,
        allowed: new Set([
          ...common,
          ORGANISATION_PERMISSIONS.create,
          ORGANISATION_PERMISSIONS.update,
          ORGANISATION_PERMISSIONS.invite,
          ORGANISATION_PERMISSIONS.removeMember,
          ORGANISATION_PERMISSIONS.changeRole,
          ORGANISATION_PERMISSIONS.readPrivateMemberFields,
          ORGANISATION_PERMISSIONS.viewInvitations,
          ORGANISATION_PERMISSIONS.readInvitation,
          ORGANISATION_PERMISSIONS.viewLicence,
          ORGANISATION_PERMISSIONS.manageDevices,
        ]),
      },
      {
        actor: SYNTHETIC_ACTORS.alphaBilling,
        allowed: new Set([
          ...common,
          ORGANISATION_PERMISSIONS.create,
          ORGANISATION_PERMISSIONS.viewBilling,
          ORGANISATION_PERMISSIONS.manageBilling,
        ]),
      },
      {
        actor: SYNTHETIC_ACTORS.alphaMember,
        allowed: new Set([...common, ORGANISATION_PERMISSIONS.create]),
      },
    ] as const;

    await Promise.all(
      expected.flatMap(({ actor, allowed }) =>
        allPermissions.map(async (permission) => {
          expect(
            (
              await harness.dependencies.authorizer.can({
                actor,
                permission,
                ...(permission === ORGANISATION_PERMISSIONS.create
                  ? {}
                  : { organisationId: "org_alpha" }),
              })
            ).allowed,
          ).toBe(allowed.has(permission));
        }),
      ),
    );
  });

  it("projects only role-authorised capabilities and private fields", async () => {
    const cases = [
      {
        actor: SYNTHETIC_ACTORS.alphaOwner,
        capabilities: {
          updateOrganisation: true,
          inviteMembers: true,
          viewInvitations: true,
          removeMembers: true,
          changeMemberRoles: true,
          viewBilling: true,
          manageBilling: true,
          viewOrganisationLicence: true,
          manageOrganisationDevices: true,
          transferOwnership: true,
          deleteOrganisation: false,
        },
        privateFields: true,
      },
      {
        actor: SYNTHETIC_ACTORS.alphaAdmin,
        capabilities: {
          updateOrganisation: true,
          inviteMembers: true,
          viewInvitations: true,
          removeMembers: true,
          changeMemberRoles: true,
          viewBilling: false,
          manageBilling: false,
          viewOrganisationLicence: true,
          manageOrganisationDevices: true,
          transferOwnership: false,
          deleteOrganisation: false,
        },
        privateFields: true,
      },
      {
        actor: SYNTHETIC_ACTORS.alphaBilling,
        capabilities: {
          updateOrganisation: false,
          inviteMembers: false,
          viewInvitations: false,
          removeMembers: false,
          changeMemberRoles: false,
          viewBilling: true,
          manageBilling: true,
          viewOrganisationLicence: false,
          manageOrganisationDevices: false,
          transferOwnership: false,
          deleteOrganisation: false,
        },
        privateFields: false,
      },
      {
        actor: SYNTHETIC_ACTORS.alphaMember,
        capabilities: {
          updateOrganisation: false,
          inviteMembers: false,
          viewInvitations: false,
          removeMembers: false,
          changeMemberRoles: false,
          viewBilling: false,
          manageBilling: false,
          viewOrganisationLicence: true,
          manageOrganisationDevices: true,
          transferOwnership: false,
          deleteOrganisation: false,
        },
        privateFields: false,
      },
    ] as const;

    await Promise.all(
      cases.map(async (testCase) => {
        const harness = createSyntheticOrganisationHarness();
        const service = createOrganisationService(harness.dependencies);
        const model = ready(await service.getAccountPage(testCase.actor, REQUEST_ID));

        expect(model.capabilities).toEqual(testCase.capabilities);
        expect(model.invitations.length > 0).toBe(testCase.capabilities.viewInvitations);
        expect(model.members.every((member) => Boolean(member.email))).toBe(testCase.privateFields);
        expect(model.members.every((member) => Boolean(member.memberRef))).toBe(
          testCase.privateFields,
        );
      }),
    );
  });

  it("allows owner/admin role changes but denies billing/member attempts", async () => {
    const cases = [
      { actor: SYNTHETIC_ACTORS.alphaOwner, allowed: true },
      { actor: SYNTHETIC_ACTORS.alphaAdmin, allowed: true },
      { actor: SYNTHETIC_ACTORS.alphaBilling, allowed: false },
      { actor: SYNTHETIC_ACTORS.alphaMember, allowed: false },
    ];

    await Promise.all(
      cases.map(async (testCase) => {
        const harness = createSyntheticOrganisationHarness();
        const service = createOrganisationService(harness.dependencies);
        const result = await service.changeMemberRole(
          testCase.actor,
          {
            memberId: "mem_alpha_billing",
            role: "member",
            expectedAggregateVersion: "7",
            expectedConsequenceRevision: "7",
          },
          REQUEST_ID,
        );

        expect(result.ok).toBe(testCase.allowed);
        expect(harness.memberRole("org_alpha", "mem_alpha_billing")).toBe(
          testCase.allowed ? "member" : "billing",
        );
      }),
    );
  });

  it("creates within the business allowance and consumes the W07 limiter", async () => {
    const harness = createSyntheticOrganisationHarness();
    const service = createOrganisationService(harness.dependencies);
    const actorWithoutMfa = {
      ...SYNTHETIC_ACTORS.alphaOwner,
      mfaEnrolled: false,
      assurance: {
        primaryAuthenticatedAt: SYNTHETIC_ACTORS.alphaOwner.assurance.primaryAuthenticatedAt,
        mfaEnrolled: false,
        risk: "normal" as const,
      },
    };

    const result = await service.createOrganisation(
      actorWithoutMfa,
      {
        name: "Gamma Engineering",
        slug: "gamma-engineering",
        idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
      },
      REQUEST_ID,
    );

    expect(result.ok).toBe(true);
    expect(harness.organisations).toHaveLength(3);
    expect(harness.rateLimitCalls).toEqual(["organisation.create"]);
  });

  it("requires enrolled MFA for organisation updates after authorisation", async () => {
    const harness = createSyntheticOrganisationHarness();
    const service = createOrganisationService(harness.dependencies);
    const actorWithoutMfa = {
      ...SYNTHETIC_ACTORS.alphaOwner,
      mfaEnrolled: false,
      assurance: {
        primaryAuthenticatedAt: SYNTHETIC_ACTORS.alphaOwner.assurance.primaryAuthenticatedAt,
        mfaEnrolled: false,
        risk: "normal" as const,
      },
    };

    const denied = await service.updateOrganisation(
      actorWithoutMfa,
      {
        name: "Renamed Alpha",
        expectedAggregateVersion: "7",
        idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
      },
      REQUEST_ID,
    );
    const allowed = await service.updateOrganisation(
      SYNTHETIC_ACTORS.alphaOwner,
      {
        name: "Renamed Alpha",
        expectedAggregateVersion: "7",
        idempotencyKey: TEST_IDEMPOTENCY_KEYS.two,
      },
      REQUEST_ID,
    );

    expect(failed(denied).code).toBe("organisation_mfa_enrolment_required");
    expect(allowed.ok).toBe(true);
    expect(harness.findOrganisation("org_alpha").name).toBe("Renamed Alpha");
  });
});

describe("cross-tenant and object substitution defence", () => {
  it("rejects unrelated active organisations without loading their snapshot", async () => {
    const harness = createSyntheticOrganisationHarness();
    const service = createOrganisationService(harness.dependencies);
    const tamperedActor = {
      ...SYNTHETIC_ACTORS.alphaAdmin,
      activeOrganisationId: "org_beta",
    };

    const model = await service.getAccountPage(tamperedActor, REQUEST_ID);

    expect(model.state).toBe("forbidden");
    expect(JSON.stringify(model)).not.toContain("Beta Studios");
    expect(JSON.stringify(model)).not.toContain("owner@beta.example");
  });

  it("rejects organisation, member, and invitation IDs from another tenant", async () => {
    const harness = createSyntheticOrganisationHarness();
    const service = createOrganisationService(harness.dependencies);

    const selection = await service.selectOrganisation(
      SYNTHETIC_ACTORS.alphaAdmin,
      { organisationId: "org_beta" },
      REQUEST_ID,
    );
    const roleChange = await service.changeMemberRole(
      SYNTHETIC_ACTORS.alphaAdmin,
      {
        memberId: "mem_beta_owner",
        role: "member",
        expectedAggregateVersion: "7",
        expectedConsequenceRevision: "7",
      },
      REQUEST_ID,
    );
    const invitation = await service.revokeInvitation(
      SYNTHETIC_ACTORS.alphaAdmin,
      {
        invitationRef: "inv_beta_valid",
        idempotencyKey: TEST_IDEMPOTENCY_KEYS.two,
      },
      REQUEST_ID,
    );

    expect(failed(selection).status).toBe(404);
    expect(harness.setActiveCalls).toEqual([]);
    expect(failed(roleChange).status).toBe(404);
    expect(harness.memberRole("org_beta", "mem_beta_owner")).toBe("owner");
    expect(failed(invitation).detail).toBe(INVITATION_GENERIC_ACTION_MESSAGE);
    expect(
      harness.findOrganisation("org_beta").invitations.find((item) => item.id === "inv_beta_valid")
        ?.state,
    ).toBe("pending");
    expect(harness.deniedAudits).toEqual([
      "organisation.select",
      "organisation.role_change",
      "organisation.invitation_read",
    ]);
  });

  it("does not share query state between unrelated organisations", async () => {
    const harness = createSyntheticOrganisationHarness();
    const service = createOrganisationService(harness.dependencies);

    const [alpha, beta] = await Promise.all([
      service.getAccountPage(SYNTHETIC_ACTORS.alphaOwner, REQUEST_ID),
      service.getAccountPage(SYNTHETIC_ACTORS.betaOwner, REQUEST_ID),
    ]);
    const alphaJson = JSON.stringify(alpha);
    const betaJson = JSON.stringify(beta);

    expect(alphaJson).toContain("Alpha Research");
    expect(alphaJson).not.toContain("Beta Studios");
    expect(alphaJson).not.toContain("owner@beta.example");
    expect(betaJson).toContain("Beta Studios");
    expect(betaJson).not.toContain("Alpha Research");
    expect(betaJson).not.toContain("owner@alpha.example");
  });
});

describe("invitation lifecycle", () => {
  it("rejects malformed recipient addresses before the identity gateway", async () => {
    const harness = createSyntheticOrganisationHarness();
    const service = createOrganisationService(harness.dependencies);

    const results = await Promise.all(
      [
        "invitee@alpha@example.com",
        ".invitee@example.com",
        "invitee..member@example.com",
        "invitee@example-.com",
      ].map((email) =>
        service.inviteMember(
          SYNTHETIC_ACTORS.alphaAdmin,
          {
            email,
            role: "member",
            idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
          },
          REQUEST_ID,
        ),
      ),
    );

    expect(results.map((result) => failed(result).code)).toEqual([
      "organisation_validation_failed",
      "organisation_validation_failed",
      "organisation_validation_failed",
      "organisation_validation_failed",
    ]);
    expect(harness.notifications).toEqual([]);
  });

  it("accepts once with an atomic replay guard", async () => {
    const harness = createSyntheticOrganisationHarness();
    const service = createOrganisationService(harness.dependencies);
    const input = {
      invitationRef: syntheticInvitationActionReference("inv_alpha_valid"),
      idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
    };

    const results = await Promise.all([
      service.acceptInvitation(SYNTHETIC_ACTORS.invitee, input, REQUEST_ID),
      service.acceptInvitation(
        SYNTHETIC_ACTORS.invitee,
        { ...input, idempotencyKey: TEST_IDEMPOTENCY_KEYS.two },
        REQUEST_ID,
      ),
    ]);

    expect(results.filter((result) => result.ok)).toHaveLength(1);
    const rejection = results.find((result) => !result.ok);
    expect(rejection && !rejection.ok ? rejection.problem.detail : "").toBe(
      INVITATION_GENERIC_ACTION_MESSAGE,
    );
    expect(
      harness
        .findOrganisation("org_alpha")
        .members.filter((member) => member.userId === "usr_invitee"),
    ).toHaveLength(1);
    expect(harness.notifications).toEqual(["organisation_invitation_accepted"]);
    expect(harness.rateLimitCalls).toEqual([
      "organisation.invitation.accept",
      "organisation.invitation.accept",
    ]);
  });

  it("returns one safe response for expired, replayed, mismatched, and unknown IDs", async () => {
    const cases = [
      {
        actor: SYNTHETIC_ACTORS.invitee,
        invitationRef: syntheticInvitationActionReference("inv_alpha_expired"),
      },
      {
        actor: SYNTHETIC_ACTORS.invitee,
        invitationRef: syntheticInvitationActionReference("inv_alpha_replayed"),
      },
      {
        actor: SYNTHETIC_ACTORS.wrongInvitee,
        invitationRef: syntheticInvitationActionReference("inv_alpha_valid"),
      },
      {
        actor: SYNTHETIC_ACTORS.invitee,
        invitationRef: syntheticInvitationActionReference("inv_unknown"),
      },
    ];

    await Promise.all(
      cases.map(async (testCase) => {
        const harness = createSyntheticOrganisationHarness();
        const service = createOrganisationService(harness.dependencies);
        const result = await service.acceptInvitation(
          testCase.actor,
          {
            invitationRef: testCase.invitationRef,
            idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
          },
          REQUEST_ID,
        );

        expect(failed(result).detail).toBe(INVITATION_GENERIC_ACTION_MESSAGE);
      }),
    );
  });

  it("rejects malformed action references before the acceptance limiter", async () => {
    const harness = createSyntheticOrganisationHarness();
    const service = createOrganisationService(harness.dependencies);

    const result = await service.acceptInvitation(
      SYNTHETIC_ACTORS.invitee,
      {
        invitationRef: "short",
        idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
      },
      REQUEST_ID,
    );

    expect(failed(result).detail).toBe(INVITATION_GENERIC_ACTION_MESSAGE);
    expect(harness.rateLimitCalls).toEqual([]);
  });

  it("enforces the live member limit when an invitation is accepted", async () => {
    const harness = createSyntheticOrganisationHarness();
    const service = createOrganisationService(harness.dependencies);
    const organisation = harness.findOrganisation("org_alpha");
    organisation.invitations.push({
      id: "inv_alpha_at_limit",
      email: SYNTHETIC_ACTORS.wrongInvitee.email,
      role: "member",
      expiresAt: new Date("2026-08-30T12:00:00.000Z"),
      state: "pending",
    });

    const first = await service.acceptInvitation(
      SYNTHETIC_ACTORS.invitee,
      {
        invitationRef: syntheticInvitationActionReference("inv_alpha_valid"),
        idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
      },
      REQUEST_ID,
    );
    const overLimit = await service.acceptInvitation(
      SYNTHETIC_ACTORS.wrongInvitee,
      {
        invitationRef: syntheticInvitationActionReference("inv_alpha_at_limit"),
        idempotencyKey: TEST_IDEMPOTENCY_KEYS.two,
      },
      REQUEST_ID,
    );

    expect(first.ok).toBe(true);
    expect(failed(overLimit).detail).toBe(INVITATION_GENERIC_ACTION_MESSAGE);
    expect(organisation.members).toHaveLength(5);
  });

  it("resends the same opaque invitation reference with a fresh expiry", async () => {
    const harness = createSyntheticOrganisationHarness();
    const service = createOrganisationService(harness.dependencies);
    const before = harness
      .findOrganisation("org_alpha")
      .invitations.find((item) => item.id === "inv_alpha_expired")?.expiresAt;

    const result = await service.resendInvitation(
      SYNTHETIC_ACTORS.alphaAdmin,
      {
        invitationRef: "inv_alpha_expired",
        idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
      },
      REQUEST_ID,
    );
    const invitation = harness
      .findOrganisation("org_alpha")
      .invitations.find((item) => item.id === "inv_alpha_expired");

    expect(result.ok).toBe(true);
    expect(invitation?.id).toBe("inv_alpha_expired");
    expect(invitation?.expiresAt.getTime()).toBeGreaterThan(before?.getTime() ?? 0);
    expect(harness.notifications).toEqual(["organisation_invitation_created"]);
    expect(harness.rateLimitCalls).toEqual(["organisation.invitation.manage"]);
  });

  it("revokes transactionally and queues a recipient notification", async () => {
    const harness = createSyntheticOrganisationHarness();
    const service = createOrganisationService(harness.dependencies);

    const result = await service.revokeInvitation(
      SYNTHETIC_ACTORS.alphaOwner,
      {
        invitationRef: "inv_alpha_valid",
        idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
      },
      REQUEST_ID,
    );

    expect(result.ok).toBe(true);
    expect(
      harness
        .findOrganisation("org_alpha")
        .invitations.find((item) => item.id === "inv_alpha_valid")?.state,
    ).toBe("revoked");
    expect(harness.notifications).toEqual(["organisation_invitation_revoked"]);
    expect(harness.rateLimitCalls).toEqual(["organisation.invitation.manage"]);
  });
});

describe("owner and transaction safeguards", () => {
  it("never accepts owner as an ordinary assignable role", async () => {
    const harness = createSyntheticOrganisationHarness();
    const service = createOrganisationService(harness.dependencies);

    const result = await service.changeMemberRole(
      SYNTHETIC_ACTORS.alphaAdmin,
      {
        memberId: "mem_alpha_billing",
        // @ts-expect-error -- Simulates a malicious request outside the role union.
        role: "owner",
        expectedAggregateVersion: "7",
        expectedConsequenceRevision: "7",
      },
      REQUEST_ID,
    );

    expect(failed(result).status).toBe(400);
    expect(harness.transactionCalls).toEqual([]);
  });

  it("cannot demote or remove the last owner through ordinary member commands", async () => {
    const harness = createSyntheticOrganisationHarness();
    const service = createOrganisationService(harness.dependencies);

    const roleResult = await service.changeMemberRole(
      SYNTHETIC_ACTORS.alphaOwner,
      {
        memberId: "mem_alpha_owner",
        role: "member",
        expectedAggregateVersion: "7",
        expectedConsequenceRevision: "7",
      },
      REQUEST_ID,
    );
    const removeResult = await service.removeMember(
      SYNTHETIC_ACTORS.alphaOwner,
      {
        memberId: "mem_alpha_owner",
        expectedAggregateVersion: "7",
        expectedConsequenceRevision: "7",
      },
      REQUEST_ID,
    );

    expect(roleResult.ok).toBe(false);
    expect(removeResult.ok).toBe(false);
    expect(harness.memberRole("org_alpha", "mem_alpha_owner")).toBe("owner");
    expect(
      harness.findOrganisation("org_alpha").members.filter((member) => member.role === "owner"),
    ).toHaveLength(1);
  });

  it("serialises concurrent role changes against one expected version", async () => {
    const harness = createSyntheticOrganisationHarness();
    const service = createOrganisationService(harness.dependencies);

    const results = await Promise.all([
      service.changeMemberRole(
        SYNTHETIC_ACTORS.alphaOwner,
        {
          memberId: "mem_alpha_billing",
          role: "member",
          expectedAggregateVersion: "7",
          expectedConsequenceRevision: "7",
        },
        REQUEST_ID,
      ),
      service.changeMemberRole(
        SYNTHETIC_ACTORS.alphaOwner,
        {
          memberId: "mem_alpha_billing",
          role: "admin",
          expectedAggregateVersion: "7",
          expectedConsequenceRevision: "7",
        },
        REQUEST_ID,
      ),
    ]);

    expect(results.filter((result) => result.ok)).toHaveLength(1);
    expect(results.filter((result) => !result.ok)).toHaveLength(1);
    expect(harness.findOrganisation("org_alpha").aggregateVersion).toBe(8);
    expect(harness.notifications).toEqual(["organisation_member_role_changed"]);
  });

  it("keeps exactly one owner under concurrent ownership transfers", async () => {
    const harness = createSyntheticOrganisationHarness();
    harness.freshMfaUsers.add(SYNTHETIC_ACTORS.alphaOwner.userId);
    const service = createOrganisationService(harness.dependencies);

    const results = await Promise.all([
      service.transferOwnership(
        SYNTHETIC_ACTORS.alphaOwner,
        {
          targetMemberId: "mem_alpha_admin",
          expectedAggregateVersion: "7",
          expectedConsequenceRevision: "7",
        },
        REQUEST_ID,
      ),
      service.transferOwnership(
        SYNTHETIC_ACTORS.alphaOwner,
        {
          targetMemberId: "mem_alpha_billing",
          expectedAggregateVersion: "7",
          expectedConsequenceRevision: "7",
        },
        REQUEST_ID,
      ),
    ]);
    const owners = harness
      .findOrganisation("org_alpha")
      .members.filter((member) => member.role === "owner");

    expect(results.filter((result) => result.ok)).toHaveLength(1);
    expect(owners).toHaveLength(1);
    expect(harness.findOrganisation("org_alpha").aggregateVersion).toBe(8);
    expect(harness.notifications).toEqual([
      "organisation_ownership_transferred",
      "organisation_ownership_transferred",
    ]);
  });

  it("requires fresh MFA before resolving the canonical transfer authority", async () => {
    const noFreshHarness = createSyntheticOrganisationHarness();
    const noFreshService = createOrganisationService(noFreshHarness.dependencies);
    const noFresh = await noFreshService.transferOwnership(
      SYNTHETIC_ACTORS.alphaOwner,
      {
        targetMemberId: "mem_alpha_admin",
        expectedAggregateVersion: "7",
        expectedConsequenceRevision: "7",
      },
      REQUEST_ID,
    );

    expect(failed(noFresh).code).toBe("organisation_mfa_required");
    expect(noFreshHarness.transactionCalls).toEqual([]);
  });

  it("commits removal, assignment consequences, audit, and notification together", async () => {
    const harness = createSyntheticOrganisationHarness();
    const service = createOrganisationService(harness.dependencies);

    const result = await service.removeMember(
      SYNTHETIC_ACTORS.alphaOwner,
      {
        memberId: "mem_alpha_admin",
        expectedAggregateVersion: "7",
        expectedConsequenceRevision: "7",
      },
      REQUEST_ID,
    );

    expect(result.ok).toBe(true);
    expect(harness.memberRole("org_alpha", "mem_alpha_admin")).toBeUndefined();
    expect(harness.deviceOutbox).toHaveLength(2);
    expect(harness.notifications).toEqual(["organisation_member_removed"]);
    expect(harness.audits.at(-1)?.action).toBe("organisation.member.removed");
  });

  it("records but never executes organisation deletion", async () => {
    const harness = createSyntheticOrganisationHarness();
    harness.freshMfaUsers.add(SYNTHETIC_ACTORS.alphaOwner.userId);
    const service = createOrganisationService(harness.dependencies);

    const result = await service.requestDeletion(SYNTHETIC_ACTORS.alphaOwner, REQUEST_ID);

    expect(result.ok).toBe(false);
    expect(harness.organisations).toHaveLength(2);
    expect(harness.audits.at(-1)).toMatchObject({
      action: "organisation.deletion.blocked",
      result: "blocked",
      reasonCode: "destructive_policy_unresolved",
    });
  });
});

describe("billing, licence, and active-organisation boundaries", () => {
  it("authorises W16's bound projection without an unrelated step-up", async () => {
    const billingHarness = createSyntheticOrganisationHarness();
    const billingService = createOrganisationService(billingHarness.dependencies);

    const billingPage = readyBilling(
      await billingService.getBillingPage(SYNTHETIC_ACTORS.alphaBilling, REQUEST_ID),
    );
    expect(billingHarness.billingCalls).toEqual(["projection"]);
    expect(billingPage.summary.plan?.offerKey).toBe("business");
    expect(billingPage.history.state).toBe("ready");

    const adminHarness = createSyntheticOrganisationHarness();
    adminHarness.freshMfaUsers.add(SYNTHETIC_ACTORS.alphaAdmin.userId);
    const adminService = createOrganisationService(adminHarness.dependencies);
    expect((await adminService.getBillingPage(SYNTHETIC_ACTORS.alphaAdmin, REQUEST_ID)).state).toBe(
      "forbidden",
    );
    expect(adminHarness.billingCalls).toEqual([]);
  });

  it("discards and audits a billing projection bound to another organisation", async () => {
    const harness = createSyntheticOrganisationHarness();
    harness.setBillingProjectionOrganisationId("org_beta");
    const service = createOrganisationService(harness.dependencies);

    const result = await service.getBillingPage(SYNTHETIC_ACTORS.alphaBilling, REQUEST_ID);

    expect(result).toEqual({
      state: "degraded",
      message:
        "The billing projection is temporarily unavailable. No subscription state has changed.",
      retryable: true,
    });
    expect(JSON.stringify(result)).not.toContain("£749.00");
    expect(harness.deniedAudits.at(-1)).toBe("organisation.private_read");
  });

  it("reauthorises invoice and portal handoffs and applies portal step-up", async () => {
    const harness = createSyntheticOrganisationHarness();
    const service = createOrganisationService(harness.dependencies);

    const invoice = await service.getInvoiceHandoff(
      SYNTHETIC_ACTORS.alphaBilling,
      { reference: "billing_ref_alpha_0001" },
      REQUEST_ID,
    );
    expect(invoice.ok).toBe(true);
    expect(harness.billingCalls).toEqual(["invoice"]);

    const deniedInvoice = await service.getInvoiceHandoff(
      SYNTHETIC_ACTORS.alphaAdmin,
      { reference: "billing_ref_alpha_0001" },
      REQUEST_ID,
    );
    expect(failed(deniedInvoice).status).toBe(404);
    expect(harness.billingCalls).toEqual(["invoice"]);

    const stepUpRequired = await service.createCustomerPortalHandoff(
      SYNTHETIC_ACTORS.alphaBilling,
      REQUEST_ID,
    );
    expect(failed(stepUpRequired).status).toBe(401);
    expect(harness.billingCalls).toEqual(["invoice"]);

    harness.freshMfaUsers.add(SYNTHETIC_ACTORS.alphaBilling.userId);
    const portal = await service.createCustomerPortalHandoff(
      SYNTHETIC_ACTORS.alphaBilling,
      REQUEST_ID,
    );
    expect(portal.ok).toBe(true);
    expect(harness.billingCalls).toEqual(["invoice", "portal"]);
  });

  it("never gives billing a licence link and scopes member links to assignments", async () => {
    const harness = createSyntheticOrganisationHarness();
    const service = createOrganisationService(harness.dependencies);
    const billing = ready(await service.getAccountPage(SYNTHETIC_ACTORS.alphaBilling, REQUEST_ID));
    const assignedMember = ready(
      await service.getAccountPage(SYNTHETIC_ACTORS.alphaMember, REQUEST_ID),
    );

    expect(billing.links.billing).toBe("/account/organisation/billing");
    expect(billing.links.licence).toBeUndefined();
    expect(billing.links.devices).toBeUndefined();
    expect(assignedMember.links.billing).toBeUndefined();
    expect(assignedMember.links.licence).toBe("/account/licence");
    expect(assignedMember.links.devices).toBe("/account/devices");
  });

  it("discards and audits licensing links bound to another organisation", async () => {
    const harness = createSyntheticOrganisationHarness();
    harness.setLicensingLinksOrganisationId("org_beta");
    const service = createOrganisationService(harness.dependencies);

    const account = ready(await service.getAccountPage(SYNTHETIC_ACTORS.alphaOwner, REQUEST_ID));

    expect(account.organisation.name).toContain("Alpha Research");
    expect(account.links.licence).toBeUndefined();
    expect(account.links.devices).toBeUndefined();
    expect(harness.deniedAudits.at(-1)).toBe("organisation.private_read");
  });

  it("switches only to another live membership", async () => {
    const harness = createSyntheticOrganisationHarness();
    const service = createOrganisationService(harness.dependencies);
    const switcher = SYNTHETIC_ACTORS.alphaMember;
    const model = ready(await service.getAccountPage(switcher, REQUEST_ID));

    expect(model.organisations.map((organisation) => organisation.id).toSorted()).toEqual([
      "org_alpha",
      "org_beta",
    ]);
    expect(
      await service.selectOrganisation(switcher, { organisationId: "org_beta" }, REQUEST_ID),
    ).toMatchObject({ ok: true });
    expect(harness.setActiveCalls).toEqual(["org_beta"]);

    const switchedModel = ready(
      await service.getAccountPage(
        {
          ...switcher,
          activeOrganisationId: "org_beta",
        },
        REQUEST_ID,
      ),
    );
    expect(switchedModel.organisation.name).toBe("Beta Studios");
    expect(
      switchedModel.organisations.find((organisation) => organisation.id === "org_beta")?.active,
    ).toBe(true);

    const unrelated = await service.selectOrganisation(
      SYNTHETIC_ACTORS.alphaOwner,
      { organisationId: "org_beta" },
      REQUEST_ID,
    );
    expect(failed(unrelated).status).toBe(404);
  });
});
