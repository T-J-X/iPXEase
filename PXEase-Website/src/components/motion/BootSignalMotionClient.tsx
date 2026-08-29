"use client";

import { useRef } from "react";

import {
  collectBootSignalTriggers,
  reportBootSignalTriggerLeaks,
} from "./diagnostics";
import { gsap, ScrollTrigger, useGSAP } from "./gsap.client";
import {
  BOOT_SIGNAL_MEDIA_QUERIES,
  calculateBootSignalPinDistance,
  getBootSignalTriggerId,
  resolveBootSignalMotionMode,
} from "./motion-plan";
import { watchBootSignalLayoutSettlement } from "./refresh-on-settle";

export interface BootSignalMotionClientProps {
  rootId: string;
}

interface MotionElements {
  scene: HTMLElement;
  aperture: HTMLElement;
  track: HTMLElement;
  media: HTMLElement;
  stageCopies: HTMLElement[];
  stageSignals: HTMLElement[];
}

function getMotionElements(root: HTMLElement): MotionElements | null {
  const scene = root.querySelector<HTMLElement>("[data-boot-signal-scene]");
  const aperture = root.querySelector<HTMLElement>("[data-boot-aperture]");
  const track = root.querySelector<HTMLElement>("[data-boot-track]");
  const media = root.querySelector<HTMLElement>("[data-boot-media]");
  const stageCopies = Array.from(
    root.querySelectorAll<HTMLElement>("[data-boot-stage-copy]"),
  );
  const stageSignals = Array.from(
    root.querySelectorAll<HTMLElement>("[data-boot-stage-signal]"),
  );

  if (
    !scene ||
    !aperture ||
    !track ||
    !media ||
    stageCopies.length === 0 ||
    stageSignals.length !== stageCopies.length
  ) {
    return null;
  }

  return {
    scene,
    aperture,
    track,
    media,
    stageCopies,
    stageSignals,
  };
}

function readPinOffset(root: HTMLElement): number {
  const value = Number.parseFloat(
    window.getComputedStyle(root).getPropertyValue("--boot-signal-pin-offset"),
  );

  return Number.isFinite(value) ? Math.max(0, value) : 0;
}

function renderFinalState(elements: MotionElements): void {
  gsap.set([elements.aperture, elements.media, ...elements.stageCopies], {
    clearProps: "transform,willChange",
  });
  gsap.set([elements.track, ...elements.stageSignals], {
    clearProps: "transform,opacity,willChange",
  });
}

function canPinWideNarrative(
  root: HTMLElement,
  elements: MotionElements,
): boolean {
  const sceneHeight = elements.scene.getBoundingClientRect().height;
  const pinOffset = readPinOffset(root);

  return sceneHeight <= window.innerHeight - pinOffset - 16;
}

function buildWideNarrative(
  root: HTMLElement,
  elements: MotionElements,
  triggerId: string,
): ReturnType<typeof gsap.timeline> | null {
  // Read all eligibility geometry before writing animation styles. A scene
  // taller than its visible area keeps the complete static composition.
  if (!canPinWideNarrative(root, elements)) {
    renderFinalState(elements);
    return null;
  }

  const transformTargets = [
    elements.aperture,
    elements.media,
    ...elements.stageCopies,
  ];
  const signalTargets = [elements.track, ...elements.stageSignals];

  gsap.set(transformTargets, { willChange: "transform" });
  gsap.set(signalTargets, { willChange: "transform,opacity" });

  const stageSpan = 0.9;
  const timelineDuration = 0.7 + elements.stageCopies.length * stageSpan;
  const timeline = gsap.timeline({
    defaults: { ease: "none" },
    scrollTrigger: {
      id: triggerId,
      trigger: elements.scene,
      start: () => `top ${readPinOffset(root)}px`,
      end: () =>
        `+=${calculateBootSignalPinDistance({
          viewportHeight: window.innerHeight,
          frameHeight: elements.scene.getBoundingClientRect().height,
          stageCount: elements.stageCopies.length,
        })}`,
      pin: elements.scene,
      pinSpacing: true,
      scrub: 0.35,
      anticipatePin: 1,
      invalidateOnRefresh: true,
      refreshPriority: 0,
    },
  });

  timeline.fromTo(
    elements.aperture,
    { x: -12, scale: 0.96 },
    { x: 0, scale: 1, duration: 0.7 },
    0,
  );
  timeline.fromTo(
    elements.track,
    { scaleY: 0.06, opacity: 0.35, transformOrigin: "top center" },
    {
      scaleY: 1,
      opacity: 1,
      duration: timelineDuration,
      transformOrigin: "top center",
    },
    0,
  );

  elements.stageCopies.forEach((copy, index) => {
    const position = 0.25 + index * stageSpan;
    const signal = elements.stageSignals[index];

    timeline.fromTo(copy, { y: 10 }, { y: 0, duration: 0.6 }, position);
    timeline.fromTo(
      signal,
      { scale: 0.72, opacity: 0.38 },
      { scale: 1, opacity: 1, duration: 0.38 },
      position,
    );
  });

  timeline.fromTo(
    elements.media,
    { y: 18, scale: 0.985 },
    { y: 0, scale: 1, duration: 0.8 },
    Math.max(0.8, timelineDuration - 0.75),
  );

  return timeline;
}

export default function BootSignalMotionClient({
  rootId,
}: BootSignalMotionClientProps) {
  const scope = useRef<HTMLElement | null>(null);

  useGSAP(
    () => {
      const root = document.getElementById(rootId);

      if (!root) {
        return undefined;
      }

      scope.current = root;
      const elements = getMotionElements(root);

      if (!elements) {
        root.dataset.bootMotionMode = "static";
        return undefined;
      }

      const triggerId = getBootSignalTriggerId(rootId);
      const media = gsap.matchMedia();
      let reconcileLayout = () => undefined;

      media.add(
        BOOT_SIGNAL_MEDIA_QUERIES,
        (context) => {
          const mode = resolveBootSignalMotionMode(context.conditions ?? {});
          let activeTimeline: ReturnType<typeof gsap.timeline> | null = null;

          root.dataset.bootMotionMode = mode;

          if (mode === "wide") {
            activeTimeline = buildWideNarrative(root, elements, triggerId);

            if (!activeTimeline) {
              root.dataset.bootMotionMode = "static";
            }
          } else {
            renderFinalState(elements);
          }

          reconcileLayout = () => {
            if (!activeTimeline) {
              return;
            }

            if (!canPinWideNarrative(root, elements)) {
              activeTimeline.scrollTrigger?.kill(true);
              activeTimeline.kill();
              activeTimeline = null;
              renderFinalState(elements);
              root.dataset.bootMotionMode = "static";
              return;
            }

            ScrollTrigger.refresh(true);
          };

          return () => {
            reconcileLayout = () => undefined;
            activeTimeline = null;
            root.dataset.bootMotionMode = "static";
          };
        },
        root,
      );

      const stopWatchingLayout = watchBootSignalLayoutSettlement(root, () =>
        reconcileLayout(),
      );

      return () => {
        const ownedTriggers = collectBootSignalTriggers(
          ScrollTrigger.getAll(),
          triggerId,
        );

        stopWatchingLayout();
        media.revert();
        root.dataset.bootMotionMode = "static";
        reportBootSignalTriggerLeaks(triggerId, ownedTriggers, () =>
          ScrollTrigger.getAll(),
        );
      };
    },
    {
      scope,
      dependencies: [rootId],
      revertOnUpdate: true,
    },
  );

  return null;
}
