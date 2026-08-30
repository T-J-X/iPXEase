import { afterEach, describe, expect, it, vi } from "vitest";

import { inspectBootSignalRuntime, reportBootSignalRuntimeLeaks } from "../diagnostics";

function createRoot(): HTMLElement {
  const root = document.createElement("section");
  root.innerHTML = `
    <div data-boot-hardware-context></div>
    <span data-boot-acquisition-segment="discover"></span>
  `;
  return root;
}

describe("Boot Signal runtime diagnostics", () => {
  afterEach(() => {
    vi.restoreAllMocks();
  });

  it("reports a clean static root after lifecycle cleanup", () => {
    const root = createRoot();

    expect(inspectBootSignalRuntime(root, () => 0)).toEqual({
      activeAnimations: 0,
      clientMarkers: 0,
      transientStyles: 0,
    });
  });

  it("counts active animation, marker and inline-style residue", () => {
    const root = createRoot();
    const hardware = root.querySelector<HTMLElement>("[data-boot-hardware-context]");

    if (!hardware) {
      throw new Error("Expected the hardware target.");
    }

    root.dataset.bootMotionClient = "active";
    hardware.style.transform = "translateX(2px)";

    expect(inspectBootSignalRuntime(root, () => 1)).toEqual({
      activeAnimations: 1,
      clientMarkers: 1,
      transientStyles: 1,
    });
  });

  it("warns synchronously only when non-production cleanup retains state", () => {
    const warn = vi.spyOn(console, "warn").mockImplementation(() => undefined);

    reportBootSignalRuntimeLeaks("boot-signal-review", {
      activeAnimations: 1,
      clientMarkers: 0,
      transientStyles: 2,
    });

    expect(warn).toHaveBeenCalledWith(
      "[BootSignalNarrative] Runtime cleanup retained state for boot-signal-review: 1 animation(s), 0 marker(s), 2 styled target(s).",
    );

    warn.mockClear();
    reportBootSignalRuntimeLeaks("boot-signal-review", {
      activeAnimations: 0,
      clientMarkers: 0,
      transientStyles: 0,
    });
    expect(warn).not.toHaveBeenCalled();
  });
});
