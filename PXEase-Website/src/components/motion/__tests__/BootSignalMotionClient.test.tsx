// cspell:words unstub vars
import { render } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import BootSignalMotionClient from "../BootSignalMotionClient";
import {
  BOOT_SIGNAL_PATH_IDS,
  BOOT_SIGNAL_TIMING,
  type BootSignalMotionConditions,
} from "../motion-plan";

type TimelineVars = Record<string, unknown>;

interface TimelineCall {
  targets: HTMLElement[];
  fromVars: TimelineVars;
  toVars: TimelineVars;
  position: number;
}

interface TimelineConfig {
  onComplete?: () => void;
  paused?: boolean;
}

interface MockTimeline {
  calls: TimelineCall[];
  complete: () => void;
  duration: () => number;
  fromTo: (
    targets: HTMLElement | HTMLElement[],
    fromVars: TimelineVars,
    toVars: TimelineVars,
    position?: number,
  ) => MockTimeline;
  isActive: () => boolean;
  kill: () => void;
  play: (position?: number) => MockTimeline;
}

const gsapHarness = vi.hoisted(() => ({
  conditions: {
    wide: true,
    smallTouch: false,
    limitedViewport: false,
    reduceMotion: false,
    forcedColors: false,
  } as BootSignalMotionConditions | undefined,
  currentMediaCleanup: undefined as (() => void) | undefined,
  currentMediaCallback: undefined as
    | ((context: { conditions: BootSignalMotionConditions | undefined }) => (() => void) | void)
    | undefined,
  timelines: [] as MockTimeline[],
}));

function normalizeTargets(targets: HTMLElement | HTMLElement[]): HTMLElement[] {
  return Array.isArray(targets) ? targets : [targets];
}

function applyFromStyles(targets: readonly HTMLElement[], vars: TimelineVars) {
  targets.forEach((target) => {
    if (typeof vars.opacity === "number") {
      target.style.opacity = String(vars.opacity);
    }

    if (typeof vars.transformOrigin === "string") {
      target.style.transformOrigin = vars.transformOrigin;
    }

    if (typeof vars.willChange === "string") {
      target.style.willChange = vars.willChange;
    }

    if (
      typeof vars.x === "number" ||
      typeof vars.y === "number" ||
      typeof vars.scaleX === "number"
    ) {
      target.style.transform = "matrix(1, 0, 0, 1, -6, 2)";
    }
  });
}

function createTimeline(config: TimelineConfig): MockTimeline {
  let active = false;
  let duration = 0;
  const timeline: MockTimeline = {
    calls: [],
    complete: () => {
      active = false;
      config.onComplete?.();
    },
    duration: () => duration,
    fromTo: (targets, fromVars, toVars, position = 0) => {
      const normalizedTargets = normalizeTargets(targets);
      const tweenDuration = typeof toVars.duration === "number" ? toVars.duration : 0;
      const stagger = typeof toVars.stagger === "number" ? toVars.stagger : 0;

      applyFromStyles(normalizedTargets, fromVars);
      timeline.calls.push({
        targets: normalizedTargets,
        fromVars,
        toVars,
        position,
      });
      duration = Math.max(
        duration,
        position + tweenDuration + stagger * Math.max(0, normalizedTargets.length - 1),
      );
      return timeline;
    },
    isActive: () => active,
    kill: vi.fn<() => void>(() => {
      active = false;
    }),
    play: () => {
      active = true;
      return timeline;
    },
  };

  gsapHarness.timelines.push(timeline);
  return timeline;
}

vi.mock("../gsap.client", async () => {
  const React = await vi.importActual<typeof import("react")>("react");

  const gsap = {
    getTweensOf: () => gsapHarness.timelines.filter((timeline) => timeline.isActive()),
    matchMedia: () => ({
      add: (
        _queries: unknown,
        callback: (context: {
          conditions: BootSignalMotionConditions | undefined;
        }) => (() => void) | void,
        _scope: Element,
      ) => {
        gsapHarness.currentMediaCallback = callback;
        const cleanup = callback({ conditions: gsapHarness.conditions });
        gsapHarness.currentMediaCleanup = typeof cleanup === "function" ? cleanup : undefined;
      },
      revert: () => {
        gsapHarness.currentMediaCleanup?.();
        gsapHarness.currentMediaCleanup = undefined;
      },
    }),
    timeline: createTimeline,
  };

  const useGSAP = (callback: () => void | (() => void), config?: { dependencies?: unknown[] }) => {
    React.useEffect(callback, [callback, ...(config?.dependencies ?? [])]);
    return {};
  };

  return { gsap, useGSAP };
});

function changeMediaConditions(conditions: BootSignalMotionConditions) {
  const callback = gsapHarness.currentMediaCallback;

  if (!callback) {
    throw new Error("Expected an active match-media callback.");
  }

  gsapHarness.currentMediaCleanup?.();
  gsapHarness.conditions = conditions;
  const cleanup = callback({ conditions });
  gsapHarness.currentMediaCleanup = typeof cleanup === "function" ? cleanup : undefined;
}

function mountStaticNarrative(rootId: string): HTMLElement {
  const root = document.createElement("section");
  root.id = rootId;
  root.dataset.bootMotionMode = "static";
  root.innerHTML = `
    <div data-boot-signal-scene>
      <div data-boot-hardware-context>
        <p data-static-content>Static hardware explanation</p>
      </div>
      <div data-boot-acquisition-band aria-hidden="true">
        ${BOOT_SIGNAL_PATH_IDS.map(
          (pathId) => `<span data-boot-acquisition-segment="${pathId}"></span>`,
        ).join("")}
      </div>
      <ol>
        <li data-boot-stage-copy>Static Discover copy</li>
        <li data-boot-stage-copy>Static Prepare copy</li>
        <li data-boot-stage-copy>Static Publish copy</li>
        <li data-boot-stage-copy>Static Observe copy</li>
      </ol>
      <article data-boot-terminal>Static Stop and reconcile copy</article>
    </div>
  `;
  document.body.append(root);
  return root;
}

function expectNoTransientRuntime(root: HTMLElement) {
  expect(root.dataset.bootMotionClient).toBeUndefined();
  expect(
    root.querySelectorAll(
      '[data-boot-hardware-context][style*="transform"], [data-boot-acquisition-segment][style]',
    ),
  ).toHaveLength(0);
  expect(gsapHarness.timelines.filter((timeline) => timeline.isActive())).toHaveLength(0);
}

describe("BootSignalMotionClient lifecycle", () => {
  beforeEach(() => {
    gsapHarness.conditions = {
      wide: true,
      smallTouch: false,
      limitedViewport: false,
      reduceMotion: false,
      forcedColors: false,
    };
    gsapHarness.currentMediaCallback = undefined;
    gsapHarness.currentMediaCleanup = undefined;
    gsapHarness.timelines = [];
  });

  afterEach(() => {
    vi.restoreAllMocks();
    vi.unstubAllGlobals();
    document.body.replaceChildren();
  });

  it("runs one finite transform/opacity publication trace and settles static", () => {
    const root = mountStaticNarrative("boot-signal-finite");
    const view = render(<BootSignalMotionClient rootId="boot-signal-finite" />);
    const timeline = gsapHarness.timelines[0];

    if (!timeline) {
      throw new Error("Expected one finite timeline.");
    }

    expect(root.dataset.bootMotionMode).toBe("playing");
    expect(root.dataset.bootMotionClient).toBe("active");
    expect(gsapHarness.timelines).toHaveLength(1);
    expect(timeline.calls).toHaveLength(2);
    expect(timeline.duration()).toBeCloseTo(BOOT_SIGNAL_TIMING.traceDurationSeconds, 8);

    const [hardwareCall, pathCall] = timeline.calls;
    expect(hardwareCall?.targets).toHaveLength(1);
    expect(hardwareCall?.fromVars).toMatchObject({
      x: -6,
      y: 2,
      willChange: "transform",
    });
    expect(hardwareCall?.toVars).toMatchObject({
      duration: 0.62,
      ease: "power3.out",
      x: 0,
      y: 0,
    });
    expect(pathCall?.targets).toHaveLength(5);
    expect(pathCall?.fromVars).toMatchObject({
      opacity: 0.46,
      scaleX: 0.16,
      willChange: "transform,opacity",
    });
    expect(pathCall?.toVars).toMatchObject({
      duration: 0.42,
      opacity: 1,
      scaleX: 1,
      stagger: 0.2095,
    });
    expect(
      timeline.calls
        .flatMap((call) => call.targets)
        .some((target) => target.hasAttribute("data-boot-stage-copy")),
    ).toBe(false);
    expect(root.querySelector("[data-static-content]")).toBeVisible();
    expect(root.querySelector("[data-boot-terminal]")).toBeVisible();

    timeline.complete();

    expect(root.dataset.bootMotionMode).toBe("settled");
    expectNoTransientRuntime(root);
    view.unmount();
    expect(root.dataset.bootMotionMode).toBe("static");
  });

  it("kills and restores every interrupted timeline across repeated mounts", () => {
    for (let index = 0; index < 3; index += 1) {
      const rootId = `boot-signal-cycle-${index}`;
      const root = mountStaticNarrative(rootId);
      const view = render(<BootSignalMotionClient rootId={rootId} />);
      const timeline = gsapHarness.timelines[index];

      if (!timeline) {
        throw new Error("Expected one timeline per mount.");
      }

      expect(timeline.isActive()).toBe(true);
      view.unmount();

      expect(timeline.kill).toHaveBeenCalledTimes(1);
      expect(root.dataset.bootMotionMode).toBe("static");
      expectNoTransientRuntime(root);
      root.remove();
    }
  });

  it("interrupts immediately when reduced motion becomes active", () => {
    const root = mountStaticNarrative("boot-signal-retarget");
    const view = render(<BootSignalMotionClient rootId="boot-signal-retarget" />);
    const timeline = gsapHarness.timelines[0];

    if (!timeline) {
      throw new Error("Expected the active timeline.");
    }

    changeMediaConditions({
      wide: true,
      smallTouch: false,
      limitedViewport: false,
      reduceMotion: true,
      forcedColors: false,
    });

    expect(timeline.kill).toHaveBeenCalledTimes(1);
    expect(root.dataset.bootMotionMode).toBe("reduced");
    expectNoTransientRuntime(root);

    changeMediaConditions({
      wide: true,
      smallTouch: false,
      limitedViewport: false,
      reduceMotion: false,
      forcedColors: false,
    });
    expect(gsapHarness.timelines).toHaveLength(1);
    expect(root.dataset.bootMotionMode).toBe("settled");
    expectNoTransientRuntime(root);

    view.unmount();
    expect(root.dataset.bootMotionMode).toBe("static");
  });

  it.each([
    {
      conditions: {
        wide: true,
        smallTouch: false,
        limitedViewport: false,
        reduceMotion: true,
        forcedColors: false,
      },
      expectedMode: "reduced",
      label: "reduced motion",
    },
    {
      conditions: {
        wide: true,
        smallTouch: false,
        limitedViewport: false,
        reduceMotion: false,
        forcedColors: true,
      },
      expectedMode: "forced-colors",
      label: "forced colours",
    },
    {
      conditions: {
        wide: true,
        smallTouch: true,
        limitedViewport: false,
        reduceMotion: false,
        forcedColors: false,
      },
      expectedMode: "small-touch",
      label: "touch",
    },
    {
      conditions: {
        wide: false,
        smallTouch: false,
        limitedViewport: true,
        reduceMotion: false,
        forcedColors: false,
      },
      expectedMode: "limited-viewport",
      label: "short viewport",
    },
  ])("keeps the $label path complete and static", ({ conditions, expectedMode }) => {
    gsapHarness.conditions = conditions;
    const root = mountStaticNarrative(`boot-signal-${expectedMode}`);
    const view = render(<BootSignalMotionClient rootId={`boot-signal-${expectedMode}`} />);

    expect(root.dataset.bootMotionMode).toBe(expectedMode);
    expect(gsapHarness.timelines).toHaveLength(0);
    expect(root.querySelector("[data-static-content]")).toBeVisible();
    expect(root.querySelector("[data-boot-terminal]")).toBeVisible();
    expectNoTransientRuntime(root);

    view.unmount();
    expect(root.dataset.bootMotionMode).toBe("static");
  });

  it("keeps missing, incomplete and undefined-condition roots static", () => {
    const missingView = render(<BootSignalMotionClient rootId="boot-signal-absent" />);
    expect(gsapHarness.timelines).toHaveLength(0);
    missingView.unmount();

    const incomplete = document.createElement("section");
    incomplete.id = "boot-signal-incomplete";
    incomplete.dataset.bootMotionMode = "static";
    document.body.append(incomplete);
    const incompleteView = render(<BootSignalMotionClient rootId="boot-signal-incomplete" />);
    expect(gsapHarness.timelines).toHaveLength(0);
    expect(incomplete.dataset.bootMotionMode).toBe("static");
    incompleteView.unmount();

    gsapHarness.conditions = undefined;
    const root = mountStaticNarrative("boot-signal-no-conditions");
    const undefinedView = render(<BootSignalMotionClient rootId="boot-signal-no-conditions" />);
    expect(gsapHarness.timelines).toHaveLength(0);
    expect(root.dataset.bootMotionMode).toBe("static");
    undefinedView.unmount();
  });

  it("preserves unrelated pre-existing inline styles after settlement", () => {
    const root = mountStaticNarrative("boot-signal-inline-style");
    const hardware = root.querySelector<HTMLElement>("[data-boot-hardware-context]");

    if (!hardware) {
      throw new Error("Expected the hardware context.");
    }

    hardware.style.color = "rgb(1, 2, 3)";
    const originalStyle = hardware.getAttribute("style");
    const view = render(<BootSignalMotionClient rootId="boot-signal-inline-style" />);
    const timeline = gsapHarness.timelines[0];

    if (!timeline) {
      throw new Error("Expected the finite timeline.");
    }

    timeline.complete();
    expect(hardware.getAttribute("style")).toBe(originalStyle);
    view.unmount();
    expect(hardware.getAttribute("style")).toBe(originalStyle);
  });
});
