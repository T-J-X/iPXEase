// cspell:words unstub vars
import { render } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import BootSignalMotionClient from "../BootSignalMotionClient";

interface MockTrigger {
  vars: { id?: string };
  kill: (revert?: boolean) => void;
}

interface MockTimeline {
  fromTo: () => MockTimeline;
  kill: () => void;
  scrollTrigger?: MockTrigger;
}

interface MockMotionConditions {
  wide: boolean;
  tablet: boolean;
  smallTouch: boolean;
  limitedViewport: boolean;
  reduceMotion: boolean;
}

const gsapHarness = vi.hoisted(() => ({
  conditions: {
    wide: true,
    tablet: false,
    smallTouch: false,
    limitedViewport: false,
    reduceMotion: false,
  } as MockMotionConditions | undefined,
  refresh: vi.fn<(safe?: boolean) => void>(),
  set: vi.fn<(targets: unknown, vars: unknown) => void>(),
  timelineConfigs: [] as Array<{
    scrollTrigger?: {
      id?: string;
      pin?: Element;
      pinSpacing?: boolean;
      scrub?: number;
      start?: () => string;
      end?: () => string;
    };
  }>,
  triggers: [] as MockTrigger[],
}));

class TestResizeObserver implements ResizeObserver {
  static instances: TestResizeObserver[] = [];

  readonly observe = vi.fn<(target: Element, options?: ResizeObserverOptions) => void>();
  readonly unobserve = vi.fn<(target: Element) => void>();
  readonly disconnect = vi.fn<() => void>();

  constructor(private readonly callback: ResizeObserverCallback) {
    TestResizeObserver.instances.push(this);
  }

  resize() {
    this.callback([], this);
  }
}

vi.mock("../gsap.client", async () => {
  const React = await vi.importActual<typeof import("react")>("react");

  const gsap = {
    set: gsapHarness.set,
    timeline: (config: {
      scrollTrigger?: {
        id?: string;
        pin?: Element;
        pinSpacing?: boolean;
        scrub?: number;
        start?: () => string;
        end?: () => string;
      };
    }) => {
      gsapHarness.timelineConfigs.push(config);

      let trigger: MockTrigger | undefined;

      if (config.scrollTrigger?.id) {
        trigger = {
          vars: { id: config.scrollTrigger.id },
          kill: () => {
            gsapHarness.triggers = gsapHarness.triggers.filter(
              (candidate) => candidate !== trigger,
            );
          },
        };
        gsapHarness.triggers.push(trigger);
      }

      const timeline: MockTimeline = {
        fromTo: () => timeline,
        kill: vi.fn<() => void>(),
        ...(trigger ? { scrollTrigger: trigger } : {}),
      };

      return timeline;
    },
    matchMedia: () => {
      let cleanup: (() => void) | undefined;
      let ownedTriggers: MockTrigger[] = [];

      return {
        add: (
          _queries: unknown,
          callback: (context: { conditions: typeof gsapHarness.conditions }) => (() => void) | void,
          _scope: Element,
        ) => {
          const triggerCount = gsapHarness.triggers.length;
          const candidateCleanup = callback({
            conditions: gsapHarness.conditions,
          });
          cleanup = typeof candidateCleanup === "function" ? candidateCleanup : undefined;
          ownedTriggers = gsapHarness.triggers.slice(triggerCount);
        },
        revert: () => {
          cleanup?.();
          gsapHarness.triggers = gsapHarness.triggers.filter(
            (trigger) => !ownedTriggers.includes(trigger),
          );
        },
      };
    },
  };

  const ScrollTrigger = {
    getAll: () => gsapHarness.triggers,
    getById: (id: string) => gsapHarness.triggers.find((trigger) => trigger.vars.id === id),
    refresh: gsapHarness.refresh,
  };

  const useGSAP = (callback: () => void | (() => void), config?: { dependencies?: unknown[] }) => {
    React.useEffect(callback, [callback, ...(config?.dependencies ?? [])]);
    return {};
  };

  return { gsap, ScrollTrigger, useGSAP };
});

function mountStaticNarrative(rootId: string): HTMLElement {
  const root = document.createElement("section");
  root.id = rootId;
  root.dataset.bootMotionMode = "static";
  root.innerHTML = `
    <div data-boot-signal-frame>
      <div data-boot-signal-scene>
        <div data-boot-aperture></div>
        <span data-boot-track></span>
        <ol>
          <li><div data-boot-stage-copy></div><span data-boot-stage-signal></span></li>
          <li><div data-boot-stage-copy></div><span data-boot-stage-signal></span></li>
          <li><div data-boot-stage-copy></div><span data-boot-stage-signal></span></li>
          <li><div data-boot-stage-copy></div><span data-boot-stage-signal></span></li>
        </ol>
        <figure data-boot-media></figure>
      </div>
    </div>
  `;
  document.body.append(root);
  return root;
}

describe("BootSignalMotionClient lifecycle", () => {
  beforeEach(() => {
    TestResizeObserver.instances = [];
    gsapHarness.conditions = {
      wide: true,
      tablet: false,
      smallTouch: false,
      limitedViewport: false,
      reduceMotion: false,
    };
    gsapHarness.triggers = [];
    gsapHarness.timelineConfigs = [];
    gsapHarness.refresh.mockClear();
    gsapHarness.set.mockClear();
    vi.stubGlobal("ResizeObserver", TestResizeObserver);
  });

  afterEach(() => {
    vi.restoreAllMocks();
    vi.unstubAllGlobals();
    document.body.replaceChildren();
  });

  it("creates one native-scroll desktop pin and removes it on every unmount", () => {
    for (let index = 0; index < 3; index += 1) {
      const rootId = `boot-signal-cycle-${index}`;
      const root = mountStaticNarrative(rootId);
      const view = render(<BootSignalMotionClient rootId={rootId} />);

      expect(root.dataset.bootMotionMode).toBe("wide");
      expect(gsapHarness.triggers).toHaveLength(1);
      expect(gsapHarness.timelineConfigs[index]?.scrollTrigger).toMatchObject({
        id: `boot-signal:${rootId}`,
        pinSpacing: true,
        scrub: 0.35,
      });

      view.unmount();

      expect(root.dataset.bootMotionMode).toBe("static");
      expect(gsapHarness.triggers).toHaveLength(0);
      root.remove();
    }

    expect(gsapHarness.timelineConfigs).toHaveLength(3);
    expect(
      gsapHarness.timelineConfigs.every((config) => config.scrollTrigger?.pin instanceof Element),
    ).toBe(true);
  });

  it("uses the sticky-header offset and finite measured trigger callbacks", () => {
    const root = mountStaticNarrative("boot-signal-offset");
    root.style.setProperty("--boot-signal-pin-offset", "32px");
    const view = render(<BootSignalMotionClient rootId="boot-signal-offset" />);
    const trigger = gsapHarness.timelineConfigs[0]?.scrollTrigger;

    if (!trigger?.start || !trigger.end) {
      throw new Error("Expected the desktop trigger callbacks to exist.");
    }

    expect(trigger.start()).toBe("top 32px");
    expect(trigger.end()).toMatch(/^\+=\d+$/);

    view.unmount();
  });

  it("keeps missing or incomplete narrative roots static", () => {
    const missingView = render(<BootSignalMotionClient rootId="boot-signal-absent" />);

    expect(gsapHarness.triggers).toHaveLength(0);
    missingView.unmount();

    const incompleteRoot = document.createElement("section");
    incompleteRoot.id = "boot-signal-incomplete";
    incompleteRoot.dataset.bootMotionMode = "static";
    document.body.append(incompleteRoot);
    const incompleteView = render(<BootSignalMotionClient rootId="boot-signal-incomplete" />);

    expect(incompleteRoot.dataset.bootMotionMode).toBe("static");
    expect(gsapHarness.triggers).toHaveLength(0);
    incompleteView.unmount();
  });

  it("defaults missing match-media conditions to the static final state", () => {
    gsapHarness.conditions = undefined;
    const root = mountStaticNarrative("boot-signal-no-conditions");
    const view = render(<BootSignalMotionClient rootId="boot-signal-no-conditions" />);

    expect(root.dataset.bootMotionMode).toBe("static");
    expect(gsapHarness.triggers).toHaveLength(0);
    expect(gsapHarness.set).toHaveBeenCalledTimes(2);

    view.unmount();
  });

  it("renders the immediate final state without a trigger for reduced motion", () => {
    gsapHarness.conditions = {
      wide: true,
      tablet: false,
      smallTouch: false,
      limitedViewport: false,
      reduceMotion: true,
    };

    const root = mountStaticNarrative("boot-signal-reduced");
    const view = render(<BootSignalMotionClient rootId="boot-signal-reduced" />);

    expect(root.dataset.bootMotionMode).toBe("reduced");
    expect(gsapHarness.triggers).toHaveLength(0);
    expect(gsapHarness.set).toHaveBeenCalledTimes(2);

    view.unmount();
    expect(root.dataset.bootMotionMode).toBe("static");
  });

  it.each([
    {
      conditions: {
        wide: false,
        tablet: true,
        smallTouch: false,
        limitedViewport: false,
        reduceMotion: false,
      },
      expectedMode: "tablet",
      label: "tablet",
    },
    {
      conditions: {
        wide: false,
        tablet: false,
        smallTouch: true,
        limitedViewport: false,
        reduceMotion: false,
      },
      expectedMode: "small-touch",
      label: "coarse or no-hover",
    },
    {
      conditions: {
        wide: false,
        tablet: false,
        smallTouch: false,
        limitedViewport: true,
        reduceMotion: false,
      },
      expectedMode: "static",
      label: "limited-height",
    },
    {
      conditions: {
        wide: true,
        tablet: false,
        smallTouch: true,
        limitedViewport: false,
        reduceMotion: false,
      },
      expectedMode: "small-touch",
      label: "hybrid touch",
    },
  ])("keeps the $label path unpinned", ({ conditions, expectedMode }) => {
    gsapHarness.conditions = conditions;
    const root = mountStaticNarrative(`boot-signal-${expectedMode}`);
    const view = render(<BootSignalMotionClient rootId={`boot-signal-${expectedMode}`} />);

    expect(root.dataset.bootMotionMode).toBe(expectedMode);
    expect(gsapHarness.triggers).toHaveLength(0);
    expect(gsapHarness.set).toHaveBeenCalledTimes(2);

    view.unmount();
  });

  it("drops an active pin when settled content outgrows the viewport", () => {
    const root = mountStaticNarrative("boot-signal-layout-growth");
    const scene = root.querySelector<HTMLElement>("[data-boot-signal-scene]");
    let sceneHeight = 700;
    let frameCallback: FrameRequestCallback | undefined;

    if (!scene) {
      throw new Error("Expected the layout-growth scene to exist.");
    }

    vi.spyOn(scene, "getBoundingClientRect").mockImplementation(() => ({
      bottom: sceneHeight,
      height: sceneHeight,
      left: 0,
      right: 1_000,
      top: 0,
      width: 1_000,
      x: 0,
      y: 0,
      toJSON: () => ({}),
    }));
    vi.spyOn(window, "requestAnimationFrame").mockImplementation((callback) => {
      frameCallback = callback;
      return 19;
    });

    const view = render(<BootSignalMotionClient rootId="boot-signal-layout-growth" />);
    expect(gsapHarness.triggers).toHaveLength(1);

    sceneHeight = 1_000;
    TestResizeObserver.instances[0]?.resize();
    frameCallback?.(0);

    expect(root.dataset.bootMotionMode).toBe("static");
    expect(gsapHarness.triggers).toHaveLength(0);

    view.unmount();
  });

  it("refreshes an active pin after settled geometry remains eligible", () => {
    const root = mountStaticNarrative("boot-signal-stable-layout");
    let frameCallback: FrameRequestCallback | undefined;

    vi.spyOn(window, "requestAnimationFrame").mockImplementation((callback) => {
      frameCallback = callback;
      return 23;
    });

    const view = render(<BootSignalMotionClient rootId="boot-signal-stable-layout" />);
    const resizeObserver = TestResizeObserver.instances[0];

    if (!resizeObserver) {
      throw new Error("Expected the stable-layout resize observer to exist.");
    }

    resizeObserver.resize();

    if (!frameCallback) {
      throw new Error("Expected stable layout to schedule one refresh frame.");
    }

    frameCallback(0);

    expect(root.dataset.bootMotionMode).toBe("wide");
    expect(gsapHarness.refresh).toHaveBeenCalledWith(true);
    expect(gsapHarness.triggers).toHaveLength(1);

    view.unmount();
  });

  it("declines pinning when expanded content cannot fit the visible scene", () => {
    const root = mountStaticNarrative("boot-signal-expanded");
    const scene = root.querySelector<HTMLElement>("[data-boot-signal-scene]");
    let frameCallback: FrameRequestCallback | undefined;

    if (!scene) {
      throw new Error("Expected the static narrative scene to exist.");
    }

    vi.spyOn(scene, "getBoundingClientRect").mockReturnValue({
      bottom: 1_000,
      height: 1_000,
      left: 0,
      right: 1_000,
      top: 0,
      width: 1_000,
      x: 0,
      y: 0,
      toJSON: () => ({}),
    });
    vi.spyOn(window, "requestAnimationFrame").mockImplementation((callback) => {
      frameCallback = callback;
      return 29;
    });

    const view = render(<BootSignalMotionClient rootId="boot-signal-expanded" />);

    expect(root.dataset.bootMotionMode).toBe("static");
    expect(gsapHarness.triggers).toHaveLength(0);
    expect(gsapHarness.set).toHaveBeenCalledTimes(2);

    const resizeObserver = TestResizeObserver.instances[0];

    if (!resizeObserver) {
      throw new Error("Expected the expanded-layout resize observer to exist.");
    }

    resizeObserver.resize();

    if (!frameCallback) {
      throw new Error("Expected expanded layout to schedule one settlement frame.");
    }

    frameCallback(0);
    expect(gsapHarness.refresh).not.toHaveBeenCalled();

    view.unmount();
  });
});
