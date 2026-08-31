import { describe, expect, it } from "vitest";
import { EMAIL_INTENT_KINDS } from "../email";
import { SUPPORT_CATEGORIES } from "../support";

describe("launch communication contracts", () => {
  it("includes explicit organisation security notifications", () => {
    expect(EMAIL_INTENT_KINDS).toHaveLength(39);
    expect(EMAIL_INTENT_KINDS).toEqual(
      expect.arrayContaining([
        "organisation_member_role_changed",
        "organisation_member_removed",
        "organisation_ownership_transferred",
      ]),
    );
  });

  it("keeps responsible security contact distinct from technical support", () => {
    expect(SUPPORT_CATEGORIES).toContain("security");
  });
});
