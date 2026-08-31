import { describe, expect, it } from "vitest";

import {
  BOOT_SIGNAL_MEDIA_QUERIES,
  BOOT_SIGNAL_PATH_IDS,
  BOOT_SIGNAL_TIMING,
  isBootSignalMotionEligible,
  resolveBootSignalMotionMode,
} from "../motion-plan";

describe("Boot Signal motion plan", () => {
  it("gives accessibility and input constraints precedence over viewport width", () => {
    expect(
      resolveBootSignalMotionMode({
        wide: true,
        reduceMotion: true,
      }),
    ).toBe("reduced");
    expect(
      resolveBootSignalMotionMode({
        wide: true,
        forcedColors: true,
      }),
    ).toBe("forced-colors");
    expect(
      resolveBootSignalMotionMode({
        wide: true,
        smallTouch: true,
      }),
    ).toBe("small-touch");
    expect(resolveBootSignalMotionMode({ limitedViewport: true })).toBe("limited-viewport");
    expect(resolveBootSignalMotionMode({ wide: true })).toBe("wide");
    expect(resolveBootSignalMotionMode({})).toBe("static");
  });

  it("enhances only the unconstrained wide fine-pointer path", () => {
    expect(isBootSignalMotionEligible({ wide: true })).toBe(true);
    expect(isBootSignalMotionEligible({ wide: true, reduceMotion: true })).toBe(false);
    expect(isBootSignalMotionEligible({ wide: true, forcedColors: true })).toBe(false);
    expect(isBootSignalMotionEligible({ wide: true, smallTouch: true })).toBe(false);
    expect(isBootSignalMotionEligible({})).toBe(false);

    expect(BOOT_SIGNAL_MEDIA_QUERIES.wide).toContain("min-height: 52rem");
    expect(BOOT_SIGNAL_MEDIA_QUERIES.wide).toContain("pointer: fine");
    expect(BOOT_SIGNAL_MEDIA_QUERIES.smallTouch).toContain("any-pointer: coarse");
    expect(BOOT_SIGNAL_MEDIA_QUERIES.limitedViewport).toContain("max-height: 51.999rem");
    expect(BOOT_SIGNAL_MEDIA_QUERIES.reduceMotion).toContain("prefers-reduced-motion: reduce");
    expect(BOOT_SIGNAL_MEDIA_QUERIES.forcedColors).toBe("(forced-colors: active)");
  });

  it("defines one five-part path inside the frozen timing ceiling", () => {
    expect(BOOT_SIGNAL_PATH_IDS).toEqual([
      "discover",
      "prepare",
      "publish",
      "observe",
      "stop-reconcile",
    ]);
    expect(
      BOOT_SIGNAL_TIMING.segmentDurationSeconds +
        BOOT_SIGNAL_TIMING.segmentStaggerSeconds * (BOOT_SIGNAL_PATH_IDS.length - 1),
    ).toBeCloseTo(BOOT_SIGNAL_TIMING.traceDurationSeconds, 8);
    expect(BOOT_SIGNAL_TIMING.traceDurationSeconds).toBe(1.258);
    expect(BOOT_SIGNAL_TIMING.hardwareSettleSeconds).toBeLessThanOrEqual(0.62);
    expect(BOOT_SIGNAL_TIMING.ease).toBe("power3.out");
  });
});
