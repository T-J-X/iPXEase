import { describe, expect, it } from "vitest";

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
} from "../domain/validation";

describe("organisation input validation", () => {
  it("normalises valid opaque, billing, invitation, and idempotency references", () => {
    expect(validateOpaqueId("memberId", "  member_01-A  ")).toEqual({
      ok: true,
      value: "member_01-A",
    });
    expect(validateBillingHistoryReference("billing_ref_0001")).toEqual({
      ok: true,
      value: "billing_ref_0001",
    });
    expect(validateInvitationActionReference("invitationRef", "a".repeat(32))).toEqual({
      ok: true,
      value: "a".repeat(32),
    });
    expect(validateIdempotencyKey("  550E8400-E29B-41D4-A716-446655440000  ")).toEqual({
      ok: true,
      value: "550e8400-e29b-41d4-a716-446655440000",
    });
  });

  it.each([
    ["", validateOpaqueId("memberId", "")],
    ["too long", validateOpaqueId("memberId", "a".repeat(129))],
    ["invalid alphabet", validateOpaqueId("memberId", "member/01")],
    ["short billing reference", validateBillingHistoryReference("short")],
    ["invalid billing alphabet", validateBillingHistoryReference("billing ref 0001")],
    [
      "short invitation reference",
      validateInvitationActionReference("invitationRef", "a".repeat(31)),
    ],
    [
      "long invitation reference",
      validateInvitationActionReference("invitationRef", "a".repeat(201)),
    ],
    [
      "invalid invitation alphabet",
      validateInvitationActionReference("invitationRef", `${"a".repeat(31)}!`),
    ],
    ["invalid idempotency key", validateIdempotencyKey("not-a-uuid")],
  ])("rejects %s", (_label, result) => {
    expect(result.ok).toBe(false);
  });

  it("normalises organisation names and slugs while enforcing their bounds", () => {
    expect(validateOrganisationName("  Alpha   Research  ")).toEqual({
      ok: true,
      value: "Alpha Research",
    });
    expect(validateOrganisationSlug("  ALPHA-Research  ")).toEqual({
      ok: true,
      value: "alpha-research",
    });

    for (const result of [
      validateOrganisationName("a"),
      validateOrganisationName("a".repeat(121)),
      validateOrganisationSlug("ab"),
      validateOrganisationSlug("a".repeat(65)),
      validateOrganisationSlug("alpha--research"),
      validateOrganisationSlug("alpha_research"),
    ]) {
      expect(result.ok).toBe(false);
    }
  });

  it("accepts a bounded, normalised email address", () => {
    expect(validateEmailAddress("  Member@Example.COM  ")).toEqual({
      ok: true,
      value: "member@example.com",
    });
  });

  it.each([
    "a".repeat(321),
    "missing-at.example.com",
    `${"a".repeat(65)}@example.com`,
    "a@x",
    `a@${"x".repeat(252)}.com`,
    "a b@example.com",
    ".local@example.com",
    "local.@example.com",
    "local..part@example.com",
    "local@.example.com",
    "local@example.com.",
    "local@example..com",
    `local@${"a".repeat(64)}.com`,
    "local@-example.com",
    "local@example-.com",
  ])("rejects malformed email address %s", (email) => {
    expect(validateEmailAddress(email)).toEqual({
      ok: false,
      issues: [{ field: "email", message: "Enter a valid email address." }],
    });
  });

  it("limits assignable roles to non-owner roles", () => {
    for (const role of ["admin", "billing", "member"] as const) {
      expect(validateAssignableRole(role)).toEqual({ ok: true, value: role });
    }
    expect(validateAssignableRole("owner")).toMatchObject({ ok: false });
    expect(validateAssignableRole("viewer")).toMatchObject({ ok: false });
  });

  it("accepts canonical revisions and rejects ambiguous or unbounded values", () => {
    for (const revision of ["0", "1", "9".repeat(64)]) {
      expect(validateAggregateVersion(revision)).toEqual({
        ok: true,
        value: revision,
      });
      expect(validateConsequenceRevision(revision)).toEqual({
        ok: true,
        value: revision,
      });
    }

    for (const revision of ["", "00", "-1", "1.0", "9".repeat(65)]) {
      expect(validateAggregateVersion(revision).ok).toBe(false);
      expect(validateConsequenceRevision(revision).ok).toBe(false);
    }
  });

  it("enforces both business-plan ceilings with safe integers", () => {
    const valid = { memberLimit: 5, activeMacLimit: 10 };
    expect(validatePlanLimits(valid)).toEqual({ ok: true, value: valid });

    expect(validatePlanLimits({ memberLimit: 0, activeMacLimit: -1 })).toEqual({
      ok: false,
      issues: [
        { field: "memberLimit", message: "Invalid member limit." },
        { field: "activeMacLimit", message: "Invalid active Mac limit." },
      ],
    });
    expect(validatePlanLimits({ memberLimit: 10_001, activeMacLimit: 100_001 })).toMatchObject({
      ok: false,
      issues: [{ field: "memberLimit" }, { field: "activeMacLimit" }],
    });
    expect(validatePlanLimits({ memberLimit: Number.NaN, activeMacLimit: 1.5 })).toMatchObject({
      ok: false,
      issues: [{ field: "memberLimit" }, { field: "activeMacLimit" }],
    });
  });

  it("collects every issue without losing successful tuple positions", () => {
    expect(
      collectValidation([
        validateOrganisationName("Alpha Research"),
        validateOrganisationSlug("alpha-research"),
        validateAssignableRole("member"),
        validateAggregateVersion("7"),
      ] as const),
    ).toEqual({
      ok: true,
      value: ["Alpha Research", "alpha-research", "member", "7"],
    });

    expect(
      collectValidation([
        validateOrganisationName("x"),
        validateOrganisationSlug("bad_slug"),
        validateAssignableRole("owner"),
      ] as const),
    ).toMatchObject({
      ok: false,
      issues: [{ field: "name" }, { field: "slug" }, { field: "role" }],
    });
  });
});
