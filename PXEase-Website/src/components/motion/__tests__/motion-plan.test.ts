import { describe, expect, it } from "vitest";

import {
  BOOT_SIGNAL_MEDIA_QUERIES,
  calculateBootSignalPinDistance,
  getBootSignalTriggerId,
  resolveBootSignalMotionMode,
} from "../motion-plan";

describe("Boot Signal motion plan", () => {
  it("gives reduced motion and touch paths precedence over viewport width", () => {
    expect(
      resolveBootSignalMotionMode({
        wide: true,
        reduceMotion: true,
      }),
    ).toBe("reduced");
    expect(
      resolveBootSignalMotionMode({
        wide: true,
        smallTouch: true,
      }),
    ).toBe("small-touch");
    expect(resolveBootSignalMotionMode({ limitedViewport: true })).toBe(
      "static",
    );
    expect(resolveBootSignalMotionMode({ tablet: true })).toBe("tablet");
    expect(resolveBootSignalMotionMode({})).toBe("static");
  });

  it("pins only the fine-pointer wide path", () => {
    expect(BOOT_SIGNAL_MEDIA_QUERIES.wide).toContain("min-width: 64rem");
    expect(BOOT_SIGNAL_MEDIA_QUERIES.wide).toContain("min-height: 52rem");
    expect(BOOT_SIGNAL_MEDIA_QUERIES.wide).toContain("pointer: fine");
    expect(BOOT_SIGNAL_MEDIA_QUERIES.tablet).toContain("max-width: 63.999rem");
    expect(BOOT_SIGNAL_MEDIA_QUERIES.smallTouch).toContain("pointer: coarse");
    expect(BOOT_SIGNAL_MEDIA_QUERIES.smallTouch).toContain(
      "any-pointer: coarse",
    );
    expect(BOOT_SIGNAL_MEDIA_QUERIES.limitedViewport).toContain(
      "max-height: 51.999rem",
    );
    expect(BOOT_SIGNAL_MEDIA_QUERIES.reduceMotion).toContain(
      "prefers-reduced-motion: reduce",
    );
  });

  it("derives a finite pin distance from stable measured geometry", () => {
    expect(
      calculateBootSignalPinDistance({
        viewportHeight: 900,
        frameHeight: 820,
        stageCount: 4,
      }),
    ).toBe(2232);
    expect(
      calculateBootSignalPinDistance({
        viewportHeight: 0,
        frameHeight: 0,
        stageCount: 0,
      }),
    ).toBeGreaterThan(0);
    expect(
      calculateBootSignalPinDistance({
        viewportHeight: Number.NaN,
        frameHeight: Number.POSITIVE_INFINITY,
        stageCount: Number.NEGATIVE_INFINITY,
      }),
    ).toBe(2);
    expect(getBootSignalTriggerId("home-boot-signal")).toBe(
      "boot-signal:home-boot-signal",
    );
  });
});
