import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

import {
  canonicalReviewedReleaseContentVerifier,
  verifyCanonicalReleaseStateNotice,
} from "../integrations/release-content";

const PAUSE_REFERENCE = Object.freeze({
  noticeId: "notice-release-paused-verification-review",
  releaseId: "release-public-test",
  state: "paused" as const,
  reasonCode: "verification_review",
  effectiveAt: "2026-08-29T11:00:00.000Z",
});

describe("canonical W03 release-state notice integration", () => {
  it("resolves exact reviewed noindex copy for a current pause reference", async () => {
    const decision = verifyCanonicalReleaseStateNotice(
      PAUSE_REFERENCE,
      new Date("2026-08-29T11:01:00.000Z"),
    );
    expect(decision.state).toBe("verified");
    if (decision.state !== "verified")
      throw new Error("Synthetic notice was not verified");
    expect(decision.value.notice.copy.heading).toContain("IPXEase");
    expect(decision.value.notice.seo.index).toBe(false);
    await expect(
      canonicalReviewedReleaseContentVerifier.verifyNotice(PAUSE_REFERENCE),
    ).resolves.toBe("verified");
  });

  it("maps an absent notice to missing and any identity mismatch to mismatch", () => {
    expect(
      verifyCanonicalReleaseStateNotice(
        { ...PAUSE_REFERENCE, noticeId: "notice-release-unknown" },
        new Date("2026-08-29T11:01:00.000Z"),
      ),
    ).toEqual({ state: "missing" });
    expect(
      verifyCanonicalReleaseStateNotice(
        { ...PAUSE_REFERENCE, reasonCode: "rollback_required" },
        new Date("2026-08-29T11:01:00.000Z"),
      ),
    ).toEqual({ state: "mismatch" });
  });
});
