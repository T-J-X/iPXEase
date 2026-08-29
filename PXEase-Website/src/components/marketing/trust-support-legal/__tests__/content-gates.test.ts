import { describe, expect, it } from "vitest";

import type { LegalDocument } from "@/content/legal";
import { selectVerifiedClaimsForRoute } from "@/content/claims";

import { resolveLegalPublication } from "../legal-publication";

const approvedDocument: LegalDocument = {
  slug: "privacy",
  routeId: "legal-privacy",
  title: "Synthetic approved privacy notice",
  sourcePath: "content/legal/privacy.synthetic-approved.md",
  status: "approved",
  version: "1.0-synthetic",
  effectiveDate: "2026-08-29",
  lastReviewedDate: "2026-08-29",
  nextReviewDate: "2027-08-29",
  qualifiedApprover: {
    name: "Synthetic Reviewer",
    role: "Synthetic legal reviewer",
    qualification: "Test fixture only",
    approvedAt: "2026-08-29",
  },
  approvalRequirement: "Synthetic fixture has no publication authority.",
};

describe("trust content gates", () => {
  it("fails closed when a legal record is missing", () => {
    expect(resolveLegalPublication(undefined, null, false)).toEqual({
      publish: false,
      reason: "record-missing",
    });
  });

  it("fails closed when approval is stale or absent", () => {
    expect(resolveLegalPublication(approvedDocument, null, true)).toMatchObject({
      publish: false,
      reason: "approval-not-current",
    });
  });

  it("requires an exact approved version and source identity", () => {
    expect(
      resolveLegalPublication(
        approvedDocument,
        { ...approvedDocument, version: "1.1-synthetic" },
        true,
      ),
    ).toMatchObject({ publish: false, reason: "approval-mismatch" });
  });

  it("does not publish metadata without matching approved copy", () => {
    expect(resolveLegalPublication(approvedDocument, approvedDocument, false)).toMatchObject({
      publish: false,
      reason: "approved-copy-missing",
    });
  });

  it("publishes only an exact current record with approved copy", () => {
    expect(resolveLegalPublication(approvedDocument, approvedDocument, true)).toEqual({
      publish: true,
      document: approvedDocument,
    });
  });

  it("rejects stale security claims at the route boundary", () => {
    expect(() =>
      selectVerifiedClaimsForRoute("security", new Date("2026-10-01T12:00:00+01:00")),
    ).toThrow(/expired/u);
  });
});
