import { afterAll, beforeAll, describe, expect, it } from "vitest";

import { fakeVendorOrigins } from "../fixtures/msw/handlers";
import { vendorFakeServer } from "../fixtures/msw/server";
import { setVendorScenario } from "../fixtures/msw/scenario";

beforeAll(() => {
  vendorFakeServer.listen({ onUnhandledRequest: "error" });
});

afterAll(() => {
  vendorFakeServer.close();
});

describe("deterministic vendor fakes", () => {
  it("returns a safe Better Auth session projection", async () => {
    const response = await fetch(`${fakeVendorOrigins.betterAuth}/api/auth/get-session`);
    const payload = await response.json();

    expect(response.status).toBe(200);
    expect(payload.user.email.endsWith(".test.invalid")).toBe(true);
    expect(JSON.stringify(payload)).not.toMatch(/password|token|secret/i);
  });

  it("matches Better Auth's null response for an absent or expired session", async () => {
    setVendorScenario({ authStatus: "expired" });

    const response = await fetch(`${fakeVendorOrigins.betterAuth}/api/auth/get-session`);

    expect(response.status).toBe(200);
    expect(await response.json()).toBeNull();
    expect(response.headers.get("cache-control")).toBe("no-store");
  });

  it("models a provider outage without exposing vendor detail", async () => {
    setVendorScenario({ keygenStatus: 503 });

    const response = await fetch(`${fakeVendorOrigins.keygen}/licenses/lic-synthetic-0001`);
    const payload = await response.json();

    expect(response.status).toBe(503);
    expect(payload.data.attributes.status).toBe("unavailable");
    expect(payload.data.attributes.maskedKey).toContain("••••");
  });

  it("captures email without sending to a real address", async () => {
    const response = await fetch(`${fakeVendorOrigins.resend}/emails`, {
      method: "POST",
      body: JSON.stringify({ to: "customer@test.invalid", template: "verification" }),
    });

    expect(response.status).toBe(202);
    expect(await response.json()).toEqual({ id: "email-synthetic-0001" });
  });
});
