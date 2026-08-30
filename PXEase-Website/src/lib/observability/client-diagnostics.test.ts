// @vitest-environment jsdom
// cspell:words unstub

import { afterEach, describe, expect, it, vi } from "vitest";

import { CLIENT_DIAGNOSTIC_EVENT, reportClientDiagnostic } from "./client-diagnostics";

const DIRTY_COUNTS = {
  activeAnimations: 1,
  clientMarkers: 2,
  transientStyles: 3,
} as const;

function ThrowingCustomEvent(): never {
  throw new Error("constructor unavailable");
}

function reportWithCounts(counts: {
  readonly activeAnimations: number;
  readonly clientMarkers: number;
  readonly transientStyles: number;
}): void {
  reportClientDiagnostic({
    code: "boot_signal_cleanup_leak",
    counts,
  });
}

describe("client diagnostics", () => {
  afterEach(() => {
    vi.restoreAllMocks();
    vi.unstubAllEnvs();
    vi.unstubAllGlobals();
  });

  it("dispatches one synchronous, deeply frozen, allowlisted development event", () => {
    vi.stubEnv("NODE_ENV", "development");
    const events: CustomEvent[] = [];
    const listener = (event: Event) => {
      if (event instanceof CustomEvent) events.push(event);
    };
    window.addEventListener(CLIENT_DIAGNOSTIC_EVENT, listener);

    try {
      const input = {
        code: "boot_signal_cleanup_leak" as const,
        counts: DIRTY_COUNTS,
      };
      reportClientDiagnostic(input);

      expect(events).toHaveLength(1);
      const event = events[0];
      expect(event).toBeDefined();
      expect(event?.type).toBe("ipxease:client-diagnostic");
      expect(event?.bubbles).toBe(false);
      expect(event?.cancelable).toBe(false);
      expect(event?.composed).toBe(false);
      expect(event?.detail).toEqual({
        schemaVersion: 1,
        component: "ui",
        severity: "warning",
        code: "boot_signal_cleanup_leak",
        counts: DIRTY_COUNTS,
      });
      expect(Object.keys(event?.detail ?? {}).toSorted()).toEqual([
        "code",
        "component",
        "counts",
        "schemaVersion",
        "severity",
      ]);
      expect(Object.isFrozen(event?.detail)).toBe(true);
      expect(Object.isFrozen(event?.detail.counts)).toBe(true);
      expect(event?.detail).not.toBe(input);
      expect(event?.detail.counts).not.toBe(input.counts);
      expect(Object.isFrozen(input)).toBe(false);
      expect(Object.isFrozen(input.counts)).toBe(false);
    } finally {
      window.removeEventListener(CLIENT_DIAGNOSTIC_EVENT, listener);
    }
  });

  it("returns before reading input or browser properties outside development and test", () => {
    for (const environment of ["production", "preview", "staging", ""] as const) {
      vi.stubEnv("NODE_ENV", environment);
      let inputReads = 0;
      let browserReads = 0;
      const originalWindow = window;
      vi.stubGlobal(
        "window",
        new Proxy(originalWindow, {
          get(target, property, receiver) {
            browserReads += 1;
            return Reflect.get(target, property, receiver);
          },
        }),
      );
      const input = {
        get code(): "boot_signal_cleanup_leak" {
          inputReads += 1;
          throw new Error("input must remain unread");
        },
        get counts(): typeof DIRTY_COUNTS {
          inputReads += 1;
          throw new Error("counts must remain unread");
        },
      };

      expect(() => reportClientDiagnostic(input)).not.toThrow();
      expect(inputReads).toBe(0);
      expect(browserReads).toBe(0);
      vi.unstubAllGlobals();
    }
  });

  it("returns before reading input or browser properties when NODE_ENV is missing", () => {
    vi.stubEnv("NODE_ENV", undefined);
    let inputReads = 0;
    const browser = vi.spyOn(window, "dispatchEvent");
    const input = {
      get code(): "boot_signal_cleanup_leak" {
        inputReads += 1;
        throw new Error("input must remain unread");
      },
      get counts(): typeof DIRTY_COUNTS {
        inputReads += 1;
        throw new Error("counts must remain unread");
      },
    };

    expect(() => reportClientDiagnostic(input)).not.toThrow();
    expect(inputReads).toBe(0);
    expect(browser).not.toHaveBeenCalled();
  });

  it("suppresses clean snapshots and every invalid numeric class", () => {
    vi.stubEnv("NODE_ENV", "test");
    const dispatch = vi.spyOn(window, "dispatchEvent");
    const invalidValues = [-1, 0.5, Number.NaN, Number.POSITIVE_INFINITY, 10_001];

    reportWithCounts({
      activeAnimations: 0,
      clientMarkers: 0,
      transientStyles: 0,
    });

    for (const value of invalidValues) {
      reportWithCounts({
        activeAnimations: value,
        clientMarkers: 0,
        transientStyles: 0,
      });
    }

    expect(dispatch).not.toHaveBeenCalled();
  });

  it("accepts the inclusive upper count bound", () => {
    vi.stubEnv("NODE_ENV", "development");
    const events: CustomEvent[] = [];
    const listener = (event: Event) => {
      if (event instanceof CustomEvent) events.push(event);
    };
    window.addEventListener(CLIENT_DIAGNOSTIC_EVENT, listener);

    try {
      reportWithCounts({
        activeAnimations: 10_000,
        clientMarkers: 0,
        transientStyles: 0,
      });

      expect(events[0]?.detail.counts.activeAnimations).toBe(10_000);
    } finally {
      window.removeEventListener(CLIENT_DIAGNOSTIC_EVENT, listener);
    }
  });

  it("rejects a wrong code supplied through a mutated runtime object", () => {
    vi.stubEnv("NODE_ENV", "development");
    const dispatch = vi.spyOn(window, "dispatchEvent");
    const input = {
      code: "boot_signal_cleanup_leak" as const,
      counts: DIRTY_COUNTS,
    };
    Object.defineProperty(input, "code", { value: "wrong_code" });

    reportClientDiagnostic(input);

    expect(dispatch).not.toHaveBeenCalled();
  });

  it("reconstructs the detail without arbitrary or sensitive caller keys", () => {
    vi.stubEnv("NODE_ENV", "development");
    const events: CustomEvent[] = [];
    const listener = (event: Event) => {
      if (event instanceof CustomEvent) events.push(event);
    };
    window.addEventListener(CLIENT_DIAGNOSTIC_EVENT, listener);
    const input = {
      code: "boot_signal_cleanup_leak" as const,
      counts: DIRTY_COUNTS,
      rootId: "customer-root",
      token: "secret-token",
      message: "private message",
      url: "https://example.invalid/private",
      error: new Error("private failure"),
    };

    try {
      reportClientDiagnostic(input);
      const serialized = JSON.stringify(events[0]?.detail);

      expect(serialized).toBe(
        '{"schemaVersion":1,"component":"ui","severity":"warning","code":"boot_signal_cleanup_leak","counts":{"activeAnimations":1,"clientMarkers":2,"transientStyles":3}}',
      );
      expect(serialized).not.toMatch(/customer-root|secret-token|private|example\.invalid/i);
    } finally {
      window.removeEventListener(CLIENT_DIAGNOSTIC_EVENT, listener);
    }
  });

  it("contains hostile input and unavailable or throwing browser primitives", () => {
    vi.stubEnv("NODE_ENV", "development");
    const hostileInput = {
      get code(): "boot_signal_cleanup_leak" {
        throw new Error("hostile getter");
      },
      counts: DIRTY_COUNTS,
    };

    expect(() => reportClientDiagnostic(hostileInput)).not.toThrow();

    vi.stubGlobal("window", undefined);
    expect(() => reportWithCounts(DIRTY_COUNTS)).not.toThrow();
    vi.unstubAllGlobals();

    const originalCustomEvent = window.CustomEvent;
    Object.defineProperty(window, "CustomEvent", {
      configurable: true,
      value: undefined,
    });
    expect(() => reportWithCounts(DIRTY_COUNTS)).not.toThrow();
    Object.defineProperty(window, "CustomEvent", {
      configurable: true,
      value: originalCustomEvent,
    });

    Object.defineProperty(window, "CustomEvent", {
      configurable: true,
      get() {
        throw new Error("constructor property unavailable");
      },
    });
    expect(() => reportWithCounts(DIRTY_COUNTS)).not.toThrow();
    Object.defineProperty(window, "CustomEvent", {
      configurable: true,
      value: originalCustomEvent,
    });

    Object.defineProperty(window, "CustomEvent", {
      configurable: true,
      value: ThrowingCustomEvent,
    });
    expect(() => reportWithCounts(DIRTY_COUNTS)).not.toThrow();
    Object.defineProperty(window, "CustomEvent", {
      configurable: true,
      value: originalCustomEvent,
    });

    vi.spyOn(window, "dispatchEvent").mockImplementation(() => {
      throw new Error("dispatch unavailable");
    });
    expect(() => reportWithCounts(DIRTY_COUNTS)).not.toThrow();
  });

  it("does not touch console, network, beacon, or browser storage", () => {
    vi.stubEnv("NODE_ENV", "development");
    const warn = vi.spyOn(console, "warn").mockImplementation(() => undefined);
    const error = vi.spyOn(console, "error").mockImplementation(() => undefined);
    const info = vi.spyOn(console, "info").mockImplementation(() => undefined);
    const log = vi.spyOn(console, "log").mockImplementation(() => undefined);
    const fetch = vi.spyOn(globalThis, "fetch").mockResolvedValue(new Response());
    const localStorage = vi.fn<() => never>(() => {
      throw new Error("local storage accessed");
    });
    const sessionStorage = vi.fn<() => never>(() => {
      throw new Error("session storage accessed");
    });
    const localStorageDescriptor = Object.getOwnPropertyDescriptor(window, "localStorage");
    const sessionStorageDescriptor = Object.getOwnPropertyDescriptor(window, "sessionStorage");
    Object.defineProperty(window, "localStorage", {
      configurable: true,
      get: localStorage,
    });
    Object.defineProperty(window, "sessionStorage", {
      configurable: true,
      get: sessionStorage,
    });
    const beacon = vi.fn<Navigator["sendBeacon"]>(() => false);
    const beaconDescriptor = Object.getOwnPropertyDescriptor(window.navigator, "sendBeacon");
    Object.defineProperty(window.navigator, "sendBeacon", {
      configurable: true,
      value: beacon,
    });

    try {
      reportWithCounts(DIRTY_COUNTS);

      expect(warn).not.toHaveBeenCalled();
      expect(error).not.toHaveBeenCalled();
      expect(info).not.toHaveBeenCalled();
      expect(log).not.toHaveBeenCalled();
      expect(fetch).not.toHaveBeenCalled();
      expect(beacon).not.toHaveBeenCalled();
      expect(localStorage).not.toHaveBeenCalled();
      expect(sessionStorage).not.toHaveBeenCalled();
    } finally {
      if (localStorageDescriptor) {
        Object.defineProperty(window, "localStorage", localStorageDescriptor);
      } else {
        Reflect.deleteProperty(window, "localStorage");
      }
      if (sessionStorageDescriptor) {
        Object.defineProperty(window, "sessionStorage", sessionStorageDescriptor);
      } else {
        Reflect.deleteProperty(window, "sessionStorage");
      }
      if (beaconDescriptor) {
        Object.defineProperty(window.navigator, "sendBeacon", beaconDescriptor);
      } else {
        Reflect.deleteProperty(window.navigator, "sendBeacon");
      }
    }
  });
});
