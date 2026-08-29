// cspell:words unstub
// oxlint-disable-next-line import/no-unassigned-import -- Registers DOM matchers by side effect.
import "@testing-library/jest-dom/vitest";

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

  readonly root = null;
  readonly rootMargin = "";
  readonly scrollMargin = "";
  readonly thresholds = [0.01];
  readonly observe = vi.fn<(target: Element) => void>();
  readonly unobserve = vi.fn<(target: Element) => void>();
  readonly disconnect = vi.fn<() => void>();
  readonly takeRecords = vi.fn<() => IntersectionObserverEntry[]>(() => []);

  constructor(
    private readonly callback: IntersectionObserverCallback,
    _options?: IntersectionObserverInit,
  ) {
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

describe("BootSignalLoader", () => {
  beforeEach(() => {
    TestIntersectionObserver.instances = [];
    TestMediaQueryList.instances.clear();
    mediaMatches.clear();
    mediaMatches.set(BOOT_SIGNAL_MEDIA_QUERIES.wide, true);
    mediaMatches.set(BOOT_SIGNAL_MEDIA_QUERIES.smallTouch, false);
    mediaMatches.set(BOOT_SIGNAL_MEDIA_QUERIES.reduceMotion, false);
    vi.stubGlobal("IntersectionObserver", TestIntersectionObserver);
    vi.stubGlobal("matchMedia", vi.fn<(query: string) => MediaQueryList>(createMediaQueryList));
  });

  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("does not render the GSAP chunk until the static narrative approaches", () => {
    render(
      <>
        <section id="boot-signal-loader-test" />
        <BootSignalLoader rootId="boot-signal-loader-test" />
      </>,
    );

    const target = document.getElementById("boot-signal-loader-test");
    const observer = TestIntersectionObserver.instances[0];

    if (!target || !observer) {
      throw new Error("Expected the loader target and observer to exist.");
    }

    expect(screen.queryByTestId("motion-chunk")).not.toBeInTheDocument();
    expect(observer.observe).toHaveBeenCalledWith(target);

    act(() => observer.intersect(target, false));
    expect(screen.queryByTestId("motion-chunk")).not.toBeInTheDocument();
    expect(observer.disconnect).not.toHaveBeenCalled();

    act(() => observer.intersect(target));

    expect(screen.getByTestId("motion-chunk")).toHaveTextContent("boot-signal-loader-test");
    expect(observer.disconnect).toHaveBeenCalledTimes(1);
  });

  it("keeps the static fallback when the target is absent", () => {
    render(<BootSignalLoader rootId="boot-signal-missing" />);

    expect(TestIntersectionObserver.instances).toHaveLength(0);
    expect(screen.queryByTestId("motion-chunk")).not.toBeInTheDocument();
  });

  it("keeps the static fallback when browser eligibility APIs are unavailable", () => {
    vi.unstubAllGlobals();
    Reflect.deleteProperty(window, "IntersectionObserver");
    vi.stubGlobal("matchMedia", vi.fn<(query: string) => MediaQueryList>(createMediaQueryList));

    const withoutObserver = render(
      <>
        <section id="boot-signal-no-observer" />
        <BootSignalLoader rootId="boot-signal-no-observer" />
      </>,
    );

    expect(TestIntersectionObserver.instances).toHaveLength(0);
    expect(screen.queryByTestId("motion-chunk")).not.toBeInTheDocument();
    withoutObserver.unmount();

    vi.stubGlobal("IntersectionObserver", TestIntersectionObserver);
    vi.stubGlobal("matchMedia", undefined);

    render(
      <>
        <section id="boot-signal-no-media-query" />
        <BootSignalLoader rootId="boot-signal-no-media-query" />
      </>,
    );

    expect(TestIntersectionObserver.instances).toHaveLength(0);
    expect(screen.queryByTestId("motion-chunk")).not.toBeInTheDocument();
  });

  it("disconnects its observer during repeated unmounts", () => {
    const first = render(
      <>
        <section id="boot-signal-loader-first" />
        <BootSignalLoader rootId="boot-signal-loader-first" />
      </>,
    );
    const firstObserver = TestIntersectionObserver.instances[0];

    if (!firstObserver) {
      throw new Error("Expected the first loader observer to exist.");
    }

    first.unmount();
    expect(firstObserver.disconnect).toHaveBeenCalledTimes(1);

    const second = render(
      <>
        <section id="boot-signal-loader-second" />
        <BootSignalLoader rootId="boot-signal-loader-second" />
      </>,
    );
    const secondObserver = TestIntersectionObserver.instances[1];

    if (!secondObserver) {
      throw new Error("Expected the second loader observer to exist.");
    }

    second.unmount();
    expect(secondObserver.disconnect).toHaveBeenCalledTimes(1);
  });

  it("keeps touch static and loads only after the nearby viewport becomes eligible", () => {
    mediaMatches.set(BOOT_SIGNAL_MEDIA_QUERIES.smallTouch, true);

    render(
      <>
        <section id="boot-signal-loader-touch" />
        <BootSignalLoader rootId="boot-signal-loader-touch" />
      </>,
    );

    const target = document.getElementById("boot-signal-loader-touch");
    const observer = TestIntersectionObserver.instances[0];

    if (!target || !observer) {
      throw new Error("Expected the touch loader target and observer to exist.");
    }

    act(() => observer.intersect(target));
    expect(screen.queryByTestId("motion-chunk")).not.toBeInTheDocument();

    act(() => {
      mediaMatches.set(BOOT_SIGNAL_MEDIA_QUERIES.smallTouch, false);
      dispatchMediaChange(BOOT_SIGNAL_MEDIA_QUERIES.smallTouch);
    });

    expect(screen.getByTestId("motion-chunk")).toHaveTextContent("boot-signal-loader-touch");
  });
});
