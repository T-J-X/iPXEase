// cspell:words unstub
import { act, cleanup, render, screen } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { BootSignalLoader } from "../BootSignalLoader";
import { BOOT_SIGNAL_MEDIA_QUERIES } from "../motion-plan";

vi.mock("next/dynamic", async () => {
  const React = await vi.importActual<typeof import("react")>("react");

  return {
    default: () => {
      return function MotionChunk({ rootId }: { rootId: string }) {
        return React.createElement("output", { "data-testid": "motion-chunk" }, rootId);
      };
    },
  };
});

class TestIntersectionObserver implements IntersectionObserver {
  static instances: TestIntersectionObserver[] = [];
  static throwOnConstruct = false;

  readonly root = null;
  readonly rootMargin: string;
  readonly scrollMargin = "";
  readonly thresholds: readonly number[];
  readonly observe = vi.fn<(target: Element) => void>();
  readonly unobserve = vi.fn<(target: Element) => void>();
  readonly disconnect = vi.fn<() => void>();
  readonly takeRecords = vi.fn<() => IntersectionObserverEntry[]>(() => []);

  constructor(
    private readonly callback: IntersectionObserverCallback,
    options: IntersectionObserverInit = {},
  ) {
    if (TestIntersectionObserver.throwOnConstruct) {
      throw new Error("Synthetic intersection observer failure");
    }

    this.rootMargin = options.rootMargin ?? "0px";
    this.thresholds = Array.isArray(options.threshold)
      ? options.threshold
      : [options.threshold ?? 0];
    TestIntersectionObserver.instances.push(this);
  }

  intersect(target: Element, isIntersecting = true) {
    this.callback(
      [
        {
          boundingClientRect: target.getBoundingClientRect(),
          intersectionRatio: isIntersecting ? 1 : 0,
          intersectionRect: target.getBoundingClientRect(),
          isIntersecting,
          rootBounds: null,
          target,
          time: 0,
        },
      ],
      this,
    );
  }
}

class TestPerformanceObserver implements PerformanceObserver {
  static instances: TestPerformanceObserver[] = [];
  static supportedEntryTypes = ["largest-contentful-paint"];
  static throwOnObserve = false;

  readonly disconnect = vi.fn<() => void>();
  readonly observe = vi.fn<(options?: PerformanceObserverInit) => void>(() => {
    if (TestPerformanceObserver.throwOnObserve) {
      throw new Error("Synthetic LCP observer failure");
    }
  });
  readonly takeRecords = vi.fn<() => PerformanceEntryList>(() => []);

  constructor(private readonly callback: PerformanceObserverCallback) {
    TestPerformanceObserver.instances.push(this);
  }

  emit(entryType: string) {
    const entry: PerformanceEntry = {
      duration: 0,
      entryType,
      name: "boot-signal-test-entry",
      startTime: 100,
      toJSON: () => ({}),
    };
    const entries = [entry];
    const list: PerformanceObserverEntryList = {
      getEntries: () => entries,
      getEntriesByName: (name) => entries.filter((candidate) => candidate.name === name),
      getEntriesByType: (type) => entries.filter((candidate) => candidate.entryType === type),
    };

    this.callback(list, this);
  }
}

const mediaMatches = new Map<string, boolean>();
type LegacyMediaQueryListener = Parameters<MediaQueryList["addListener"]>[0];

class TestMediaQueryList implements MediaQueryList {
  static instances = new Map<string, Set<TestMediaQueryList>>();

  readonly onchange: MediaQueryList["onchange"] = null;
  private readonly listeners = new Set<EventListenerOrEventListenerObject>();
  private readonly legacyListeners = new Set<LegacyMediaQueryListener>();

  constructor(readonly media: string) {
    const instances = TestMediaQueryList.instances.get(media) ?? new Set();
    instances.add(this);
    TestMediaQueryList.instances.set(media, instances);
  }

  get listenerCount() {
    return this.listeners.size;
  }

  get matches() {
    return mediaMatches.get(this.media) ?? false;
  }

  addEventListener<K extends keyof MediaQueryListEventMap>(
    _type: K,
    listener: (this: MediaQueryList, event: MediaQueryListEventMap[K]) => void,
    _options?: boolean | AddEventListenerOptions,
  ): void;
  addEventListener(
    _type: string,
    listener: EventListenerOrEventListenerObject | null,
    _options?: boolean | AddEventListenerOptions,
  ): void;
  addEventListener(_type: string, listener: EventListenerOrEventListenerObject | null) {
    if (listener) {
      this.listeners.add(listener);
    }
  }

  removeEventListener<K extends keyof MediaQueryListEventMap>(
    _type: K,
    listener: (this: MediaQueryList, event: MediaQueryListEventMap[K]) => void,
    _options?: boolean | EventListenerOptions,
  ): void;
  removeEventListener(
    _type: string,
    listener: EventListenerOrEventListenerObject | null,
    _options?: boolean | EventListenerOptions,
  ): void;
  removeEventListener(_type: string, listener: EventListenerOrEventListenerObject | null) {
    if (listener) {
      this.listeners.delete(listener);
    }
  }

  addListener(listener: LegacyMediaQueryListener) {
    this.legacyListeners.add(listener);
  }

  removeListener(listener: LegacyMediaQueryListener) {
    this.legacyListeners.delete(listener);
  }

  dispatchEvent(event: Event) {
    this.listeners.forEach((listener) => {
      if (typeof listener === "function") {
        listener(event);
      } else {
        listener.handleEvent(event);
      }
    });
    return true;
  }
}

function dispatchMediaChange(query: string) {
  const event = new Event("change");

  TestMediaQueryList.instances.get(query)?.forEach((queryList) => queryList.dispatchEvent(event));
}

function createMediaQueryList(query: string): MediaQueryList {
  return new TestMediaQueryList(query);
}

function renderLoader(rootId: string) {
  return render(
    <>
      <section id={rootId} />
      <BootSignalLoader rootId={rootId} />
    </>,
  );
}

function completeEligibility(rootId: string) {
  const target = document.getElementById(rootId);
  const intersectionObserver = TestIntersectionObserver.instances.at(-1);
  const lcpObserver = TestPerformanceObserver.instances.at(-1);

  if (!target || !intersectionObserver || !lcpObserver) {
    throw new Error("Expected both eligibility observers and the target.");
  }

  act(() => {
    intersectionObserver.intersect(target);
    lcpObserver.emit("largest-contentful-paint");
  });

  return { intersectionObserver, lcpObserver };
}

describe("BootSignalLoader", () => {
  let originalVisibility: PropertyDescriptor | undefined;

  beforeEach(() => {
    TestIntersectionObserver.instances = [];
    TestIntersectionObserver.throwOnConstruct = false;
    TestPerformanceObserver.instances = [];
    TestPerformanceObserver.supportedEntryTypes = ["largest-contentful-paint"];
    TestPerformanceObserver.throwOnObserve = false;
    TestMediaQueryList.instances.clear();
    mediaMatches.clear();
    mediaMatches.set(BOOT_SIGNAL_MEDIA_QUERIES.wide, true);
    mediaMatches.set(BOOT_SIGNAL_MEDIA_QUERIES.smallTouch, false);
    mediaMatches.set(BOOT_SIGNAL_MEDIA_QUERIES.limitedViewport, false);
    mediaMatches.set(BOOT_SIGNAL_MEDIA_QUERIES.reduceMotion, false);
    mediaMatches.set(BOOT_SIGNAL_MEDIA_QUERIES.forcedColors, false);
    originalVisibility = Object.getOwnPropertyDescriptor(document, "visibilityState");
    Object.defineProperty(document, "visibilityState", {
      configurable: true,
      value: "visible",
    });
    vi.stubGlobal("IntersectionObserver", TestIntersectionObserver);
    vi.stubGlobal("PerformanceObserver", TestPerformanceObserver);
    vi.stubGlobal("matchMedia", vi.fn<(query: string) => MediaQueryList>(createMediaQueryList));
  });

  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();

    if (originalVisibility) {
      Object.defineProperty(document, "visibilityState", originalVisibility);
    } else {
      Reflect.deleteProperty(document, "visibilityState");
    }
  });

  it("waits for both near-viewport and buffered LCP gates", () => {
    renderLoader("boot-signal-two-gates");

    const target = document.getElementById("boot-signal-two-gates");
    const intersectionObserver = TestIntersectionObserver.instances[0];
    const lcpObserver = TestPerformanceObserver.instances[0];

    if (!target || !intersectionObserver || !lcpObserver) {
      throw new Error("Expected both eligibility observers and the target.");
    }

    expect(intersectionObserver.rootMargin).toBe("50% 0px");
    expect(intersectionObserver.thresholds).toEqual([0.01]);
    expect(lcpObserver.observe).toHaveBeenCalledWith({
      buffered: true,
      type: "largest-contentful-paint",
    });
    expect(screen.queryByTestId("motion-chunk")).not.toBeInTheDocument();

    act(() => intersectionObserver.intersect(target));
    expect(screen.queryByTestId("motion-chunk")).not.toBeInTheDocument();

    act(() => lcpObserver.emit("layout-shift"));
    expect(screen.queryByTestId("motion-chunk")).not.toBeInTheDocument();

    act(() => lcpObserver.emit("largest-contentful-paint"));
    expect(screen.getByTestId("motion-chunk")).toHaveTextContent("boot-signal-two-gates");
    expect(intersectionObserver.disconnect).toHaveBeenCalledTimes(1);
    expect(lcpObserver.disconnect).toHaveBeenCalled();
    expect(
      [...TestMediaQueryList.instances.values()].every((instances) =>
        [...instances].every((instance) => instance.listenerCount === 0),
      ),
    ).toBe(true);
  });

  it("accepts an LCP record before the narrative approaches", () => {
    renderLoader("boot-signal-lcp-first");

    const target = document.getElementById("boot-signal-lcp-first");
    const intersectionObserver = TestIntersectionObserver.instances[0];
    const lcpObserver = TestPerformanceObserver.instances[0];

    if (!target || !intersectionObserver || !lcpObserver) {
      throw new Error("Expected both eligibility observers and the target.");
    }

    act(() => lcpObserver.emit("largest-contentful-paint"));
    expect(screen.queryByTestId("motion-chunk")).not.toBeInTheDocument();

    act(() => intersectionObserver.intersect(target, false));
    expect(screen.queryByTestId("motion-chunk")).not.toBeInTheDocument();

    act(() => intersectionObserver.intersect(target));
    expect(screen.getByTestId("motion-chunk")).toHaveTextContent("boot-signal-lcp-first");
  });

  it.each([
    {
      label: "touch",
      query: BOOT_SIGNAL_MEDIA_QUERIES.smallTouch,
    },
    {
      label: "reduced motion",
      query: BOOT_SIGNAL_MEDIA_QUERIES.reduceMotion,
    },
    {
      label: "forced colours",
      query: BOOT_SIGNAL_MEDIA_QUERIES.forcedColors,
    },
    {
      label: "limited height",
      query: BOOT_SIGNAL_MEDIA_QUERIES.limitedViewport,
    },
  ])("keeps $label static and does not render the GSAP chunk", ({ query }) => {
    mediaMatches.set(query, true);
    renderLoader("boot-signal-constrained");

    completeEligibility("boot-signal-constrained");
    expect(screen.queryByTestId("motion-chunk")).not.toBeInTheDocument();
  });

  it("keeps non-wide fine-pointer layouts static", () => {
    mediaMatches.set(BOOT_SIGNAL_MEDIA_QUERIES.wide, false);
    renderLoader("boot-signal-not-wide");

    completeEligibility("boot-signal-not-wide");
    expect(screen.queryByTestId("motion-chunk")).not.toBeInTheDocument();
  });

  it("waits while hidden and reevaluates when the document becomes visible", () => {
    Object.defineProperty(document, "visibilityState", {
      configurable: true,
      value: "hidden",
    });
    renderLoader("boot-signal-hidden");
    completeEligibility("boot-signal-hidden");
    expect(screen.queryByTestId("motion-chunk")).not.toBeInTheDocument();

    Object.defineProperty(document, "visibilityState", {
      configurable: true,
      value: "visible",
    });
    act(() => {
      document.dispatchEvent(new Event("visibilitychange"));
    });
    expect(screen.getByTestId("motion-chunk")).toHaveTextContent("boot-signal-hidden");
  });

  it("can become eligible before any enhancement request is made", () => {
    mediaMatches.set(BOOT_SIGNAL_MEDIA_QUERIES.smallTouch, true);
    renderLoader("boot-signal-retarget");
    completeEligibility("boot-signal-retarget");
    expect(screen.queryByTestId("motion-chunk")).not.toBeInTheDocument();

    act(() => {
      mediaMatches.set(BOOT_SIGNAL_MEDIA_QUERIES.smallTouch, false);
      dispatchMediaChange(BOOT_SIGNAL_MEDIA_QUERIES.smallTouch);
    });
    expect(screen.getByTestId("motion-chunk")).toHaveTextContent("boot-signal-retarget");
  });

  it("keeps the static fallback when the root or required APIs are unavailable", () => {
    render(<BootSignalLoader rootId="boot-signal-missing" />);
    expect(TestIntersectionObserver.instances).toHaveLength(0);

    vi.unstubAllGlobals();
    vi.stubGlobal("PerformanceObserver", TestPerformanceObserver);
    vi.stubGlobal("matchMedia", vi.fn<(query: string) => MediaQueryList>(createMediaQueryList));
    const withoutIntersection = renderLoader("boot-signal-no-intersection-observer");
    expect(screen.queryByTestId("motion-chunk")).not.toBeInTheDocument();
    withoutIntersection.unmount();

    vi.stubGlobal("IntersectionObserver", TestIntersectionObserver);
    vi.stubGlobal("matchMedia", undefined);
    const withoutMediaQueries = renderLoader("boot-signal-no-media-query");
    expect(screen.queryByTestId("motion-chunk")).not.toBeInTheDocument();
    withoutMediaQueries.unmount();

    vi.stubGlobal("matchMedia", vi.fn<(query: string) => MediaQueryList>(createMediaQueryList));
    vi.stubGlobal("PerformanceObserver", undefined);
    renderLoader("boot-signal-no-performance-observer");
    expect(screen.queryByTestId("motion-chunk")).not.toBeInTheDocument();
  });

  it("declines unsupported LCP observation without installing other observers", () => {
    TestPerformanceObserver.supportedEntryTypes = ["layout-shift"];
    renderLoader("boot-signal-no-lcp-support");

    expect(TestPerformanceObserver.instances).toHaveLength(0);
    expect(TestIntersectionObserver.instances).toHaveLength(0);
    expect(screen.queryByTestId("motion-chunk")).not.toBeInTheDocument();
  });

  it("cleans partial subscriptions when observer setup throws", () => {
    TestIntersectionObserver.throwOnConstruct = true;
    renderLoader("boot-signal-intersection-setup-failure");

    expect(TestPerformanceObserver.instances[0]?.disconnect).toHaveBeenCalledTimes(1);
    expect(
      [...TestMediaQueryList.instances.values()].every((instances) =>
        [...instances].every((instance) => instance.listenerCount === 0),
      ),
    ).toBe(true);
    expect(screen.queryByTestId("motion-chunk")).not.toBeInTheDocument();

    cleanup();
    TestIntersectionObserver.throwOnConstruct = false;
    TestPerformanceObserver.throwOnObserve = true;
    renderLoader("boot-signal-lcp-setup-failure");

    expect(TestIntersectionObserver.instances).toHaveLength(0);
    expect(
      [...TestMediaQueryList.instances.values()].every((instances) =>
        [...instances].every((instance) => instance.listenerCount === 0),
      ),
    ).toBe(true);
    expect(screen.queryByTestId("motion-chunk")).not.toBeInTheDocument();
  });

  it("disconnects observers and listeners on every repeated unmount", () => {
    for (let index = 0; index < 3; index += 1) {
      const view = renderLoader(`boot-signal-unmount-${index}`);
      const intersectionObserver = TestIntersectionObserver.instances[index];
      const lcpObserver = TestPerformanceObserver.instances[index];

      if (!intersectionObserver || !lcpObserver) {
        throw new Error("Expected one observer pair per mount.");
      }

      view.unmount();
      expect(intersectionObserver.disconnect).toHaveBeenCalledTimes(1);
      expect(lcpObserver.disconnect).toHaveBeenCalledTimes(1);
    }

    expect(
      [...TestMediaQueryList.instances.values()].every((instances) =>
        [...instances].every((instance) => instance.listenerCount === 0),
      ),
    ).toBe(true);
  });
});
