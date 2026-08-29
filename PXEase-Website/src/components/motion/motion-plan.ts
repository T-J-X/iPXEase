export const BOOT_SIGNAL_MEDIA_QUERIES = {
  wide: "(min-width: 64rem) and (min-height: 52rem) and (hover: hover) and (pointer: fine)",
  tablet:
    "(min-width: 48rem) and (max-width: 63.999rem) and (hover: hover) and (pointer: fine)",
  smallTouch:
    "(max-width: 47.999rem), (hover: none), (pointer: coarse), (any-pointer: coarse)",
  limitedViewport:
    "(min-width: 64rem) and (max-height: 51.999rem) and (hover: hover) and (pointer: fine)",
  reduceMotion: "(prefers-reduced-motion: reduce)",
} as const;

export interface BootSignalMotionConditions {
  wide: boolean;
  tablet: boolean;
  smallTouch: boolean;
  limitedViewport: boolean;
  reduceMotion: boolean;
}

export type BootSignalMotionMode =
  "wide" | "tablet" | "small-touch" | "reduced" | "static";

export function resolveBootSignalMotionMode(
  conditions: Partial<BootSignalMotionConditions>,
): BootSignalMotionMode {
  if (conditions.reduceMotion) {
    return "reduced";
  }

  if (conditions.smallTouch) {
    return "small-touch";
  }

  if (conditions.limitedViewport) {
    return "static";
  }

  if (conditions.wide) {
    return "wide";
  }

  if (conditions.tablet) {
    return "tablet";
  }

  return "static";
}

export interface PinDistanceInput {
  viewportHeight: number;
  frameHeight: number;
  stageCount: number;
}

function finiteAtLeast(value: number, minimum: number): number {
  return Number.isFinite(value) ? Math.max(minimum, value) : minimum;
}

/**
 * Gives each evidence station a bounded scroll interval without deriving the
 * distance from mutable animated geometry.
 */
export function calculateBootSignalPinDistance({
  viewportHeight,
  frameHeight,
  stageCount,
}: PinDistanceInput): number {
  const safeViewportHeight = finiteAtLeast(viewportHeight, 1);
  const safeFrameHeight = finiteAtLeast(frameHeight, 1);
  const safeStageCount = Math.floor(finiteAtLeast(stageCount, 1));
  const stationDistance = safeViewportHeight * 0.62 * safeStageCount;
  const compositionDistance = safeFrameHeight * 1.75;

  return Math.round(
    Math.max(safeViewportHeight * 2.4, stationDistance, compositionDistance),
  );
}

export function getBootSignalTriggerId(rootId: string): string {
  return `boot-signal:${rootId}`;
}
