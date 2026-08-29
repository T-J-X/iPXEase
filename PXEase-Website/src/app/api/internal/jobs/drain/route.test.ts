import { describe, expect, it } from "vitest";

import { POST } from "./route";

describe("internal scheduler route", () => {
  it("fails closed when durable scheduler composition is unavailable", async () => {
    const response = await POST(
      new Request("https://ipxease.test/api/internal/jobs/drain", {
        method: "POST",
      }),
    );
    const body = await response.json();

    expect(response.status).toBe(503);
    expect(response.headers.get("cache-control")).toContain("no-store");
    expect(body).toMatchObject({ status: "unavailable" });
    expect(body.requestId).toMatch(
      /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/,
    );
    expect(JSON.stringify(body)).not.toMatch(/database|outbox|secret|vendor/i);
  });
});
