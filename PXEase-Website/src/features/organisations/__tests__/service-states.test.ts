import { describe, expect, it, vi } from "vitest";

import type { ProblemCode } from "@/contracts/problem";
import type { ChangeOrganisationRoleResult } from "@/contracts/organisations";

import { createOrganisationService } from "../application/service";
import type { OrganisationActorContext } from "../application/ports";
import type { OrganisationActionResult } from "../public/types";
import {
  createSyntheticOrganisationHarness,
  SYNTHETIC_ACTORS,
  TEST_IDEMPOTENCY_KEYS,
} from "../__fixtures__/synthetic-organisations";

const REQUEST_ID = "request_w15_service_states";

function failedCode(result: OrganisationActionResult<unknown>): string {
  if (result.ok) throw new Error("Expected a closed action result.");
  return result.problem.code;
}

describe("organisation account read states", () => {
  it("returns anonymous, unavailable, selection, and unlisted-active states", async () => {
    const anonymousHarness = createSyntheticOrganisationHarness();
    await expect(
      createOrganisationService(anonymousHarness.dependencies).getAccountPage(null, REQUEST_ID),
    ).resolves.toMatchObject({ state: "unauthenticated" });

    const unavailableHarness = createSyntheticOrganisationHarness();
    vi.spyOn(unavailableHarness.dependencies.identity, "listForCurrentUser").mockResolvedValue({
      ok: false,
      reason: "unavailable",
      retryable: true,
    });
    await expect(
      createOrganisationService(unavailableHarness.dependencies).getAccountPage(
        SYNTHETIC_ACTORS.alphaOwner,
        REQUEST_ID,
      ),
    ).resolves.toMatchObject({ state: "degraded", retryable: true });

    const selectionHarness = createSyntheticOrganisationHarness();
    const noActiveOrganisation: OrganisationActorContext = {
      ...SYNTHETIC_ACTORS.alphaOwner,
      activeOrganisationId: null,
    };
    await expect(
      createOrganisationService(selectionHarness.dependencies).getAccountPage(
        noActiveOrganisation,
        REQUEST_ID,
      ),
    ).resolves.toMatchObject({ state: "selection-required" });

    const unlistedHarness = createSyntheticOrganisationHarness();
    const unlistedActive: OrganisationActorContext = {
      ...SYNTHETIC_ACTORS.alphaOwner,
      activeOrganisationId: "org_beta",
    };
    await expect(
      createOrganisationService(unlistedHarness.dependencies).getAccountPage(
        unlistedActive,
        REQUEST_ID,
      ),
    ).resolves.toMatchObject({ state: "forbidden" });
    expect(unlistedHarness.deniedAudits).toEqual(["organisation.private_read"]);
  });

  it("derives create capability from both policy and the live allowance", async () => {
    for (const allowed of [true, false]) {
      const harness = createSyntheticOrganisationHarness();
      vi.spyOn(harness.dependencies.identity, "listForCurrentUser").mockResolvedValue({
        ok: true,
        value: [],
      });
      vi.spyOn(harness.dependencies.identity, "canCreate").mockResolvedValue({
        ok: true,
        value: { allowed },
      });
      // oxlint-disable-next-line no-await-in-loop -- Each allowance needs an isolated gateway.
      await expect(
        createOrganisationService(harness.dependencies).getAccountPage(
          SYNTHETIC_ACTORS.alphaOwner,
          REQUEST_ID,
        ),
      ).resolves.toMatchObject({
        state: "no-organisations",
        canCreate: allowed,
      });
    }

    const deniedHarness = createSyntheticOrganisationHarness();
    vi.spyOn(deniedHarness.dependencies.identity, "listForCurrentUser").mockResolvedValue({
      ok: true,
      value: [],
    });
    vi.spyOn(deniedHarness.dependencies.authorizer, "can").mockResolvedValue({
      allowed: false,
      reason: "permission_denied",
    });
    await expect(
      createOrganisationService(deniedHarness.dependencies).getAccountPage(
        SYNTHETIC_ACTORS.alphaOwner,
        REQUEST_ID,
      ),
    ).resolves.toMatchObject({ state: "no-organisations", canCreate: false });

    const allowanceFailureHarness = createSyntheticOrganisationHarness();
    vi.spyOn(allowanceFailureHarness.dependencies.identity, "listForCurrentUser").mockResolvedValue(
      {
        ok: true,
        value: [],
      },
    );
    vi.spyOn(allowanceFailureHarness.dependencies.identity, "canCreate").mockResolvedValue({
      ok: false,
      reason: "unavailable",
    });
    await expect(
      createOrganisationService(allowanceFailureHarness.dependencies).getAccountPage(
        SYNTHETIC_ACTORS.alphaOwner,
        REQUEST_ID,
      ),
    ).resolves.toMatchObject({ state: "no-organisations", canCreate: false });
  });

  it("collapses snapshot disappearance, outage, and invalid plan limits", async () => {
    for (const reason of ["not-found", "unavailable"] as const) {
      const harness = createSyntheticOrganisationHarness();
      vi.spyOn(harness.dependencies.identity, "getForMember").mockResolvedValue({
        ok: false,
        reason,
        ...(reason === "unavailable" ? { retryable: true } : {}),
      });
      // oxlint-disable-next-line no-await-in-loop -- Each failure needs an isolated identity port.
      const model = await createOrganisationService(harness.dependencies).getAccountPage(
        SYNTHETIC_ACTORS.alphaOwner,
        REQUEST_ID,
      );
      expect(model.state).toBe(reason === "unavailable" ? "degraded" : "forbidden");
    }

    const invalidLimitsHarness = createSyntheticOrganisationHarness();
    const snapshot = await invalidLimitsHarness.dependencies.identity.getForMember(
      SYNTHETIC_ACTORS.alphaOwner,
      "org_alpha",
    );
    if (!snapshot.ok) throw new Error("Synthetic snapshot is unavailable.");
    vi.spyOn(invalidLimitsHarness.dependencies.identity, "getForMember").mockResolvedValue({
      ok: true,
      value: {
        ...snapshot.value,
        limits: { memberLimit: 0, activeMacLimit: -1 },
      },
    });
    await expect(
      createOrganisationService(invalidLimitsHarness.dependencies).getAccountPage(
        SYNTHETIC_ACTORS.alphaOwner,
        REQUEST_ID,
      ),
    ).resolves.toMatchObject({ state: "degraded", retryable: true });
  });
});

describe("organisation dependency failure mapping", () => {
  it("maps every identity gateway failure to a bounded public problem", async () => {
    const cases = [
      ["unavailable", "temporarily_unavailable"],
      ["stale", "conflict"],
      ["conflict", "conflict"],
      ["limit-reached", "conflict"],
      ["forbidden", "access_denied"],
    ] as const;

    for (const [reason, expectedCode] of cases) {
      const harness = createSyntheticOrganisationHarness();
      vi.spyOn(harness.dependencies.identity, "createForCurrentUser").mockResolvedValue({
        ok: false,
        reason,
        retryable: reason === "unavailable",
      });
      // oxlint-disable-next-line no-await-in-loop -- Gateway failures need isolated idempotency state.
      const result = await createOrganisationService(harness.dependencies).createOrganisation(
        SYNTHETIC_ACTORS.alphaOwner,
        {
          name: "Gamma Engineering",
          slug: "gamma-engineering",
          idempotencyKey: TEST_IDEMPOTENCY_KEYS.one,
        },
        REQUEST_ID,
      );
      expect(failedCode(result)).toBe(expectedCode);
    }

    const tenantHarness = createSyntheticOrganisationHarness();
    vi.spyOn(tenantHarness.dependencies.identity, "setActive").mockResolvedValue({
      ok: false,
      reason: "not-found",
    });
    const tenantResult = await createOrganisationService(
      tenantHarness.dependencies,
    ).selectOrganisation(SYNTHETIC_ACTORS.alphaOwner, { organisationId: "org_alpha" }, REQUEST_ID);
    expect(failedCode(tenantResult)).toBe("resource_unavailable");
  });

  it("maps every canonical transaction envelope without leaking producer detail", async () => {
    const codes: readonly ProblemCode[] = [
      "forbidden",
      "not_found",
      "conflict",
      "state_transition_rejected",
      "rate_limited",
      "provider_unavailable",
      "temporarily_unavailable",
      "internal_error",
      "invalid_request",
    ] as const;

    await Promise.all(
      codes.map(async (code) => {
        const harness = createSyntheticOrganisationHarness();
        await harness.dependencies.identity.getForMember(SYNTHETIC_ACTORS.alphaOwner, "org_alpha");
        const principal = await harness.dependencies.transactionAuthority.resolvePrincipal();
        if (!principal.ok) throw new Error("Synthetic principal is unavailable.");
        const transactionResult: ChangeOrganisationRoleResult = {
          status: "failed",
          problem: {
            type: "https://problems.invalid/synthetic",
            title: "Synthetic producer failure",
            status: 400,
            code,
            detail: "This private detail must not cross the W15 boundary.",
            requestId: principal.value.requestId,
          },
        };
        vi.spyOn(harness.dependencies.transactions, "changeMemberRole").mockResolvedValue(
          transactionResult,
        );
        const result = await createOrganisationService(harness.dependencies).changeMemberRole(
          SYNTHETIC_ACTORS.alphaOwner,
          {
            memberId: "mem_alpha_billing",
            role: "member",
            expectedAggregateVersion: "7",
            expectedConsequenceRevision: "7",
          },
          REQUEST_ID,
        );
        if (result.ok) throw new Error("Expected a closed transaction result.");
        expect(result.problem.detail).not.toContain("private detail");
      }),
    );
  });
});
