import type { ComponentType, ReactNode } from "react";

import { render } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";

interface DynamicModule {
  default: ComponentType<{ rootId: string }>;
}

interface LoadingState {
  error: Error | null;
  isLoading: boolean;
  pastDelay: boolean;
  timedOut: boolean;
}

const dynamicHarness = vi.hoisted(() => ({
  load: undefined as (() => Promise<DynamicModule>) | undefined,
  loading: undefined as ((state: LoadingState) => ReactNode) | undefined,
}));

vi.mock("next/dynamic", () => ({
  default: (
    load: () => Promise<DynamicModule>,
    options: { loading: (state: LoadingState) => ReactNode },
  ) => {
    dynamicHarness.load = load;
    dynamicHarness.loading = options.loading;

    return function DeferredMotionBoundary() {
      return null;
    };
  },
}));

vi.mock("../BootSignalMotionClient", () => {
  throw new Error("Synthetic motion chunk failure");
});

describe("BootSignalLoader dynamic fallback", () => {
  it("renders null while loading and after a failed motion import", async () => {
    await import("../BootSignalLoader");

    if (!dynamicHarness.load || !dynamicHarness.loading) {
      throw new Error("Expected the dynamic loader contract to be captured.");
    }

    const loadingView = render(
      <>
        {dynamicHarness.loading({
          error: null,
          isLoading: true,
          pastDelay: false,
          timedOut: false,
        })}
      </>,
    );
    expect(loadingView.container.childElementCount).toBe(0);

    const loaded = await dynamicHarness.load();
    const StaticFallback = loaded.default;
    const fallbackView = render(<StaticFallback rootId="boot-signal-import-failure" />);

    expect(fallbackView.container.childElementCount).toBe(0);
  });
});
