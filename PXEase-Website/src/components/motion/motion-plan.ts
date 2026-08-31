export const BOOT_SIGNAL_MEDIA_QUERIES = {
  wide: "(min-width: 64rem) and (min-height: 52rem) and (hover: hover) and (pointer: fine)",
  smallTouch: "(max-width: 47.999rem), (hover: none), (pointer: coarse), (any-pointer: coarse)",
  limitedViewport:
    "(min-width: 64rem) and (max-height: 51.999rem) and (hover: hover) and (pointer: fine)",
  reduceMotion: "(prefers-reduced-motion: reduce)",
  forcedColors: "(forced-colors: active)",
} as const;

export const BOOT_SIGNAL_PATH_IDS = [
  "discover",
  "prepare",
  "publish",
  "observe",
  "stop-reconcile",
] as const;

/**
 * The five decorative path segments overlap to form one finite 1.258 second
 * acquisition. The hardware context settles concurrently and never exceeds
 * 620ms. Both use a strong ease-out with no bounce or repeated motion.
 */
export const BOOT_SIGNAL_TIMING = {
  ease: "power3.out",
  hardwareOffsetX: -6,
  hardwareOffsetY: 2,
  hardwareSettleSeconds: 0.62,
  segmentDurationSeconds: 0.42,
  segmentInitialOpacity: 0.46,
  segmentInitialScaleX: 0.16,
  segmentStaggerSeconds: 0.2095,
  traceDurationSeconds: 1.258,
} as const;

export interface BootSignalMotionConditions {
  wide: boolean;
  smallTouch: boolean;
  limitedViewport: boolean;
  reduceMotion: boolean;
  forcedColors: boolean;
}

export type BootSignalMotionMode =
  "wide" | "small-touch" | "limited-viewport" | "reduced" | "forced-colors" | "static";

export function resolveBootSignalMotionMode(
  conditions: Partial<BootSignalMotionConditions>,
): BootSignalMotionMode {
  if (conditions.reduceMotion) {
    return "reduced";
  }

  if (conditions.forcedColors) {
    return "forced-colors";
  }

  if (conditions.smallTouch) {
    return "small-touch";
  }

  if (conditions.limitedViewport) {
    return "limited-viewport";
  }

  if (conditions.wide) {
    return "wide";
  }

  return "static";
}

export function isBootSignalMotionEligible(
  conditions: Partial<BootSignalMotionConditions>,
): boolean {
  return resolveBootSignalMotionMode(conditions) === "wide";
}
