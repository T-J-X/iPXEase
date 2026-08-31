// @vitest-environment node

import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

import { getReleaseRuntime } from "../server/release-runtime";

describe("release runtime composition", () => {
  it("has no process-global or in-memory production fallback", async () => {
    await expect(getReleaseRuntime()).resolves.toBeNull();
  });
});
