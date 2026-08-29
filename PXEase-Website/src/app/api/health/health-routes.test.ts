import { describe, expect, it, vi } from "vitest";

const database = vi.hoisted(() => ({
  getRuntimeDatabaseClient: vi.fn<() => never>(() => {
    throw new Error("unavailable");
  }),
}));

vi.mock("@/server/composition/database", () => database);

import { GET as getLiveness, HEAD as headLiveness } from "./live/route";
import { GET as getReadiness } from "./ready/route";

describe("public health routes", () => {
  it("reports process liveness without versions or dependency details", async () => {
    const response = getLiveness();
    expect(response.status).toBe(200);
    const body = await response.json();
    expect(body).toMatchObject({ status: "alive" });
    expect(JSON.stringify(body)).not.toMatch(/version|database|vendor|host|region/i);
    expect(response.headers.get("cache-control")).toContain("no-store");

    const head = headLiveness();
    expect(head.status).toBe(200);
    await expect(head.text()).resolves.toBe("");
  });

  it("does not claim readiness when the required database probe fails", async () => {
    const log = vi.spyOn(console, "log").mockImplementation(() => undefined);
    try {
      const response = await getReadiness();
      expect(response.status).toBe(503);
      const body = await response.json();
      expect(body).toMatchObject({ status: "not_ready" });
      expect(JSON.stringify(body)).not.toMatch(/database|vendor|storage|email|error/i);
    } finally {
      log.mockRestore();
    }
  });
});
