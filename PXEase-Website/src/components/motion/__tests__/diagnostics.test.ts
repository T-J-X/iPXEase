// cspell:words unstub
import { afterEach, describe, expect, it, vi } from "vitest";

import { CLIENT_DIAGNOSTIC_EVENT } from "@/lib/observability/client-diagnostics";

import { inspectBootSignalRuntime, reportBootSignalRuntimeLeaks } from "../diagnostics";

const LEAK_SNAPSHOTS = [
  {
    label: "active animation",
    snapshot: { activeAnimations: 1, clientMarkers: 0, transientStyles: 0 },
  },
  {
    label: "client marker",
    snapshot: { activeAnimations: 0, clientMarkers: 1, transientStyles: 0 },
  },
  {
    label: "transient style",
    snapshot: { activeAnimations: 0, clientMarkers: 0, transientStyles: 1 },
  },
] as const;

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
    vi.unstubAllEnvs();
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

  it.each(LEAK_SNAPSHOTS)("reports $label residue synchronously", ({ snapshot }) => {
    const events: CustomEvent[] = [];
    const listener = (event: Event) => {
      if (event instanceof CustomEvent) events.push(event);
    };
    window.addEventListener(CLIENT_DIAGNOSTIC_EVENT, listener);

    try {
      reportBootSignalRuntimeLeaks(snapshot);

      expect(events).toHaveLength(1);
      expect(events[0]?.detail).toEqual({
        schemaVersion: 1,
        component: "ui",
        severity: "warning",
        code: "boot_signal_cleanup_leak",
        counts: snapshot,
      });
      expect(events[0]?.detail).not.toHaveProperty("rootId");
      expect(JSON.stringify(events[0]?.detail)).not.toContain("boot-signal-review");
    } finally {
      window.removeEventListener(CLIENT_DIAGNOSTIC_EVENT, listener);
    }
  });

  it("keeps clean and production cleanup silent", () => {
    const events: CustomEvent[] = [];
    const listener = (event: Event) => {
      if (event instanceof CustomEvent) events.push(event);
    };
    window.addEventListener(CLIENT_DIAGNOSTIC_EVENT, listener);

    try {
      reportBootSignalRuntimeLeaks({
        activeAnimations: 0,
        clientMarkers: 0,
        transientStyles: 0,
      });
      vi.stubEnv("NODE_ENV", "production");
      reportBootSignalRuntimeLeaks({
        activeAnimations: 1,
        clientMarkers: 1,
        transientStyles: 1,
      });

      expect(events).toHaveLength(0);
    } finally {
      window.removeEventListener(CLIENT_DIAGNOSTIC_EVENT, listener);
    }
  });
});
