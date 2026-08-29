type Cleanup = () => void;

/**
 * Requests one safe ScrollTrigger refresh after layout-affecting resources
 * settle. Normal resize refreshes remain ScrollTrigger's responsibility.
 */
export function watchBootSignalLayoutSettlement(
  root: HTMLElement,
  refresh: () => void,
): Cleanup {
  let active = true;
  let frameId: number | undefined;
  const cleanups: Cleanup[] = [];

  const scheduleRefresh = () => {
    if (!active || frameId !== undefined) {
      return;
    }

    frameId = window.requestAnimationFrame(() => {
      frameId = undefined;

      if (active) {
        refresh();
      }
    });
  };

  root.querySelectorAll("img").forEach((image) => {
    if (image.complete) {
      return;
    }

    image.addEventListener("load", scheduleRefresh, { once: true });
    image.addEventListener("error", scheduleRefresh, { once: true });
    cleanups.push(() => {
      image.removeEventListener("load", scheduleRefresh);
      image.removeEventListener("error", scheduleRefresh);
    });
  });

  root.querySelectorAll("video").forEach((video) => {
    if (video.readyState >= HTMLMediaElement.HAVE_METADATA) {
      return;
    }

    video.addEventListener("loadedmetadata", scheduleRefresh, { once: true });
    cleanups.push(() =>
      video.removeEventListener("loadedmetadata", scheduleRefresh),
    );
  });

  if ("fonts" in document) {
    void document.fonts.ready.then(scheduleRefresh, () => undefined);
  }

  if ("ResizeObserver" in window) {
    const resizeObserver = new ResizeObserver(scheduleRefresh);
    const scene = root.querySelector("[data-boot-signal-scene]") ?? root;

    resizeObserver.observe(scene);
    cleanups.push(() => resizeObserver.disconnect());
  }

  window.addEventListener("orientationchange", scheduleRefresh, {
    passive: true,
  });
  window.addEventListener("pageshow", scheduleRefresh, { passive: true });
  cleanups.push(() => {
    window.removeEventListener("orientationchange", scheduleRefresh);
    window.removeEventListener("pageshow", scheduleRefresh);
  });

  return () => {
    active = false;

    if (frameId !== undefined) {
      window.cancelAnimationFrame(frameId);
    }

    cleanups.forEach((cleanup) => cleanup());
  };
}
