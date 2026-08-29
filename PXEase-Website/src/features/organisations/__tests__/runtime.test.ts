import type { AuthenticatedPrincipal } from "@/contracts/auth";
import type { OrganisationActorContext } from "@/features/auth/public/organisations";
import type { GetBillingHistoryInput } from "@/features/billing/public/get-billing-history";
import type { GetInvoiceHandoffInput } from "@/features/billing/public/get-invoice-handoff";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import type { SyntheticOrganisationHarness } from "../__fixtures__/synthetic-organisations";
import {
  createSyntheticOrganisationHarness,
  syntheticInvitationActionReference,
  SYNTHETIC_ACTORS,
  SYNTHETIC_NOW,
  TEST_IDEMPOTENCY_KEYS,
} from "../__fixtures__/synthetic-organisations";

type PrincipalState =
  "anonymous" | "authenticated" | "degraded" | "expired" | "unexpected" | "verification_required";
type FreshState =
  | "authentication_required"
  | "degraded"
  | "fresh_auth_required"
  | "mfa_required"
  | "session_expired"
  | "unexpected"
  | "verification_required"
  | "verified";

const runtimeMocks = vi.hoisted(() => ({
  actor: null as OrganisationActorContext | null,
  actorThrows: false,
  auditEvents: [] as unknown[],
  billingProjectionOverride: null as unknown,
  compositionUnavailable: false,
  consumeCalls: [] as unknown[],
  freshState: "verified" as FreshState,
  gatewayMode: "delegate" as "delegate" | "throw" | "unavailable",
  getForMemberMode: "delegate" as "delegate" | "missing-member" | "not-found" | "unavailable",
  harness: null as SyntheticOrganisationHarness | null,
  invoiceOverride: null as unknown,
  licensingMode: "delegate" as "access-denied" | "delegate" | "unavailable",
  networkState: "resolved" as "degraded" | "resolved",
  portalOverride: null as unknown,
  principalState: "authenticated" as PrincipalState,
  rateLimitAllowed: true,
  resolverCalls: [] as unknown[],
  resolverThrows: false,
}));

vi.mock("server-only", () => ({}));

function requiredHarness(): SyntheticOrganisationHarness {
  const harness = runtimeMocks.harness;
  if (!harness) throw new Error("Runtime harness was not configured.");
  return harness;
}

async function authenticatedPrincipal(): Promise<AuthenticatedPrincipal> {
  const result = await requiredHarness().dependencies.transactionAuthority.resolvePrincipal();
  if (!result.ok) throw new Error("Synthetic authenticated principal is unavailable.");
  return result.value;
}

vi.mock("@/features/auth/public/organisations", () => ({
  betterAuthOrganisationGateway: new Proxy(
    {},
    {
      get(_target, property) {
        return async (...arguments_: readonly unknown[]) => {
          if (runtimeMocks.gatewayMode === "throw") {
            throw new Error("Synthetic identity composition failure.");
          }
          if (runtimeMocks.gatewayMode === "unavailable") {
            return { ok: false, reason: "unavailable", retryable: true };
          }
          const gateway = requiredHarness().dependencies.identity;
          const method = Reflect.get(gateway, property);
          if (typeof method !== "function") throw new Error("Unknown identity gateway method.");
          const result = await Reflect.apply(method, gateway, arguments_);
          if (property !== "getForMember" || runtimeMocks.getForMemberMode === "delegate") {
            return result;
          }
          if (runtimeMocks.getForMemberMode === "not-found") {
            return { ok: false, reason: "not-found" };
          }
          if (runtimeMocks.getForMemberMode === "unavailable") {
            return { ok: false, reason: "unavailable", retryable: true };
          }
          if (
            typeof result !== "object" ||
            result === null ||
            !("ok" in result) ||
            !result.ok ||
            !("value" in result) ||
            typeof result.value !== "object" ||
            result.value === null ||
            !("members" in result.value) ||
            !Array.isArray(result.value.members)
          ) {
            return result;
          }
          const actor = runtimeMocks.actor;
          return {
            ...result,
            value: {
              ...result.value,
              members: result.value.members.filter(
                (member) =>
                  typeof member !== "object" ||
                  member === null ||
                  !("userId" in member) ||
                  member.userId !== actor?.userId,
              ),
            },
          };
        };
      },
    },
  ),
  getOrganisationActorContext: async () => {
    if (runtimeMocks.actorThrows) throw new Error("Synthetic actor resolution failure.");
    return runtimeMocks.actor;
  },
}));

vi.mock("@/features/auth/public/transaction-authority", () => ({
  resolveCurrentAuthenticatedPrincipal: async () =>
    runtimeMocks.principalState === "authenticated"
      ? { state: "authenticated", principal: await authenticatedPrincipal() }
      : { state: runtimeMocks.principalState, requestId: "request_runtime" },
  resolveCurrentOrganisationFreshAuth: async () =>
    runtimeMocks.freshState === "verified"
      ? {
          state: "verified",
          principal: await authenticatedPrincipal(),
          freshAuth: {
            verificationId: "fresh_auth_proof_15",
            verifiedAt: "2026-08-29T12:00:00.000Z",
            validUntil: "2026-08-29T12:15:00.000Z",
            assurance: "aal2",
            methods: ["password", "totp"],
          },
        }
      : { state: runtimeMocks.freshState, requestId: "request_runtime" },
  resolveCurrentTrustedRequestNetwork: async () =>
    runtimeMocks.networkState === "resolved"
      ? {
          state: "resolved",
          requestId: "request_runtime",
          networkAddress: "192.0.2.15",
        }
      : { state: "degraded", requestId: "request_runtime" },
}));

vi.mock("@/features/billing/public/billing-interruption", () => ({
  captureBillingInterruption: async (operation: () => Promise<unknown>) => operation(),
}));

vi.mock("@/features/billing/public/get-organisation-billing-projection", () => ({
  getOrganisationBillingProjection: async (input?: GetBillingHistoryInput) =>
    runtimeMocks.billingProjectionOverride ??
    requiredHarness().dependencies.billing.getProjection(input),
}));

vi.mock("@/features/billing/public/get-invoice-handoff", () => ({
  getInvoiceHandoff: async (input: GetInvoiceHandoffInput) =>
    runtimeMocks.invoiceOverride ?? requiredHarness().dependencies.billing.getInvoiceHandoff(input),
}));

vi.mock("@/features/billing/public/create-customer-portal-handoff", () => ({
  createCustomerPortalHandoff: async () =>
    runtimeMocks.portalOverride ??
    requiredHarness().dependencies.billing.createCustomerPortalHandoff(),
}));

vi.mock("@/features/licensing/public/get-organisation-licensing-links", () => ({
  getOrganisationLicensingLinks: async () => {
    if (runtimeMocks.licensingMode === "access-denied") {
      return { state: "access_denied", requestId: "request_runtime" };
    }
    if (runtimeMocks.licensingMode === "unavailable") {
      return { state: "error", requestId: "request_runtime" };
    }
    const actor = runtimeMocks.actor;
    if (!actor) return { state: "access_denied", requestId: "request_runtime" };
    const result = await requiredHarness().dependencies.licensingLinks.resolve(actor);
    return result.ok
      ? {
          state: "success",
          requestId: "request_runtime",
          data: {
            organisationId: result.value.organisationId,
            links: {
              ...(result.value.licence ? { licence: result.value.licence } : {}),
              ...(result.value.devices ? { devices: result.value.devices } : {}),
            },
            responsePolicy: {},
          },
        }
      : {
          state: result.reason === "forbidden" ? "access_denied" : "error",
          requestId: "request_runtime",
        };
  },
}));

vi.mock("@/lib/observability/request-id", () => ({
  createRequestId: () => "request_runtime",
}));

vi.mock("@/lib/security/rate-limit", () => ({
  consumeRateLimit: async (_store: unknown, operation: unknown, subjects: unknown) => {
    runtimeMocks.consumeCalls.push({ operation, subjects });
    return { allowed: runtimeMocks.rateLimitAllowed };
  },
}));

vi.mock("@/server/composition/organisations", () => ({
  getOrganisationInfrastructure: () => {
    if (runtimeMocks.compositionUnavailable) {
      throw new Error("Synthetic organisation infrastructure failure.");
    }
    return {
      database: {},
      transactionGateway: new Proxy(
        {},
        {
          get(_target, property) {
            return (...arguments_: readonly unknown[]) => {
              const gateway = requiredHarness().dependencies.transactions;
              const method = Reflect.get(gateway, property);
              if (typeof method !== "function") {
                throw new Error("Unknown transaction gateway method.");
              }
              return Reflect.apply(method, gateway, arguments_);
            };
          },
        },
      ),
      securityAuditSink: {
        async emit(event: unknown) {
          runtimeMocks.auditEvents.push(event);
        },
      },
      rateLimitStore: {},
      rateLimitSubjectResolver: {
        async resolveSubjects(input: unknown) {
          if (runtimeMocks.resolverThrows) throw new Error("Synthetic resolver failure.");
          runtimeMocks.resolverCalls.push(input);
          return Object.freeze([]);
        },
      },
    };
  },
}));

import { getOrganisationRuntime } from "../server/runtime";

function resetRuntime(actor: OrganisationActorContext | null = SYNTHETIC_ACTORS.alphaOwner): void {
  runtimeMocks.actor = actor;
  runtimeMocks.actorThrows = false;
  runtimeMocks.auditEvents.length = 0;
  runtimeMocks.billingProjectionOverride = null;
  runtimeMocks.compositionUnavailable = false;
  runtimeMocks.consumeCalls.length = 0;
  runtimeMocks.freshState = "verified";
  runtimeMocks.gatewayMode = "delegate";
  runtimeMocks.getForMemberMode = "delegate";
  runtimeMocks.harness = createSyntheticOrganisationHarness();
  runtimeMocks.invoiceOverride = null;
  runtimeMocks.licensingMode = "delegate";
  runtimeMocks.networkState = "resolved";
  runtimeMocks.portalOverride = null;
  runtimeMocks.principalState = "authenticated";
  runtimeMocks.rateLimitAllowed = true;
  runtimeMocks.resolverCalls.length = 0;
  runtimeMocks.resolverThrows = false;
}

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(SYNTHETIC_NOW);
  resetRuntime();
});

afterEach(() => {
  vi.useRealTimers();
});

describe("organisation server runtime", () => {
  it("composes tenant-bound account, licensing, and billing reads", async () => {
    const runtime = getOrganisationRuntime();
    await expect(runtime.queries.getAccountPage()).resolves.toMatchObject({
      state: "ready",
      links: {
        billing: "/account/organisation/billing",
        licence: "/account/licence",
        devices: "/account/devices",
      },
    });
    await expect(runtime.queries.getBillingPage()).resolves.toMatchObject({
      state: "ready",
    });

    requiredHarness().setLicensingLinksOrganisationId("org_beta");
    await expect(runtime.queries.getAccountPage()).resolves.toMatchObject({
      state: "ready",
      links: { billing: "/account/organisation/billing" },
    });
    expect(runtimeMocks.auditEvents).toHaveLength(1);

    requiredHarness().setBillingProjectionOrganisationId("org_beta");
    await expect(runtime.queries.getBillingPage()).resolves.toMatchObject({
      state: "degraded",
      retryable: true,
    });
    expect(runtimeMocks.auditEvents).toHaveLength(2);
  });

  it("executes every action through canonical runtime ports", async () => {
    const operations = [
      async () =>
        getOrganisationRuntime().actions.create({
          name: "Gamma Engineering",
          slug: "gamma-engineering",
          idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
        }),
      async () =>
        getOrganisationRuntime().actions.select({
          organisationId: "org_alpha",
        }),
      async () =>
        getOrganisationRuntime().actions.update({
          name: "Alpha Research Updated",
          expectedAggregateVersion: "7",
          idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
        }),
      async () =>
        getOrganisationRuntime().actions.invite({
          email: "new-member@example.com",
          role: "member",
          idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
        }),
      async () =>
        getOrganisationRuntime().actions.resendInvitation({
          invitationRef: "inv_alpha_expired",
          idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
        }),
      async () =>
        getOrganisationRuntime().actions.revokeInvitation({
          invitationRef: "inv_alpha_valid",
          idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
        }),
      async () => {
        runtimeMocks.actor = SYNTHETIC_ACTORS.invitee;
        return getOrganisationRuntime().actions.acceptInvitation({
          invitationRef: syntheticInvitationActionReference("inv_alpha_valid"),
          idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
        });
      },
      async () =>
        getOrganisationRuntime().actions.changeMemberRole({
          memberId: "mem_alpha_billing",
          role: "member",
          expectedAggregateVersion: "7",
          expectedConsequenceRevision: "7",
        }),
      async () =>
        getOrganisationRuntime().actions.removeMember({
          memberId: "mem_alpha_member",
          expectedAggregateVersion: "7",
          expectedConsequenceRevision: "7",
        }),
      async () =>
        getOrganisationRuntime().actions.transferOwnership({
          targetMemberId: "mem_alpha_admin",
          expectedAggregateVersion: "7",
          expectedConsequenceRevision: "7",
        }),
      async () =>
        getOrganisationRuntime().actions.getInvoiceHandoff({
          reference: "billing_ref_alpha_0001",
        }),
      async () => getOrganisationRuntime().actions.createCustomerPortalHandoff(),
    ];

    for (const operation of operations) {
      resetRuntime();
      // oxlint-disable-next-line no-await-in-loop -- Every mutation needs isolated tenant state.
      expect(await operation()).toMatchObject({ state: "success" });
    }

    resetRuntime();
    await expect(getOrganisationRuntime().actions.requestDeletion()).resolves.toMatchObject({
      state: "conflict",
    });
    expect(runtimeMocks.auditEvents).toHaveLength(1);
  });

  it("uses each rate-limit subject shape and fails closed before identity access", async () => {
    const runtime = getOrganisationRuntime();
    await runtime.actions.create({
      name: "Gamma Engineering",
      slug: "gamma-engineering",
      idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
    });
    expect(runtimeMocks.resolverCalls).toEqual([
      expect.objectContaining({ operation: "organisation.create" }),
    ]);
    resetRuntime();
    await getOrganisationRuntime().actions.invite({
      email: "new-member@example.com",
      role: "member",
      idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
    });
    await getOrganisationRuntime().actions.resendInvitation({
      invitationRef: "inv_alpha_expired",
      idempotencyKey: TEST_IDEMPOTENCY_KEYS.two,
    });
    expect(runtimeMocks.resolverCalls).toEqual([
      expect.objectContaining({
        operation: "organisation.invitation.manage",
        recipient: { kind: "address", address: "new-member@example.com" },
      }),
      expect.objectContaining({
        operation: "organisation.invitation.manage",
        recipient: { kind: "address", address: "invitee@example.com" },
      }),
    ]);
    resetRuntime(SYNTHETIC_ACTORS.invitee);
    await getOrganisationRuntime().actions.acceptInvitation({
      invitationRef: syntheticInvitationActionReference("inv_alpha_valid"),
      idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
    });

    expect(runtimeMocks.resolverCalls).toEqual([
      expect.objectContaining({ operation: "organisation.invitation.accept" }),
    ]);
    expect(runtimeMocks.consumeCalls).toHaveLength(1);

    resetRuntime();
    runtimeMocks.networkState = "degraded";
    await expect(
      getOrganisationRuntime().actions.create({
        name: "Gamma Engineering",
        slug: "gamma-engineering",
        idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
      }),
    ).resolves.toMatchObject({ state: "rate_limited" });
    expect(runtimeMocks.resolverCalls).toHaveLength(0);

    resetRuntime();
    runtimeMocks.resolverThrows = true;
    await expect(
      getOrganisationRuntime().actions.invite({
        email: "new-member@example.com",
        role: "member",
        idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
      }),
    ).resolves.toMatchObject({ state: "rate_limited" });

    resetRuntime();
    runtimeMocks.rateLimitAllowed = false;
    await expect(
      getOrganisationRuntime().actions.create({
        name: "Gamma Engineering",
        slug: "gamma-engineering",
        idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
      }),
    ).resolves.toMatchObject({ state: "rate_limited" });
  });

  it("maps every current-principal authority state without trusting browser identity", async () => {
    for (const state of [
      "anonymous",
      "expired",
      "verification_required",
      "degraded",
      "unexpected",
    ] as const) {
      resetRuntime();
      runtimeMocks.principalState = state;
      // oxlint-disable-next-line no-await-in-loop -- Each authority state needs fresh aggregate state.
      const result = await getOrganisationRuntime().actions.changeMemberRole({
        memberId: "mem_alpha_billing",
        role: "member",
        expectedAggregateVersion: "7",
        expectedConsequenceRevision: "7",
      });
      expect(result.state).not.toBe("success");
    }
  });

  it("maps every current fresh-auth authority state and local step-up denial", async () => {
    for (const state of [
      "authentication_required",
      "session_expired",
      "verification_required",
      "fresh_auth_required",
      "mfa_required",
      "degraded",
      "unexpected",
    ] as const) {
      resetRuntime();
      runtimeMocks.freshState = state;
      // oxlint-disable-next-line no-await-in-loop -- Each authority state needs fresh aggregate state.
      const result = await getOrganisationRuntime().actions.transferOwnership({
        targetMemberId: "mem_alpha_admin",
        expectedAggregateVersion: "7",
        expectedConsequenceRevision: "7",
      });
      expect(result.state).not.toBe("success");
    }

    resetRuntime({
      ...SYNTHETIC_ACTORS.alphaOwner,
      assurance: {
        ...SYNTHETIC_ACTORS.alphaOwner.assurance,
        primaryAuthenticatedAt: SYNTHETIC_NOW.getTime() - 16 * 60 * 1_000,
        mfaAuthenticatedAt: SYNTHETIC_NOW.getTime() - 16 * 60 * 1_000,
      },
    });
    await expect(
      getOrganisationRuntime().actions.transferOwnership({
        targetMemberId: "mem_alpha_admin",
        expectedAggregateVersion: "7",
        expectedConsequenceRevision: "7",
      }),
    ).resolves.toMatchObject({ state: "fresh_auth_required" });

    resetRuntime({
      ...SYNTHETIC_ACTORS.alphaOwner,
      assurance: {
        primaryAuthenticatedAt: SYNTHETIC_ACTORS.alphaOwner.assurance.primaryAuthenticatedAt,
        mfaEnrolled: SYNTHETIC_ACTORS.alphaOwner.assurance.mfaEnrolled,
        risk: SYNTHETIC_ACTORS.alphaOwner.assurance.risk,
      },
    });
    await expect(
      getOrganisationRuntime().actions.transferOwnership({
        targetMemberId: "mem_alpha_admin",
        expectedAggregateVersion: "7",
        expectedConsequenceRevision: "7",
      }),
    ).resolves.toMatchObject({ state: "mfa_required" });
  });

  it("fails closed for missing live membership and unavailable composition", async () => {
    runtimeMocks.getForMemberMode = "missing-member";
    await expect(getOrganisationRuntime().queries.getAccountPage()).resolves.toMatchObject({
      state: "forbidden",
    });
    expect(runtimeMocks.auditEvents).toHaveLength(1);

    resetRuntime();
    runtimeMocks.gatewayMode = "unavailable";
    await expect(getOrganisationRuntime().queries.getAccountPage()).resolves.toMatchObject({
      state: "degraded",
      retryable: true,
    });

    resetRuntime();
    runtimeMocks.compositionUnavailable = true;
    await expect(
      getOrganisationRuntime().actions.changeMemberRole({
        memberId: "mem_alpha_billing",
        role: "member",
        expectedAggregateVersion: "7",
        expectedConsequenceRevision: "7",
      }),
    ).resolves.toMatchObject({ state: "error" });

    resetRuntime();
    runtimeMocks.actorThrows = true;
    await expect(getOrganisationRuntime().queries.getAccountPage()).resolves.toMatchObject({
      state: "degraded",
    });
    await expect(
      getOrganisationRuntime().actions.select({ organisationId: "org_alpha" }),
    ).resolves.toMatchObject({ state: "error" });
  });

  it("maps licensing failures and billing interruption envelopes safely", async () => {
    runtimeMocks.licensingMode = "access-denied";
    await expect(getOrganisationRuntime().queries.getAccountPage()).resolves.toMatchObject({
      state: "ready",
      capabilities: {
        viewOrganisationLicence: false,
        manageOrganisationDevices: false,
      },
    });

    resetRuntime();
    runtimeMocks.licensingMode = "unavailable";
    await expect(getOrganisationRuntime().queries.getAccountPage()).resolves.toMatchObject({
      state: "ready",
      capabilities: {
        viewOrganisationLicence: false,
        manageOrganisationDevices: false,
      },
    });

    for (const failure of [
      "unauthenticated",
      "session_expired",
      "fresh_auth_required",
      "mfa_required",
      "forbidden",
      "object_not_found_or_forbidden",
      "invalid_request",
    ] as const) {
      resetRuntime();
      runtimeMocks.billingProjectionOverride = {
        state: "interrupted",
        failure,
      };
      // oxlint-disable-next-line no-await-in-loop -- Billing failures are isolated security states.
      const result = await getOrganisationRuntime().queries.getBillingPage();
      expect(["unauthenticated", "forbidden", "degraded"]).toContain(result.state);
    }

    resetRuntime();
    runtimeMocks.invoiceOverride = {
      state: "interrupted",
      failure: "invalid_request",
    };
    await expect(
      getOrganisationRuntime().actions.getInvoiceHandoff({
        reference: "billing_ref_alpha_0001",
      }),
    ).resolves.toMatchObject({
      state: "error",
      problem: { code: "invalid_request" },
    });

    resetRuntime();
    runtimeMocks.portalOverride = {
      state: "interrupted",
      failure: "mfa_required",
    };
    await expect(
      getOrganisationRuntime().actions.createCustomerPortalHandoff(),
    ).resolves.toMatchObject({ state: "mfa_required" });
  });
});
