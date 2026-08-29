// cspell:words Enrollment

import { describe, expect, it } from "vitest";

import {
  readEmailVerificationView,
  readPasskeySetupView,
  readPasswordResetView,
  readSecondFactorChallengeView,
  readTotpEnrollmentView,
} from "../auth-route-view";

function success(data: Record<string, unknown>) {
  return { state: "success", requestId: "test-request-0001", data };
}

describe("auth route views", () => {
  it("reads state only from successful data envelopes", () => {
    expect(readEmailVerificationView(success({ state: "verified" }))).toBe(
      "verified",
    );
    expect(readPasswordResetView(success({ state: "ready" }))).toBe("ready");
    expect(readEmailVerificationView({ state: "verified", data: {} })).toBe(
      "unavailable",
    );
  });

  it("accepts only closed second-factor methods", () => {
    expect(
      readSecondFactorChallengeView(
        success({ state: "required", methods: ["totp", "recovery_code"] }),
      ),
    ).toEqual({ state: "required", methods: ["totp", "recovery_code"] });

    expect(
      readSecondFactorChallengeView(
        success({ state: "required", methods: ["totp", "vendor_push"] }),
      ),
    ).toEqual({ state: "unavailable" });

    expect(
      readSecondFactorChallengeView(
        success({ state: "required", methods: ["totp", "totp"] }),
      ),
    ).toEqual({ state: "unavailable" });
  });

  it("maps setup readiness and fresh-proof states", () => {
    expect(readPasskeySetupView(success({ state: "ready" }))).toBe("ready");
    expect(readPasskeySetupView({ state: "fresh_auth_required" })).toBe(
      "step-up-required",
    );
    expect(
      readTotpEnrollmentView(
        success({ state: "ready", requiresPassword: false }),
      ),
    ).toEqual({ state: "ready", requiresPassword: false });
    expect(readTotpEnrollmentView(success({ state: "ready" }))).toEqual({
      state: "unavailable",
    });
  });
});
