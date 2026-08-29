import { describe, expect, it } from "vitest";

import { readOAuthConsentView, readOAuthResultView } from "../oauth-view";

function success(data: Record<string, unknown>) {
  return { state: "success", requestId: "test-request-0001", data };
}

describe("readOAuthConsentView", () => {
  const readyRequest = {
    state: "ready",
    accountLabel: "t•••@example.invalid",
    applicationDescription: "Sign the native app in to this account.",
    applicationName: "IPXEase for Mac",
    grantDurationLabel: "until revoked",
    scopes: [
      {
        id: "openid",
        label: "Confirm your account",
        description: "Identify the account used by the native app.",
        required: true,
        selectedByDefault: true,
      },
    ],
  };

  it("accepts a bounded reviewed consent DTO", () => {
    expect(readOAuthConsentView(success(readyRequest))).toEqual(readyRequest);
  });

  it("maps action authentication states without producer copy", () => {
    expect(readOAuthConsentView({ state: "authentication_required" })).toEqual({
      state: "authentication-required",
    });
  });

  it("fails closed for malformed app metadata", () => {
    expect(
      readOAuthConsentView(
        success({ ...readyRequest, applicationName: "Unsafe\nname" }),
      ),
    ).toEqual({ state: "unavailable" });
  });
});

describe("readOAuthResultView", () => {
  it("maps only closed result states", () => {
    expect(readOAuthResultView(success({ state: "approved" }))).toBe(
      "approved",
    );
    expect(readOAuthResultView(success({ state: "vendor_success" }))).toBe(
      "unavailable",
    );
  });
});
