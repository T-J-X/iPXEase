import { describe, expect, it } from "vitest";

import {
  readAuthNavigationPath,
  readAuthSuccessData,
} from "../auth-result-data";

describe("readAuthSuccessData", () => {
  it("returns only record data from the closed success envelope", () => {
    expect(
      readAuthSuccessData({
        state: "success",
        requestId: "test-request-0001",
        data: { state: "ready" },
      }),
    ).toEqual({ state: "ready" });

    expect(readAuthSuccessData({ state: "error", data: {} })).toBeUndefined();
    expect(
      readAuthSuccessData({ state: "success", data: "unsafe" }),
    ).toBeUndefined();
  });
});

describe("readAuthNavigationPath", () => {
  it("preserves W07's already-normalised action navigation", () => {
    expect(
      readAuthNavigationPath({
        state: "success",
        data: {
          navigation: {
            kind: "internal",
            path: "/account/security?step=passkey",
          },
        },
      }),
    ).toBe("/account/security?step=passkey");
  });

  it("accepts the closed passkey client outcome shape", () => {
    expect(
      readAuthNavigationPath({
        state: "success",
        navigation: { kind: "internal", path: "/account" },
      }),
    ).toBe("/account");
  });

  it.each([
    "https://attacker.example/account",
    "//attacker.example/account",
    "/account\\redirect",
    "/account#secret",
    "/account\nnext",
  ])("rejects a malformed internal navigation path", (path) => {
    expect(
      readAuthNavigationPath({
        state: "success",
        navigation: { kind: "internal", path },
      }),
    ).toBeUndefined();
  });
});
