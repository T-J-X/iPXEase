import { beforeEach, describe, expect, it, vi } from "vitest";

import type { GetPublicPricing } from "@/features/billing/public/get-public-pricing";

interface HeaderReader {
  get(name: string): string | null;
}

const pricingMocks = vi.hoisted(() => ({
  getPublicPricing: vi.fn<GetPublicPricing>(),
  headers: vi.fn<() => Promise<HeaderReader>>(),
}));

vi.mock("next/headers", () => ({ headers: pricingMocks.headers }));
vi.mock("@/features/billing/public/get-public-pricing", () => ({
  getPublicPricing: pricingMocks.getPublicPricing,
}));

import { pricingContentFixture } from "../__fixtures__/commercial-content";
import { loadPublicPricingProjection } from "../load-public-pricing";

describe("loadPublicPricingProjection", () => {
  beforeEach(() => {
    pricingMocks.headers.mockReset();
    pricingMocks.getPublicPricing.mockReset();
  });

  it("passes one canonical request locale to W16 and preserves its safe fallback", async () => {
    pricingMocks.headers.mockResolvedValue({
      get: vi.fn<(name: string) => string | null>(() => "de-de;q=0.9, en-GB;q=0.8"),
    });
    pricingMocks.getPublicPricing.mockResolvedValue({
      state: "fallback",
      source: "catalogue",
      locale: "de-DE",
      offers: [],
      retryAfterSeconds: 30,
    });

    await expect(loadPublicPricingProjection(pricingContentFixture)).resolves.toEqual({
      checkoutMode: "disabled",
      state: "fallback",
    });
    expect(pricingMocks.getPublicPricing).toHaveBeenCalledWith({
      locale: "de-DE",
    });
  });

  it("fails closed when request headers or the pricing boundary throws", async () => {
    pricingMocks.headers.mockRejectedValue(new Error("private request failure"));

    await expect(loadPublicPricingProjection(pricingContentFixture)).resolves.toEqual({
      checkoutMode: "disabled",
      state: "error",
    });
    expect(pricingMocks.getPublicPricing).not.toHaveBeenCalled();

    pricingMocks.headers.mockResolvedValue({
      get: vi.fn<(name: string) => string | null>(() => null),
    });
    pricingMocks.getPublicPricing.mockRejectedValue(new Error("private vendor failure"));
    await expect(loadPublicPricingProjection(pricingContentFixture)).resolves.toEqual({
      checkoutMode: "disabled",
      state: "error",
    });
    expect(pricingMocks.getPublicPricing).toHaveBeenCalledWith({
      locale: "en-GB",
    });
  });
});
