"use client";

import { inspectBootSignalRuntime, reportBootSignalRuntimeLeaks } from "./diagnostics";
import { gsap, useGSAP } from "./gsap.client";
import {
  BOOT_SIGNAL_MEDIA_QUERIES,
  BOOT_SIGNAL_PATH_IDS,
  BOOT_SIGNAL_TIMING,
  resolveBootSignalMotionMode,
} from "./motion-plan";

export interface BootSignalMotionClientProps {
  rootId: string;
}

interface MotionElements {
  hardwareContext: HTMLElement;
  pathSegments: HTMLElement[];
}

interface InlineStyleSnapshot {
  element: HTMLElement;
  style: string | null;
}

function getMotionElements(root: HTMLElement): MotionElements | null {
  const hardwareContext = root.querySelector<HTMLElement>("[data-boot-hardware-context]");
  const pathSegments = BOOT_SIGNAL_PATH_IDS.map((pathId) =>
    root.querySelector<HTMLElement>(`[data-boot-acquisition-segment="${pathId}"]`),
  );

  if (!hardwareContext || pathSegments.some((segment) => segment === null)) {
    return null;
  }

  return {
    hardwareContext,
    pathSegments: pathSegments.filter((segment): segment is HTMLElement => segment !== null),
  };
}

function captureInlineStyles(elements: MotionElements): InlineStyleSnapshot[] {
  return [elements.hardwareContext, ...elements.pathSegments].map((element) => ({
    element,
    style: element.getAttribute("style"),
  }));
}

function restoreInlineStyles(snapshots: readonly InlineStyleSnapshot[]): void {
  snapshots.forEach(({ element, style }) => {
    if (style === null) {
      element.removeAttribute("style");
    } else {
      element.setAttribute("style", style);
    }
  });
}

function countActiveAnimations(targets: readonly HTMLElement[]): number {
  return gsap.getTweensOf(targets, true).filter((animation) => animation.isActive()).length;
}

function buildPublicationTrace(
  root: HTMLElement,
  elements: MotionElements,
  onSettled: () => void,
): ReturnType<typeof gsap.timeline> {
  const timeline = gsap.timeline({
    onComplete: onSettled,
    paused: true,
  });

  root.dataset.bootMotionClient = "active";
  root.dataset.bootMotionMode = "playing";

  timeline.fromTo(
    elements.hardwareContext,
    {
      x: BOOT_SIGNAL_TIMING.hardwareOffsetX,
      y: BOOT_SIGNAL_TIMING.hardwareOffsetY,
      willChange: "transform",
    },
    {
      duration: BOOT_SIGNAL_TIMING.hardwareSettleSeconds,
      ease: BOOT_SIGNAL_TIMING.ease,
      x: 0,
      y: 0,
    },
    0,
  );
  timeline.fromTo(
    elements.pathSegments,
    {
      opacity: BOOT_SIGNAL_TIMING.segmentInitialOpacity,
      scaleX: BOOT_SIGNAL_TIMING.segmentInitialScaleX,
      transformOrigin: "left center",
      willChange: "transform,opacity",
    },
    {
      duration: BOOT_SIGNAL_TIMING.segmentDurationSeconds,
      ease: BOOT_SIGNAL_TIMING.ease,
      opacity: 1,
      scaleX: 1,
      stagger: BOOT_SIGNAL_TIMING.segmentStaggerSeconds,
    },
    0,
  );

  timeline.play(0);
  return timeline;
}

export default function BootSignalMotionClient({ rootId }: BootSignalMotionClientProps) {
  useGSAP(
    () => {
      const root = document.getElementById(rootId);

      if (!root) {
        return undefined;
      }

      const elements = getMotionElements(root);

      if (!elements) {
        root.dataset.bootMotionMode = "static";
        delete root.dataset.bootMotionClient;
        return undefined;
      }

      const initialStyles = captureInlineStyles(elements);
      const media = gsap.matchMedia();
      let hasStarted = false;

      media.add(
        BOOT_SIGNAL_MEDIA_QUERIES,
        (context) => {
          const mode = resolveBootSignalMotionMode(context.conditions ?? {});
          let timeline: ReturnType<typeof gsap.timeline> | null = null;
          let settled = false;

          const restoreStaticPresentation = () => {
            restoreInlineStyles(initialStyles);
            delete root.dataset.bootMotionClient;
          };

          root.dataset.bootMotionMode = mode;
          restoreStaticPresentation();

          if (mode === "wide" && !hasStarted) {
            hasStarted = true;
            timeline = buildPublicationTrace(root, elements, () => {
              settled = true;
              timeline = null;
              restoreStaticPresentation();
              root.dataset.bootMotionMode = "settled";
            });
          } else if (mode === "wide") {
            root.dataset.bootMotionMode = "settled";
          }

          return () => {
            timeline?.kill();
            timeline = null;
            restoreStaticPresentation();

            if (!settled || root.dataset.bootMotionMode !== "settled") {
              root.dataset.bootMotionMode = "static";
            }
          };
        },
        root,
      );

      return () => {
        media.revert();
        restoreInlineStyles(initialStyles);
        delete root.dataset.bootMotionClient;
        root.dataset.bootMotionMode = "static";
        reportBootSignalRuntimeLeaks(rootId, inspectBootSignalRuntime(root, countActiveAnimations));
      };
    },
    {
      dependencies: [rootId],
      revertOnUpdate: true,
    },
  );

  return null;
}
