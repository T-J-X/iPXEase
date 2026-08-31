import { describe, expect, it } from "vitest";

import { requestedPricingLocale } from "../requested-locale";

describe("requestedPricingLocale", () => {
  it("selects and canonicalises the first valid bounded language tag", () => {
    expect(requestedPricingLocale("de-de;q=0.9,en-GB;q=0.8")).toBe("de-DE");
    expect(requestedPricingLocale("***, fr-fr;q=0.8")).toBe("fr-FR");
  });

  it("honours quality weights and rejects a q=0 language range", () => {
    expect(requestedPricingLocale("fr-FR;q=0.2, en-gb;q=1")).toBe("en-GB");
    expect(requestedPricingLocale("de-DE;q=0, en-US;q=0.7")).toBe("en-US");
  });

  it("falls back to en-GB for missing or malformed request data", () => {
    expect(requestedPricingLocale(null)).toBe("en-GB");
    expect(requestedPricingLocale("<script>, *;q=0.8")).toBe("en-GB");
    expect(requestedPricingLocale("a".repeat(600))).toBe("en-GB");
  });

  it("ignores malformed quality values and preserves source order on a tie", () => {
    expect(requestedPricingLocale("en-US;q=invalid, fr-FR;q=0.8")).toBe("fr-FR");
    expect(requestedPricingLocale("de-DE;q=0.7, en-US;q=0.7")).toBe("de-DE");
  });
});
