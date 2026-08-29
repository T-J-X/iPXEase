// @vitest-environment jsdom

import { beforeEach, describe, expect, it, vi } from "vitest";

const mocks = vi.hoisted(() => ({
  track: vi.fn<(name: string, properties?: Record<string, unknown>) => void>(),
}));

vi.mock("@vercel/analytics", () => ({ track: mocks.track }));

import { trackPublicEvent } from "./events";

describe("public custom analytics", () => {
  beforeEach(() => {
    mocks.track.mockReset();
  });

  it("does not emit when activation is omitted", () => {
    window.history.replaceState({}, "", "/pricing");
    expect(
      trackPublicEvent({
        name: "pricing_cta_selected",
        properties: { placement: "pricing" },
      }),
    ).toBe(false);
    expect(mocks.track).not.toHaveBeenCalled();
  });

  it("does not emit when activation is false", () => {
    window.history.replaceState({}, "", "/pricing");
    expect(
      trackPublicEvent(
        {
          name: "pricing_cta_selected",
          properties: { placement: "pricing" },
        },
        { enabled: false },
      ),
    ).toBe(false);
    expect(mocks.track).not.toHaveBeenCalled();
  });

  it("emits an allowlisted event only when explicitly enabled", () => {
    window.history.replaceState({}, "", "/pricing?email=person@example.com");
    expect(
      trackPublicEvent(
        {
          name: "pricing_cta_selected",
          properties: { placement: "pricing" },
        },
        { enabled: true },
      ),
    ).toBe(true);
    expect(mocks.track).toHaveBeenCalledWith("pricing_cta_selected", {
      placement: "pricing",
      route: "/pricing",
    });
  });

  it("cannot be made to emit on a sensitive route", () => {
    window.history.replaceState({}, "", "/support/contact");
    expect(
      trackPublicEvent(
        {
          name: "support_article_opened",
          properties: { topic: "licensing" },
        },
        { enabled: true },
      ),
    ).toBe(false);
    expect(mocks.track).not.toHaveBeenCalled();
  });
});
