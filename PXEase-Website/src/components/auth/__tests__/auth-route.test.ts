import { describe, expect, it } from "vitest";

import { authPathWithReturnTo, authReturnPath } from "../auth-route";

describe("authReturnPath", () => {
  it("keeps an allowlisted local account path", () => {
    expect(authReturnPath({ returnTo: "/account/licence?view=masked" })).toBe(
      "/account/licence?view=masked",
    );
  });

  it("uses only the first query value", () => {
    expect(
      authReturnPath({ returnTo: ["/download", "/account/security"] }),
    ).toBe("/download");
  });

  it.each([
    "https://attacker.example/account",
    "//attacker.example/account",
    // cspell:disable-next-line
    "/%2f%2fattacker.example",
    "/accountant",
    "/pricing",
  ])("fails closed for %s", (candidate) => {
    expect(authReturnPath({ returnTo: candidate })).toBe("/account");
  });
});

describe("authPathWithReturnTo", () => {
  it("encodes the already-sanitised return path", () => {
    expect(
      authPathWithReturnTo("/login", "/account/security?step=passkey"),
      // cspell:disable-next-line
    ).toBe("/login?returnTo=%2Faccount%2Fsecurity%3Fstep%3Dpasskey");
  });
});
