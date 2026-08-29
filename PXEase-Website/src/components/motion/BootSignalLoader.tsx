"use client";

import dynamic from "next/dynamic";
import { useEffect, useState } from "react";

import { BOOT_SIGNAL_MEDIA_QUERIES } from "./motion-plan";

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

/**
 * Keeps GSAP out of the route's initial chunk and does not request the motion
 * chunk until the static narrative approaches an eligible desktop viewport.
 */
export function BootSignalLoader({ rootId }: BootSignalLoaderProps) {
  const [shouldEnhance, setShouldEnhance] = useState(false);

  useEffect(() => {
    const root = document.getElementById(rootId);

    if (!root) {
      return undefined;
    }

    if (
      !("IntersectionObserver" in window) ||
      typeof window.matchMedia !== "function"
    ) {
      return undefined;
    }

    const wideQuery = window.matchMedia(BOOT_SIGNAL_MEDIA_QUERIES.wide);
    const touchQuery = window.matchMedia(BOOT_SIGNAL_MEDIA_QUERIES.smallTouch);
    const reducedMotionQuery = window.matchMedia(
      BOOT_SIGNAL_MEDIA_QUERIES.reduceMotion,
    );
    const eligibilityQueries = [wideQuery, touchQuery, reducedMotionQuery];
    let isNearViewport = false;
    let didRequestEnhancement = false;

    const requestEnhancementIfEligible = () => {
      if (
        didRequestEnhancement ||
        !isNearViewport ||
        !wideQuery.matches ||
        touchQuery.matches ||
        reducedMotionQuery.matches
      ) {
        return;
      }

      didRequestEnhancement = true;
      eligibilityQueries.forEach((query) =>
        query.removeEventListener("change", requestEnhancementIfEligible),
      );
      setShouldEnhance(true);
    };

    eligibilityQueries.forEach((query) =>
      query.addEventListener("change", requestEnhancementIfEligible),
    );

    const observer = new IntersectionObserver(
      (entries) => {
        if (!entries.some((entry) => entry.isIntersecting)) {
          return;
        }

        isNearViewport = true;
        observer.disconnect();
        requestEnhancementIfEligible();
      },
      {
        rootMargin: "50% 0px",
        threshold: 0.01,
      },
    );

    observer.observe(root);

    return () => {
      observer.disconnect();
      eligibilityQueries.forEach((query) =>
        query.removeEventListener("change", requestEnhancementIfEligible),
      );
    };
  }, [rootId]);

  return shouldEnhance ? <BootSignalMotionClient rootId={rootId} /> : null;
}
