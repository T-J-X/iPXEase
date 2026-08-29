import { afterEach, beforeEach, vi } from "vitest";

import { FIXED_INSTANT } from "../fixtures/deterministic";

beforeEach(() => {
  process.env.TZ = "UTC";
  vi.useFakeTimers({ now: FIXED_INSTANT, shouldAdvanceTime: false, toFake: ["Date"] });
});

afterEach(() => {
  vi.useRealTimers();
});
