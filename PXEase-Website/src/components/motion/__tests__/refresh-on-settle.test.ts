// cspell:words unstub
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { watchBootSignalLayoutSettlement } from "../refresh-on-settle";

describe("watchBootSignalLayoutSettlement", () => {
  let animationFrameCallback: FrameRequestCallback | undefined;
  let originalFonts: PropertyDescriptor | undefined;
  let resizeCallback: ResizeObserverCallback | undefined;
  let resizeObservers: ResizeObserver[];
  const resizeDisconnect = vi.fn<() => void>();
  const resizeObserve = vi.fn<(target: Element) => void>();

  beforeEach(() => {
    animationFrameCallback = undefined;
    resizeCallback = undefined;
    resizeObservers = [];
    resizeDisconnect.mockClear();
    resizeObserve.mockClear();
    originalFonts = Object.getOwnPropertyDescriptor(document, "fonts");
    Object.defineProperty(document, "fonts", {
      configurable: true,
      value: {
        ready: new Promise(() => undefined),
      },
    });
    vi.spyOn(window, "requestAnimationFrame").mockImplementation((callback) => {
      animationFrameCallback = callback;
      return 17;
    });
    vi.spyOn(window, "cancelAnimationFrame").mockImplementation(() => undefined);
    vi.stubGlobal(
      "ResizeObserver",
      class TestResizeObserver implements ResizeObserver {
        constructor(callback: ResizeObserverCallback) {
          resizeCallback = callback;
          resizeObservers.push(this);
        }

        observe = resizeObserve;
        unobserve = vi.fn<(target: Element) => void>();
        disconnect = resizeDisconnect;
      },
    );
  });

  afterEach(() => {
    vi.restoreAllMocks();
    vi.unstubAllGlobals();

    if (originalFonts) {
      Object.defineProperty(document, "fonts", originalFonts);
    } else {
      Reflect.deleteProperty(document, "fonts");
    }
  });

  it("coalesces media settlement into one frame and removes every listener", () => {
    const root = document.createElement("div");
    const image = document.createElement("img");
    const video = document.createElement("video");
    const refresh = vi.fn<() => void>();

    Object.defineProperty(image, "complete", {
      configurable: true,
      value: false,
    });
    root.append(image, video);

    const stop = watchBootSignalLayoutSettlement(root, refresh);

    image.dispatchEvent(new Event("load"));
    video.dispatchEvent(new Event("loadedmetadata"));

    expect(window.requestAnimationFrame).toHaveBeenCalledTimes(1);
    animationFrameCallback?.(0);
    expect(refresh).toHaveBeenCalledTimes(1);

    const resizeObserver = resizeObservers[0];

    if (!resizeCallback || !resizeObserver) {
      throw new Error("Expected the resize observer to be installed.");
    }

    resizeCallback([], resizeObserver);
    expect(resizeObserve).toHaveBeenCalledWith(root);
    expect(window.requestAnimationFrame).toHaveBeenCalledTimes(2);

    window.dispatchEvent(new Event("orientationchange"));
    expect(window.requestAnimationFrame).toHaveBeenCalledTimes(2);

    stop();
    expect(window.cancelAnimationFrame).toHaveBeenCalledWith(17);
    expect(resizeDisconnect).toHaveBeenCalledTimes(1);

    image.dispatchEvent(new Event("error"));
    video.dispatchEvent(new Event("loadedmetadata"));
    window.dispatchEvent(new PageTransitionEvent("pageshow"));
    expect(window.requestAnimationFrame).toHaveBeenCalledTimes(2);
  });

  it("skips settled media and optional APIs, then ignores a stale cleanup frame", () => {
    const root = document.createElement("div");
    const image = document.createElement("img");
    const video = document.createElement("video");
    const refresh = vi.fn<() => void>();

    Object.defineProperty(image, "complete", {
      configurable: true,
      value: true,
    });
    Object.defineProperty(video, "readyState", {
      configurable: true,
      value: HTMLMediaElement.HAVE_METADATA,
    });
    root.append(image, video);
    Reflect.deleteProperty(document, "fonts");
    vi.unstubAllGlobals();
    Reflect.deleteProperty(window, "ResizeObserver");

    const stop = watchBootSignalLayoutSettlement(root, refresh);

    image.dispatchEvent(new Event("load"));
    video.dispatchEvent(new Event("loadedmetadata"));
    expect(window.requestAnimationFrame).not.toHaveBeenCalled();

    window.dispatchEvent(new PageTransitionEvent("pageshow"));
    expect(window.requestAnimationFrame).toHaveBeenCalledTimes(1);

    stop();

    if (!animationFrameCallback) {
      throw new Error("Expected pageshow to schedule one settlement frame.");
    }

    animationFrameCallback(0);
    expect(refresh).not.toHaveBeenCalled();
    expect(window.cancelAnimationFrame).toHaveBeenCalledWith(17);
  });

  it("keeps font readiness failure as a static no-op", async () => {
    const root = document.createElement("div");
    const refresh = vi.fn<() => void>();

    Object.defineProperty(document, "fonts", {
      configurable: true,
      value: {
        ready: Promise.reject(new Error("Synthetic font readiness failure")),
      },
    });

    const stop = watchBootSignalLayoutSettlement(root, refresh);
    await Promise.resolve();

    expect(refresh).not.toHaveBeenCalled();
    stop();
  });
});
