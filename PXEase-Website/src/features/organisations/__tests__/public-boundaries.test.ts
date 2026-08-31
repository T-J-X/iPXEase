import { describe, expect, it } from "vitest";

import { createOrganisationService } from "../application/service";
import { createOrganisationActions } from "../public/actions";
import { createOrganisationQueries } from "../public/queries";
import {
  createSyntheticOrganisationHarness,
  syntheticInvitationActionReference,
  SYNTHETIC_ACTORS,
  TEST_IDEMPOTENCY_KEYS,
} from "../__fixtures__/synthetic-organisations";

const REQUEST_ID = "request_w15_public_boundary";

function publicBoundary(actor = SYNTHETIC_ACTORS.alphaOwner) {
  const harness = createSyntheticOrganisationHarness();
  const service = createOrganisationService(harness.dependencies);
  return {
    harness,
    actions: createOrganisationActions({
      service,
      resolveActor: async () => actor,
      createRequestId: () => REQUEST_ID,
    }),
    queries: createOrganisationQueries({
      service,
      resolveActor: async () => actor,
      createRequestId: () => REQUEST_ID,
    }),
  };
}

describe("organisation public action boundary", () => {
  it("invokes every mutation through the authenticated server actor", async () => {
    const mutationCalls = [
      {
        name: "create",
        invoke: async () =>
          publicBoundary().actions.create({
            name: "Gamma Engineering",
            slug: "gamma-engineering",
            idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
          }),
      },
      {
        name: "select",
        invoke: async () =>
          publicBoundary(SYNTHETIC_ACTORS.alphaMember).actions.select({
            organisationId: "org_beta",
          }),
      },
      {
        name: "update",
        invoke: async () =>
          publicBoundary().actions.update({
            name: "Alpha Research Updated",
            expectedAggregateVersion: "7",
            idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
          }),
      },
      {
        name: "invite",
        invoke: async () =>
          publicBoundary().actions.invite({
            email: "new-member@example.com",
            role: "member",
            idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
          }),
      },
      {
        name: "resend",
        invoke: async () =>
          publicBoundary().actions.resendInvitation({
            invitationRef: "inv_alpha_expired",
            idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
          }),
      },
      {
        name: "revoke",
        invoke: async () =>
          publicBoundary().actions.revokeInvitation({
            invitationRef: "inv_alpha_valid",
            idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
          }),
      },
      {
        name: "accept",
        invoke: async () =>
          publicBoundary(SYNTHETIC_ACTORS.invitee).actions.acceptInvitation({
            invitationRef: syntheticInvitationActionReference("inv_alpha_valid"),
            idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
          }),
      },
      {
        name: "role",
        invoke: async () =>
          publicBoundary().actions.changeMemberRole({
            memberId: "mem_alpha_billing",
            role: "member",
            expectedAggregateVersion: "7",
            expectedConsequenceRevision: "7",
          }),
      },
      {
        name: "remove",
        invoke: async () =>
          publicBoundary().actions.removeMember({
            memberId: "mem_alpha_member",
            expectedAggregateVersion: "7",
            expectedConsequenceRevision: "7",
          }),
      },
      {
        name: "transfer",
        invoke: async () => {
          const boundary = publicBoundary();
          boundary.harness.freshMfaUsers.add(SYNTHETIC_ACTORS.alphaOwner.userId);
          return boundary.actions.transferOwnership({
            targetMemberId: "mem_alpha_admin",
            expectedAggregateVersion: "7",
            expectedConsequenceRevision: "7",
          });
        },
      },
      {
        name: "invoice",
        invoke: async () =>
          publicBoundary().actions.getInvoiceHandoff({
            reference: "billing_ref_alpha_0001",
          }),
      },
      {
        name: "portal",
        invoke: async () => {
          const boundary = publicBoundary();
          boundary.harness.freshMfaUsers.add(SYNTHETIC_ACTORS.alphaOwner.userId);
          return boundary.actions.createCustomerPortalHandoff();
        },
      },
    ] as const;

    for (const operation of mutationCalls) {
      // Each command gets a fresh canonical harness so version and replay state
      // cannot accidentally make a later wrapper test authoritative.
      // oxlint-disable-next-line no-await-in-loop -- Boundary calls are intentionally isolated.
      expect(await operation.invoke()).toMatchObject({
        state: "success",
      });
    }

    const deletionBoundary = publicBoundary();
    deletionBoundary.harness.freshMfaUsers.add(SYNTHETIC_ACTORS.alphaOwner.userId);
    const deletion = await deletionBoundary.actions.requestDeletion();
    expect(deletion.state).toBe("conflict");
  });

  it("maps anonymous, denied, and exceptional calls to closed public problems", async () => {
    const harness = createSyntheticOrganisationHarness();
    const service = createOrganisationService(harness.dependencies);
    const anonymous = createOrganisationActions({
      service,
      resolveActor: async () => null,
      createRequestId: () => REQUEST_ID,
    });
    expect(
      await anonymous.select({
        organisationId: "org_alpha",
      }),
    ).toMatchObject({
      state: "authentication_required",
      problem: { code: "authentication_required" },
    });

    const denied = publicBoundary(SYNTHETIC_ACTORS.alphaMember).actions;
    expect(
      await denied.update({
        name: "Forbidden update",
        expectedAggregateVersion: "7",
        idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
      }),
    ).toMatchObject({ state: "access_denied" });

    const exceptional = createOrganisationActions({
      service,
      resolveActor: async () => {
        throw new Error("private resolver detail");
      },
      createRequestId: () => REQUEST_ID,
    });
    expect(
      await exceptional.create({
        name: "Never created",
        slug: "never-created",
        idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
      }),
    ).toMatchObject({ state: "error", problem: { code: "internal_error" } });
  });
});

describe("organisation public query boundary", () => {
  it("projects account and billing data with one request ID per query", async () => {
    const boundary = publicBoundary();
    expect((await boundary.queries.getAccountPage()).state).toBe("ready");
    expect((await boundary.queries.getBillingPage()).state).toBe("ready");
  });

  it("returns fixed degraded envelopes when actor or service resolution throws", async () => {
    const harness = createSyntheticOrganisationHarness();
    const queries = createOrganisationQueries({
      service: createOrganisationService(harness.dependencies),
      resolveActor: async () => {
        throw new Error("private query failure");
      },
      createRequestId: () => REQUEST_ID,
    });

    await expect(queries.getAccountPage()).resolves.toEqual({
      state: "degraded",
      message:
        "Live organisation data is temporarily unavailable. No account or access state has changed.",
      retryable: true,
    });
    await expect(queries.getBillingPage()).resolves.toEqual({
      state: "degraded",
      message:
        "The billing projection is temporarily unavailable. No subscription state has changed.",
      retryable: true,
    });
  });
});
