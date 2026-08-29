// @vitest-environment jsdom

import { beforeEach, describe, expect, it, vi } from "vitest";

const mocks = vi.hoisted(() => ({ track: vi.fn() }));

vi.mock("@vercel/analytics", () => ({ track: mocks.track }));

import { trackPublicEvent } from "./events";

describe("public custom analytics", () => {
  beforeEach(() => {
    mocks.track.mockReset();
  });

  it("emits an allowlisted event on a public route", () => {
    window.history.replaceState({}, "", "/pricing?email=person@example.com");
    expect(
      trackPublicEvent({
        name: "pricing_cta_selected",
        properties: { placement: "pricing" },
      }),
    ).toBe(true);
    expect(mocks.track).toHaveBeenCalledWith("pricing_cta_selected", {
      placement: "pricing",
      route: "/pricing",
    });
  });

  it("cannot be made to emit on a sensitive route", () => {
    window.history.replaceState({}, "", "/support/contact");
    expect(
      trackPublicEvent({
        name: "support_article_opened",
        properties: { topic: "licensing" },
      }),
    ).toBe(false);
    expect(mocks.track).not.toHaveBeenCalled();
  });
});
