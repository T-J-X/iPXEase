import { describe, expect, it } from "vitest";

import {
  DeterministicClock,
  DeterministicIdGenerator,
  deterministicShuffle,
  FIXED_INSTANT,
} from "../fixtures/deterministic";

describe("deterministic test primitives", () => {
  it("advances a fixed clock without reading wall time", () => {
    const clock = new DeterministicClock();

    expect(clock.now()).toEqual(FIXED_INSTANT);
    expect(clock.advanceBy(1_500).toISOString()).toBe("2026-08-29T09:00:01.500Z");
  });

  it("generates stable, namespaced identifiers", () => {
    const ids = new DeterministicIdGenerator("w06");

    expect(ids.next("event")).toBe("w06-event-0001");
    expect(ids.next("event")).toBe("w06-event-0002");
  });

  it("repeats a seeded ordering", () => {
    const values = ["a", "b", "c", "d"];

    expect(deterministicShuffle(values, 42)).toEqual(deterministicShuffle(values, 42));
    expect(values).toEqual(["a", "b", "c", "d"]);
  });
});
