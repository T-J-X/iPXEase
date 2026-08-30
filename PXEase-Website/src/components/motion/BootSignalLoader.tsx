"use client";

import dynamic from "next/dynamic";
import { useEffect, useState } from "react";

import {
  BOOT_SIGNAL_MEDIA_QUERIES,
  isBootSignalMotionEligible,
  type BootSignalMotionConditions,
} from "./motion-plan";

export interface BootSignalLoaderProps {
  rootId: string;
}

function StaticMotionFallback(_props: BootSignalLoaderProps) {
  return null;
}

const BootSignalMotionClient = dynamic(
  () =>
    import("./BootSignalMotionClient").catch(() => ({
      default: StaticMotionFallback,
    })),
  {
    loading: () => null,
    ssr: false,
  },
);

interface EligibilityQueries {
  wide: MediaQueryList;
  smallTouch: MediaQueryList;
  limitedViewport: MediaQueryList;
  reduceMotion: MediaQueryList;
  forcedColors: MediaQueryList;
}

type Cleanup = () => void;

function readConditions(queries: EligibilityQueries): BootSignalMotionConditions {
  return {
    wide: queries.wide.matches,
    smallTouch: queries.smallTouch.matches,
    limitedViewport: queries.limitedViewport.matches,
    reduceMotion: queries.reduceMotion.matches,
    forcedColors: queries.forcedColors.matches,
  };
}

function supportsLargestContentfulPaint(): boolean {
  return (
    typeof window.PerformanceObserver === "function" &&
    Array.isArray(window.PerformanceObserver.supportedEntryTypes) &&
    window.PerformanceObserver.supportedEntryTypes.includes("largest-contentful-paint")
  );
}

function watchBootSignalEligibility(rootId: string, onEligible: () => void): Cleanup {
  const root = document.getElementById(rootId);

  if (
    !root ||
    typeof window.IntersectionObserver !== "function" ||
    typeof window.matchMedia !== "function" ||
    !supportsLargestContentfulPaint()
  ) {
    return () => undefined;
  }

  let queries: EligibilityQueries;

  try {
    queries = {
      wide: window.matchMedia(BOOT_SIGNAL_MEDIA_QUERIES.wide),
      smallTouch: window.matchMedia(BOOT_SIGNAL_MEDIA_QUERIES.smallTouch),
      limitedViewport: window.matchMedia(BOOT_SIGNAL_MEDIA_QUERIES.limitedViewport),
      reduceMotion: window.matchMedia(BOOT_SIGNAL_MEDIA_QUERIES.reduceMotion),
      forcedColors: window.matchMedia(BOOT_SIGNAL_MEDIA_QUERIES.forcedColors),
    };
  } catch {
    return () => undefined;
  }

  const queryLists = Object.values(queries);

  if (
    queryLists.some(
      (query) =>
        typeof query.addEventListener !== "function" ||
        typeof query.removeEventListener !== "function",
    )
  ) {
    return () => undefined;
  }

  let active = true;
  let isNearViewport = false;
  let hasLcpRecord = false;
  let intersectionObserver: IntersectionObserver | undefined;
  let lcpObserver: PerformanceObserver | undefined;

  const stopWatching = () => {
    if (!active) {
      return;
    }

    active = false;
    intersectionObserver?.disconnect();
    lcpObserver?.disconnect();
    queryLists.forEach((query) => query.removeEventListener("change", evaluate));
    document.removeEventListener("visibilitychange", evaluate);
  };

  const evaluate = () => {
    if (
      !active ||
      !isNearViewport ||
      !hasLcpRecord ||
      document.visibilityState !== "visible" ||
      !isBootSignalMotionEligible(readConditions(queries))
    ) {
      return;
    }

    stopWatching();
    onEligible();
  };

  try {
    queryLists.forEach((query) => query.addEventListener("change", evaluate));
    document.addEventListener("visibilitychange", evaluate);

    lcpObserver = new window.PerformanceObserver((entries) => {
      if (entries.getEntries().some((entry) => entry.entryType === "largest-contentful-paint")) {
        hasLcpRecord = true;
        lcpObserver?.disconnect();
        lcpObserver = undefined;
        evaluate();
      }
    });
    lcpObserver.observe({
      buffered: true,
      type: "largest-contentful-paint",
    });

    intersectionObserver = new window.IntersectionObserver(
      (entries) => {
        const rootEntry = entries.find((entry) => entry.target === root);

        if (!rootEntry) {
          return;
        }

        isNearViewport = rootEntry.isIntersecting;
        evaluate();
      },
      {
        rootMargin: "50% 0px",
        threshold: 0.01,
      },
    );
    intersectionObserver.observe(root);
  } catch {
    stopWatching();
    return () => undefined;
  }

  return stopWatching;
}

/**
 * Requests the GSAP client only after both independent gates have resolved:
 * the complete static narrative is near the viewport and the browser has
 * recorded LCP. Unsupported and accessibility-constrained paths never import
 * the enhancement chunk.
 */
export function BootSignalLoader({ rootId }: BootSignalLoaderProps) {
  const [enhancementRootId, setEnhancementRootId] = useState<string | null>(null);

  useEffect(
    () =>
      watchBootSignalEligibility(rootId, () => {
        setEnhancementRootId(rootId);
      }),
    [rootId],
  );

  return enhancementRootId === rootId ? <BootSignalMotionClient rootId={rootId} /> : null;
}
